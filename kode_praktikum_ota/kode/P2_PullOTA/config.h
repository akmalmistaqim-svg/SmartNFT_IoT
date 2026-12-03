#pragma once
// ============================================================
//  KONFIGURASI KELOMPOK - Pertemuan 2 (Pull OTA)
// ============================================================
#define GROUP_ID      "kel01"                 // unik per kelompok
#define WIFI_SSID     "SRI ALDI"
#define WIFI_PASS     "87654321"

// Alamat server OTA TANPA garis miring di akhir.
//  Langkah A (lab lokal) : "http://192.168.10.2:8000"
//  Langkah B (HTTPS)     : "https://<user>.github.io/<repo>"
#define SERVER_BASE   "http://192.168.1.16:8000"

// Jeda antar-pengecekan update (ms). 60 detik cukup untuk praktikum.
#define CHECK_INTERVAL_MS 60000UL
