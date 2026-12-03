# Backend REST API Lokal — Smart NFT Hidroponik

Server REST API ringan berbasis **Python (FastAPI + Uvicorn + SQLite)** untuk integrasi tahap *laptop-first* antara **ESP32**, **penyimpanan SQLite lokal**, dan **aplikasi mobile Flutter**.

## 1. Struktur Folder

```text
backend/
├── main.py              # Entry point FastAPI + CORS + server 0.0.0.0:8000
├── schemas.py           # Validasi JSON request/response (kompatibel dengan sensor_data.dart)
├── database.py          # Lapisan penyimpanan SQLite (backend/data/smart_nft.db)
├── requirements.txt     # Dependensi minimal (fastapi, uvicorn, pydantic)
├── tests/
│   └── test_api.py      # Pengujian otomatis 5 endpoint
└── README_BACKEND.md    # Panduan instalasi & penggunaan
```

---

## 2. Prasyarat & Instalasi Dependensi

Pastikan **Python 3.10+** sudah terpasang di Windows:

```powershell
python --version
```

Masuk ke folder `backend/` lalu instal dependensi dari `requirements.txt`:

```powershell
cd "d:\IoT Smart NFT\backend"
python -m pip install -r requirements.txt
```

*(Opsional jika ingin memakai virtual environment:)*

```powershell
cd "d:\IoT Smart NFT\backend"
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

---

## 3. Cara Menjalankan Server

Jalankan perintah berikut dari dalam folder `backend/`:

```powershell
python main.py
```

Atau langsung melalui Uvicorn:

```powershell
uvicorn main:app --host 0.0.0.0 --port 8000
```

Server akan langsung aktif pada **`0.0.0.0:8000`** sehingga dapat diakses oleh perangkat lain di jaringan Wi-Fi/LAN yang sama (ESP32 dan HP Android).

> **Catatan Port Praktikum OTA:** Jika Anda menjalankan server Pull OTA (`python -m http.server`) secara bersamaan di laptop yang sama, gunakan port yang berbeda untuk server file OTA (misalnya `8080`) agar tidak bentrok dengan port backend `8000`, atau jalankan backend di port lain lewat variabel environment `$env:PORT="8001"`.

---

## 4. Cara Mengecek IP LAN Laptop (`ipconfig`) & Pengaturan Firewall

Agar ESP32 dan HP Android fisik bisa menghubungi backend di laptop, gunakan **IPv4 Address** laptop (bukan `localhost` / `127.0.0.1`):

1. Buka PowerShell atau Command Prompt di Windows, lalu jalankan:
   ```powershell
   ipconfig
   ```
2. Cari bagian **Wireless LAN adapter Wi-Fi** (atau adapter jaringan yang terhubung ke Wi-Fi 2,4 GHz yang sama dengan ESP32) dan catat nilai **IPv4 Address**, misalnya:
   ```text
   IPv4 Address. . . . . . . . . . . : 192.168.1.15
   ```
3. Gunakan Base URL sesuai perangkat yang mengakses:
   - **Browser di laptop / Swagger UI:** `http://localhost:8000/docs`
   - **ESP32 & HP Android fisik (Wi-Fi yang sama):** `http://192.168.1.15:8000` *(sesuaikan dengan hasil `ipconfig`)*
   - **Android Emulator di laptop:** `http://10.0.2.2:8000`

### Membuka Port `8000` di Windows Firewall (Jika ESP32/HP Timeout)

Jika browser di laptop bisa membuka `http://localhost:8000`, tetapi ESP32 atau HP gagal terhubung, pastikan Windows Defender Firewall mengizinkan trafik masuk port `8000` pada profil jaringan **Private**:

```powershell
New-NetFirewallRule -DisplayName "Smart NFT Backend 8000" -Direction Inbound -Protocol TCP -LocalPort 8000 -Action Allow -Profile Private
```

Pastikan juga jaringan Wi-Fi laptop diatur ke **Private network** (bukan Public) dan fitur *AP/Client Isolation* router dalam keadaan nonaktif.

---

## 5. Kontrak Endpoint API

| Method | Endpoint | Pengguna | Fungsi |
| :--- | :--- | :--- | :--- |
| `GET` | `/` | Browser / Cek | Verifikasi server aktif (`status: "ok"`) |
| `POST` | `/api/telemetry` | **ESP32** | Mengirim data pembacaan/simulasi sensor ke SQLite |
| `GET` | `/api/telemetry/latest` | **Flutter** | Mengambil 1 data terbaru, riwayat 20 titik grafik, & state pompa |
| `POST` | `/api/pump/command` | **Flutter** | Mengirim perintah pompa (`ON`/`OFF`) + menghasilkan `commandId` |
| `GET` | `/api/pump/command` | **ESP32** | Polling perintah pompa terbaru & status acknowledgement |
| `POST` | `/api/pump/ack` | **ESP32** | Melapor balik status eksekusi aktual (`command_received`, `hardware_not_connected`, atau status relay aktual) |

### Contoh Payload `POST /api/telemetry`

Nilai `systemStatus` kompatibel dengan enum `SystemStatus` di `lib/models/sensor_data.dart` (`normal`, `pumpOff`, `needCheck`, `flowError`). Jika pembacaan sensor gagal (misal DHT22 `NaN` atau DS18B20 `-127`), kirim `null` pada nilainya dan tandai di `sensorValidity`:

```json
{
  "airTemperatureC": 29.4,
  "humidityPercent": 68.0,
  "waterTemperatureC": 26.8,
  "tdsPpm": 652.0,
  "waterSensorRaw": 1623,
  "waterLevelStatus": "Cukup · simulasi",
  "flowLpm": 1.42,
  "pumpOn": true,
  "systemStatus": "normal",
  "isSimulated": true,
  "sensorValidity": {
    "dht22": true,
    "ds18b20": true,
    "tds": true,
    "waterLevel": true,
    "flow": true
  }
}
```

### Contoh Payload `POST /api/pump/command`

```json
{
  "desiredPumpState": "ON"
}
```

### Contoh Payload `POST /api/pump/ack`

```json
{
  "commandId": "cmd-20261203114000-a1b2c3",
  "ackStatus": "hardware_not_connected",
  "actualPumpOn": false,
  "actualRelayState": "SIMULATED_ONLY",
  "hardwareConnected": false,
  "note": "ESP32 mode simulasi, relay fisik belum terpasang"
}
```

---

## 6. Pengujian Cepat

Jalankan suite pengujian otomatis (jika `pytest` dan `httpx` tersedia):

```powershell
cd "d:\IoT Smart NFT\backend"
python -m pytest -v
```

Atau uji manual dari PowerShell setelah server berjalan:

```powershell
Invoke-RestMethod -Uri "http://localhost:8000/" -Method Get
```
