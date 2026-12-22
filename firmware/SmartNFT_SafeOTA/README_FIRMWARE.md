# Firmware ESP32 — SmartNFT_SafeOTA

Sketch integrasi untuk monitoring Smart NFT, konfigurasi Wi-Fi melalui SoftAP + NVS, telemetry, deteksi status sensor, kontrol pompa dengan ACK, LCD lokal empat halaman, dan Safe OTA. Firmware memakai simulator secara default agar dapat diuji lewat laptop tanpa menggerakkan relay.

## Berkas dan konfigurasi

- SmartNFT_SafeOTA.ino — loop perangkat, SoftAP, pembacaan sensor, backend, pompa, LCD, dan Safe OTA.
- config.h — pin dan flag default.
- config_local.example.h — contoh override token; salin menjadi config_local.h hanya jika memakai autentikasi. File lokal diabaikan Git.
- root_ca.h — trust root untuk Pull OTA HTTPS.

Pilih ESP32 Dev Module, core ESP32 Espressif 3.x, dan partisi yang mendukung dua slot OTA (misalnya Default 4MB with spiffs). ArduinoJson 7.x diperlukan. Library DHT, OneWire/DallasTemperature, dan LiquidCrystal_I2C dibutuhkan bila sensor/LCD fisik diaktifkan.

## Pin utama

| Komponen | GPIO | Catatan |
|---|---:|---|
| Relay pompa | 26 | RELAY_ACTIVE_LOW 0: HIGH = ON, LOW = OFF |
| Flow YF-S201 | 32 | Pulsa interrupt; sinyal maksimum 3,3 V |
| DHT22 | 4 | Data digital |
| DS18B20 | 5 | OneWire, pull-up 4,7 kΩ ke 3V3 |
| Water Level | 34 | ADC1 input-only; nilai dilaporkan RAW |
| TDS | 35 | ADC1 input-only; tegangan AO maksimum 3,3 V |
| LCD I2C SDA/SCL | 21 / 22 | Alamat 0x27 |
| Tombol BOOT (Setup) | 0 | Tahan 3 detik untuk membuka Wi-Fi `SmartNFT-Setup` kapan saja |

GPIO34 dipilih agar pembacaan analog water-level tetap dapat digunakan saat Wi-Fi aktif. Jangan menghubungkan keluaran analog di atas 3,3 V ke pin ESP32.

## Mode laptop-first dan aktivasi hardware

Nilai awal di config.h adalah SIMULATION_MODE 1, ACTUATOR_CONNECTED 0, seluruh ENABLE_* 0, RELAY_ACTIVE_LOW 0, dan Push OTA nonaktif. Artinya relay fisik tidak dijalankan; sensor/LCD juga belum dibaca sampai flag dan wiring terkait diaktifkan. Ubah flag hanya setelah komponen dan catu dayanya siap. FLOW_PULSES_PER_LITER masih nilai awal dan harus dikalibrasi pada instalasi nyata.

Safe OTA tetap memakai Pull OTA dan health gate/rollback yang sudah ada. Saat boot, pemasangan OTA, dan rollback, firmware masuk ke safe state relay OFF. Push OTA ArduinoOTA opsional dan tetap nonaktif.

## Setup Wi-Fi dengan SoftAP

Saat SSID belum tersimpan atau koneksi Wi-Fi gagal, ESP32 membuka:

- SSID: SmartNFT-Setup
- Password: smartnftsetup
- IP: 192.168.4.1
- Halaman setup: http://192.168.4.1/

1. Hubungkan HP/laptop ke SSID tersebut; tetap gunakan jaringan walau OS mengatakan “tanpa internet”.
2. Buka halaman setup, masukkan SSID/password Wi-Fi 2,4 GHz dan URL backend LAN, misalnya http://192.168.1.15:8000.
3. ESP32 menyimpan SSID, password, dan backend di namespace NVS smartnft, lalu mencoba koneksi. Pantau GET /api/config/status.
4. Setelah Wi-Fi berstatus connected, app atau halaman setup dapat meminta `POST /api/config/finish` (mendukung `{"allowDeferredConnect":true}` untuk alur Hotspot HP agar AP langsung ditutup sebelum HP mengaktifkan Hotspot kembali). AP juga otomatis ditutup 60 detik setelah koneksi sukses.
5. Jika IP backend berubah karena DHCP Hotspot HP, ESP32 mendengarkan beacon UDP port 42100 (plus pemindaian fallback port 8000 pada subnet `/24`) dan memperbarui `backendBaseUrl` ke NVS secara otomatis.
6. Untuk reset/membuka ulang `SmartNFT-Setup`, gunakan tombol **Buka SmartNFT-Setup Tanpa Tekan Tombol** di aplikasi HP (melalui backend `POST /api/device/command`), kirim `POST /api/config/reset`, tekan `w` pada Serial Monitor 115200 baud, atau tahan tombol fisik BOOT (GPIO0) selama 3 detik.
7. Untuk cek/pasang Pull OTA tanpa buka panel box, gunakan tombol **Cek & Pasang Update OTA** di aplikasi HP; secara default jika `SERVER_BASE` bukan `https://...`, firmware otomatis memakai `<backendBaseUrl>/ota` dari `backend/ota/`.

Endpoint lokal: `GET /api/config/status`, `GET /api/config/scan`, `POST /api/config`, `POST /api/config/finish`, dan `POST /api/config/reset`. Payload konfigurasi berbentuk `{"ssid":"...","password":"...","backendBaseUrl":"http://IP-LAPTOP:8000"}` (`backendBaseUrl` opsional saat `ENABLE_AUTO_DISCOVERY 1`). Password Wi-Fi disimpan di NVS ESP32, dikirim hanya saat konfigurasi, dan tidak dicetak ke Serial.

## LCD lokal

Jika LCD I2C diaktifkan, empat halaman berputar lokal setiap 2,5 detik tanpa bergantung koneksi backend:

1. Suhu dan kelembapan DHT22.
2. Suhu air DS18B20 dan status pompa.
3. TDS RAW ADC dan tegangan.
4. Water Level RAW dan flow.

## Sensor dan kontrol pompa

Sensor digital menandai bacaan invalid setelah tiga pembacaan gagal, kemudian mengeluarkan status disconnected; setelah bacaan pulih status dapat menjadi recovering sebelum normal. TDS/Water Level mengirim ADC RAW + status validitas; angka nol tidak otomatis berarti sensor putus. Flow 0 saat pompa OFF adalah normal. Jika pompa ON tanpa pulsa, flow memberi peringatan suspected_disconnected setelah 10 detik dan tetap pada status peringatan itu sampai ada pulsa/validasi lain; ketiadaan pulsa saja tidak membuktikan kabel sensor putus.

Backend membuat command pompa berstatus pending; firmware mengambilnya, menentukan kondisi hardware/relay, lalu mengirim ACK aktual. UI mempertahankan status ON/OFF terakhir sampai nilai aktual diterima atau ACK timeout.

## Pemeriksaan lokal

Jalankan backend dan suite Flutter dari root project sesuai README backend/root Flutter. Firmware harus diverifikasi compile dan diuji dengan ESP32 fisik melalui Arduino IDE/CLI sebelum mengaktifkan SIMULATION_MODE 0 atau ACTUATOR_CONNECTED 1.
