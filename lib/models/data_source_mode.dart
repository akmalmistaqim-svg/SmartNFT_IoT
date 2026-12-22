/// Mode sumber data aplikasi Smart NFT Hidroponik.
enum DataSourceMode {
  simulation(
    id: 'simulation',
    label: 'Simulasi',
    description: 'Data contoh offline di HP',
  ),
  backendApi(
    id: 'backend_api',
    label: 'Perangkat (Wi-Fi)',
    description: 'Terhubung ke server & ESP32',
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
