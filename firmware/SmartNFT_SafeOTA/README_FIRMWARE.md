# Firmware ESP32 — SmartNFT_SafeOTA

Sketch terpadu yang menggabungkan sistem pemantauan & kontrol pompa **Smart NFT Hidroponik** dengan mekanisme **Safe OTA (Pertemuan 3)** dari `kode_praktikum_ota/kode/P3_SafeOTA/`.

---

## 1. Struktur File

```text
firmware/SmartNFT_SafeOTA/
├── SmartNFT_SafeOTA.ino   # Kode utama ESP32 (Safe OTA + telemetri + kontrol pompa)
├── config.h               # Konfigurasi Wi-Fi, IP backend, pinout, relay, dan mode simulasi
├── root_ca.h              # Sertifikat Root CA untuk Pull OTA HTTPS (Langkah B)
└── README_FIRMWARE.md     # Panduan kompilasi, konfigurasi, dan uji bertahap
```

---

## 2. Pengaturan Wajib Arduino IDE 2.x

Merujuk `kode_praktikum_ota/kode/README.txt`:
- **Board:** `ESP32 Dev Module` (core `esp32 by Espressif 3.x`)
- **Partition Scheme:** **`Default 4MB with spiffs`** *(JANGAN memilih `Huge APP (No OTA)` karena menghilangkan partisi OTA kedua)*
- **Library Wajib (Library Manager):**
  - `ArduinoJson` oleh Benoit Blanchon **versi 7.x**
- **Library Opsional (hanya diperlukan bila mengaktifkan `ENABLE_* 1` pada `config.h`):**
  - `DHT sensor library` (jika `ENABLE_DHT22 1`)
  - `OneWire` + `DallasTemperature` (jika `ENABLE_DS18B20 1`)
  - `LiquidCrystal_I2C` (jika `ENABLE_LCD_I2C 1`)

---

## 3. Peta Pin ESP32 & Catatan Hardware Penting

| Komponen | Pin | Catatan |
| :--- | :--- | :--- |
| Relay Pompa | `GPIO26` | Output aman saat boot/OTA/rollback (`RELAY_OFF`) via `RELAY_ACTIVE_LOW` |
| Flow Sensor YF-S201 | `GPIO32` | Interrupt non-blocking (`IRAM_ATTR`), pastikan level sinyal maks 3,3V |
| DHT22 | `GPIO4` | Data digital |
| DS18B20 | `GPIO5` | OneWire + resistor pull-up 4,7 kΩ ke `3V3` |
| Water Level Sensor | `GPIO27` | Analog RAW; **lihat catatan konflik ADC2 di bawah** |
| TDS V1.0 | `GPIO35` | Analog input-only (`ADC1`), pastikan AO $\le 3,3\text{V}$ |
| LCD 16×2 I2C | `GPIO21` / `GPIO22` | SDA `21`, SCL `22`, alamat `0x27` |

> **Peringatan Penting GPIO27 (ADC2 vs Wi-Fi ESP32):**  
> `GPIO27` pada ESP32 terletak pada kanal **ADC2 (`ADC2_CH7`)**. Secara desain chip ESP32, pembacaan `analogRead(27)` dapat gagal atau menghasilkan nilai `0` ketika modul Wi-Fi sedang aktif. Pin tetap dipertahankan `27` sesuai dokumentasi proyek; pada tahap perakitan sensor analog fisik bersama Wi-Fi nanti, disarankan memindahkan kabel AO Water Level ke pin **ADC1** bebas (misalnya `GPIO33` atau `GPIO34`) setelah konfirmasi perubahan wiring.

---

## 4. Langkah Uji Tahap Laptop-First (USB Tanpa Relay/Pompa)

1. Jalankan backend lokal terlebih dahulu (`python backend/main.py`) dan catat IPv4 Wi-Fi laptop dari `ipconfig`.
2. Buka `firmware/SmartNFT_SafeOTA/config.h` dan sesuaikan:
   - `WIFI_SSID` & `WIFI_PASS` (Wi-Fi 2,4 GHz yang sama dengan laptop).
   - `BACKEND_BASE` dengan IP LAN laptop, misalnya `"http://192.168.1.15:8000"`.
   - `SERVER_BASE` untuk Pull OTA, misalnya `"http://192.168.1.15:8080"` *(gunakan port selain `8000` jika dijalankan bersamaan di laptop yang sama)*.
   - Biarkan `SIMULATION_MODE 1`, `ACTUATOR_CONNECTED 0`, dan `HEALTH_I2C_ADDR 0x00`.
3. Upload sketch melalui USB ke ESP32 dan buka **Serial Monitor** (`115200 baud`).
4. Verifikasi di Serial Monitor:
   - ESP32 terhubung ke Wi-Fi dan menampilkan IP ESP32.
   - Setiap 3 detik muncul `[Telemetry] OK (200) sim=1 ...`.
   - Kirim perintah pompa lewat Swagger `http://localhost:8000/docs` (`POST /api/pump/command` dengan `{"desiredPumpState": "ON"}`).
   - Dalam $\le 2$ detik di Serial Monitor akan muncul `[PumpACK] commandId=... -> hardware_not_connected (pumpOn=0, hw=0)` dan `GPIO26` tetap pada kondisi `RELAY_OFF`.

---

## 5. Pengujian Safe OTA

1. Naikkan `FW_VERSION` (misalnya `"1.0.1"`), pilih **Sketch → Export Compiled Binary**, dan terbitkan file `.ino.bin` menggunakan `kode_praktikum_ota/kode/tools/publish_fw.py` ke folder server OTA lokal (`python -m http.server 8080 --directory server_root`).
2. Ketik `u` di Serial Monitor untuk memicu cek manifest seketika (atau tunggu `CHECK_INTERVAL_MS`).
3. Uji skenario modul praktikum:
   - Pastikan saat OTA mulai (`installFirmware`), `enterSafeState()` mengunci `GPIO26` ke `RELAY_OFF`.
   - Uji `FAULT_MODE 1` (simulasi health check gagal) dan `FAULT_MODE 2` (simulasi crash boot $> 3$ kali) untuk memverifikasi blacklist di EEPROM dan rollback otomatis ke versi `stable`.
4. Untuk HTTPS (Langkah B), tempel sertifikat Root CA asli pada `root_ca.h` dan ganti `SERVER_BASE` ke URL `https://...` (tanpa `setInsecure()`).
