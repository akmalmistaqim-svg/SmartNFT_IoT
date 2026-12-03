import 'dart:math' as math;
import '../models/sensor_data.dart';
import '../models/simulation_scenario.dart';
import 'hydroponic_data_source.dart';

/// Implementasi simulator lokal untuk Smart NFT Hidroponik (MockHydroponicDataSource).
/// Menghasilkan pergerakan data halus berbasis fungsi sinus ganda agar terlihat realistis
/// seperti sensor fisik, tanpa perubahan melonjak yang drastis.
class MockHydroponicDataSource extends HydroponicDataSource {
  late HydroponicSnapshot _current;
  final math.Random _random = math.Random();

  MockHydroponicDataSource() {
    reset();
  }

  @override
  void reset() {
    _current = HydroponicSnapshot.initial();
  }

  @override
  HydroponicSnapshot getCurrentSnapshot() => _current;

  @override
  HydroponicSnapshot getNextSnapshot({
    required bool pumpOn,
    required SimulationScenario scenario,
    required int tick,
  }) {
    // 1. Suhu udara (DHT22): 27 - 34 °C (1 desimal)
    final double airT = 29.5 +
        1.6 * (0.6 * math.sin(tick * 0.17 + 0.3) + 0.4 * math.sin(tick * 0.53 + 0.6)) +
        (_random.nextDouble() - 0.5) * 0.1;
    final double clampedAirT = (airT.clamp(27.0, 34.0) * 10).round() / 10.0;

    // 2. Kelembapan udara (DHT22): 50 - 85 % (angka bulat)
    final double hum = 68.0 +
        7.0 * (0.6 * math.sin(tick * 0.17 + 1.7) + 0.4 * math.sin(tick * 0.53 + 3.4)) +
        (_random.nextDouble() - 0.5) * 0.4;
    final double clampedHum = (hum.clamp(50.0, 85.0)).roundToDouble();

    // 3. Suhu air (DS18B20): 23 - 31 °C (1 desimal)
    final double waterT = 26.8 +
        1.2 * (0.6 * math.sin(tick * 0.17 + 2.9) + 0.4 * math.sin(tick * 0.53 + 5.8)) +
        (_random.nextDouble() - 0.5) * 0.08;
    final double clampedWaterT = (waterT.clamp(23.0, 31.0) * 10).round() / 10.0;

    // 4. TDS (TDS Meter V1.0): 400 - 900 ppm (angka bulat)
    final double tds = 650.0 +
        70.0 * (0.6 * math.sin(tick * 0.17 + 4.1) + 0.4 * math.sin(tick * 0.53 + 8.2)) +
        (_random.nextDouble() - 0.5) * 2.0;
    final double clampedTds = (tds.clamp(400.0, 900.0)).roundToDouble();

    // 5. Water Sensor RAW ADC dan Status Demo
    int raw;
    String waterStatus;
    if (scenario == SimulationScenario.lowWater) {
      // Rendah (< 1000 ADC)
      raw = 912 + (math.sin(tick * 0.3) * 25).round() + (_random.nextInt(15) - 7);
      if (raw > 980) raw = 980;
      if (raw < 820) raw = 820;
      waterStatus = 'Rendah · demo';
    } else {
      // Normal / Cukup
      raw = 1623 + (math.sin(tick * 0.2) * 45).round() + (_random.nextInt(20) - 10);
      if (raw > 2100) raw = 2100;
      if (raw < 1300) raw = 1300;
      waterStatus = 'Cukup · demo';
    }

    // 6. Debit Aliran (Flow L/min)
    double flow;
    if (!pumpOn) {
      // Pompa mati: debit 0 L/min
      flow = 0.0;
    } else if (scenario == SimulationScenario.noFlow) {
      // Skenario aliran tidak terdeteksi: debit 0 L/min meskipun pompa ON
      flow = 0.0;
    } else if (scenario == SimulationScenario.lowWater) {
      // Air rendah: debit sedikit lebih kecil (0.90 - 1.10 L/min)
      flow = 0.96 + 0.08 * math.sin(tick * 0.4) + (_random.nextDouble() - 0.5) * 0.02;
      flow = (flow.clamp(0.70, 1.20) * 100).round() / 100.0;
    } else {
      // Normal: 0.8 - 2.0 L/min (sekitar 1.35 - 1.50 L/min)
      flow = 1.42 + 0.15 * math.sin(tick * 0.3) + (_random.nextDouble() - 0.5) * 0.03;
      flow = (flow.clamp(0.80, 2.00) * 100).round() / 100.0;
    }

    // 7. Status Sistem (FR-05)
    SystemStatus systemStatus;
    if (!pumpOn) {
      systemStatus = SystemStatus.pumpOff;
    } else if (scenario == SimulationScenario.noFlow || flow == 0.0) {
      systemStatus = SystemStatus.flowError;
    } else if (scenario == SimulationScenario.lowWater) {
      systemStatus = SystemStatus.needCheck;
    } else {
      systemStatus = SystemStatus.normal;
    }

    _current = HydroponicSnapshot(
      timestamp: DateTime.now(),
      airTemperatureC: clampedAirT,
      humidityPercent: clampedHum,
      waterTemperatureC: clampedWaterT,
      tdsPpm: clampedTds,
      waterSensorRaw: raw,
      waterLevelStatus: waterStatus,
      flowLpm: flow,
      pumpOn: pumpOn,
      systemStatus: systemStatus,
      isSimulated: true,
      hasData: true,
      sensorValidity: const {
        'dht22': true,
        'ds18b20': true,
        'tds': true,
        'waterLevel': true,
        'flow': true,
      },
    );

    return _current;
  }
}
