KODE PRAKTIKUM OTA - IoT Semester 3 (ESP8266 & ESP32)
=====================================================
P1_PushOTA/        Pertemuan 1 - Push OTA LAN (ArduinoOTA)
P2_PullOTA/        Pertemuan 2 - Pull OTA + manifest + MD5 + HTTPS
P3_SafeOTA/        Pertemuan 3 - Health gate + rollback tingkat aplikasi
tools/publish_fw.py  Menyalin .bin ke folder server dan membuat manifest
pengayaan_esp32_idf/ Tabel partisi 4 MB + sdkconfig untuk pengayaan ESP-IDF

Persiapan Arduino IDE 2.x
- Core: esp8266 by ESP8266 Community 3.1.x; esp32 by Espressif 3.x
- Library (Library Manager): ArduinoJson by Benoit Blanchon, versi 7.x
- NodeMCU: Board "NodeMCU 1.0 (ESP-12E Module)", Flash Size "4MB (FS:2MB OTA:~1019KB)"
- ESP32  : Board "ESP32 Dev Module", Partition Scheme "Default 4MB with spiffs"
           (JANGAN "Huge APP ... No OTA")

Isi config.h setiap sketch (GROUP_ID, Wi-Fi, password, SERVER_BASE) sesuai
lembar pembagian dari dosen sebelum meng-upload.

Status uji: semua sketch lolos pemeriksaan sintaks/tipe (g++ dengan stub API
ESP8266 & ESP32). Uji kompilasi dengan core asli dan uji di board dilakukan
oleh asisten sebelum praktikum (lihat checklist di Panduan Dosen).
