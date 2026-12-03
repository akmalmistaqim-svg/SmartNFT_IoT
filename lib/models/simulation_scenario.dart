/// Skenario simulasi untuk demonstrasi dan pengujian sistem.
enum SimulationScenario {
  normal(
    id: 'normal',
    label: 'Normal',
    description: 'Sirkulasi lancar, air tandon cukup',
    statusBadgeText: 'Normal',
  ),
  lowWater(
    id: 'low_water',
    label: 'Air Tandon Rendah',
    description: 'Simulasi air tandon turun (RAW < 1000)',
    statusBadgeText: 'Perlu diperiksa',
  ),
  noFlow(
    id: 'no_flow',
    label: 'Aliran Tidak Terdeteksi',
    description: 'Pompa ON tetapi debit 0 L/min',
    statusBadgeText: 'Aliran tidak terdeteksi',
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

  static SimulationScenario fromId(String id) {
    return SimulationScenario.values.firstWhere(
      (e) => e.id == id,
      orElse: () => SimulationScenario.normal,
    );
  }
}

