import '../models/sensor_data.dart';
import '../models/simulation_scenario.dart';

/// Paket data hasil sinkronisasi dengan backend API lokal.
class RemoteTelemetryBundle {
  final bool hasData;
  final HydroponicSnapshot snapshot;
  final List<HydroponicSnapshot> history;
  final PumpDeviceState pumpState;
  final DeviceStatus deviceStatus;

  const RemoteTelemetryBundle({
    required this.hasData,
    required this.snapshot,
    required this.history,
    required this.pumpState,
    this.deviceStatus = const DeviceStatus(
      deviceId: 'esp32-nft-01',
      isOnline: false,
    ),
  });
}

/// Hasil pengecekan koneksi backend.
class BackendConnectionResult {
  final bool success;
  final String message;

  const BackendConnectionResult({required this.success, required this.message});
}

/// Abstraksi sumber data hidroponik (PRD Bagian 11).
/// Memisahkan antarmuka agar sumber data simulasi lokal (`MockHydroponicDataSource`)
/// maupun backend REST API (`ApiHydroponicDataSource`) dapat saling menggantikan
/// tanpa mengubah struktur widget utama.
abstract class HydroponicDataSource {
  /// Menandakan apakah sumber data terhubung ke server/jaringan.
  bool get isRemote => false;

  /// Mendapatkan snapshot terbaru secara sinkron (cached/lokal).
  HydroponicSnapshot getCurrentSnapshot();

  /// Menghasilkan snapshot berikutnya untuk sumber data berbasis simulasi lokal.
  HydroponicSnapshot getNextSnapshot({
    required bool pumpOn,
    required SimulationScenario scenario,
    required int tick,
  });

  /// Mengambil snapshot terbaru + riwayat 20 titik + state pompa (untuk mode remote/API).
  Future<RemoteTelemetryBundle> fetchLatestBundle({int limit = 20}) async {
    final snap = getCurrentSnapshot();
    return RemoteTelemetryBundle(
      hasData: snap.hasData,
      snapshot: snap,
      history: [snap],
      pumpState: PumpDeviceState.idle(),
      deviceStatus: DeviceStatus.unknown(),
    );
  }

  /// Mengirim perintah pompa ON/OFF (untuk mode remote/API).
  Future<PumpDeviceState> sendPumpCommand({required bool pumpOn}) async {
    return PumpDeviceState(
      hasCommand: true,
      desiredPumpState: pumpOn ? 'ON' : 'OFF',
      desiredPumpOn: pumpOn,
      ackStatus: 'simulated_local',
      actualPumpOn: pumpOn,
    );
  }

  /// Menguji konektivitas ke sumber data.
  Future<BackendConnectionResult> checkConnection() async {
    return const BackendConnectionResult(
      success: true,
      message: 'Simulasi lokal aktif',
    );
  }

  /// Mengembalikan sumber data ke kondisi awal.
  void reset();
}
