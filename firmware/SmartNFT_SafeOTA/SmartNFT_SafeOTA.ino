/*
 * Smart NFT Hydroponic Monitoring & Circulation — Terintegrasi Safe OTA
 * Board   : ESP32 Dev Module (Partition Scheme: Default 4MB with spiffs)
 * Basis   : kode_praktikum_ota/kode/P3_SafeOTA/P3_SafeOTA.ino
 * Library : ArduinoJson versi 7.x (wajib)
 *           Opsional saat sensor fisik aktif: DHT sensor library, OneWire,
 *           DallasTemperature, LiquidCrystal_I2C.
 *
 * Fitur:
 *  - Safe OTA penuh (SemVer anti-downgrade, FAULT_MODE, MAX_TRIAL_BOOTS,
 *    EEPROM pending/blacklist/lastGood, verifikasi MD5, Root CA HTTPS).
 *  - enterSafeState() mengatur relay pompa GPIO26 ke RELAY_OFF saat startup,
 *    saat OTA mulai (Pull/Push), dan saat rollback.
 *  - projectHealthCheck() realistis: Wi-Fi, free heap, opsional I2C 0x27,
 *    serta validitas DHT22/DS18B20 jika sensor fisik diaktifkan.
 *    Debit flow == 0 saat pompa OFF TIDAK menggagalkan health check.
 *  - Komunikasi non-blocking (millis()) ke backend lokal port 8000:
 *      POST /api/telemetry
 *      GET  /api/pump/command
 *      POST /api/pump/ack
 */

#include "config.h"
#include "root_ca.h"

#if !defined(ESP32)
  #error "Firmware ini dirancang khusus untuk ESP32 Dev Module (peta pin GPIO4..35)."
#endif

#include <ArduinoJson.h>
#include <EEPROM.h>
#include <HTTPClient.h>
#include <Update.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <Wire.h>
#include <math.h>
#include <time.h>

#if ENABLE_PUSH_OTA
  #include <ArduinoOTA.h>
  #include <ESPmDNS.h>
#endif

#if ENABLE_DHT22
  #include <DHT.h>
#endif

#if ENABLE_DS18B20
  #include <DallasTemperature.h>
  #include <OneWire.h>
#endif

#if ENABLE_LCD_I2C
  #include <LiquidCrystal_I2C.h>
#endif

#define BOARD_NAME "esp32"

// ---- Versi firmware: NAIKKAN di setiap biner baru, harus sama dengan manifest ----
const char* FW_VERSION = "1.0.0";
const unsigned long BLINK_INTERVAL_MS = 1000;

// ---- Injeksi kesalahan untuk pengujian Safe OTA (KEMBALIKAN ke 0 setelah uji) ----
//  0 = normal
//  1 = health check gagal (disimulasikan gagal verifikasi)
//  2 = crash saat boot (penulisan ke pointer null pada trial boot)
#define FAULT_MODE 0

const int LED_PIN = 2;

// ================== Tipe data OTA & Telemetri ==================
struct SemVer {
  int major = 0, minor = 0, patch = 0;
};

struct FwInfo {
  String version;
  String url;
  String md5;
  size_t size = 0;
};

// Disimpan di flash (EEPROM emulasi), bertahan walau reboot atau OTA.
struct OtaState {
  uint32_t magic;
  char pending[16];      // versi yang sedang dalam masa percobaan
  uint8_t attempts;      // jumlah boot percobaan
  char blacklisted[16];  // versi yang pernah gagal: jangan dipasang lagi
  char lastGood[16];     // versi terakhir yang lolos health check
};

struct SensorSnapshot {
  bool dhtValid = false;
  float airTempC = 0.0f;
  float humidityPct = 0.0f;

  bool ds18Valid = false;
  float waterTempC = 0.0f;

  bool tdsValid = false;
  int tdsRawAdc = 0;
  float tdsPpm = 0.0f;

  bool waterLevelValid = false;
  int waterSensorRaw = 0;
  String waterLevelStatus = "Belum dikalibrasi";

  bool flowValid = true;
  float flowLpm = 0.0f;

  bool pumpOn = false;
  String systemStatus = "pumpOff";
  bool isSimulated = (SIMULATION_MODE != 0);
};

// ================== Variabel Global ==================
const uint32_t STATE_MAGIC = 0x4F544131;  // "OTA1"
OtaState st;
bool trialBoot = false;
bool versionMismatch = false;

WiFiClient plainClient;
WiFiClientSecure secureClient;

// Sensor instances (opsional sesuai config.h)
#if ENABLE_DHT22
  DHT dht(PIN_DHT22, DHT22);
#endif

#if ENABLE_DS18B20
  OneWire oneWire(PIN_DS18B20);
  DallasTemperature ds18b20(&oneWire);
#endif

#if ENABLE_LCD_I2C
  LiquidCrystal_I2C lcd(LCD_I2C_ADDR, 16, 2);
  bool lcdReady = false;
  unsigned long lastLcdUpdate = 0;
  uint8_t lcdPage = 0;
#endif

// Flow interrupt state
volatile uint32_t flowPulseCount = 0;
portMUX_TYPE flowMux = portMUX_INITIALIZER_UNLOCKED;
float currentFlowLpm = 0.0f;
unsigned long lastFlowCalcMs = 0;

// State kontrol pompa & sinkronisasi perintah backend
bool desiredPumpOn = false;
bool actualPumpOn = false;
String lastHandledCommandId = "";

// Snapshot terakhir & timer loop non-blocking
SensorSnapshot currentSnapshot;
uint32_t simTick = 0;

unsigned long lastOtaCheckMs = 0;
unsigned long lastBlinkMs = 0;
unsigned long lastSensorReadMs = 0;
unsigned long lastTelemetryMs = 0;
unsigned long lastPumpPollMs = 0;
unsigned long lastWifiRetryMs = 0;

// ================== Interrupt Flow Sensor YF-S201 ==================
void IRAM_ATTR onFlowPulse() {
  portENTER_CRITICAL_ISR(&flowMux);
  flowPulseCount++;
  portEXIT_CRITICAL_ISR(&flowMux);
}

// ================== Safe State Aktuator ==================
void enterSafeState() {
  // Set latch ke RELAY_OFF sebelum mengubah mode pin agar relay active-LOW tidak glitch.
  digitalWrite(PIN_RELAY_POMPA, RELAY_OFF);
  pinMode(PIN_RELAY_POMPA, OUTPUT);
  digitalWrite(PIN_RELAY_POMPA, RELAY_OFF);
  desiredPumpOn = false;
  actualPumpOn = false;
}

// ================== Penyimpanan Status OTA (EEPROM) ==================
void saveState() {
  EEPROM.put(0, st);
  EEPROM.commit();
}

void loadState() {
  EEPROM.begin(sizeof(OtaState));
  EEPROM.get(0, st);
  if (st.magic != STATE_MAGIC) {
    memset(&st, 0, sizeof(st));
    st.magic = STATE_MAGIC;
    strlcpy(st.lastGood, FW_VERSION, sizeof(st.lastGood));
    saveState();
  }
}

void printState() {
  Serial.printf("[State] pending='%s' attempts=%u blacklisted='%s' lastGood='%s'\n",
                st.pending, st.attempts, st.blacklisted, st.lastGood);
  Serial.printf("[NFT] sim=%d actConn=%d pumpOn=%d flow=%.2f L/m air=%.1fC water=%.1fC raw=%d\n",
                SIMULATION_MODE,
                ACTUATOR_CONNECTED,
                actualPumpOn ? 1 : 0,
                currentSnapshot.flowLpm,
                currentSnapshot.airTempC,
                currentSnapshot.waterTempC,
                currentSnapshot.waterSensorRaw);
}

// ================== Utilitas SemVer & Jaringan ==================
bool parseSemVer(const String& s, SemVer& v) {
  return sscanf(s.c_str(), "%d.%d.%d", &v.major, &v.minor, &v.patch) == 3;
}

int compareSemVer(const SemVer& a, const SemVer& b) {
  if (a.major != b.major) return a.major - b.major;
  if (a.minor != b.minor) return a.minor - b.minor;
  return a.patch - b.patch;
}

void connectWiFi() {
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  Serial.print("[WiFi] Menghubungkan");
  unsigned long t0 = millis();
  while (WiFi.status() != WL_CONNECTED) {
    delay(250);
    Serial.print(".");
    if (millis() - t0 > 20000UL) {
      Serial.println("\n[WiFi] Gagal tersambung 20 detik. Restart.");
      enterSafeState();
      ESP.restart();
    }
  }
  Serial.printf("\n[WiFi] Tersambung. IP: %s\n", WiFi.localIP().toString().c_str());
}

void ensureWiFiConnectedNonBlocking() {
  if (WiFi.status() == WL_CONNECTED) return;
  unsigned long now = millis();
  if (now - lastWifiRetryMs >= WIFI_RETRY_INTERVAL_MS) {
    lastWifiRetryMs = now;
    Serial.println("[WiFi] Terputus, mencoba reconnect...");
    WiFi.disconnect();
    WiFi.begin(WIFI_SSID, WIFI_PASS);
  }
}

void syncClock() {
  configTime(7 * 3600, 0, "pool.ntp.org", "time.google.com");
  Serial.print("[NTP] Sinkronisasi jam");
  unsigned long t0 = millis();
  while (time(nullptr) < 1700000000 && millis() - t0 < 15000UL) {
    delay(300);
    Serial.print(".");
  }
  Serial.println(time(nullptr) >= 1700000000 ? " OK" : " GAGAL (HTTPS bisa ditolak)");
}

void setupSecureClient() {
  secureClient.setCACert(ROOT_CA_PEM);
}

WiFiClient& clientFor(const String& url) {
  if (url.startsWith("https://")) return secureClient;
  return plainClient;
}

#if ENABLE_PUSH_OTA
void setupPushOTA() {
  String hostName = String("iot-") + GROUP_ID;
  ArduinoOTA.setHostname(hostName.c_str());
  ArduinoOTA.setPassword(OTA_PASSWORD);

  ArduinoOTA.onStart([]() {
    enterSafeState();
    Serial.printf("[PushOTA] Mulai menerima %s\n",
                  ArduinoOTA.getCommand() == U_FLASH ? "firmware" : "filesystem");
  });
  ArduinoOTA.onEnd([]() {
    Serial.println("\n[PushOTA] Transfer selesai. Reboot...");
  });
  ArduinoOTA.onProgress([](unsigned int progress, unsigned int total) {
    if (total > 0) Serial.printf("[PushOTA] Progres: %u%%\r", (progress * 100U) / total);
  });
  ArduinoOTA.onError([](ota_error_t error) {
    Serial.printf("\n[PushOTA] Error[%u]\n", (unsigned)error);
  });

  ArduinoOTA.begin();
  Serial.printf("[PushOTA] Siap. Hostname: %s\n", hostName.c_str());
}
#endif

// ================== Manifest & Instalasi Pull OTA (Pertemuan 2 & 3) ==================
bool fetchManifest(JsonDocument& doc) {
  if (WiFi.status() != WL_CONNECTED) return false;
  String url = String(SERVER_BASE) + "/" + GROUP_ID + "/manifest-" + BOARD_NAME + ".json";
  Serial.printf("[Manifest] GET %s\n", url.c_str());
  HTTPClient http;
  http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  http.setTimeout(10000);
  if (!http.begin(clientFor(url), url)) return false;
  int code = http.GET();
  if (code != HTTP_CODE_OK) {
    Serial.printf("[Manifest] Gagal, HTTP %d (%s)\n", code, http.errorToString(code).c_str());
    http.end();
    return false;
  }
  String body = http.getString();
  http.end();
  DeserializationError err = deserializeJson(doc, body);
  if (err) {
    Serial.printf("[Manifest] JSON rusak: %s\n", err.c_str());
    return false;
  }
  const char* board = doc["board"] | "";
  if (strcmp(board, BOARD_NAME) != 0) {
    Serial.printf("[Manifest] Ditolak: untuk board '%s', perangkat ini '%s'\n", board, BOARD_NAME);
    return false;
  }
  return true;
}

bool readFw(JsonObjectConst o, FwInfo& fw) {
  if (o.isNull()) return false;
  fw.version = o["version"] | "";
  fw.url     = o["url"] | "";
  fw.md5     = o["md5"] | "";
  fw.size    = o["size"] | 0;
  return fw.version.length() > 0 && fw.url.length() > 0 &&
         fw.md5.length() == 32 && fw.size > 0;
}

bool installFirmware(const FwInfo& fw) {
  Serial.printf("[OTA] Mengunduh v%s (%u byte)\n", fw.version.c_str(), (unsigned)fw.size);
  enterSafeState();
  HTTPClient http;
  http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  http.setTimeout(15000);
  if (!http.begin(clientFor(fw.url), fw.url)) return false;
  int code = http.GET();
  if (code != HTTP_CODE_OK) {
    Serial.printf("[OTA] Unduh gagal, HTTP %d\n", code);
    http.end();
    return false;
  }
  int len = http.getSize();
  if (len > 0 && (size_t)len != fw.size) {
    Serial.println("[OTA] Ukuran tidak cocok dengan manifest. Dibatalkan.");
    http.end();
    return false;
  }
  if (!Update.begin(fw.size)) {
    Update.printError(Serial);
    http.end();
    return false;
  }
  Update.setMD5(fw.md5.c_str());
  size_t written = Update.writeStream(http.getStream());
  Serial.printf("[OTA] Tertulis %u/%u byte\n", (unsigned)written, (unsigned)fw.size);
  bool ok = Update.end();
  http.end();
  if (!ok) {
    Serial.print("[OTA] Verifikasi gagal: ");
    Update.printError(Serial);
    return false;
  }
  return true;
}

// ================== Inisialisasi & Pembacaan Sensor NFT ==================
void initSensorsAndDisplay() {
  Wire.begin(I2C_SDA, I2C_SCL);

#if ENABLE_LCD_I2C
  Wire.beginTransmission(LCD_I2C_ADDR);
  if (Wire.endTransmission() == 0) {
    lcd.init();
    lcd.backlight();
    lcd.clear();
    lcd.setCursor(0, 0);
    lcd.print("Smart NFT ESP32");
    lcd.setCursor(0, 1);
    lcd.print(SIMULATION_MODE ? "Mode: SIMULASI" : "Mode: SENSOR");
    lcdReady = true;
  } else {
    Serial.printf("[LCD] Alamat 0x%02X tidak terdeteksi.\n", LCD_I2C_ADDR);
  }
#endif

#if ENABLE_DHT22
  dht.begin();
#endif

#if ENABLE_DS18B20
  ds18b20.begin();
#endif

#if ENABLE_TDS_SENSOR
  pinMode(PIN_TDS, INPUT);
#endif

#if ENABLE_WATER_LEVEL
  pinMode(PIN_WATER_LEVEL, INPUT);
#endif

#if ENABLE_FLOW_SENSOR
  pinMode(PIN_FLOW_SENSOR, INPUT_PULLUP);
  attachInterrupt(digitalPinToInterrupt(PIN_FLOW_SENSOR), onFlowPulse, FALLING);
#endif

  lastFlowCalcMs = millis();
}

void updateFlowCalculation() {
  unsigned long now = millis();
  unsigned long elapsed = now - lastFlowCalcMs;
  if (elapsed < FLOW_CALC_INTERVAL_MS) return;
  lastFlowCalcMs = now;

#if ENABLE_FLOW_SENSOR && !SIMULATION_MODE
  uint32_t pulses = 0;
  portENTER_CRITICAL(&flowMux);
  pulses = flowPulseCount;
  flowPulseCount = 0;
  portEXIT_CRITICAL(&flowMux);

  currentFlowLpm = ((float)pulses / FLOW_PULSES_PER_LITER) * (60000.0f / (float)elapsed);
#else
  if (!actualPumpOn) {
    currentFlowLpm = 0.0f;
  }
#endif
}

SensorSnapshot buildSimulatedSnapshot() {
  simTick++;
  SensorSnapshot s;
  s.isSimulated = true;

  // Gelombang sinus halus menyerupai fluktuasi alami (rentang aman pengujian UI)
  float t = (float)simTick;
  s.airTempC = 29.5f + 1.4f * (0.6f * sinf(t * 0.17f + 0.3f) + 0.4f * sinf(t * 0.53f + 0.6f));
  s.airTempC = roundf(s.airTempC * 10.0f) / 10.0f;
  s.dhtValid = true;

  s.humidityPct = roundf(68.0f + 6.0f * (0.6f * sinf(t * 0.17f + 1.7f) + 0.4f * sinf(t * 0.53f + 3.4f)));
  s.waterTempC = 26.8f + 1.1f * (0.6f * sinf(t * 0.17f + 2.9f) + 0.4f * sinf(t * 0.53f + 5.8f));
  s.waterTempC = roundf(s.waterTempC * 10.0f) / 10.0f;
  s.ds18Valid = true;

  s.tdsPpm = roundf(650.0f + 55.0f * (0.6f * sinf(t * 0.17f + 4.1f) + 0.4f * sinf(t * 0.53f + 8.2f)));
  s.tdsValid = true;

  s.waterSensorRaw = 1623 + (int)roundf(sinf(t * 0.2f) * 35.0f);
  s.waterLevelValid = true;
  s.waterLevelStatus = (s.waterSensorRaw < WATER_LOW_RAW_THRESHOLD)
                           ? "Rendah · simulasi"
                           : "Cukup · simulasi";

  // Kejujuran status pompa saat aktuator fisik belum tersambung
  s.pumpOn = actualPumpOn;
  if (!actualPumpOn) {
    s.flowLpm = 0.0f;
    s.systemStatus = "pumpOff";
  } else {
    s.flowLpm = roundf((1.42f + 0.12f * sinf(t * 0.3f)) * 100.0f) / 100.0f;
    if (s.waterSensorRaw < WATER_LOW_RAW_THRESHOLD) {
      s.systemStatus = "needCheck";
    } else if (s.flowLpm <= 0.01f) {
      s.systemStatus = "flowError";
    } else {
      s.systemStatus = "normal";
    }
  }
  s.flowValid = true;
  return s;
}

SensorSnapshot readPhysicalSnapshot() {
  SensorSnapshot s;
  s.isSimulated = false;

#if ENABLE_DHT22
  float h = dht.readHumidity();
  float t = dht.readTemperature();
  if (!isnan(h) && !isnan(t)) {
    s.dhtValid = true;
    s.airTempC = roundf(t * 10.0f) / 10.0f;
    s.humidityPct = roundf(h);
  } else {
    s.dhtValid = false;
  }
#else
  s.dhtValid = false;
#endif

#if ENABLE_DS18B20
  ds18b20.requestTemperatures();
  float wt = ds18b20.getTempCByIndex(0);
  if (wt != DEVICE_DISCONNECTED_C && wt > -50.0f && wt < 100.0f) {
    s.ds18Valid = true;
    s.waterTempC = roundf(wt * 10.0f) / 10.0f;
  } else {
    s.ds18Valid = false;
  }
#else
  s.ds18Valid = false;
#endif

#if ENABLE_TDS_SENSOR
  s.tdsRawAdc = analogRead(PIN_TDS);
  if (s.tdsRawAdc > 0) {
    float voltage = ((float)s.tdsRawAdc * TDS_VREF) / ADC_RESOLUTION_MAX;
    float compTemp = s.ds18Valid ? s.waterTempC : 25.0f;
    float compCoeff = 1.0f + 0.02f * (compTemp - 25.0f);
    float compVoltage = voltage / compCoeff;
    float ec = (133.42f * powf(compVoltage, 3) - 255.86f * powf(compVoltage, 2) + 857.39f * compVoltage);
    s.tdsPpm = roundf(fmaxf(0.0f, ec * 0.5f));
    s.tdsValid = true;
  } else {
    // Sesuai dokumentasi: ADC mentah 0 tidak boleh dilaporkan sebagai nilai terkalibrasi
    s.tdsValid = false;
    s.tdsPpm = 0.0f;
  }
#else
  s.tdsValid = false;
#endif

#if ENABLE_WATER_LEVEL
  // Catatan: GPIO27 adalah ADC2_CH7; jika Wi-Fi aktif, analogRead(27) bisa gagal di ESP32.
  s.waterSensorRaw = analogRead(PIN_WATER_LEVEL);
  s.waterLevelValid = true;
  s.waterLevelStatus = (s.waterSensorRaw < WATER_LOW_RAW_THRESHOLD)
                           ? "Rendah (RAW)"
                           : "Cukup (RAW)";
#else
  s.waterLevelValid = false;
  s.waterLevelStatus = "Belum dikalibrasi";
#endif

#if ENABLE_FLOW_SENSOR
  s.flowValid = true;
  s.flowLpm = roundf(currentFlowLpm * 100.0f) / 100.0f;
#else
  s.flowValid = false;
  s.flowLpm = 0.0f;
#endif

  s.pumpOn = actualPumpOn;
  if (!actualPumpOn) {
    s.systemStatus = "pumpOff";
  } else if (s.waterLevelValid && s.waterSensorRaw < WATER_LOW_RAW_THRESHOLD) {
    s.systemStatus = "needCheck";
  } else if (s.flowValid && s.flowLpm <= 0.01f) {
    s.systemStatus = "flowError";
  } else {
    s.systemStatus = "normal";
  }
  return s;
}

void updateLcdNonBlocking() {
#if ENABLE_LCD_I2C
  if (!lcdReady) return;
  unsigned long now = millis();
  if (now - lastLcdUpdate < 2500UL) return;
  lastLcdUpdate = now;

  lcd.clear();
  if (lcdPage == 0) {
    lcd.setCursor(0, 0);
    if (currentSnapshot.dhtValid) {
      lcd.printf("Udara:%.1fC %d%%", currentSnapshot.airTempC, (int)currentSnapshot.humidityPct);
    } else {
      lcd.print("DHT22: Invalid");
    }
    lcd.setCursor(0, 1);
    if (currentSnapshot.ds18Valid) {
      lcd.printf("Air:%.1fC", currentSnapshot.waterTempC);
    } else {
      lcd.print("Air: Invalid");
    }
  } else {
    lcd.setCursor(0, 0);
    lcd.printf("TDS:%dppm R:%d", (int)currentSnapshot.tdsPpm, currentSnapshot.waterSensorRaw);
    lcd.setCursor(0, 1);
    lcd.printf("F:%.2f %s", currentSnapshot.flowLpm, actualPumpOn ? "P:ON" : "P:OFF");
  }
  lcdPage = (lcdPage + 1) % 2;
#endif
}

// ================== Komunikasi Backend Lokal (:8000) ==================
void postTelemetryToBackend() {
  if (WiFi.status() != WL_CONNECTED) return;

  String url = String(BACKEND_BASE) + "/api/telemetry";
  JsonDocument doc;
  doc["deviceId"] = DEVICE_ID;

  if (currentSnapshot.dhtValid) {
    doc["airTemperatureC"] = currentSnapshot.airTempC;
    doc["humidityPercent"] = currentSnapshot.humidityPct;
  } else {
    doc["airTemperatureC"] = nullptr;
    doc["humidityPercent"] = nullptr;
  }

  if (currentSnapshot.ds18Valid) {
    doc["waterTemperatureC"] = currentSnapshot.waterTempC;
  } else {
    doc["waterTemperatureC"] = nullptr;
  }

  if (currentSnapshot.tdsValid) {
    doc["tdsPpm"] = currentSnapshot.tdsPpm;
  } else {
    doc["tdsPpm"] = nullptr;
  }

  if (currentSnapshot.waterLevelValid) {
    doc["waterSensorRaw"] = currentSnapshot.waterSensorRaw;
  } else {
    doc["waterSensorRaw"] = nullptr;
  }

  doc["waterLevelStatus"] = currentSnapshot.waterLevelStatus;
  doc["flowLpm"] = currentSnapshot.flowLpm;
  doc["pumpOn"] = currentSnapshot.pumpOn;
  doc["systemStatus"] = currentSnapshot.systemStatus;
  doc["isSimulated"] = currentSnapshot.isSimulated;

  JsonObject validity = doc["sensorValidity"].to<JsonObject>();
  validity["dht22"] = currentSnapshot.dhtValid;
  validity["ds18b20"] = currentSnapshot.ds18Valid;
  validity["tds"] = currentSnapshot.tdsValid;
  validity["waterLevel"] = currentSnapshot.waterLevelValid;
  validity["flow"] = currentSnapshot.flowValid;
  validity["actuatorConnected"] = (ACTUATOR_CONNECTED != 0);

  String payload;
  serializeJson(doc, payload);

  HTTPClient http;
  http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) {
    Serial.println("[Telemetry] URL backend tidak valid");
    return;
  }
  http.addHeader("Content-Type", "application/json");
  int code = http.POST(payload);
  if (code >= 200 && code < 300) {
    Serial.printf("[Telemetry] OK (%d) sim=%d status=%s flow=%.2f\n",
                  code,
                  currentSnapshot.isSimulated ? 1 : 0,
                  currentSnapshot.systemStatus.c_str(),
                  currentSnapshot.flowLpm);
  } else {
    Serial.printf("[Telemetry] Gagal HTTP %d (%s)\n", code, http.errorToString(code).c_str());
  }
  http.end();
}

bool sendPumpAck(const String& commandId,
                 const char* ackStatus,
                 bool reportedPumpOn,
                 const char* relayState,
                 bool hwConnected,
                 const char* note) {
  if (WiFi.status() != WL_CONNECTED) return false;

  String url = String(BACKEND_BASE) + "/api/pump/ack";
  JsonDocument doc;
  doc["commandId"] = commandId;
  doc["deviceId"] = DEVICE_ID;
  doc["ackStatus"] = ackStatus;
  doc["actualPumpOn"] = reportedPumpOn;
  doc["actualRelayState"] = relayState;
  doc["hardwareConnected"] = hwConnected;
  doc["note"] = note;

  String payload;
  serializeJson(doc, payload);

  HTTPClient http;
  http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) return false;
  http.addHeader("Content-Type", "application/json");
  int code = http.POST(payload);
  http.end();

  if (code >= 200 && code < 300) {
    Serial.printf("[PumpACK] commandId=%s -> %s (pumpOn=%d, hw=%d)\n",
                  commandId.c_str(), ackStatus, reportedPumpOn ? 1 : 0, hwConnected ? 1 : 0);
    return true;
  }
  Serial.printf("[PumpACK] Gagal HTTP %d\n", code);
  return false;
}

void pollPumpCommandFromBackend() {
  if (WiFi.status() != WL_CONNECTED) return;

  String url = String(BACKEND_BASE) + "/api/pump/command?deviceId=" + DEVICE_ID;
  HTTPClient http;
  http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) return;

  int code = http.GET();
  if (code != HTTP_CODE_OK) {
    http.end();
    return;
  }
  String body = http.getString();
  http.end();

  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, body);
  if (err) {
    Serial.printf("[PumpPoll] JSON rusak: %s\n", err.c_str());
    return;
  }

  bool hasCommand = doc["hasCommand"] | false;
  String commandId = doc["commandId"] | "";
  String ackStatus = doc["ackStatus"] | "";
  // Hanya proses perintah baru yang masih menunggu eksekusi ('pending').
  // Setelah reboot, perintah lama yang sudah di-ack tidak otomatis menyalakan pompa (safe state OFF).
  if (!hasCommand || commandId.length() == 0) return;
  if (ackStatus != "pending" || commandId == lastHandledCommandId) return;

  bool reqPumpOn = doc["desiredPumpOn"] | false;
  desiredPumpOn = reqPumpOn;

#if ACTUATOR_CONNECTED && !SIMULATION_MODE
  digitalWrite(PIN_RELAY_POMPA, reqPumpOn ? RELAY_ON : RELAY_OFF);
  actualPumpOn = reqPumpOn;
  bool acked = sendPumpAck(
      commandId,
      "command_received",
      actualPumpOn,
      actualPumpOn ? "RELAY_ON" : "RELAY_OFF",
      true,
      "Relay GPIO26 diubah sesuai perintah mobile");
#else
  // Tahap laptop-first / simulasi: relay fisik tetap dijaga OFF
  digitalWrite(PIN_RELAY_POMPA, RELAY_OFF);
  actualPumpOn = false;
  const char* msg = reqPumpOn
                        ? "command_received: perintah ON diterima, relay pompa belum terpasang (safe OFF)"
                        : "command_received: perintah OFF diterima, relay dalam safe OFF";
  bool acked = sendPumpAck(
      commandId,
      "hardware_not_connected",
      false,
      "RELAY_OFF_SIMULATED",
      false,
      msg);
#endif

  if (acked) {
    lastHandledCommandId = commandId;
  }
}

// ================== Health Gate & Rollback (Pertemuan 3) ==================
bool projectHealthCheck() {
  bool ok = true;

  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("[ProjectHealth] GAGAL: Wi-Fi tidak tersambung");
    ok = false;
  }
  if (ESP.getFreeHeap() < MIN_FREE_HEAP) {
    Serial.println("[ProjectHealth] GAGAL: sisa heap di bawah batas");
    ok = false;
  }

#if HEALTH_I2C_ADDR
  Wire.begin(I2C_SDA, I2C_SCL);
  Wire.beginTransmission(HEALTH_I2C_ADDR);
  if (Wire.endTransmission() != 0) {
    Serial.printf("[ProjectHealth] GAGAL: perangkat I2C 0x%02X tidak merespons\n", HEALTH_I2C_ADDR);
    ok = false;
  }
#endif

#if ENABLE_DHT22 && !SIMULATION_MODE
  float h = dht.readHumidity();
  float t = dht.readTemperature();
  if (isnan(h) || isnan(t)) {
    delay(2100);  // DHT22 butuh jeda >= 2 detik antar pembacaan fisik
    h = dht.readHumidity();
    t = dht.readTemperature();
  }
  if (isnan(h) || isnan(t)) {
    Serial.println("[ProjectHealth] GAGAL: DHT22 mengembalikan NaN");
    ok = false;
  }
#endif

#if ENABLE_DS18B20 && !SIMULATION_MODE
  ds18b20.requestTemperatures();
  float wt = ds18b20.getTempCByIndex(0);
  if (wt == DEVICE_DISCONNECTED_C || wt < -50.0f || wt > 100.0f) {
    Serial.printf("[ProjectHealth] GAGAL: DS18B20 tidak valid (%.2f C)\n", wt);
    ok = false;
  }
#endif

  // Catatan: debit flow == 0 saat pompa OFF adalah kondisi wajar (safe state),
  // sehingga TIDAK dianggap gagal health check.
  if (!actualPumpOn && currentSnapshot.flowLpm <= 0.01f) {
    Serial.println("[ProjectHealth] Info: flow 0 L/min diizinkan karena pompa OFF");
  }

  return ok;
}

bool runHealthCheck() {
  bool ok = true;
  Serial.println("[Health] Menjalankan health check...");

  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("[Health] GAGAL: Wi-Fi tidak tersambung");
    ok = false;
  }
  uint32_t heap = ESP.getFreeHeap();
  if (heap < MIN_FREE_HEAP) {
    Serial.printf("[Health] GAGAL: heap %u < %u\n", (unsigned)heap, (unsigned)MIN_FREE_HEAP);
    ok = false;
  }
#if HEALTH_I2C_ADDR
  Wire.begin(I2C_SDA, I2C_SCL);
  Wire.beginTransmission(HEALTH_I2C_ADDR);
  if (Wire.endTransmission() != 0) {
    Serial.printf("[Health] GAGAL: sensor I2C 0x%02X tidak merespons\n", HEALTH_I2C_ADDR);
    ok = false;
  }
#endif
  if (!projectHealthCheck()) {
    Serial.println("[Health] GAGAL: uji fungsi proyek");
    ok = false;
  }
#if FAULT_MODE == 1
  Serial.println("[FAULT] Injeksi: health check dipaksa gagal");
  ok = false;
#endif
  Serial.println(ok ? "[Health] LULUS" : "[Health] TIDAK LULUS");
  return ok;
}

void confirmFirmware() {
  st.pending[0] = '\0';
  st.attempts = 0;
  strlcpy(st.lastGood, FW_VERSION, sizeof(st.lastGood));
  saveState();
  trialBoot = false;
  Serial.printf("[SafeOTA] v%s dikonfirmasi VALID\n", FW_VERSION);
}

void rollback(const char* reason, const char* badVersion) {
  Serial.printf("[SafeOTA] ROLLBACK v%s: %s\n", badVersion, reason);
  enterSafeState();
  strlcpy(st.blacklisted, badVersion, sizeof(st.blacklisted));
  saveState();

  JsonDocument doc;
  FwInfo stable;
  if (fetchManifest(doc) && readFw(doc["stable"].as<JsonObjectConst>(), stable)) {
    if (installFirmware(stable)) {
      st.pending[0] = '\0';
      st.attempts = 0;
      strlcpy(st.lastGood, stable.version.c_str(), sizeof(st.lastGood));
      saveState();
      Serial.printf("[SafeOTA] Kembali ke v%s. Reboot...\n", stable.version.c_str());
      delay(500);
      ESP.restart();
    }
  }
  Serial.println("[SafeOTA] Rollback gagal (server/manifest). Coba lagi 30 detik.");
  enterSafeState();
  delay(30000);
  ESP.restart();
}

void beginBootCheck() {
  if (st.pending[0] != '\0' && strcmp(st.pending, FW_VERSION) == 0) {
    st.attempts++;
    saveState();
    trialBoot = true;
    Serial.printf("[SafeOTA] TRIAL BOOT v%s, percobaan %u/%u\n",
                  FW_VERSION, st.attempts, (unsigned)MAX_TRIAL_BOOTS);
  } else if (st.pending[0] != '\0') {
    Serial.printf("[SafeOTA] PERINGATAN: manifest v%s tetapi biner melapor v%s\n",
                  st.pending, FW_VERSION);
    versionMismatch = true;
  }
}

void checkForUpdate() {
  JsonDocument doc;
  if (!fetchManifest(doc)) return;

  FwInfo latest;
  if (!readFw(doc["latest"].as<JsonObjectConst>(), latest)) {
    Serial.println("[Manifest] Entri 'latest' tidak lengkap");
    return;
  }
  SemVer cur, next;
  if (!parseSemVer(FW_VERSION, cur) || !parseSemVer(latest.version, next)) {
    Serial.println("[Manifest] Format versi harus MAJOR.MINOR.PATCH");
    return;
  }
  Serial.printf("[Versi] Berjalan v%s | Server v%s\n", FW_VERSION, latest.version.c_str());

  if (latest.version == st.blacklisted) {
    Serial.println("[Versi] Versi server ada di blacklist (pernah gagal). Diabaikan.");
    return;
  }
  if (compareSemVer(next, cur) <= 0) {
    Serial.println("[Versi] Tidak ada versi yang lebih baru.");
    return;
  }
  if (installFirmware(latest)) {
    strlcpy(st.pending, latest.version.c_str(), sizeof(st.pending));
    st.attempts = 0;
    saveState();
    Serial.println("[OTA] Reboot ke firmware baru (masa percobaan)...");
    delay(500);
    ESP.restart();
  }
}

// ================== Program Utama ==================
void setup() {
  // Prioritas keselamatan tertinggi: pastikan pompa dalam kondisi OFF sebelum hal lain.
  enterSafeState();

  Serial.begin(115200);
  delay(200);
  pinMode(LED_PIN, OUTPUT);
  Serial.printf("\n=== Smart NFT SafeOTA | %s | %s | v%s ===\n",
                GROUP_ID, BOARD_NAME, FW_VERSION);

  loadState();
  beginBootCheck();
  printState();

  initSensorsAndDisplay();
  connectWiFi();

  if (String(SERVER_BASE).startsWith("https://") ||
      String(BACKEND_BASE).startsWith("https://")) {
    syncClock();
    setupSecureClient();
  }

#if ENABLE_PUSH_OTA
  setupPushOTA();
#endif

  if (versionMismatch) {
    rollback("versi biner tidak sama dengan versi di manifest", st.pending);
  }
  if (trialBoot && st.attempts > MAX_TRIAL_BOOTS) {
    rollback("terlalu banyak crash/reboot saat masa percobaan", FW_VERSION);
  }

#if FAULT_MODE == 2
  if (trialBoot) {
    Serial.println("[FAULT] Injeksi: crash (tulis ke pointer null)");
    delay(100);
    volatile int* p = nullptr;
    *p = 42;
  }
#endif

  if (trialBoot) {
    if (runHealthCheck()) confirmFirmware();
    else rollback("health check gagal", FW_VERSION);
  }

  // Ambil snapshot awal (simulasi/sensor)
  currentSnapshot = SIMULATION_MODE ? buildSimulatedSnapshot() : readPhysicalSnapshot();

  Serial.println("Perintah Serial: 'u' cek OTA | 's' status | 't' kirim telemetry | 'p' poll pompa");
  checkForUpdate();
  lastOtaCheckMs = millis();
  lastSensorReadMs = millis();
  lastTelemetryMs = millis();
  lastPumpPollMs = millis();
}

void loop() {
#if ENABLE_PUSH_OTA
  ArduinoOTA.handle();
#endif

  ensureWiFiConnectedNonBlocking();
  updateFlowCalculation();

  unsigned long now = millis();

  // 1. Pembacaan sensor berkala (non-blocking)
  if (now - lastSensorReadMs >= 1000UL) {
    lastSensorReadMs = now;
    currentSnapshot = SIMULATION_MODE ? buildSimulatedSnapshot() : readPhysicalSnapshot();
  }

  // 2. Update tampilan LCD 16x2 jika diaktifkan
  updateLcdNonBlocking();

  // 3. Kirim telemetri ke backend lokal (:8000)
  if (now - lastTelemetryMs >= TELEMETRY_INTERVAL_MS) {
    lastTelemetryMs = now;
    postTelemetryToBackend();
  }

  // 4. Polling perintah pompa dari backend lokal (:8000)
  if (now - lastPumpPollMs >= PUMP_POLL_INTERVAL_MS) {
    lastPumpPollMs = now;
    pollPumpCommandFromBackend();
  }

  // 5. Cek pembaruan Pull OTA berkala sesuai CHECK_INTERVAL_MS
  if (now - lastOtaCheckMs >= CHECK_INTERVAL_MS) {
    lastOtaCheckMs = now;
    checkForUpdate();
  }

  // 6. Perintah Serial Monitor untuk debugging cepat
  if (Serial.available()) {
    char c = Serial.read();
    if (c == 'u') checkForUpdate();
    if (c == 's') printState();
    if (c == 't') postTelemetryToBackend();
    if (c == 'p') pollPumpCommandFromBackend();
  }

  // 7. LED heartbeat penanda firmware berjalan
  if (now - lastBlinkMs >= BLINK_INTERVAL_MS) {
    lastBlinkMs = now;
    digitalWrite(LED_PIN, !digitalRead(LED_PIN));
  }
}
