/// Skenario demo untuk pengujian sensor, koneksi, dan kontrol pompa.
enum SimulationScenario {
  normal(
    id: 'normal',
    label: 'Normal',
    description: 'Semua sensor terbaca normal.',
    statusBadgeText: 'Normal',
  ),
  lowWater(
    id: 'low_water',
    label: 'Level air rendah',
    description: 'Nilai RAW air turun di bawah batas demo.',
    statusBadgeText: 'Air rendah',
  ),
  noFlow(
    id: 'no_flow',
    label: 'Pompa ON tanpa aliran',
    description: 'Pompa menyala tanpa pulsa aliran.',
    statusBadgeText: 'Tanpa aliran',
  ),
  flowPumpOff(
    id: 'flow_pump_off',
    label: 'Aliran 0 saat pompa OFF',
    description: 'Debit nol saat pompa mati adalah normal.',
    statusBadgeText: 'Pompa OFF',
  ),
  esp32Offline(
    id: 'esp32_offline',
    label: 'ESP32 offline',
    description: 'Perangkat demo tidak mengirim data.',
    statusBadgeText: 'ESP32 offline',
  ),
  dht22Disconnected(
    id: 'dht22_disconnected',
    label: 'DHT22 terputus',
    description: 'Suhu & kelembapan udara tidak terbaca.',
    statusBadgeText: 'DHT22 putus',
  ),
  ds18b20Disconnected(
    id: 'ds18b20_disconnected',
    label: 'DS18B20 terputus',
    description: 'Suhu air tidak terbaca.',
    statusBadgeText: 'DS18B20 putus',
  ),
  tdsDisconnected(
    id: 'tds_disconnected',
    label: 'TDS terputus',
    description: 'Sensor TDS tidak aktif atau lepas.',
    statusBadgeText: 'TDS putus',
  ),
  waterLevelDisconnected(
    id: 'water_level_disconnected',
    label: 'Level air terputus',
    description: 'Sensor level air tidak terbaca.',
    statusBadgeText: 'Level air putus',
  ),
  tdsRawZero(
    id: 'tds_raw_zero',
    label: 'TDS RAW 0',
    description: 'Nilai analog 0 tetap dianggap valid.',
    statusBadgeText: 'TDS 0',
  ),
  waterLevelRawZero(
    id: 'water_level_raw_zero',
    label: 'Level air RAW 0',
    description: 'Nilai analog 0 tetap dianggap valid.',
    statusBadgeText: 'Level air 0',
  ),
  ackTimeout(
    id: 'ack_timeout',
    label: 'Respons pompa timeout',
    description: 'Tidak ada balasan alat dalam 10 detik.',
    statusBadgeText: 'Timeout',
  ),
  sensorRecovery(
    id: 'sensor_recovery',
    label: 'Sensor pulih',
    description: 'Sensor kembali terbaca normal.',
    statusBadgeText: 'Memulih',
  );

  final String id;
  final String label;
  final String description;
  final String statusBadgeText;
  const SimulationScenario({
    required this.id,
    required this.label,
    required this.description,
    required this.statusBadgeText,
  });

  bool get isWarning => this == SimulationScenario.lowWater;
  bool get isDanger => switch (this) {
    SimulationScenario.noFlow ||
    SimulationScenario.esp32Offline ||
    SimulationScenario.dht22Disconnected ||
    SimulationScenario.ds18b20Disconnected ||
    SimulationScenario.tdsDisconnected ||
    SimulationScenario.waterLevelDisconnected ||
    SimulationScenario.ackTimeout => true,
    _ => false,
  };

  static SimulationScenario fromId(String id) =>
      SimulationScenario.values.firstWhere(
        (scenario) => scenario.id == id,
        orElse: () => SimulationScenario.normal,
      );
}
