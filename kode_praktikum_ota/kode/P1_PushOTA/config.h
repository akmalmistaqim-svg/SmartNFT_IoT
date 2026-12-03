#pragma once
// ============================================================
//  KONFIGURASI KELOMPOK - isi sesuai lembar pembagian dari dosen
// ============================================================

// ID kelompok WAJIB unik (kel01..kel11). Dipakai sebagai hostname
// "iot-kel01" di jaringan. ID yang sama di dua board = mDNS bentrok.
#define GROUP_ID      "SMARTNFT1"

// Wi-Fi khusus lab (2.4 GHz, AP/Client Isolation dimatikan)
#define WIFI_SSID     "SRI-ALDI-ATAS"
#define WIFI_PASS     "08APRIL2026"

// Password OTA per kelompok. Jangan pakai password kelompok lain.
#define OTA_PASSWORD  "SANDISMARTNFT1"
