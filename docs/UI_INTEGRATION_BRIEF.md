# Smart NFT Hidroponik — Brief Visual untuk AI Handoff

Dokumen ini menjelaskan tampilan Flutter proyek Smart NFT Hidroponik agar AI/pengembang berikutnya dapat melanjutkan UI tanpa menebak struktur, gaya, atau perilaku. Proyek ini terpisah dari AI Assessment.

Gambar ringkas empat tab: [ui-overview.svg](ui-overview.svg).

## Arah visual

- Aplikasi mobile berbahasa Indonesia untuk pemantauan hidroponik NFT.
- Gaya bersih dan terasa seperti dashboard perangkat kebun rumahan.
- Latar hijau pucat #F5F8F5, kartu putih, garis batas #E1E9E2.
- Hijau utama #247A4B, hijau gelap #174D32; aksen air #1D6672.
- Kuning menandai perhatian; merah menandai gangguan. Warna status selalu disertai teks.
- Kartu membulat sekitar 16 px, jarak antarkartu lega, label sensor ringkas.
- Bedakan SIMULASI dan BACKEND; jangan tampilkan angka demo seolah bacaan alat fisik.

## Peta navigasi

~~~text
┌──────────────────────────────────────────────┐
│ Smart NFT Hidroponik              [DEMO/API] │
│                                              │
│             Konten tab aktif                 │
│                                              │
├──────────────────────────────────────────────┤
│ Beranda   Monitoring   Riwayat   Pengaturan  │
└──────────────────────────────────────────────┘
~~~

Empat tab bawah harus tetap ada: Beranda, Monitoring, Riwayat, Pengaturan.

## Sketsa layar

### 1. Beranda

~~~text
┌ Smart NFT Hidroponik · status sumber data ┐
│ MODE DEMO · DATA SIMULASI / MODE BACKEND  │
│ Selamat datang                 diperbarui │
│ [Status sistem: Normal / Perlu diperiksa] │
│                                           │
│ ┌──────────── KONTROL POMPA ────────────┐ │
│ │ Pompa ON       [ACK / SIMULASI]       │ │
│ │ Debit 1,42 L/min   Aliran Terdeteksi  │ │
│ │ [Matikan Pompa (Simulasi/Kirim OFF)]  │ │
│ └───────────────────────────────────────┘ │
│ [Suhu udara] [Kelembapan]                 │
│ [Suhu air]   [TDS RAW ADC + volt]         │
│ [Water RAW GPIO34] [Flow L/min]            │
│ [Grafik mini flow]                         │
│ [3 aktivitas terbaru]                      │
└────────────────────────────────────────────┘
~~~

Bagian paling atas memberi konteks sumber data. Kartu status menampilkan error flow atau offline ESP32. Kontrol pompa menunjukkan state aktual terkonfirmasi, bukan target perintah. Selama ACK pending, tombol terkunci; timeout 10 detik tidak boleh mengubah status pompa. Nilai water level adalah ADC RAW tanpa persen/kategori terkalibrasi.

### 2. Monitoring

~~~text
┌ Monitoring Sensor ─────────────────────────┐
│ [Perangkat online/offline + waktu terakhir]│
│ [Banner sensor terputus / recovering]      │
│ ┌ Suhu udara ┐ ┌ Kelembapan ┐              │
│ ┌ Suhu air   ┐ ┌ TDS RAW   ┐              │
│ ┌ Water RAW GPIO34 ┐ ┌ Flow ┐              │
│ [Grafik sensor] [pilih parameter/periode]  │
└────────────────────────────────────────────┘
~~~

Setiap kartu sensor memiliki chip statusnya sendiri (normal, recovering, disconnected, disabled). Offline perangkat dibedakan dari sensor yang rusak. Flow 0 tetap terlihat sebagai angka ketika sensor flow mengirim pembacaan valid; status peringatannya berada di chip/banner.

### 3. Riwayat

~~~text
┌ Riwayat Aktivitas ─────────────────────────┐
│ Sumber: Backend / Catatan SIMULASI lokal   │
│ [Semua] [Sensor] [Pompa] [Peringatan]     │
│ ● Sensor pulih · waktu · nilai/status      │
│ ● Perintah pompa · menunggu ACK / hasil    │
│ ● ESP32 offline · simulasi/backend         │
│                           [Hapus riwayat]   │
└────────────────────────────────────────────┘
~~~

Item menjelaskan sumber dan status dengan waktu yang dapat dibaca. Event sensor tidak diduplikasi berulang pada setiap polling.

### 4. Pengaturan

~~~text
┌ Pengaturan ────────────────────────────────┐
│ SUMBER DATA & KONEKSI                      │
│ [Mode Simulasi Offline] [Mode Backend API] │
│ URL backend [http://IP-LAPTOP:8000] [Cek]  │
│ API Control Key [opsional, sesi ini]       │
│ PROVISIONING ESP32                         │
│ SSID [SmartNFT-Setup] · password AP        │
│ Wi-Fi rumah [••••] · URL backend           │
│ [Kirim ke ESP32] [Cek status] [Selesai]    │
│ MODE SIMULASI · interval 3/5/10 dtk        │
│ SKENARIO DEMO SENSOR                   │
│ [Reset Simulasi] [Hapus Riwayat]           │
└────────────────────────────────────────────┘
~~~

API key kontrol hanya berada di memori sesi aplikasi. Password Wi-Fi dikirim langsung ke ESP32 saat provisioning dan tidak disimpan di SharedPreferences. UI perlu meminta pengguna menyambung ke SoftAP sebelum cek/kirim konfigurasi.

## Data dan label yang wajib konsisten

- TDS: tampilkan RAW ADC dan tegangan; PPM nullable/legacy, jangan mengarang kalibrasi.
- Water Level: tampilkan RAW dan GPIO34; jangan ubah ke persen atau label “cukup/rendah” untuk hardware. Label rendah hanya boleh muncul pada skenario demo yang diberi label.
- Offline: ESP32 offline adalah keadaan perangkat; jangan menyamakan dengan semua sensor putus.
- ADC 0: angka valid bila validity/status sensor normal.
- Pump: actual ON/OFF mengikuti ACK/telemetry; target command tampil sebagai status proses tersendiri.
- Flow 0: normal ketika pompa OFF; peringatan ketika pompa ON dan tak ada pulsa.
- Semua data simulasi diberi badge/banner SIMULASI yang terlihat.

## Batas fitur yang dipertahankan

Empat tab tetap dipakai. Jangan menambahkan login, sensor pH, buzzer, LED, atau mode pompa otomatis. Hardware control baru boleh diklaim aktif setelah ESP32 memberi ACK aktual.
