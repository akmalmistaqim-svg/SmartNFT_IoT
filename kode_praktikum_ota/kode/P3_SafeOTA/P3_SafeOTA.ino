/*
 * Praktikum OTA - Pertemuan 3: Safe OTA (health gate + rollback tingkat aplikasi)
 * Board  : NodeMCU ESP8266 atau ESP32 DevKit (satu kode untuk keduanya)
 * Library: ArduinoJson versi 7.x
 */
#include "config.h"
#include "root_ca.h"

#if defined(ESP8266)
  #include <ESP8266WiFi.h>
  #include <ESP8266HTTPClient.h>
  #include <Updater.h>
  #define BOARD_NAME "esp8266"
#elif defined(ESP32)
  #include <WiFi.h>
  #include <HTTPClient.h>
  #include <Update.h>
  #define BOARD_NAME "esp32"
#else
  #error "Board tidak didukung. Pilih NodeMCU 1.0 (ESP8266) atau ESP32 Dev Module."
#endif
#include <WiFiClientSecure.h>
#include <ArduinoJson.h>
#include <EEPROM.h>
#include <Wire.h>
#include <time.h>

// ---- Versi firmware: NAIKKAN di setiap biner baru, harus sama dengan manifest ----
const char* FW_VERSION = "1.0.0";
const unsigned long BLINK_INTERVAL_MS = 1000;

// ---- Injeksi kesalahan untuk pengujian (KEMBALIKAN ke 0 setelah uji) ----
#define FAULT_MODE 0

const int LED_PIN = 2;

// ================== Tipe data ==================
struct SemVer {
  int major = 0, minor = 0, patch = 0;
};

struct FwInfo {
  String version;
  String url;
  String md5;
  size_t size = 0;
};

struct OtaState {
  uint32_t magic;
  char pending[16];
  uint8_t attempts;
  char blacklisted[16];
  char lastGood[16];
};

const uint32_t STATE_MAGIC = 0x4F544131;  // "OTA1"
OtaState st;
bool trialBoot = false;
bool versionMismatch = false;

WiFiClient plainClient;
WiFiClientSecure secureClient;

unsigned long lastCheck = 0;
unsigned long lastBlink = 0;

// ================== Penyimpanan status ==================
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
}

// ================== Utilitas ==================
bool parseSemVer(const String& s, SemVer& v) {
  return sscanf(s.c_str(), "%d.%d.%d", &v.major, &v.minor, &v.patch) == 3;
}

int compareSemVer(const SemVer& a, const SemVer& b) {
  if (a.major != b.major) return a.major - b.major;
  if (a.minor != b.minor) return a.minor - b.minor;
  return a.patch - b.patch;
}

void enterSafeState() {
  // TODO(proyek): matikan pompa/motor, kunci servo, dsb.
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
      ESP.restart();
    }
  }
  Serial.printf("\n[WiFi] Tersambung. IP: %s\n", WiFi.localIP().toString().c_str());
}

void syncClock() {
  configTime(7 * 3600, 0, "pool.ntp.org", "time.google.com");
  Serial.print("[NTP] Sinkronisasi jam");
  unsigned long t0 = millis();
  while (time(nullptr) < 1700000000 && millis() - t0 < 15000UL) {
    delay(300);
    Serial.print(".");
  }
  Serial.println(time(nullptr) >= 1700000000 ? " OK" : " GAGAL (HTTPS tetap lanjut)");
}

void setupSecureClient() {
  secureClient.setInsecure();
}

WiFiClient& clientFor(const String& url) {
  if (url.startsWith("https://")) return secureClient;
  return plainClient;
}

// ================== Manifest & instalasi ==================
bool fetchManifest(JsonDocument& doc) {
  // Langsung akses manifest di root repo GitHub tanpa folder GROUP_ID
  String url = String(SERVER_BASE) + "/manifest-" + BOARD_NAME + ".json";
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

// ================== Health gate & rollback ==================
bool projectHealthCheck() {
  return true;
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

// ================== Program utama ==================
void setup() {
  Serial.begin(115200);
  delay(200);
  pinMode(LED_PIN, OUTPUT);
  enterSafeState();
  Serial.printf("\n=== %s | %s | firmware v%s ===\n", GROUP_ID, BOARD_NAME, FW_VERSION);

  loadState();
  beginBootCheck();
  printState();

  connectWiFi();
  if (String(SERVER_BASE).startsWith("https://")) {
    syncClock();
    setupSecureClient();
  }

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

  Serial.println("Ketik 'u' cek update, 's' lihat status.");
  checkForUpdate();
  lastCheck = millis();
}

void loop() {
  if (millis() - lastCheck >= CHECK_INTERVAL_MS) {
    lastCheck = millis();
    checkForUpdate();
  }
  if (Serial.available()) {
    char c = Serial.read();
    if (c == 'u') checkForUpdate();
    if (c == 's') printState();e();
    if (c == 's') printState();
  }
  if (millis() - lastBlink >= BLINK_INTERVAL_MS) {
    lastBlink = millis();
    digitalWrite(LED_PIN, !digitalRead(LED_PIN));
  }
}