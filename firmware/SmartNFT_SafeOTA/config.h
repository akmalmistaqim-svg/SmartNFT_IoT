#pragma once
// ============================================================================
//  KONFIGURASI SMART NFT HYDROPONIC + SAFE OTA (ESP32)
//  Merujuk pada: kode_praktikum_ota/kode/P3_SafeOTA/config.h
//                Dokumentasi_Sistem_Smart_NFT_Hydroponic.md
// ============================================================================

// ---- 1. Identitas Kelompok & Perangkat ----
// GROUP_ID dipakai untuk URL manifest OTA: /<GROUP_ID>/manifest-esp32.json
// DEVICE_ID harus sama dengan deviceId pada backend/schemas.py (default: "esp32-nft-01")
#define GROUP_ID          "kel01"
#define DEVICE_ID         "esp32-nft-01"

// ---- 2. Jaringan Wi-Fi (WAJIB 2,4 GHz untuk ESP32) ----
#define WIFI_SSID ""
#define WIFI_PASS ""

// ---- 3. Server Backend Lokal (FastAPI port 8000) ----
// Gunakan IP LAN laptop dari perintah `ipconfig` (JANGAN localhost/127.0.0.1).
// Pastikan tanpa garis miring di akhir.
#define BACKEND_BASE ""
#define TELEMETRY_INTERVAL_MS   3000UL   // Interval kirim POST /api/telemetry
#define PUMP_POLL_INTERVAL_MS   2000UL   // Interval cek GET /api/pump/command
#define DEVICE_CMD_POLL_INTERVAL_MS 4000UL // Interval cek perintah remote (SoftAP / OTA)
#define WIFI_RETRY_INTERVAL_MS  10000UL  // Interval reconnect Wi-Fi non-blocking
#define HTTP_TIMEOUT_MS         3000     // Timeout request backend agar loop tetap responsif

// ---- 4. Server Pull OTA & Opsi Push OTA (Pertemuan 1–3) ----
// Langkah A (server OTA lokal di port berbeda dari backend, mis. 8080):
//   "http://192.168.1.16:8080"
// Langkah B (HTTPS GitHub Raw — Pull OTA jarak jauh tanpa backend laptop):
//   "https://raw.githubusercontent.com/akmalmistaqim-svg/esp32-safeota/main"
#define SERVER_BASE       "https://raw.githubusercontent.com/akmalmistaqim-svg/esp32-safeota/main"
#define CHECK_INTERVAL_MS 60000UL  // Interval cek manifest Pull OTA

// Push OTA opsional via ArduinoOTA di jaringan LAN (0 = nonaktif, 1 = aktif)
#define ENABLE_PUSH_OTA   0
#define OTA_PASSWORD ""

// ---- 5. Safe OTA Health Gate (Pertemuan 3) ----
#define MAX_TRIAL_BOOTS   3
#define MIN_FREE_HEAP     12000

// Alamat I2C LCD yang wajib merespons saat health check (0x27 jika LCD terpasang).
// Set ke 0x00 saat uji laptop-first via USB tanpa LCD/sensor fisik agar health check tidak gagal.
#define HEALTH_I2C_ADDR   0x00

// ---- 6. Mode Simulasi & Pengaktifan Hardware Tahap Laptop-First ----
// SIMULATION_MODE 1 = menghasilkan data sensor simulasi realistis ("isSimulated": true)
//                     dan TIDAK menggerakkan relay pompa fisik.
// SIMULATION_MODE 0 = membaca sensor fisik sesuai flag ENABLE_* di bawah.
#define SIMULATION_MODE 0

// Set 1 HANYA ketika modul relay + pompa DC + catu daya sudah dirangkai dengan aman.
#define ACTUATOR_CONNECTED 1

// Toggle modul sensor fisik (0 = nonaktif, 1 = aktif; butuh library masing-masing jika 1)
#define ENABLE_DHT22        1
#define ENABLE_DS18B20      1
#define ENABLE_LCD_I2C      1
#define ENABLE_TDS_SENSOR   1
#define ENABLE_WATER_LEVEL  1
#define ENABLE_FLOW_SENSOR  1

// ---- 7. Peta Pin ESP32 (Sesuai Dokumentasi Sistem) ----
#define PIN_RELAY_POMPA   26  // Output kontrol modul relay pompa
#define PIN_FLOW_SENSOR   32  // Input pulsa/interrupt YF-S201 (maks 3,3V!)
#define PIN_DHT22          4  // Data digital DHT22
#define PIN_DS18B20        5  // OneWire DS18B20 (pasang pull-up 4,7 kOhm ke 3V3)
// GPIO34 adalah ADC1 input-only, sehingga pembacaan water-level tetap tersedia saat Wi-Fi aktif.
#define PIN_WATER_LEVEL 34  // ADC1 input-only; aman saat Wi-Fi aktif
#define PIN_TDS           35  // Input analog TDS V1.0 (ADC1 input-only, maks 3,3V!)

#define I2C_SDA           21  // I2C SDA LCD 16x2
#define I2C_SCL           22  // I2C SCL LCD 16x2
#define LCD_I2C_ADDR      0x27

// ---- 8. Logika Trigger Relay ----
// Sesuaikan dengan jumper/karakteristik modul relay 5V optocoupler:
// 1 = Active LOW (LOW menyalakan relay, HIGH mematikan relay)
// 0 = Active HIGH (HIGH menyalakan relay, LOW mematikan relay)
#define RELAY_ACTIVE_LOW 0

#if RELAY_ACTIVE_LOW
  #define RELAY_ON  LOW
  #define RELAY_OFF HIGH
#else
  #define RELAY_ON  HIGH
  #define RELAY_OFF LOW
#endif

// ---- 9. Konstanta Sensor & Kalibrasi Awal ----
#define FLOW_CALC_INTERVAL_MS    1000UL   // Jendela hitung pulsa debit aliran
#define FLOW_PULSES_PER_LITER    450.0f   // Estimasi awal YF-S201 (perlu kalibrasi nyata)
#define WATER_LOW_RAW_THRESHOLD  1000     // Batas demo sementara sebelum kalibrasi fisik
#define TDS_VREF                 3.3f
#define ADC_RESOLUTION_MAX       4095.0f
#define SETUP_AP_SSID "SmartNFT-Setup"
#define SETUP_AP_PASSWORD "smartnftsetup"
#define SETUP_AP_TIMEOUT_MS 60000UL
#define REMOTE_SETUP_AP_TIMEOUT_MS 180000UL
#define WIFI_BOOT_CONNECT_TIMEOUT_MS 15000UL
#define WIFI_MAX_RETRIES_BEFORE_AP 3

// Tombol fisik BOOT (GPIO0) untuk masuk mode SmartNFT-Setup kapan saja (tekan tahan 3 detik)
#define PIN_SETUP_BUTTON 0
#define SETUP_BUTTON_HOLD_MS 3000UL

// Auto-discovery IP backend via UDP broadcast (port 42100) + fallback subnet scan port 8000
#define ENABLE_AUTO_DISCOVERY 1
#define DISCOVERY_UDP_PORT 42100
#define BACKEND_PORT 8000
#define FLOW_NO_PULSE_SUSPECT_MS 10000UL
#define SENSOR_INVALID_LIMIT 3
#ifndef DEVICE_TOKEN
#define DEVICE_TOKEN ""
#endif
