/*
 * Smart NFT Hydroponic Monitoring & Circulation â€” Terintegrasi Safe OTA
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

#if __has_include("config_local.h")
#include "config_local.h"
#endif
#include "config.h"
#include "root_ca.h"

#if !defined(ESP32)
  #error "Firmware ini dirancang khusus untuk ESP32 Dev Module (peta pin GPIO4..35)."
#endif

#include <ArduinoJson.h>
#include <DNSServer.h>
#include <EEPROM.h>
#include <Preferences.h>
#include <WebServer.h>
#include <HTTPClient.h>
#include <Update.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <WiFiUdp.h>
#include <driver/gpio.h>
#include <esp_system.h>
#include <esp_timer.h>
#include <Wire.h>
#include <math.h>
#include <time.h>

#if ENABLE_PUSH_OTA
  #include <ArduinoOTA.h>
  #include <ESPmDNS.h>
#endif

#if ENABLE_DHT22
  // Pembacaan DHT22 memakai helper WDT-safe bawaan (tanpa InterruptLock Adafruit DHT)
  // agar timeout pulsa akibat noise relay/pompa tidak memicu Interrupt WDT CPU1.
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
const char* FW_VERSION = "1.2.2";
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
  String dhtStatus = "disabled";

  bool ds18Valid = false;
  float waterTempC = 0.0f;
  String ds18Status = "disabled";

  bool tdsValid = false;
  int tdsRawAdc = 0;
  float tdsVoltage = 0.0f;
  float tdsPpm = 0.0f;  // Kompatibilitas internal; tidak dikirim/tidak ditampilkan sebelum kalibrasi.
  String tdsStatus = "disabled";

  bool waterLevelValid = false;
  int waterSensorRaw = 0;
  String waterLevelStatus = "RAW belum dikalibrasi";
  String waterLevelSensorStatus = "disabled";

  bool flowValid = true;
  float flowLpm = 0.0f;
  String flowStatus = "normal";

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
Preferences preferences;
WebServer setupServer(80);
DNSServer dnsServer;
WiFiUDP discoveryUdp;

String wifiSsid;
String wifiPassword;
String backendBaseUrl;
String otaBaseUrl;
String provisioningStatus = "not_configured";
bool setupApActive = false;
bool remoteSetupApRequested = false;
bool provisioningPending = false;
bool pendingBootValidation = false;
bool discoveryUdpStarted = false;
bool setupBtnPressed = false;
bool setupBtnTriggered = false;
uint8_t wifiRetryCount = 0;
uint8_t consecutiveBackendFailures = 0;
uint8_t subnetScanHost = 1;
bool subnetScanActive = false;
unsigned long wifiAttemptStartedMs = 0;
unsigned long setupApStartedMs = 0;
unsigned long lastPortalActivityMs = 0;
unsigned long setupBtnPressedMs = 0;
unsigned long lastDiscoveryBeaconMs = 0;
unsigned long lastSubnetScanCycleMs = 0;
unsigned long lastFlowPulseMs = 0;
unsigned long flowNoPulseSinceMs = 0;
String flowHealthStatus = "normal";
String dhtHealthStatus = "normal";
String ds18HealthStatus = "normal";
String tdsHealthStatus = "disabled";
String waterLevelHealthStatus = "disabled";
uint8_t dhtInvalidReads = 0;
uint8_t ds18InvalidReads = 0;

// Sensor instances (opsional sesuai config.h)
#if ENABLE_DHT22
  portMUX_TYPE dhtMux = portMUX_INITIALIZER_UNLOCKED;
  const unsigned long DHT_MIN_INTERVAL_MS = 2500UL;
  unsigned long lastDhtReadMs = 0;
  bool dhtHasAttempted = false;
  bool lastDhtValid = false;
  float lastDhtHumidity = NAN;
  float lastDhtTempC = NAN;
  const char* lastDhtErr = "";

  // Tunggu level GPIO keluar dari `level` paling lama `timeoutUs` mikrodetik
  // dan tidak melewati batas keseluruhan `deadlineUs`. Mengembalikan durasi (us)
  // atau 0 jika timeout.
  uint32_t dhtWaitPulseUs(gpio_num_t pin, int level, uint32_t timeoutUs, int64_t deadlineUs) {
    int64_t startUs = esp_timer_get_time();
    while (gpio_get_level(pin) == level) {
      int64_t nowUs = esp_timer_get_time();
      if ((nowUs - startUs) > (int64_t)timeoutUs || nowUs > deadlineUs) {
        return 0;
      }
    }
    uint32_t dur = (uint32_t)(esp_timer_get_time() - startUs);
    return dur == 0 ? 1 : dur;
  }

  // Pembacaan DHT22 aman Interrupt WDT:
  // - Memakai timeout mikrodetik asli (esp_timer_get_time), bukan hitungan iterasi digitalRead.
  // - Langsung keluar saat 1 pulsa timeout (batas total critical section <= 6,5 ms).
  bool readDht22Safe(float& outHumidity, float& outTempC, bool force = false, bool* didFreshRead = nullptr) {
    unsigned long nowMs = millis();
    if (!force && dhtHasAttempted && (nowMs - lastDhtReadMs) < DHT_MIN_INTERVAL_MS) {
      if (didFreshRead) *didFreshRead = false;
      outHumidity = lastDhtHumidity;
      outTempC = lastDhtTempC;
      return lastDhtValid;
    }

    dhtHasAttempted = true;
    lastDhtReadMs = nowMs;
    if (didFreshRead) *didFreshRead = true;

    gpio_num_t pin = (gpio_num_t)PIN_DHT22;
    uint16_t lowUs[40];
    uint16_t highUs[40];
    uint8_t data[5] = {0, 0, 0, 0, 0};

    pinMode(PIN_DHT22, INPUT_PULLUP);
    delay(1);

    // Sinyal start DHT22: LOW >= 1 ms lalu lepas ke INPUT_PULLUP ~30 us.
    pinMode(PIN_DHT22, OUTPUT);
    digitalWrite(PIN_DHT22, LOW);
    delayMicroseconds(1200);
    pinMode(PIN_DHT22, INPUT_PULLUP);
    delayMicroseconds(30);

    bool timedOut = false;
    const char* errReason = "";
    portENTER_CRITICAL(&dhtMux);
    int64_t deadlineUs = esp_timer_get_time() + 6500LL;
    if (dhtWaitPulseUs(pin, 1, 120, deadlineUs) == 0) {
      timedOut = true; errReason = "start_high";
    } else if (dhtWaitPulseUs(pin, 0, 150, deadlineUs) == 0) {
      timedOut = true; errReason = "resp_low";
    } else if (dhtWaitPulseUs(pin, 1, 150, deadlineUs) == 0) {
      timedOut = true; errReason = "resp_high";
    } else {
      for (int i = 0; i < 40; i++) {
        uint32_t l = dhtWaitPulseUs(pin, 0, 120, deadlineUs);
        if (l == 0) { timedOut = true; errReason = "bit_low"; break; }
        uint32_t h = dhtWaitPulseUs(pin, 1, 120, deadlineUs);
        if (h == 0) { timedOut = true; errReason = "bit_high"; break; }
        lowUs[i] = (uint16_t)l;
        highUs[i] = (uint16_t)h;
      }
    }
    portEXIT_CRITICAL(&dhtMux);

    if (timedOut) {
      lastDhtValid = false;
      lastDhtHumidity = NAN;
      lastDhtTempC = NAN;
      lastDhtErr = errReason;
      outHumidity = NAN;
      outTempC = NAN;
      return false;
    }

    for (int i = 0; i < 40; i++) {
      data[i / 8] <<= 1;
      if (highUs[i] > lowUs[i]) data[i / 8] |= 1;
    }

    uint8_t sum = (uint8_t)(data[0] + data[1] + data[2] + data[3]);
    if (data[4] != sum) {
      lastDhtValid = false;
      lastDhtHumidity = NAN;
      lastDhtTempC = NAN;
      lastDhtErr = "checksum";
      outHumidity = NAN;
      outTempC = NAN;
      return false;
    }

    float hum = (float)(((uint16_t)data[0] << 8) | data[1]) * 0.1f;
    float temp = (float)((((uint16_t)(data[2] & 0x7F)) << 8) | data[3]) * 0.1f;
    if (data[2] & 0x80) temp = -temp;

    if (hum < 0.0f || hum > 100.0f || temp < -40.0f || temp > 80.0f) {
      lastDhtValid = false;
      lastDhtHumidity = NAN;
      lastDhtTempC = NAN;
      lastDhtErr = "range";
      outHumidity = NAN;
      outTempC = NAN;
      return false;
    }

    lastDhtValid = true;
    lastDhtHumidity = hum;
    lastDhtTempC = temp;
    lastDhtErr = "";
    outHumidity = hum;
    outTempC = temp;
    return true;
  }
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
volatile int64_t lastFlowIsrUs = 0;
portMUX_TYPE flowMux = portMUX_INITIALIZER_UNLOCKED;
float currentFlowLpm = 0.0f;
unsigned long lastFlowCalcMs = 0;

// State kontrol pompa & sinkronisasi perintah backend
bool desiredPumpOn = false;
bool actualPumpOn = false;
String lastHandledCommandId = "";
String lastHandledDeviceCmdId = "";

// Snapshot terakhir & timer loop non-blocking
SensorSnapshot currentSnapshot;
uint32_t simTick = 0;

unsigned long lastOtaCheckMs = 0;
unsigned long lastBlinkMs = 0;
unsigned long lastSensorReadMs = 0;
unsigned long lastTelemetryMs = 0;
unsigned long lastPumpPollMs = 0;
unsigned long lastDeviceCmdPollMs = 0;
unsigned long lastWifiRetryMs = 0;

// ================== Interrupt Flow Sensor YF-S201 ==================
void IRAM_ATTR onFlowPulse() {
  int64_t nowUs = esp_timer_get_time();
  portENTER_CRITICAL_ISR(&flowMux);
  if (nowUs - lastFlowIsrUs >= 1500LL) {  // Abaikan pulsa EMI/noise < 1,5 ms
    lastFlowIsrUs = nowUs;
    flowPulseCount++;
  }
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

void addSetupCorsHeaders() {
  setupServer.sendHeader("Access-Control-Allow-Origin", "*");
  setupServer.sendHeader("Access-Control-Allow-Methods", "GET,POST,OPTIONS");
  setupServer.sendHeader("Access-Control-Allow-Headers", "Content-Type");
}

void sendSetupJson(int code, const String& body) {
  addSetupCorsHeaders();
  setupServer.send(code, "application/json", body);
}

void sendProvisioningStatus() {
  JsonDocument doc;
  doc["status"] = provisioningStatus;
  if (provisioningStatus == "failed") {
    doc["message"] = "Wi-Fi gagal terhubung. Periksa SSID/password atau pastikan Hotspot HP aktif, lalu coba lagi.";
  } else if (provisioningStatus == "success") {
    doc["message"] = "Wi-Fi berhasil terhubung.";
  } else if (provisioningStatus == "not_configured") {
    doc["message"] = "Wi-Fi belum dikonfigurasi pada ESP32.";
  } else {
    doc["message"] = "ESP32 sedang mencoba terhubung ke Wi-Fi / menunggu Hotspot aktif.";
  }
  doc["configured"] = wifiSsid.length() > 0;
  doc["savedSsid"] = wifiSsid;
  doc["backendBaseUrl"] = backendBaseUrl;
  doc["wifiConnected"] = WiFi.status() == WL_CONNECTED;
  doc["stationIp"] = WiFi.status() == WL_CONNECTED ? WiFi.localIP().toString() : "";
  doc["apActive"] = setupApActive;
  doc["apSsid"] = SETUP_AP_SSID;
  doc["apIp"] = setupApActive ? WiFi.softAPIP().toString() : String("192.168.4.1");
  String body;
  serializeJson(doc, body);
  sendSetupJson(200, body);
}

void saveNetworkSettings(const String& ssid, const String& password, const String& backend) {
  preferences.begin("smartnft", false);
  preferences.putString("ssid", ssid);
  preferences.putString("password", password);
  preferences.putString("backend", backend);
  preferences.putString("otaBase", otaBaseUrl);
  preferences.end();
}

void startStationConnection() {
  if (wifiSsid.length() == 0) return;
  WiFi.mode(setupApActive ? WIFI_AP_STA : WIFI_STA);
  WiFi.setAutoReconnect(true);
  WiFi.disconnect(false, false);
  WiFi.begin(wifiSsid.c_str(), wifiPassword.c_str());
  wifiAttemptStartedMs = millis();
  lastWifiRetryMs = wifiAttemptStartedMs;
  wifiRetryCount = 0;
  provisioningStatus = "connecting";
  provisioningPending = true;
}

void clearNetworkSettings() {
  preferences.begin("smartnft", false);
  preferences.remove("ssid");
  preferences.remove("password");
  preferences.remove("backend");
  preferences.remove("otaBase");
  preferences.end();
  wifiSsid = "";
  wifiPassword = "";
  backendBaseUrl = "";
  otaBaseUrl = "";
  remoteSetupApRequested = false;
  provisioningPending = false;
  provisioningStatus = "not_configured";
  consecutiveBackendFailures = 0;
  WiFi.disconnect(false, false);
  WiFi.mode(WIFI_AP_STA);
}

void sendWifiScanResults() {
  lastPortalActivityMs = millis();
  int n = WiFi.scanNetworks(false, false);
  struct NetEntry {
    String ssid;
    int32_t rssi;
    bool secured;
  };
  const int MAX_NETS = 15;
  NetEntry entries[MAX_NETS];
  int count = 0;

  for (int i = 0; i < n; i++) {
    String ssid = WiFi.SSID(i);
    ssid.trim();
    if (ssid.length() == 0 || ssid == SETUP_AP_SSID) continue;
    int32_t rssi = WiFi.RSSI(i);
    bool secured = WiFi.encryptionType(i) != WIFI_AUTH_OPEN;

    int existingIdx = -1;
    for (int j = 0; j < count; j++) {
      if (entries[j].ssid == ssid) { existingIdx = j; break; }
    }
    if (existingIdx >= 0) {
      if (rssi > entries[existingIdx].rssi) {
        entries[existingIdx].rssi = rssi;
        entries[existingIdx].secured = secured;
      }
    } else if (count < MAX_NETS) {
      entries[count++] = {ssid, rssi, secured};
    }
  }
  WiFi.scanDelete();

  for (int i = 0; i < count - 1; i++) {
    for (int j = i + 1; j < count; j++) {
      if (entries[j].rssi > entries[i].rssi) {
        NetEntry tmp = entries[i];
        entries[i] = entries[j];
        entries[j] = tmp;
      }
    }
  }

  JsonDocument doc;
  JsonArray arr = doc["networks"].to<JsonArray>();
  for (int i = 0; i < count; i++) {
    JsonObject obj = arr.add<JsonObject>();
    obj["ssid"] = entries[i].ssid;
    obj["rssi"] = entries[i].rssi;
    obj["secured"] = entries[i].secured;
  }
  String body;
  serializeJson(doc, body);
  sendSetupJson(200, body);
}

void stopSetupAP() {
  if (!setupApActive) return;
  dnsServer.stop();
  setupServer.stop();
  WiFi.softAPdisconnect(true);
  WiFi.mode(WIFI_STA);
  setupApActive = false;
  remoteSetupApRequested = false;
  Serial.println("[SetupAP] SoftAP ditutup; kembali ke mode Station (STA).");
}

void startSetupAP();

void setupProvisioningRoutes() {
  static bool routesRegistered = false;
  if (routesRegistered) return;
  routesRegistered = true;

  setupServer.on("/", HTTP_GET, []() {
    lastPortalActivityMs = millis();
    static const char page[] PROGMEM = R"html(<!doctype html><html lang="id"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Smart NFT Setup</title><body style="font:16px system-ui;max-width:480px;margin:24px auto;padding:16px;background:#f5f8f5;color:#183329"><h1>Smart NFT Â· Wi-Fi ESP32</h1><p>Konfigurasi disimpan lokal pada ESP32. Setelah kirim, matikan Wi-Fi HP dan aktifkan Hotspot jika memakai Hotspot HP.</p><button type="button" id="sc" style="margin-bottom:12px">Pindai Wi-Fi Sekitar</button><div id="wl" style="margin-bottom:12px"></div><form id="f"><label>SSID Wi-Fi / Hotspot<br><input id="s" required autocomplete="off" style="width:100%;padding:8px;margin-top:4px"></label><p><label>Password Wi-Fi<br><input id="p" type="password" autocomplete="new-password" style="width:100%;padding:8px;margin-top:4px"></label></p><p><label>URL Backend (opsional jika auto-discovery aktif)<br><input id="b" placeholder="http://10.136.131.10:8000" style="width:100%;padding:8px;margin-top:4px"></label></p><button style="padding:10px 16px">Kirim konfigurasi</button></form><pre id="o" style="white-space:pre-wrap;background:#e8efe9;padding:10px;border-radius:8px;margin-top:12px">Belum dikonfigurasi</pre><script>sc.onclick=async()=>{wl.textContent='Memindai...';try{let r=await fetch('/api/config/scan');let d=await r.json();wl.innerHTML='';(d.networks||[]).forEach(n=>{let bt=document.createElement('button');bt.type='button';bt.textContent=n.ssid+' ('+n.rssi+' dBm)';bt.style.cssText='margin:3px;padding:6px 10px';bt.onclick=()=>{s.value=n.ssid};wl.appendChild(bt)});if(!(d.networks||[]).length)wl.textContent='Tidak ada Wi-Fi ditemukan'}catch(_){wl.textContent='Gagal memindai'}};f.onsubmit=async e=>{e.preventDefault();o.textContent='Menyimpan & menghubungkan...';try{let r=await fetch('/api/config',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({ssid:s.value,password:p.value,backendBaseUrl:b.value})});o.textContent=JSON.stringify(await r.json())}catch(_){o.textContent='Gagal mengirim konfigurasi'}};</script></body></html>)html";
    addSetupCorsHeaders();
    setupServer.send(200, "text/html; charset=utf-8", page);
  });
  setupServer.on("/api/config/status", HTTP_OPTIONS, []() { addSetupCorsHeaders(); setupServer.send(204); });
  setupServer.on("/api/config/status", HTTP_GET, []() {
    lastPortalActivityMs = millis();
    sendProvisioningStatus();
  });
  setupServer.on("/api/config/scan", HTTP_OPTIONS, []() { addSetupCorsHeaders(); setupServer.send(204); });
  setupServer.on("/api/config/scan", HTTP_GET, []() { sendWifiScanResults(); });
  setupServer.on("/api/config", HTTP_OPTIONS, []() { addSetupCorsHeaders(); setupServer.send(204); });
  setupServer.on("/api/config", HTTP_POST, []() {
    lastPortalActivityMs = millis();
    JsonDocument doc;
    DeserializationError error = deserializeJson(doc, setupServer.arg("plain"));
    if (error) { sendSetupJson(400, "{\"status\":\"failed\",\"message\":\"JSON tidak valid\"}"); return; }
    String ssid = doc["ssid"] | "";
    String password = doc["password"] | "";
    String backend = doc["backendBaseUrl"] | "";
    String customOta = doc["otaBaseUrl"] | "";
    ssid.trim(); backend.trim(); customOta.trim();
    while (backend.endsWith("/")) backend.remove(backend.length() - 1);
    while (customOta.endsWith("/")) customOta.remove(customOta.length() - 1);
    bool backendValid = backend.length() == 0
        ? (ENABLE_AUTO_DISCOVERY != 0)
        : (backend.startsWith("http://") || backend.startsWith("https://"));
    bool otaValid = customOta.length() == 0 ||
        customOta.startsWith("http://") || customOta.startsWith("https://");
    if (ssid.length() == 0 || !backendValid || !otaValid) {
      sendSetupJson(400, "{\"status\":\"failed\",\"message\":\"SSID dan format URL backend wajib valid\"}"); return;
    }
    wifiSsid = ssid;
    wifiPassword = password;
    backendBaseUrl = backend;
    if (customOta.length() > 0) otaBaseUrl = customOta;
    consecutiveBackendFailures = 0;
    remoteSetupApRequested = false;
    saveNetworkSettings(wifiSsid, wifiPassword, backendBaseUrl);
    startStationConnection();
    sendSetupJson(202, "{\"status\":\"connecting\",\"message\":\"Konfigurasi tersimpan di ESP32. Jika pakai Hotspot HP, matikan Wi-Fi lalu aktifkan Hotspot sekarang.\"}");
  });
  setupServer.on("/api/config/finish", HTTP_OPTIONS, []() { addSetupCorsHeaders(); setupServer.send(204); });
  setupServer.on("/api/config/finish", HTTP_POST, []() {
    lastPortalActivityMs = millis();
    bool allowDeferred = false;
    if (setupServer.arg("plain").length() > 0) {
      JsonDocument doc;
      if (!deserializeJson(doc, setupServer.arg("plain"))) {
        allowDeferred = doc["allowDeferredConnect"] | false;
      }
    }
    if (WiFi.status() == WL_CONNECTED) {
      addSetupCorsHeaders();
      setupServer.send(200, "application/json", "{\"status\":\"success\"}");
      delay(80);
      stopSetupAP();
      provisioningPending = false;
      provisioningStatus = "success";
      return;
    }
    if (allowDeferred && wifiSsid.length() > 0) {
      addSetupCorsHeaders();
      setupServer.send(200, "application/json", "{\"status\":\"connecting\",\"deferred\":true,\"message\":\"SoftAP ditutup; ESP32 siap menyambung saat Hotspot HP aktif.\"}");
      delay(80);
      stopSetupAP();
      provisioningPending = true;
      provisioningStatus = "connecting";
      WiFi.begin(wifiSsid.c_str(), wifiPassword.c_str());
      lastWifiRetryMs = millis();
      wifiRetryCount = 0;
      return;
    }
    sendSetupJson(409, "{\"status\":\"failed\",\"message\":\"Wi-Fi belum terhubung\"}");
  });
  setupServer.on("/api/config/reset", HTTP_OPTIONS, []() { addSetupCorsHeaders(); setupServer.send(204); });
  setupServer.on("/api/config/reset", HTTP_POST, []() {
    lastPortalActivityMs = millis();
    clearNetworkSettings();
    sendSetupJson(200, "{\"status\":\"not_configured\",\"message\":\"Wi-Fi dihapus dari NVS\"}");
    startSetupAP();
  });
  setupServer.onNotFound([]() {
    if (setupServer.method() == HTTP_OPTIONS) { addSetupCorsHeaders(); setupServer.send(204); return; }
    if (setupServer.uri().startsWith("/api/")) {
      sendSetupJson(404, "{\"status\":\"failed\",\"message\":\"Endpoint tidak ditemukan\"}");
      return;
    }
    // Redirect captive-portal probes (Android/iOS) to http://192.168.4.1/
    addSetupCorsHeaders();
    setupServer.sendHeader("Location", "http://192.168.4.1/", true);
    setupServer.send(302, "text/plain", "");
  });
}

void startSetupAP() {
  if (setupApActive) return;
  WiFi.mode(WIFI_AP_STA);
  IPAddress apIp(192, 168, 4, 1);
  WiFi.softAPConfig(apIp, apIp, IPAddress(255, 255, 255, 0));
  if (!WiFi.softAP(SETUP_AP_SSID, SETUP_AP_PASSWORD)) {
    Serial.println("[SetupAP] Gagal memulai SoftAP");
    return;
  }
  setupApActive = true;
  setupApStartedMs = millis();
  lastPortalActivityMs = setupApStartedMs;
  dnsServer.setErrorReplyCode(DNSReplyCode::NoError);
  dnsServer.start(53, "*", apIp);
  setupProvisioningRoutes();
  setupServer.begin();
  Serial.printf("[SetupAP] SSID=%s IP=%s | password tidak dicetak\n", SETUP_AP_SSID, WiFi.softAPIP().toString().c_str());
}

void loadNetworkSettings() {
  preferences.begin("smartnft", true);
  wifiSsid = preferences.getString("ssid", WIFI_SSID);
  wifiPassword = preferences.getString("password", WIFI_PASS);
  backendBaseUrl = preferences.getString("backend", BACKEND_BASE);
  otaBaseUrl = preferences.getString("otaBase", "");
  preferences.end();
  wifiSsid.trim();
  backendBaseUrl.trim();
  otaBaseUrl.trim();
  while (backendBaseUrl.endsWith("/")) backendBaseUrl.remove(backendBaseUrl.length() - 1);
  while (otaBaseUrl.endsWith("/")) otaBaseUrl.remove(otaBaseUrl.length() - 1);
}

void connectWiFi() {
  loadNetworkSettings();
  if (wifiSsid.length() == 0) {
    provisioningStatus = "not_configured";
    startSetupAP();
    return;
  }
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);
  WiFi.setAutoReconnect(true);
  WiFi.begin(wifiSsid.c_str(), wifiPassword.c_str());
  provisioningStatus = "connecting";
  uint32_t started = millis();
  Serial.print("[WiFi] Menghubungkan ke jaringan tersimpan");
  while (WiFi.status() != WL_CONNECTED && millis() - started < WIFI_BOOT_CONNECT_TIMEOUT_MS) {
    delay(100);
    if ((millis() - started) % 1000 < 100) Serial.print(".");
  }
  if (WiFi.status() == WL_CONNECTED) {
    provisioningStatus = "success";
    wifiRetryCount = 0;
    Serial.printf("\n[WiFi] Terhubung. IP: %s\n", WiFi.localIP().toString().c_str());
  } else {
    provisioningStatus = "failed";
    wifiRetryCount = 1;
    Serial.println("\n[WiFi] Gagal tersambung; mengaktifkan SoftAP setup.");
    startSetupAP();
  }
}

void ensureWiFiConnectedNonBlocking() {
  if (WiFi.status() == WL_CONNECTED) {
    if (!discoveryUdpStarted && ENABLE_AUTO_DISCOVERY) {
      discoveryUdpStarted = discoveryUdp.begin(DISCOVERY_UDP_PORT) != 0;
    }
#if ENABLE_PUSH_OTA
    setupPushOTA();
#endif
    wifiRetryCount = 0;
    if (provisioningPending || provisioningStatus != "success") {
      provisioningStatus = "success";
      provisioningPending = false;
      Serial.printf("[WiFi] Terhubung. IP: %s\n", WiFi.localIP().toString().c_str());
    }
    return;
  }
  if (discoveryUdpStarted) {
    discoveryUdp.stop();
    discoveryUdpStarted = false;
  }
  if (wifiSsid.length() == 0) { if (!setupApActive) startSetupAP(); return; }
  unsigned long now = millis();
  // Jangan memutus-nyambung radio saat HP sedang aktif mengirim data di portal SoftAP.
  if (setupApActive && WiFi.softAPgetStationNum() > 0 && (now - lastPortalActivityMs < 30000UL)) {
    return;
  }
  unsigned long retryInterval = provisioningPending ? 8000UL : WIFI_RETRY_INTERVAL_MS;
  if (now - lastWifiRetryMs >= retryInterval) {
    lastWifiRetryMs = now;
    wifiAttemptStartedMs = now;
    wifiRetryCount++;
    Serial.printf("[WiFi] Menunggu jaringan (%u/%u). Pompa mempertahankan status terakhir.\n", wifiRetryCount, WIFI_MAX_RETRIES_BEFORE_AP);
    WiFi.disconnect(false, false);
    WiFi.begin(wifiSsid.c_str(), wifiPassword.c_str());
    if (wifiRetryCount >= WIFI_MAX_RETRIES_BEFORE_AP) {
      if (provisioningPending) provisioningStatus = "failed";
      startSetupAP();
    }
  }
}

void handleSerialSetupCommand(char command) {
  if (command == 'w' || command == 'W') {
    clearNetworkSettings();
    startSetupAP();
    Serial.println("[SetupAP] Konfigurasi Wi-Fi dihapus. Sambungkan HP ke SmartNFT-Setup.");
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
  static bool pushOtaStarted = false;
  if (pushOtaStarted) return;
  pushOtaStarted = true;
  String hostName = String("iot-") + GROUP_ID;
  ArduinoOTA.setHostname(hostName.c_str());
  ArduinoOTA.setPassword(OTA_PASSWORD);
  ArduinoOTA.setTimeout(5000);  // Hindari Error[3] akibat jeda singkat Wi-Fi/hotspot (>1s)
  WiFi.setSleep(false);

  ArduinoOTA.onStart([]() {
    enterSafeState();
    Serial.printf("[PushOTA] Mulai menerima %s\n",
                  ArduinoOTA.getCommand() == U_FLASH ? "firmware" : "filesystem");
  });
  ArduinoOTA.onEnd([]() {
    Serial.println("\n[PushOTA] Transfer selesai. Reboot...");
  });
  ArduinoOTA.onProgress([](unsigned int progress, unsigned int total) {
    static int lastPrintedPct = -1;
    if (total > 0) {
      int pct = (int)((progress * 100U) / total);
      if (pct == 0 || pct == 100 || pct < lastPrintedPct || pct - lastPrintedPct >= 5) {
        lastPrintedPct = pct;
        Serial.printf("[PushOTA] Progres: %d%%\n", pct);
      }
    }
  });
  ArduinoOTA.onError([](ota_error_t error) {
    Serial.printf("\n[PushOTA] Error[%u]\n", (unsigned)error);
  });

  ArduinoOTA.begin();
  Serial.printf("[PushOTA] Siap. Hostname: %s\n", hostName.c_str());
}
#endif

// ================== Manifest & Instalasi Pull OTA (Pertemuan 2 & 3) ==================
String getEffectiveOtaBaseUrl(const String& overrideUrl) {
  String cleanOverride = overrideUrl;
  cleanOverride.trim();
  while (cleanOverride.endsWith("/")) cleanOverride.remove(cleanOverride.length() - 1);
  if (cleanOverride.length() > 0) return cleanOverride;
  if (otaBaseUrl.length() > 0) return otaBaseUrl;
  String fallback = String(SERVER_BASE);
  if (fallback.startsWith("https://")) return fallback;
  if (backendBaseUrl.length() > 0) return backendBaseUrl + "/ota";
  return fallback;
}

bool fetchManifestWithBase(JsonDocument& doc, const String& overrideUrl, String& usedBaseOut) {
  if (WiFi.status() != WL_CONNECTED) return false;
  usedBaseOut = getEffectiveOtaBaseUrl(overrideUrl);
  if (usedBaseOut.length() == 0) return false;
  String url = usedBaseOut + "/" + GROUP_ID + "/manifest-" + BOARD_NAME + ".json";
  Serial.printf("[Manifest] GET %s\n", url.c_str());
  HTTPClient http;
  http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  http.setConnectTimeout(4000);
  http.setTimeout(5000);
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

bool fetchManifest(JsonDocument& doc) {
  String ignored;
  return fetchManifestWithBase(doc, "", ignored);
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
  pinMode(PIN_DHT22, INPUT_PULLUP);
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
  if (!actualPumpOn) {
    currentFlowLpm = 0.0f;
    flowNoPulseSinceMs = 0;
    flowHealthStatus = "normal";
  } else if (pulses > 0) {
    flowNoPulseSinceMs = 0;
    lastFlowPulseMs = now;
    flowHealthStatus = (flowHealthStatus == "disconnected" ||
                        flowHealthStatus == "suspected_disconnected")
                           ? "recovering" : "normal";
  } else {
    if (flowNoPulseSinceMs == 0) flowNoPulseSinceMs = now;
    unsigned long quiet = now - flowNoPulseSinceMs;
    // Tanpa pulsa hanya membuktikan flow belum terdeteksi; jangan menyatakan
    // kabel/sensor putus tanpa validasi hardware terpisah.
    if (quiet >= FLOW_NO_PULSE_SUSPECT_MS) {
      flowHealthStatus = "suspected_disconnected";
    }
    currentFlowLpm = 0.0f;
  }
#else
  if (!actualPumpOn) currentFlowLpm = 0.0f;
  flowHealthStatus = "normal";
#endif
}

SensorSnapshot buildSimulatedSnapshot() {
  simTick++;
  SensorSnapshot s;
  s.isSimulated = true;
  float t = (float)simTick;
  s.airTempC = roundf((29.5f + 1.4f * (0.6f * sinf(t * 0.17f + 0.3f) + 0.4f * sinf(t * 0.53f + 0.6f))) * 10.0f) / 10.0f;
  s.humidityPct = roundf(68.0f + 6.0f * (0.6f * sinf(t * 0.17f + 1.7f) + 0.4f * sinf(t * 0.53f + 3.4f)));
  s.dhtValid = true;
  s.dhtStatus = "normal";
  s.waterTempC = roundf((26.8f + 1.1f * (0.6f * sinf(t * 0.17f + 2.9f) + 0.4f * sinf(t * 0.53f + 5.8f))) * 10.0f) / 10.0f;
  s.ds18Valid = true;
  s.ds18Status = "normal";
  s.tdsRawAdc = 1250 + (int)roundf(sinf(t * 0.22f) * 35.0f);
  s.tdsVoltage = ((float)s.tdsRawAdc * TDS_VREF) / ADC_RESOLUTION_MAX;
  s.tdsValid = true;
  s.tdsStatus = "normal";
  s.waterSensorRaw = 1623 + (int)roundf(sinf(t * 0.2f) * 35.0f);
  s.waterLevelValid = true;
  s.waterLevelStatus = "RAW simulasi";
  s.waterLevelSensorStatus = "normal";
  s.pumpOn = actualPumpOn;
  s.flowLpm = actualPumpOn ? roundf((1.42f + 0.12f * sinf(t * 0.3f)) * 100.0f) / 100.0f : 0.0f;
  s.flowValid = true;
  s.flowStatus = "normal";
  s.systemStatus = !actualPumpOn ? "pumpOff" : "normal";
  return s;
}

String updateDigitalSensorStatus(bool valid, uint8_t& invalidReads, String& currentStatus) {
  if (valid) {
    invalidReads = 0;
    if (currentStatus == "disconnected" || currentStatus == "suspected_disconnected") currentStatus = "recovering";
    else if (currentStatus == "recovering") currentStatus = "normal";
    else currentStatus = "normal";
  } else {
    if (invalidReads < 255) invalidReads++;
    currentStatus = invalidReads >= SENSOR_INVALID_LIMIT ? "disconnected" : "suspected_disconnected";
  }
  return currentStatus;
}

SensorSnapshot readPhysicalSnapshot() {
  SensorSnapshot s;
  s.isSimulated = false;

#if ENABLE_DHT22
  float h = NAN;
  float t = NAN;
  bool freshDht = false;
  bool dhtOk = readDht22Safe(h, t, false, &freshDht);
  s.dhtValid = dhtOk && !isnan(h) && !isnan(t);
  if (freshDht) {
    s.dhtStatus = updateDigitalSensorStatus(s.dhtValid, dhtInvalidReads, dhtHealthStatus);
    if (!s.dhtValid) {
      Serial.printf("[DHT22] Gagal baca (%s), invalid=%u\n", lastDhtErr, dhtInvalidReads);
    }
  } else {
    s.dhtStatus = dhtHealthStatus;
  }
  if (s.dhtValid) { s.airTempC = roundf(t * 10.0f) / 10.0f; s.humidityPct = roundf(h); }
#else
  s.dhtValid = false; s.dhtStatus = "disabled"; dhtHealthStatus = "disabled";
#endif

#if ENABLE_DS18B20
  ds18b20.requestTemperatures();
  float wt = ds18b20.getTempCByIndex(0);
  s.ds18Valid = wt != DEVICE_DISCONNECTED_C && wt != -127.0f && wt > -50.0f && wt < 100.0f;
  s.ds18Status = updateDigitalSensorStatus(s.ds18Valid, ds18InvalidReads, ds18HealthStatus);
  if (s.ds18Valid) s.waterTempC = roundf(wt * 10.0f) / 10.0f;
#else
  s.ds18Valid = false; s.ds18Status = "disabled"; ds18HealthStatus = "disabled";
#endif

#if ENABLE_TDS_SENSOR
  s.tdsRawAdc = analogRead(PIN_TDS);
  s.tdsVoltage = analogReadMilliVolts(PIN_TDS) / 1000.0f;
  s.tdsValid = true;  // Nilai 0/stabil tidak cukup untuk menyimpulkan sensor putus.
  s.tdsStatus = "normal"; tdsHealthStatus = "normal";
#else
  s.tdsValid = false; s.tdsStatus = "disabled"; tdsHealthStatus = "disabled";
#endif

#if ENABLE_WATER_LEVEL
  s.waterSensorRaw = analogRead(PIN_WATER_LEVEL);
  s.waterLevelValid = true;  // Nilai RAW dipertahankan; tidak ada persen/kategori terkalibrasi.
  s.waterLevelStatus = "RAW belum dikalibrasi";
  s.waterLevelSensorStatus = "normal"; waterLevelHealthStatus = "normal";
#else
  s.waterLevelValid = false; s.waterLevelSensorStatus = "disabled";
  s.waterLevelStatus = "RAW tidak aktif"; waterLevelHealthStatus = "disabled";
#endif

#if ENABLE_FLOW_SENSOR
  s.flowValid = true;
  s.flowLpm = roundf(currentFlowLpm * 100.0f) / 100.0f;
  s.flowStatus = flowHealthStatus;
#else
  s.flowValid = false; s.flowLpm = 0.0f; s.flowStatus = "disabled"; flowHealthStatus = "disabled";
#endif

  s.pumpOn = actualPumpOn;
  if (!actualPumpOn) s.systemStatus = "pumpOff";
  else if (s.flowStatus == "suspected_disconnected" || s.flowStatus == "disconnected") s.systemStatus = "flowError";
  else s.systemStatus = "normal";
  return s;
}

void updateLcdNonBlocking() {
#if ENABLE_LCD_I2C
  if (!lcdReady) return;
  unsigned long now = millis();
  if (now - lastLcdUpdate < 2500UL) return;
  lastLcdUpdate = now;
  lcd.clear();
  switch (lcdPage) {
    case 0:
      lcd.setCursor(0, 0); lcd.print(currentSnapshot.dhtValid ? String("Udara:") + String(currentSnapshot.airTempC, 1) + "C" : "DHT22: off/error");
      lcd.setCursor(0, 1); lcd.print(currentSnapshot.dhtValid ? String("Hum:") + String((int)currentSnapshot.humidityPct) + "%" : "sensor invalid");
      break;
    case 1:
      lcd.setCursor(0, 0); lcd.print(currentSnapshot.ds18Valid ? String("Air:") + String(currentSnapshot.waterTempC, 1) + "C" : "DS18B20: off/error");
      lcd.setCursor(0, 1); lcd.print(String("Pompa: ") + (actualPumpOn ? "ON" : "OFF"));
      break;
    case 2:
      lcd.setCursor(0, 0); lcd.print(currentSnapshot.tdsValid ? String("TDS RAW:") + String(currentSnapshot.tdsRawAdc) : "TDS: nonaktif");
      lcd.setCursor(0, 1); lcd.print(currentSnapshot.tdsValid ? String("Volt:") + String(currentSnapshot.tdsVoltage, 2) + "V" : "");
      break;
    default:
      lcd.setCursor(0, 0); lcd.print(currentSnapshot.waterLevelValid ? String("WL RAW:") + String(currentSnapshot.waterSensorRaw) : "WL: nonaktif");
      lcd.setCursor(0, 1); lcd.print(String("Flow:") + String(currentSnapshot.flowLpm, 2) + "L/m");
      break;
  }
  lcdPage = (lcdPage + 1) % 4;
#endif
}

// ================== Komunikasi Backend Lokal (:8000) ==================
void applyDiscoveredBackendUrl(const String& discoveredUrl, const char* via) {
  if (discoveredUrl.length() == 0) return;
  String clean = discoveredUrl;
  clean.trim();
  while (clean.endsWith("/")) clean.remove(clean.length() - 1);
  if (!clean.startsWith("http://") && !clean.startsWith("https://")) return;

  bool changed = (clean != backendBaseUrl);
  backendBaseUrl = clean;
  consecutiveBackendFailures = 0;
  subnetScanActive = false;
  if (changed) {
    saveNetworkSettings(wifiSsid, wifiPassword, backendBaseUrl);
    Serial.printf("[Discovery:%s] URL backend diperbarui & disimpan ke NVS: %s\n", via, backendBaseUrl.c_str());
  }
}

bool probeBackendHost(const IPAddress& ip) {
  WiFiClient probe;
  if (!probe.connect(ip, BACKEND_PORT, 75)) return false;
  probe.stop();

  String candidateUrl = "http://" + ip.toString() + ":" + String(BACKEND_PORT);
  HTTPClient http;
  http.setTimeout(600);
  if (!http.begin(plainClient, candidateUrl + "/")) return false;
  int code = http.GET();
  String body = (code == HTTP_CODE_OK) ? http.getString() : "";
  http.end();
  if (code == HTTP_CODE_OK && body.indexOf("Smart NFT Hidroponik Local API") >= 0) {
    applyDiscoveredBackendUrl(candidateUrl, "ScanTCP");
    return true;
  }
  return false;
}

void handleBackendDiscoveryNonBlocking() {
#if ENABLE_AUTO_DISCOVERY
  if (WiFi.status() != WL_CONNECTED) return;

  if (!discoveryUdpStarted) {
    discoveryUdpStarted = discoveryUdp.begin(DISCOVERY_UDP_PORT) != 0;
  }

  IPAddress local = WiFi.localIP();
  if (discoveryUdpStarted) {
    int pktLen = discoveryUdp.parsePacket();
    if (pktLen > 0) {
      char buf[384];
      int n = discoveryUdp.read(buf, sizeof(buf) - 1);
      if (n > 0) {
        buf[n] = '\0';
        IPAddress remote = discoveryUdp.remoteIP();
        bool sameSubnet = (remote[0] == local[0] && remote[1] == local[1] && remote[2] == local[2]);
        if (sameSubnet) {
          JsonDocument doc;
          if (!deserializeJson(doc, buf)) {
            String service = doc["service"] | "";
            String url = doc["url"] | "";
            if (url.length() == 0) {
              int port = doc["port"] | BACKEND_PORT;
              url = "http://" + remote.toString() + ":" + String(port);
            }
            if (service == "smart-nft-backend") {
              bool shouldAdopt = (backendBaseUrl.length() == 0) ||
                                 (consecutiveBackendFailures >= 2 && url != backendBaseUrl);
              if (shouldAdopt) {
                applyDiscoveredBackendUrl(url, "UDP");
              }
            }
          }
        }
      }
    }
  }

  bool needsBackend = (backendBaseUrl.length() == 0) || (consecutiveBackendFailures >= 3);
  if (!needsBackend || setupApActive) return;

  unsigned long now = millis();
  if (!subnetScanActive) {
    if (now - lastSubnetScanCycleMs < 15000UL) return;
    subnetScanActive = true;
    subnetScanHost = 1;
    Serial.println("[Discovery] Memulai pemindaian backend lokal (:8000)...");
  }

  for (int step = 0; step < 2 && subnetScanActive; step++) {
    if (subnetScanHost == local[3]) {
      subnetScanHost++;
    }
    if (subnetScanHost >= 255) {
      subnetScanActive = false;
      lastSubnetScanCycleMs = now;
      break;
    }
    IPAddress candidate(local[0], local[1], local[2], subnetScanHost);
    subnetScanHost++;
    if (probeBackendHost(candidate)) {
      return;
    }
  }
#endif
}

void postTelemetryToBackend() {
  if (WiFi.status() != WL_CONNECTED || backendBaseUrl.length() == 0) return;
  String url = backendBaseUrl + "/api/telemetry";
  JsonDocument doc;
  doc["deviceId"] = DEVICE_ID;
  if (currentSnapshot.dhtValid) { doc["airTemperatureC"] = currentSnapshot.airTempC; doc["humidityPercent"] = currentSnapshot.humidityPct; }
  else { doc["airTemperatureC"] = nullptr; doc["humidityPercent"] = nullptr; }
  if (currentSnapshot.ds18Valid) doc["waterTemperatureC"] = currentSnapshot.waterTempC; else doc["waterTemperatureC"] = nullptr;
  doc["tdsPpm"] = nullptr;  // Tidak mengklaim PPM sebelum kalibrasi.
  if (currentSnapshot.tdsValid) { doc["tdsRaw"] = currentSnapshot.tdsRawAdc; doc["tdsVoltage"] = currentSnapshot.tdsVoltage; }
  else { doc["tdsRaw"] = nullptr; doc["tdsVoltage"] = nullptr; }
  if (currentSnapshot.waterLevelValid) doc["waterSensorRaw"] = currentSnapshot.waterSensorRaw; else doc["waterSensorRaw"] = nullptr;
  doc["waterLevelStatus"] = currentSnapshot.waterLevelStatus;
  doc["flowLpm"] = currentSnapshot.flowLpm;
  doc["pumpOn"] = currentSnapshot.pumpOn;
  doc["systemStatus"] = currentSnapshot.systemStatus;
  doc["isSimulated"] = currentSnapshot.isSimulated;
  JsonObject validity = doc["sensorValidity"].to<JsonObject>();
  validity["dht22"] = currentSnapshot.dhtValid; validity["ds18b20"] = currentSnapshot.ds18Valid;
  validity["tds"] = currentSnapshot.tdsValid; validity["waterLevel"] = currentSnapshot.waterLevelValid;
  validity["flow"] = currentSnapshot.flowValid; validity["actuatorConnected"] = (ACTUATOR_CONNECTED != 0);
  JsonObject statuses = doc["sensorStatuses"].to<JsonObject>();
  statuses["dht22"] = currentSnapshot.dhtStatus; statuses["ds18b20"] = currentSnapshot.ds18Status;
  statuses["tds"] = currentSnapshot.tdsStatus; statuses["waterLevel"] = currentSnapshot.waterLevelSensorStatus;
  statuses["flow"] = currentSnapshot.flowStatus;
  doc["firmwareVersion"] = FW_VERSION;
  doc["wifiSsid"] = WiFi.SSID();
  doc["localIp"] = WiFi.localIP().toString();
  String payload; serializeJson(doc, payload);
  HTTPClient http; http.setConnectTimeout(1500); http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) { Serial.println("[Telemetry] URL backend tidak valid"); return; }
  http.addHeader("Content-Type", "application/json");
  if (strlen(DEVICE_TOKEN) > 0) http.addHeader("X-Device-Token", DEVICE_TOKEN);
  int code = http.POST(payload);
  if (code >= 200 && code < 300) {
    consecutiveBackendFailures = 0;
    Serial.printf("[Telemetry] OK (%d) sim=%d status=%s flow=%.2f\n", code, currentSnapshot.isSimulated ? 1 : 0, currentSnapshot.systemStatus.c_str(), currentSnapshot.flowLpm);
  } else {
    if (code == 401 || code == 403 || code == 422) {
      consecutiveBackendFailures = 0;
    } else if (consecutiveBackendFailures < 255) {
      consecutiveBackendFailures++;
    }
    Serial.printf("[Telemetry] Gagal HTTP %d (%s)\n", code, http.errorToString(code).c_str());
  }
  http.end();
}

bool sendPumpAck(const String& commandId, const char* ackStatus, bool reportedPumpOn,
                 const char* relayState, bool hwConnected, const char* note) {
  if (WiFi.status() != WL_CONNECTED || backendBaseUrl.length() == 0) return false;
  String url = backendBaseUrl + "/api/pump/ack";
  JsonDocument doc;
  doc["commandId"] = commandId; doc["deviceId"] = DEVICE_ID; doc["ackStatus"] = ackStatus;
  doc["actualPumpOn"] = reportedPumpOn; doc["actualRelayState"] = relayState;
  doc["hardwareConnected"] = hwConnected; doc["note"] = note;
  String payload; serializeJson(doc, payload);
  HTTPClient http; http.setConnectTimeout(1500); http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) return false;
  http.addHeader("Content-Type", "application/json");
  if (strlen(DEVICE_TOKEN) > 0) http.addHeader("X-Device-Token", DEVICE_TOKEN);
  int code = http.POST(payload); http.end();
  if (code >= 200 && code < 300) {
    consecutiveBackendFailures = 0;
    Serial.printf("[PumpACK] commandId=%s -> %s (pumpOn=%d, hw=%d)\n", commandId.c_str(), ackStatus, reportedPumpOn ? 1 : 0, hwConnected ? 1 : 0);
    return true;
  }
  Serial.printf("[PumpACK] Gagal HTTP %d\n", code); return false;
}

void pollPumpCommandFromBackend() {
  if (WiFi.status() != WL_CONNECTED || backendBaseUrl.length() == 0) return;
  String url = backendBaseUrl + "/api/pump/command?deviceId=" + DEVICE_ID;
  HTTPClient http; http.setConnectTimeout(1500); http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) return;
  if (strlen(DEVICE_TOKEN) > 0) http.addHeader("X-Device-Token", DEVICE_TOKEN);
  int code = http.GET();
  if (code != HTTP_CODE_OK) {
    if (code <= 0 || code >= 500) {
      if (consecutiveBackendFailures < 255) consecutiveBackendFailures++;
    }
    http.end();
    return;
  }
  consecutiveBackendFailures = 0;
  String body = http.getString(); http.end();
  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, body);
  if (err) { Serial.printf("[PumpPoll] JSON rusak: %s\n", err.c_str()); return; }
  bool hasCommand = doc["hasCommand"] | false;
  String commandId = doc["commandId"] | "";
  String ackStatus = doc["ackStatus"] | "";
  bool requestOn = doc["desiredPumpOn"] | false;
  bool isPending = (ackStatus == "pending");
  bool isMissedFailsafeOff = (ackStatus == "timeout" && !requestOn && actualPumpOn);
  if (!hasCommand || commandId.length() == 0 || commandId == lastHandledCommandId) return;
  if (!isPending && !isMissedFailsafeOff) return;
  desiredPumpOn = requestOn;
#if ACTUATOR_CONNECTED && !SIMULATION_MODE
  digitalWrite(PIN_RELAY_POMPA, requestOn ? RELAY_ON : RELAY_OFF);
  actualPumpOn = requestOn;
  // Buang pulsa noise switching relay pada momen transisi ON/OFF.
  portENTER_CRITICAL(&flowMux);
  flowPulseCount = 0;
  lastFlowIsrUs = esp_timer_get_time();
  portEXIT_CRITICAL(&flowMux);
  currentSnapshot.pumpOn = actualPumpOn;
  currentSnapshot.systemStatus = actualPumpOn ? "normal" : "pumpOff";
  if (!actualPumpOn) {
    currentFlowLpm = 0.0f;
    currentSnapshot.flowLpm = 0.0f;
  }
  const char* ackNote = isMissedFailsafeOff
      ? "Fail-safe OFF diterapkan setelah koneksi/Wi-Fi pulih"
      : "Relay GPIO26 berubah sesuai perintah mobile";
  bool acked = sendPumpAck(commandId, "command_received", actualPumpOn,
                           actualPumpOn ? "RELAY_ON" : "RELAY_OFF", true, ackNote);
  if (acked || isMissedFailsafeOff) {
    lastHandledCommandId = commandId;
  }
  postTelemetryToBackend();
  lastTelemetryMs = millis();
#else
  // Tanpa rangkaian aktuator, perintah diterima tetapi pompa tetap OFF.
  digitalWrite(PIN_RELAY_POMPA, RELAY_OFF);
  actualPumpOn = false;
  bool acked = sendPumpAck(commandId, "hardware_not_connected", false,
                           "RELAY_OFF", false,
                           "Perintah diterima; aktuator tidak terhubung, relay tetap OFF");
  if (acked) lastHandledCommandId = commandId;
#endif
}

void executeOtaUpdate(const String& overrideUrl, const String& commandId);

bool sendDeviceCommandAck(const String& commandId, const char* ackStatus, const String& note) {
  if (commandId.length() == 0 || WiFi.status() != WL_CONNECTED || backendBaseUrl.length() == 0) return false;
  String url = backendBaseUrl + "/api/device/command/ack";
  JsonDocument doc;
  doc["commandId"] = commandId;
  doc["deviceId"] = DEVICE_ID;
  doc["ackStatus"] = ackStatus;
  doc["note"] = note;
  String payload;
  serializeJson(doc, payload);
  HTTPClient http;
  http.setConnectTimeout(1500);
  http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) return false;
  http.addHeader("Content-Type", "application/json");
  if (strlen(DEVICE_TOKEN) > 0) http.addHeader("X-Device-Token", DEVICE_TOKEN);
  int code = http.POST(payload);
  http.end();
  if (code >= 200 && code < 300) {
    Serial.printf("[DeviceACK] commandId=%s -> %s\n", commandId.c_str(), ackStatus);
    return true;
  }
  Serial.printf("[DeviceACK] Gagal HTTP %d\n", code);
  return false;
}

void pollDeviceCommandFromBackend() {
  if (WiFi.status() != WL_CONNECTED || backendBaseUrl.length() == 0) return;
  String url = backendBaseUrl + "/api/device/command?deviceId=" + DEVICE_ID;
  HTTPClient http;
  http.setConnectTimeout(1500);
  http.setTimeout(HTTP_TIMEOUT_MS);
  if (!http.begin(clientFor(url), url)) return;
  if (strlen(DEVICE_TOKEN) > 0) http.addHeader("X-Device-Token", DEVICE_TOKEN);
  int code = http.GET();
  if (code != HTTP_CODE_OK) {
    http.end();
    return;
  }
  String body = http.getString();
  http.end();
  JsonDocument doc;
  if (deserializeJson(doc, body)) return;
  bool hasCommand = doc["hasCommand"] | false;
  String commandId = doc["commandId"] | "";
  String ackStatus = doc["ackStatus"] | "";
  String action = doc["action"] | "";
  String otaOverride = doc["otaBaseUrl"] | "";
  if (!hasCommand || commandId.length() == 0 || ackStatus != "pending" || commandId == lastHandledDeviceCmdId) return;

  lastHandledDeviceCmdId = commandId;
  if (action == "open_setup_ap") {
    enterSafeState();
    remoteSetupApRequested = true;
    startSetupAP();
    sendDeviceCommandAck(
        commandId,
        "executed",
        "SoftAP SmartNFT-Setup aktif (192.168.4.1). Pompa aman OFF; sambungkan HP ke SmartNFT-Setup."
    );
    Serial.println("[SetupAP] Diaktifkan dari perintah remote aplikasi HP.");
  } else if (action == "check_ota") {
    executeOtaUpdate(otaOverride, commandId);
  }
}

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
  float h = NAN;
  float t = NAN;
  if (!readDht22Safe(h, t, true)) {
    delay(2200);  // DHT22 butuh jeda >= 2 detik antar pembacaan fisik
    readDht22Safe(h, t, true);
  }
  if (isnan(h) || isnan(t)) {
    Serial.printf("[ProjectHealth] GAGAL: DHT22 tidak valid (%s)\n", lastDhtErr);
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
  for (int i = 1; i <= 3; i++) {
    // Beri jeda agar ARP/TCP Wi-Fi stabil sesudah boot sebelum mengunduh manifest rollback.
    delay(i == 1 ? 1500 : 2500);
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
    Serial.printf("[SafeOTA] Percobaan rollback %d/3 gagal.\n", i);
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

void executeOtaUpdate(const String& overrideUrl, const String& commandId) {
  JsonDocument doc;
  String usedBase;
  if (!fetchManifestWithBase(doc, overrideUrl, usedBase)) {
    if (commandId.length() > 0) {
      sendDeviceCommandAck(commandId, "failed", String("Server/manifest OTA tidak terjangkau di ") + usedBase);
    }
    return;
  }

  FwInfo latest;
  if (!readFw(doc["latest"].as<JsonObjectConst>(), latest)) {
    Serial.println("[Manifest] Entri 'latest' tidak lengkap");
    if (commandId.length() > 0) sendDeviceCommandAck(commandId, "failed", "Manifest OTA ('latest') tidak lengkap.");
    return;
  }
  SemVer cur, next;
  if (!parseSemVer(FW_VERSION, cur) || !parseSemVer(latest.version, next)) {
    Serial.println("[Manifest] Format versi harus MAJOR.MINOR.PATCH");
    if (commandId.length() > 0) sendDeviceCommandAck(commandId, "failed", "Format versi di manifest harus X.Y.Z.");
    return;
  }
  Serial.printf("[Versi] Berjalan v%s | Server v%s\n", FW_VERSION, latest.version.c_str());

  if (latest.version == st.blacklisted) {
    Serial.println("[Versi] Versi server ada di blacklist (pernah gagal). Diabaikan.");
    if (commandId.length() > 0) sendDeviceCommandAck(commandId, "rejected", String("Versi v") + latest.version + " ada di blacklist rollback.");
    return;
  }
  if (compareSemVer(next, cur) <= 0) {
    Serial.println("[Versi] Tidak ada versi yang lebih baru.");
    if (commandId.length() > 0) sendDeviceCommandAck(commandId, "up_to_date", String("Firmware sudah versi terbaru (v") + FW_VERSION + ").");
    return;
  }
  if (overrideUrl.length() > 0 && overrideUrl != otaBaseUrl) {
    otaBaseUrl = overrideUrl;
    saveNetworkSettings(wifiSsid, wifiPassword, backendBaseUrl);
  }
  if (commandId.length() > 0) {
    sendDeviceCommandAck(commandId, "updating", String("Mengunduh & memasang firmware v") + latest.version + " ...");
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

void checkForUpdate() {
  executeOtaUpdate("", "");
}

// ================== Program Utama ==================
void setup() {
  // Safe state aktif-HIGH relay: LOW dikunci sebelum Wi-Fi/sensor/OTA.
  enterSafeState();
  Serial.begin(115200);
  delay(200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(PIN_SETUP_BUTTON, INPUT_PULLUP);
  Serial.printf("\n=== Smart NFT SafeOTA | %s | %s | v%s | reset=%d ===\n",
                GROUP_ID, BOARD_NAME, FW_VERSION, (int)esp_reset_reason());
  loadState(); beginBootCheck(); printState();
  initSensorsAndDisplay();
  currentSnapshot = SIMULATION_MODE ? buildSimulatedSnapshot() : readPhysicalSnapshot();
  connectWiFi();
  setupSecureClient();
  if (String(SERVER_BASE).startsWith("https://") || backendBaseUrl.startsWith("https://") || otaBaseUrl.startsWith("https://")) {
    syncClock();
  }
#if ENABLE_PUSH_OTA
  if (WiFi.status() == WL_CONNECTED) setupPushOTA();
#endif
  if (versionMismatch || (trialBoot && st.attempts > MAX_TRIAL_BOOTS)) {
    if (WiFi.status() == WL_CONNECTED) rollback(versionMismatch ? "versi biner tidak sama dengan versi di manifest" : "terlalu banyak crash/reboot saat masa percobaan", versionMismatch ? st.pending : FW_VERSION);
    pendingBootValidation = true;
  }
#if FAULT_MODE == 2
  if (trialBoot) { Serial.println("[FAULT] Injeksi: crash (tulis ke pointer null)"); delay(100); volatile int* p = nullptr; *p = 42; }
#endif
  if (trialBoot && WiFi.status() == WL_CONNECTED) {
    if (runHealthCheck()) confirmFirmware(); else rollback("health check gagal", FW_VERSION);
  } else if (trialBoot || versionMismatch) {
    pendingBootValidation = true;
    Serial.println("[SafeOTA] Validasi trial menunggu Wi-Fi tersambung.");
  }
  Serial.println("Perintah Serial: 'u' cek OTA | 's' status | 't' telemetri | 'p' poll pompa | 'w' setup/reset Wi-Fi");
  Serial.println("Tombol fisik BOOT (GPIO0) tahan 3 detik untuk membuka Wi-Fi SmartNFT-Setup kapan saja.");
  if (WiFi.status() == WL_CONNECTED) checkForUpdate();
  lastOtaCheckMs = millis(); lastSensorReadMs = millis(); lastTelemetryMs = millis(); lastPumpPollMs = millis(); lastDeviceCmdPollMs = millis();
}

void handleSetupButton(unsigned long now) {
  if (digitalRead(PIN_SETUP_BUTTON) == LOW) {
    if (!setupBtnPressed) {
      setupBtnPressed = true;
      setupBtnPressedMs = now;
      setupBtnTriggered = false;
    } else if (!setupBtnTriggered && now - setupBtnPressedMs >= SETUP_BUTTON_HOLD_MS) {
      setupBtnTriggered = true;
      enterSafeState();
      remoteSetupApRequested = true;
      startSetupAP();
      Serial.println("[SetupAP] Tombol BOOT ditahan 3 detik -> SmartNFT-Setup aktif.");
    }
  } else {
    setupBtnPressed = false;
    setupBtnTriggered = false;
  }
}

void loop() {
#if ENABLE_PUSH_OTA
  if (WiFi.status() == WL_CONNECTED) ArduinoOTA.handle();
#endif
  unsigned long now = millis();
  handleSetupButton(now);
  ensureWiFiConnectedNonBlocking();
  if (setupApActive) {
    dnsServer.processNextRequest();
    setupServer.handleClient();
    unsigned long apWindow = remoteSetupApRequested ? REMOTE_SETUP_AP_TIMEOUT_MS : SETUP_AP_TIMEOUT_MS;
    if (provisioningStatus == "success" &&
        WiFi.softAPgetStationNum() == 0 &&
        now - lastPortalActivityMs >= apWindow) {
      stopSetupAP();
      provisioningPending = false;
    }
  }
  handleBackendDiscoveryNonBlocking();
  updateFlowCalculation();
  if (pendingBootValidation && WiFi.status() == WL_CONNECTED) {
    pendingBootValidation = false;
    if (versionMismatch) rollback("versi biner tidak sama dengan versi di manifest", st.pending);
    if (trialBoot && st.attempts > MAX_TRIAL_BOOTS) rollback("terlalu banyak crash/reboot saat masa percobaan", FW_VERSION);
    if (trialBoot) { if (runHealthCheck()) confirmFirmware(); else rollback("health check gagal", FW_VERSION); }
  }
  if (now - lastSensorReadMs >= 1000UL) {
    lastSensorReadMs = now;
    currentSnapshot = SIMULATION_MODE ? buildSimulatedSnapshot() : readPhysicalSnapshot();
  }
  updateLcdNonBlocking();
  if (now - lastTelemetryMs >= TELEMETRY_INTERVAL_MS) { lastTelemetryMs = now; postTelemetryToBackend(); }
  if (now - lastPumpPollMs >= PUMP_POLL_INTERVAL_MS) { lastPumpPollMs = now; pollPumpCommandFromBackend(); }
  if (now - lastDeviceCmdPollMs >= DEVICE_CMD_POLL_INTERVAL_MS) { lastDeviceCmdPollMs = now; pollDeviceCommandFromBackend(); }
  if (now - lastOtaCheckMs >= CHECK_INTERVAL_MS) { lastOtaCheckMs = now; if (!actualPumpOn) checkForUpdate(); }
  if (Serial.available()) {
    char c = Serial.read();
    if (c == 'u') checkForUpdate();
    if (c == 's') printState();
    if (c == 't') postTelemetryToBackend();
    if (c == 'p') pollPumpCommandFromBackend();
    handleSerialSetupCommand(c);
  }
  if (now - lastBlinkMs >= BLINK_INTERVAL_MS) { lastBlinkMs = now; digitalWrite(LED_PIN, !digitalRead(LED_PIN)); }
}
