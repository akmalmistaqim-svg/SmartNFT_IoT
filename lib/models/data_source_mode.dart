/// Mode sumber data aplikasi Smart NFT Hidroponik.
enum DataSourceMode {
  simulation(
    id: 'simulation',
    label: 'Mode Simulasi Offline',
    description: 'Data dibuat otomatis di perangkat (tanpa server / ESP32)',
  ),
  backendApi(
    id: 'backend_api',
    label: 'Mode Backend API / ESP32',
    description: 'Mengambil telemetri & mengirim kontrol pompa ke server REST API lokal',
  );

  final String id;
  final String label;
  final String description;

  const DataSourceMode({
    required this.id,
    required this.label,
    required this.description,
  });

  static DataSourceMode fromId(String id) {
    return DataSourceMode.values.firstWhere(
      (e) => e.id == id,
      orElse: () => DataSourceMode.simulation,
    );
  }
}
