import 'package:flutter/foundation.dart';

/// Status operasional sistem NFT berdasarkan kondisi sensor dan pompa.
enum SystemStatus {
  normal(
    label: 'Normal',
    description: 'Pompa dan aliran berjalan, air tandon cukup.',
  ),
  pumpOff(
    label: 'Pompa OFF',
    description: 'Pompa sedang dimatikan, aliran berhenti.',
  ),
  needCheck(
    label: 'Perlu diperiksa',
    description: 'Air tandon rendah. Periksa ketinggian air di tandon nutrisi.',
  ),
  flowError(
    label: 'Aliran tidak terdeteksi',
    description: 'Pompa ON, debit 0 L/min. Periksa jalur pipa atau sensor aliran.',
  );

  final String label;
  final String description;

  const SystemStatus({
    required this.label,
    required this.description,
  });
}

/// Model snapshot data pembacaan hidroponik pada satu waktu tertentu.
@immutable
class HydroponicSnapshot {
  final DateTime timestamp;
  final double airTemperatureC;
  final double humidityPercent;
  final double waterTemperatureC;
  final double tdsPpm;
  final int waterSensorRaw;
  final String waterLevelStatus; // 'Cukup · demo', 'Rendah · demo', dll
  final double flowLpm;
  final bool pumpOn;
  final SystemStatus systemStatus;
  final bool isSimulated;
  final bool hasData;
  final Map<String, bool> sensorValidity;

  const HydroponicSnapshot({
    required this.timestamp,
    required this.airTemperatureC,
    required this.humidityPercent,
    required this.waterTemperatureC,
    required this.tdsPpm,
    required this.waterSensorRaw,
    required this.waterLevelStatus,
    required this.flowLpm,
    required this.pumpOn,
    required this.systemStatus,
    this.isSimulated = true,
    this.hasData = true,
    this.sensorValidity = const {},
  });

  /// Apakah pembacaan sensor tertentu valid (true secara default di mode simulasi).
  bool isSensorValid(String sensorKey) {
    if (!hasData) return false;
    if (sensorValidity.isEmpty) return true;
    return sensorValidity[sensorKey] ?? true;
  }

  /// Factory untuk kondisi awal simulasi offline.
  factory HydroponicSnapshot.initial() {
    return HydroponicSnapshot(
      timestamp: DateTime.now(),
      airTemperatureC: 29.4,
      humidityPercent: 68.0,
      waterTemperatureC: 26.8,
      tdsPpm: 652.0,
      waterSensorRaw: 1623,
      waterLevelStatus: 'Cukup · demo',
      flowLpm: 1.42,
      pumpOn: true,
      systemStatus: SystemStatus.normal,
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
  }

  /// Factory ketika backend belum memiliki data telemetri (`hasData: false`).
  factory HydroponicSnapshot.empty({bool pumpOn = false}) {
    return HydroponicSnapshot(
      timestamp: DateTime.now(),
      airTemperatureC: 0.0,
      humidityPercent: 0.0,
      waterTemperatureC: 0.0,
      tdsPpm: 0.0,
      waterSensorRaw: 0,
      waterLevelStatus: 'Belum ada data',
      flowLpm: 0.0,
      pumpOn: pumpOn,
      systemStatus: pumpOn ? SystemStatus.normal : SystemStatus.pumpOff,
      isSimulated: false,
      hasData: false,
      sensorValidity: const {
        'dht22': false,
        'ds18b20': false,
        'tds': false,
        'waterLevel': false,
        'flow': false,
      },
    );
  }

  HydroponicSnapshot copyWith({
    DateTime? timestamp,
    double? airTemperatureC,
    double? humidityPercent,
    double? waterTemperatureC,
    double? tdsPpm,
    int? waterSensorRaw,
    String? waterLevelStatus,
    double? flowLpm,
    bool? pumpOn,
    SystemStatus? systemStatus,
    bool? isSimulated,
    bool? hasData,
    Map<String, bool>? sensorValidity,
  }) {
    return HydroponicSnapshot(
      timestamp: timestamp ?? this.timestamp,
      airTemperatureC: airTemperatureC ?? this.airTemperatureC,
      humidityPercent: humidityPercent ?? this.humidityPercent,
      waterTemperatureC: waterTemperatureC ?? this.waterTemperatureC,
      tdsPpm: tdsPpm ?? this.tdsPpm,
      waterSensorRaw: waterSensorRaw ?? this.waterSensorRaw,
      waterLevelStatus: waterLevelStatus ?? this.waterLevelStatus,
      flowLpm: flowLpm ?? this.flowLpm,
      pumpOn: pumpOn ?? this.pumpOn,
      systemStatus: systemStatus ?? this.systemStatus,
      isSimulated: isSimulated ?? this.isSimulated,
      hasData: hasData ?? this.hasData,
      sensorValidity: sensorValidity ?? this.sensorValidity,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'timestamp': timestamp.toIso8601String(),
      'airTemperatureC': airTemperatureC,
      'humidityPercent': humidityPercent,
      'waterTemperatureC': waterTemperatureC,
      'tdsPpm': tdsPpm,
      'waterSensorRaw': waterSensorRaw,
      'waterLevelStatus': waterLevelStatus,
      'flowLpm': flowLpm,
      'pumpOn': pumpOn,
      'systemStatus': systemStatus.name,
      'isSimulated': isSimulated,
      'hasData': hasData,
      'sensorValidity': sensorValidity,
    };
  }

  factory HydroponicSnapshot.fromJson(Map<String, dynamic> json) {
    final parsedValidity = <String, bool>{};
    final rawValidity = json['sensorValidity'];
    if (rawValidity is Map) {
      rawValidity.forEach((key, value) {
        if (value is bool) {
          parsedValidity[key.toString()] = value;
        }
      });
    }

    final hasAir = json['airTemperatureC'] != null;
    final hasHum = json['humidityPercent'] != null;
    final hasWater = json['waterTemperatureC'] != null;
    final hasTds = json['tdsPpm'] != null;
    final hasWaterRaw = json['waterSensorRaw'] != null;

    if (!hasAir || !hasHum) {
      parsedValidity['dht22'] = false;
    } else {
      parsedValidity.putIfAbsent('dht22', () => true);
    }

    if (!hasWater) {
      parsedValidity['ds18b20'] = false;
    } else {
      parsedValidity.putIfAbsent('ds18b20', () => true);
    }

    if (!hasTds) {
      parsedValidity['tds'] = false;
    } else {
      parsedValidity.putIfAbsent('tds', () => true);
    }

    if (!hasWaterRaw) {
      parsedValidity['waterLevel'] = false;
    } else {
      parsedValidity.putIfAbsent('waterLevel', () => true);
    }

    parsedValidity.putIfAbsent('flow', () => json['flowLpm'] != null);

    return HydroponicSnapshot(
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ??
          DateTime.now(),
      airTemperatureC: (json['airTemperatureC'] as num?)?.toDouble() ?? 0.0,
      humidityPercent: (json['humidityPercent'] as num?)?.toDouble() ?? 0.0,
      waterTemperatureC: (json['waterTemperatureC'] as num?)?.toDouble() ?? 0.0,
      tdsPpm: (json['tdsPpm'] as num?)?.toDouble() ?? 0.0,
      waterSensorRaw: (json['waterSensorRaw'] as num?)?.toInt() ?? 0,
      waterLevelStatus:
          json['waterLevelStatus'] as String? ?? 'Belum dikalibrasi',
      flowLpm: (json['flowLpm'] as num?)?.toDouble() ?? 0.0,
      pumpOn: json['pumpOn'] as bool? ?? false,
      systemStatus: SystemStatus.values.firstWhere(
        (e) => e.name == json['systemStatus'],
        orElse: () => SystemStatus.normal,
      ),
      isSimulated: json['isSimulated'] as bool? ?? true,
      hasData: json['hasData'] as bool? ?? true,
      sensorValidity: Map.unmodifiable(parsedValidity),
    );
  }
}

/// Model status perintah & acknowledgement pompa dari backend/ESP32 (`pumpState`).
@immutable
class PumpDeviceState {
  final bool hasCommand;
  final String? commandId;
  final String deviceId;
  final String desiredPumpState; // 'ON' atau 'OFF'
  final bool desiredPumpOn;
  final String ackStatus; // 'idle', 'pending', 'command_received', 'hardware_not_connected', dll
  final bool? actualPumpOn;
  final String? actualRelayState;
  final bool? hardwareConnected;
  final String? note;
  final DateTime? createdAt;
  final DateTime? ackAt;

  const PumpDeviceState({
    required this.hasCommand,
    this.commandId,
    this.deviceId = 'esp32-nft-01',
    required this.desiredPumpState,
    required this.desiredPumpOn,
    required this.ackStatus,
    this.actualPumpOn,
    this.actualRelayState,
    this.hardwareConnected,
    this.note,
    this.createdAt,
    this.ackAt,
  });

  factory PumpDeviceState.idle() {
    return const PumpDeviceState(
      hasCommand: false,
      desiredPumpState: 'OFF',
      desiredPumpOn: false,
      ackStatus: 'idle',
      actualRelayState: 'RELAY_OFF',
    );
  }

  factory PumpDeviceState.fromJson(Map<String, dynamic> json) {
    final desiredState =
        (json['desiredPumpState'] as String? ?? 'OFF').toUpperCase();
    return PumpDeviceState(
      hasCommand: json['hasCommand'] as bool? ?? false,
      commandId: json['commandId'] as String?,
      deviceId: json['deviceId'] as String? ?? 'esp32-nft-01',
      desiredPumpState: desiredState,
      desiredPumpOn: json['desiredPumpOn'] as bool? ?? (desiredState == 'ON'),
      ackStatus: json['ackStatus'] as String? ?? 'idle',
      actualPumpOn: json['actualPumpOn'] as bool?,
      actualRelayState: json['actualRelayState'] as String?,
      hardwareConnected: json['hardwareConnected'] as bool?,
      note: json['note'] as String?,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      ackAt: json['ackAt'] != null
          ? DateTime.tryParse(json['ackAt'].toString())
          : null,
    );
  }
}
