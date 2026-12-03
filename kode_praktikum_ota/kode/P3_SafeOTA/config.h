#pragma once
// ============================================================
//  KONFIGURASI KELOMPOK - Pertemuan 3 (Safe OTA + Rollback)
// ============================================================
#define GROUP_ID      "kel01"                 // unik per kelompok
#define WIFI_SSID     "SRI ALDI"
#define WIFI_PASS     "87654321"
#define SERVER_BASE   "https://raw.githubusercontent.com/akmalmistaqim-svg/esp32-safeota/main"
#define CHECK_INTERVAL_MS 60000UL

// ---- Health gate ----
// Berapa kali firmware baru boleh crash/reboot sebelum dianggap gagal.
#define MAX_TRIAL_BOOTS   3
// Sisa heap minimum (byte) agar dianggap sehat.
#define MIN_FREE_HEAP     12000
// Alamat I2C sensor proyek yang wajib merespons (0 = tidak diperiksa).
// Contoh: 0x27 LCD I2C, 0x68 RTC DS3231/MPU6050, 0x76 BME280.
#define HEALTH_I2C_ADDR   0x00

#if defined(ESP8266)
  #define I2C_SDA 4   // D2
  #define I2C_SCL 5   // D1
#else
  #define I2C_SDA 21
  #define I2C_SCL 22
#endif