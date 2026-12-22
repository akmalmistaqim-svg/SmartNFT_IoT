# Backend REST API Lokal — Smart NFT Hidroponik

Backend lokal FastAPI + SQLite untuk menghubungkan firmware ESP32 SmartNFT_SafeOTA dengan aplikasi Flutter. API menyimpan nilai sensor RAW, status per sensor, status online perangkat, event perubahan sensor, dan alur command/ACK pompa.

## Menjalankan

~~~powershell
cd "D:\IoT Smart NFT\backend"
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements-dev.txt
python main.py
~~~

Server berjalan di 0.0.0.0:8000; dokumentasi interaktif ada di http://localhost:8000/docs. Untuk HP/ESP32, pakai IPv4 laptop dari ipconfig atau fitur auto-discovery LAN (UDP port 42100 yang disiarkan otomatis tiap 3 detik saat server berjalan; set DISABLE_UDP_DISCOVERY=1 jika ingin menonaktifkan). Android Emulator memakai http://10.0.2.2:8000.

SQLite dibuat otomatis di backend/data/smart_nft.db. Salin .env.example ke .env jika ingin mengaktifkan token. API_DEVICE_TOKEN melindungi kiriman telemetry, polling command, dan ACK ESP32 melalui header X-Device-Token. API_CONTROL_KEY melindungi pengiriman command dari Flutter melalui X-API-Key. Jika variabel kosong, mode pengembangan lokal tidak meminta header. Jangan commit .env.

## Kontrak API

| Method | Path | Pemanggil | Header opsional jika token diaktifkan | Fungsi |
|---|---|---|---|---|
| GET | / | Flutter/browser | — | Health check |
| POST | /api/telemetry | ESP32 | X-Device-Token | Simpan telemetry dan update health sensor |
| GET | /api/telemetry/latest?limit=20&deviceId=esp32-nft-01 | Flutter | — | Snapshot terbaru, histori, status perangkat, dan command pompa |
| GET | /api/device/status?deviceId=esp32-nft-01 | Flutter | — | Status online, sensor, dan notifikasi |
| POST | /api/pump/command | Flutter | X-API-Key | Buat command ON/OFF; status awal pending |
| GET | /api/pump/command?deviceId=esp32-nft-01 | ESP32 | X-Device-Token | Ambil command aktif/terbaru |
| POST | /api/pump/ack | ESP32 | X-Device-Token | Simpan hasil aktual dari ESP32 |
| POST | /api/device/command | Flutter | X-API-Key | Kirim perintah jarak jauh (`open_setup_ap` / `check_ota`) |
| GET | /api/device/command?deviceId=esp32-nft-01 | ESP32 | X-Device-Token | Poll perintah remote terbaru oleh ESP32 |
| GET | /api/device/command/latest?deviceId=esp32-nft-01 | Flutter | — | Cek status/ACK perintah remote terakhir |
| POST | /api/device/command/ack | ESP32 | X-Device-Token | Kirim ACK eksekusi `open_setup_ap` / `check_ota` |
| GET | /ota/{group_id}/{filename} | ESP32 | — | Sajikan `manifest-*.json` (rewrite URL host aktif) dan file `.bin` dari `backend/ota/` |

Status device berubah offline setelah telemetry melewati ESP32_OFFLINE_SECONDS (default 15 detik). Perubahan status sensor menjadi event yang dideduplikasi; pulihnya sensor juga dicatat. ACK command kedaluwarsa setelah PUMP_ACK_TIMEOUT_SECONDS (default 10 detik); ACK terlambat ditolak dan tidak boleh mengubah state aktual.

### Telemetry — POST /api/telemetry

Kirim tdsRaw, tdsVoltage, dan waterSensorRaw sebagai bacaan aktual ADC. tdsPpm boleh null dan tidak dikalibrasi oleh firmware tahap ini. Status health sensor menggunakan normal, suspected_disconnected, disconnected, recovering, atau disabled. ADC bernilai 0 dapat valid; gunakan sensorValidity/sensorStatuses, jangan menyimpulkan putus dari nilai nol.

~~~json
{
  "deviceId": "esp32-nft-01",
  "airTemperatureC": 29.4,
  "humidityPercent": 68.0,
  "waterTemperatureC": 26.8,
  "tdsPpm": null,
  "tdsRaw": 1810,
  "tdsVoltage": 1.459,
  "waterSensorRaw": 1623,
  "waterLevelStatus": "RAW · belum dikalibrasi",
  "flowLpm": 1.42,
  "pumpOn": true,
  "systemStatus": "normal",
  "isSimulated": true,
  "sensorValidity": {
    "dht22": true, "ds18b20": true, "tds": true,
    "waterLevel": true, "flow": true
  },
  "sensorStatuses": {
    "dht22": "normal", "ds18b20": "normal", "tds": "normal",
    "waterLevel": "normal", "flow": "normal"
  }
}
~~~

Respons 200 berisi status, id, timestamp, data, dan deviceStatus.

### Snapshot dan health

GET /api/telemetry/latest menerima limit 1–200 dan deviceId. Respons memuat latest (atau null), history, pumpState, dan deviceStatus; untuk database kosong, status bernilai empty dan hasData bernilai false. Health response memuat isOnline, lastSeen, ageSeconds, offlineAfterSeconds, sensorStatuses, dan notifications.

### Command dan ACK pompa

POST /api/pump/command:

~~~json
{"desiredPumpState": "ON", "deviceId": "esp32-nft-01", "requestedBy": "mobile"}
~~~

desiredPumpState hanya ON/OFF. Respons memberi commandId, desiredPumpState, ackStatus pending, serta state aktual terakhir. UI tidak menganggap pompa sudah berubah sebelum ACK berisi nilai aktual.

POST /api/pump/ack:

~~~json
{
  "commandId": "cmd-20261207114000-a1b2c3",
  "deviceId": "esp32-nft-01",
  "ackStatus": "hardware_not_connected",
  "actualPumpOn": false,
  "actualRelayState": "RELAY_OFF",
  "hardwareConnected": false,
  "note": "Mode simulasi; relay fisik belum terpasang"
}
~~~

## Pengujian

~~~powershell
cd "D:\IoT Smart NFT\backend"
python -m pytest -q
~~~
