import 'dart:math' as math;

import '../models/sensor_data.dart';
import '../models/simulation_scenario.dart';
import 'hydroponic_data_source.dart';

/// Simulator lokal untuk uji UI/status. Semua hasil berlabel isSimulated=true.
class MockHydroponicDataSource extends HydroponicDataSource {
  late HydroponicSnapshot _current;
  final math.Random _random = math.Random();

  MockHydroponicDataSource() {
    reset();
  }

  @override
  void reset() => _current = HydroponicSnapshot.initial();

  @override
  HydroponicSnapshot getCurrentSnapshot() => _current;

  @override
  HydroponicSnapshot getNextSnapshot({
    required bool pumpOn,
    required SimulationScenario scenario,
    required int tick,
  }) {
    final t = tick.toDouble();
    final air =
        29.5 +
        1.6 *
            (0.6 * math.sin(t * 0.17 + 0.3) + 0.4 * math.sin(t * 0.53 + 0.6)) +
        (_random.nextDouble() - 0.5) * 0.1;
    final humidity =
        68.0 +
        7.0 *
            (0.6 * math.sin(t * 0.17 + 1.7) + 0.4 * math.sin(t * 0.53 + 3.4)) +
        (_random.nextDouble() - 0.5) * 0.4;
    final waterTemperature =
        26.8 +
        1.2 *
            (0.6 * math.sin(t * 0.17 + 2.9) + 0.4 * math.sin(t * 0.53 + 5.8)) +
        (_random.nextDouble() - 0.5) * 0.08;

    var waterRaw = scenario == SimulationScenario.lowWater
        ? 912 + (math.sin(t * 0.3) * 25).round() + (_random.nextInt(15) - 7)
        : 1623 + (math.sin(t * 0.2) * 45).round() + (_random.nextInt(20) - 10);
    waterRaw = waterRaw.clamp(0, 4095);
    if (scenario == SimulationScenario.waterLevelRawZero ||
        scenario == SimulationScenario.waterLevelDisconnected) {
      waterRaw = 0;
    }

    final baseTdsRaw = 1810 + (math.sin(t * 0.22) * 35).round();
    final int? tdsRaw = scenario == SimulationScenario.tdsDisconnected
        ? null
        : scenario == SimulationScenario.tdsRawZero
        ? 0
        : baseTdsRaw;
    final double? tdsVoltage = tdsRaw == null ? null : (tdsRaw * 3.3) / 4095.0;

    var airStatus = 'normal';
    var waterTempStatus = 'normal';
    var tdsStatus = 'normal';
    var waterStatus = 'normal';
    var flowStatus = 'normal';

    if (scenario == SimulationScenario.dht22Disconnected) {
      airStatus = 'disconnected';
    }
    if (scenario == SimulationScenario.ds18b20Disconnected) {
      waterTempStatus = 'disconnected';
    }
    if (scenario == SimulationScenario.tdsDisconnected) {
      tdsStatus = 'disconnected';
    }
    if (scenario == SimulationScenario.waterLevelDisconnected) {
      waterStatus = 'disconnected';
    }
    if (scenario == SimulationScenario.sensorRecovery && tick <= 2) {
      airStatus = 'recovering';
      waterTempStatus = 'recovering';
      tdsStatus = 'recovering';
      waterStatus = 'recovering';
    }

    final flowPumpOff = scenario == SimulationScenario.flowPumpOff || !pumpOn;
    final noPulse = scenario == SimulationScenario.noFlow && pumpOn;
    final flow = flowPumpOff || noPulse
        ? 0.0
        : 1.42 + 0.15 * math.sin(t * 0.3) + (_random.nextDouble() - 0.5) * 0.03;
    if (noPulse) flowStatus = 'suspected_disconnected';

    final statuses = <String, String>{
      'dht22': airStatus,
      'ds18b20': waterTempStatus,
      'tds': tdsStatus,
      'waterLevel': waterStatus,
      'flow': flowStatus,
    };
    final validity = <String, bool>{
      'dht22': airStatus != 'disconnected',
      'ds18b20': waterTempStatus != 'disconnected',
      'tds': tdsStatus != 'disconnected',
      'waterLevel': waterStatus != 'disconnected',
      'flow': true,
    };
    final systemStatus = !pumpOn
        ? SystemStatus.pumpOff
        : noPulse
        ? SystemStatus.flowError
        : scenario == SimulationScenario.lowWater
        ? SystemStatus.needCheck
        : SystemStatus.normal;

    _current = HydroponicSnapshot(
      timestamp: DateTime.now(),
      airTemperatureC: (air.clamp(27.0, 34.0) * 10).round() / 10.0,
      humidityPercent: humidity.clamp(50.0, 85.0).roundToDouble(),
      waterTemperatureC:
          (waterTemperature.clamp(23.0, 31.0) * 10).round() / 10.0,
      tdsPpm: 0, // legacy compatibility only; no simulated PPM calibration
      tdsRaw: tdsRaw,
      tdsVoltage: tdsVoltage,
      waterSensorRaw: waterRaw,
      waterLevelStatus: 'RAW · belum dikalibrasi · SIMULASI',
      flowLpm: flow.clamp(0.0, 2.0),
      pumpOn: pumpOn,
      systemStatus: systemStatus,
      isSimulated: true,
      hasData: true,
      sensorValidity: Map.unmodifiable(validity),
      sensorStatuses: Map.unmodifiable(statuses),
    );
    return _current;
  }
}
