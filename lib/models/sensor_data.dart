import 'package:flutter/foundation.dart';

/// Status operasional umum NFT. Status RAW sensor tidak dikonversi menjadi
/// kategori level air tanpa kalibrasi perangkat.
enum SystemStatus {
  normal(label: 'Normal', description: 'Sirkulasi berjalan lancar.'),
  pumpOff(
    label: 'Pompa OFF',
    description: 'Pompa sedang dimatikan.',
  ),
  needCheck(
    label: 'Perlu diperiksa',
    description: 'Ada kondisi perangkat yang perlu dicek.',
  ),
  flowError(
    label: 'Aliran tidak terdeteksi',
    description: 'Pompa menyala, tetapi air belum terdeteksi.',
  );

  final String label;
  final String description;
  const SystemStatus({required this.label, required this.description});
}

@immutable
class HydroponicSnapshot {
  final DateTime timestamp;
  final double airTemperatureC;
  final double humidityPercent;
  final double waterTemperatureC;

  /// PPM nullable dipertahankan hanya untuk kompatibilitas payload lama.
  final double tdsPpm;
  final int? tdsRaw;
  final double? tdsVoltage;
  final int waterSensorRaw;
  final String waterLevelStatus;
  final double flowLpm;
  final bool pumpOn;
  final SystemStatus systemStatus;
  final bool isSimulated;
  final bool hasData;
  final Map<String, bool> sensorValidity;
  final Map<String, String> sensorStatuses;

  const HydroponicSnapshot({
    required this.timestamp,
    required this.airTemperatureC,
    required this.humidityPercent,
    required this.waterTemperatureC,
    required this.tdsPpm,
    this.tdsRaw,
    this.tdsVoltage,
    required this.waterSensorRaw,
    required this.waterLevelStatus,
    required this.flowLpm,
    required this.pumpOn,
    required this.systemStatus,
    this.isSimulated = true,
    this.hasData = true,
    this.sensorValidity = const {},
    this.sensorStatuses = const {},
  });

  String sensorStatus(String key) {
    final status = sensorStatuses[key];
    if (status != null && status.isNotEmpty) return status;
    if (!hasData || !(sensorValidity[key] ?? true)) return 'disconnected';
    return 'normal';
  }

  bool isSensorValid(String sensorKey) {
    if (!hasData) return false;
    final status = sensorStatuses[sensorKey];
    if (status == 'disabled' || status == 'disconnected') {
      return false;
    }
    // Flow 0 tetap data ukur yang valid saat alat hidup; status suspected
    // dipakai sebagai peringatan tidak ada pulsa, bukan nilai yang hilang.
    if (status == 'suspected_disconnected') {
      return sensorKey == 'flow' && (sensorValidity['flow'] ?? false);
    }
    if (status == 'normal' || status == 'recovering') return true;
    return sensorValidity[sensorKey] ?? true;
  }

  factory HydroponicSnapshot.initial() => HydroponicSnapshot(
    timestamp: DateTime.now(),
    airTemperatureC: 29.4,
    humidityPercent: 68.0,
    waterTemperatureC: 26.8,
    tdsPpm: 0,
    tdsRaw: 1810,
    tdsVoltage: 1.46,
    waterSensorRaw: 1623,
    waterLevelStatus: 'RAW · belum dikalibrasi',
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
    sensorStatuses: const {
      'dht22': 'normal',
      'ds18b20': 'normal',
      'tds': 'normal',
      'waterLevel': 'normal',
      'flow': 'normal',
    },
  );

  factory HydroponicSnapshot.empty({bool pumpOn = false}) => HydroponicSnapshot(
    timestamp: DateTime.now(),
    airTemperatureC: 0,
    humidityPercent: 0,
    waterTemperatureC: 0,
    tdsPpm: 0,
    waterSensorRaw: 0,
    waterLevelStatus: 'Belum ada data',
    flowLpm: 0,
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

  HydroponicSnapshot copyWith({
    DateTime? timestamp,
    double? airTemperatureC,
    double? humidityPercent,
    double? waterTemperatureC,
    double? tdsPpm,
    int? tdsRaw,
    double? tdsVoltage,
    int? waterSensorRaw,
    String? waterLevelStatus,
    double? flowLpm,
    bool? pumpOn,
    SystemStatus? systemStatus,
    bool? isSimulated,
    bool? hasData,
    Map<String, bool>? sensorValidity,
    Map<String, String>? sensorStatuses,
  }) => HydroponicSnapshot(
    timestamp: timestamp ?? this.timestamp,
    airTemperatureC: airTemperatureC ?? this.airTemperatureC,
    humidityPercent: humidityPercent ?? this.humidityPercent,
    waterTemperatureC: waterTemperatureC ?? this.waterTemperatureC,
    tdsPpm: tdsPpm ?? this.tdsPpm,
    tdsRaw: tdsRaw ?? this.tdsRaw,
    tdsVoltage: tdsVoltage ?? this.tdsVoltage,
    waterSensorRaw: waterSensorRaw ?? this.waterSensorRaw,
    waterLevelStatus: waterLevelStatus ?? this.waterLevelStatus,
    flowLpm: flowLpm ?? this.flowLpm,
    pumpOn: pumpOn ?? this.pumpOn,
    systemStatus: systemStatus ?? this.systemStatus,
    isSimulated: isSimulated ?? this.isSimulated,
    hasData: hasData ?? this.hasData,
    sensorValidity: sensorValidity ?? this.sensorValidity,
    sensorStatuses: sensorStatuses ?? this.sensorStatuses,
  );

  Map<String, dynamic> toJson() => {
    'timestamp': timestamp.toIso8601String(),
    'airTemperatureC': airTemperatureC,
    'humidityPercent': humidityPercent,
    'waterTemperatureC': waterTemperatureC,
    'tdsPpm': tdsPpm,
    'tdsRaw': tdsRaw,
    'tdsVoltage': tdsVoltage,
    'waterSensorRaw': waterSensorRaw,
    'waterLevelStatus': waterLevelStatus,
    'flowLpm': flowLpm,
    'pumpOn': pumpOn,
    'systemStatus': systemStatus.name,
    'isSimulated': isSimulated,
    'hasData': hasData,
    'sensorValidity': sensorValidity,
    'sensorStatuses': sensorStatuses,
  };

  factory HydroponicSnapshot.fromJson(Map<String, dynamic> json) {
    final validity = <String, bool>{};
    final rawValidity = json['sensorValidity'];
    if (rawValidity is Map) {
      rawValidity.forEach((key, value) {
        if (value is bool) validity[key.toString()] = value;
      });
    }
    final statuses = <String, String>{};
    final rawStatuses = json['sensorStatuses'];
    if (rawStatuses is Map) {
      rawStatuses.forEach((key, value) {
        if (value != null) statuses[key.toString()] = value.toString();
      });
    }
    final hasAir =
        json['airTemperatureC'] != null && json['humidityPercent'] != null;
    final hasWater = json['waterTemperatureC'] != null;
    final hasTds = json['tdsRaw'] != null || json['tdsPpm'] != null;
    final hasWaterRaw = json['waterSensorRaw'] != null;
    validity.putIfAbsent('dht22', () => hasAir);
    validity.putIfAbsent('ds18b20', () => hasWater);
    validity.putIfAbsent('tds', () => hasTds);
    validity.putIfAbsent('waterLevel', () => hasWaterRaw);
    validity.putIfAbsent('flow', () => json['flowLpm'] != null);
    return HydroponicSnapshot(
      timestamp:
          DateTime.tryParse(json['timestamp']?.toString() ?? '') ??
          DateTime.now(),
      airTemperatureC: (json['airTemperatureC'] as num?)?.toDouble() ?? 0,
      humidityPercent: (json['humidityPercent'] as num?)?.toDouble() ?? 0,
      waterTemperatureC: (json['waterTemperatureC'] as num?)?.toDouble() ?? 0,
      tdsPpm: (json['tdsPpm'] as num?)?.toDouble() ?? 0,
      tdsRaw: (json['tdsRaw'] as num?)?.toInt(),
      tdsVoltage: (json['tdsVoltage'] as num?)?.toDouble(),
      waterSensorRaw: (json['waterSensorRaw'] as num?)?.toInt() ?? 0,
      waterLevelStatus:
          json['waterLevelStatus'] as String? ?? 'RAW · belum dikalibrasi',
      flowLpm: (json['flowLpm'] as num?)?.toDouble() ?? 0,
      pumpOn: json['pumpOn'] as bool? ?? false,
      systemStatus: SystemStatus.values.firstWhere(
        (e) => e.name == json['systemStatus'],
        orElse: () => SystemStatus.normal,
      ),
      isSimulated: json['isSimulated'] as bool? ?? false,
      hasData: json['hasData'] as bool? ?? true,
      sensorValidity: Map.unmodifiable(validity),
      sensorStatuses: Map.unmodifiable(statuses),
    );
  }
}

@immutable
class SensorEvent {
  final int eventId;
  final String deviceId;
  final String sensorKey;
  final String status;
  final String severity;
  final String message;
  final DateTime createdAt;
  final bool isSimulated;

  const SensorEvent({
    required this.eventId,
    required this.deviceId,
    required this.sensorKey,
    required this.status,
    required this.severity,
    required this.message,
    required this.createdAt,
    required this.isSimulated,
  });

  factory SensorEvent.fromJson(Map<String, dynamic> json) => SensorEvent(
    eventId: (json['eventId'] as num?)?.toInt() ?? 0,
    deviceId: json['deviceId']?.toString() ?? 'esp32-nft-01',
    sensorKey: json['sensorKey']?.toString() ?? 'sensor',
    status: json['status']?.toString() ?? 'normal',
    severity: json['severity']?.toString() ?? 'info',
    message: json['message']?.toString() ?? 'Status sensor berubah',
    createdAt:
        DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
        DateTime.now(),
    isSimulated: json['isSimulated'] as bool? ?? false,
  );
}

@immutable
class DeviceStatus {
  final String deviceId;
  final bool isOnline;
  final DateTime? lastSeen;
  final double? ageSeconds;
  final int offlineAfterSeconds;
  final String? firmwareVersion;
  final String? wifiSsid;
  final String? localIp;
  final Map<String, String> sensorStatuses;
  final List<SensorEvent> notifications;

  const DeviceStatus({
    required this.deviceId,
    required this.isOnline,
    this.lastSeen,
    this.ageSeconds,
    this.offlineAfterSeconds = 15,
    this.firmwareVersion,
    this.wifiSsid,
    this.localIp,
    this.sensorStatuses = const {},
    this.notifications = const [],
  });
  factory DeviceStatus.unknown() =>
      const DeviceStatus(deviceId: 'esp32-nft-01', isOnline: false);

  factory DeviceStatus.fromJson(Map<String, dynamic> json) {
    final statuses = <String, String>{};
    final rawStatuses = json['sensorStatuses'];
    if (rawStatuses is Map) {
      rawStatuses.forEach((key, value) {
        if (value != null) statuses[key.toString()] = value.toString();
      });
    }
    final events = <SensorEvent>[];
    final rawEvents = json['notifications'];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        if (item is Map<String, dynamic>) {
          events.add(SensorEvent.fromJson(item));
        }
      }
    }
    return DeviceStatus(
      deviceId: json['deviceId']?.toString() ?? 'esp32-nft-01',
      isOnline: json['isOnline'] as bool? ?? false,
      lastSeen: DateTime.tryParse(json['lastSeen']?.toString() ?? ''),
      ageSeconds: (json['ageSeconds'] as num?)?.toDouble(),
      offlineAfterSeconds: (json['offlineAfterSeconds'] as num?)?.toInt() ?? 15,
      firmwareVersion: json['firmwareVersion']?.toString(),
      wifiSsid: json['wifiSsid']?.toString(),
      localIp: json['localIp']?.toString(),
      sensorStatuses: Map.unmodifiable(statuses),
      notifications: List.unmodifiable(events),
    );
  }
}

@immutable
class DeviceActionState {
  final bool hasCommand;
  final String? commandId;
  final String deviceId;
  final String? action;
  final String? otaBaseUrl;
  final String ackStatus;
  final String? note;
  final DateTime? createdAt;
  final DateTime? ackAt;

  const DeviceActionState({
    required this.hasCommand,
    this.commandId,
    this.deviceId = 'esp32-nft-01',
    this.action,
    this.otaBaseUrl,
    required this.ackStatus,
    this.note,
    this.createdAt,
    this.ackAt,
  });

  factory DeviceActionState.idle() => const DeviceActionState(
    hasCommand: false,
    ackStatus: 'idle',
  );

  factory DeviceActionState.fromJson(Map<String, dynamic> json) =>
      DeviceActionState(
        hasCommand: json['hasCommand'] as bool? ?? false,
        commandId: json['commandId']?.toString(),
        deviceId: json['deviceId']?.toString() ?? 'esp32-nft-01',
        action: json['action']?.toString(),
        otaBaseUrl: json['otaBaseUrl']?.toString(),
        ackStatus: json['ackStatus']?.toString() ?? 'idle',
        note: json['note']?.toString(),
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
        ackAt: DateTime.tryParse(json['ackAt']?.toString() ?? ''),
      );
}

@immutable
class PumpDeviceState {
  final bool hasCommand;
  final String? commandId;
  final String deviceId;
  final String desiredPumpState;
  final bool desiredPumpOn;
  final String ackStatus;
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

  factory PumpDeviceState.idle() => const PumpDeviceState(
    hasCommand: false,
    desiredPumpState: 'OFF',
    desiredPumpOn: false,
    ackStatus: 'idle',
    actualRelayState: 'RELAY_OFF',
  );

  factory PumpDeviceState.fromJson(Map<String, dynamic> json) {
    final desired = (json['desiredPumpState'] as String? ?? 'OFF')
        .toUpperCase();
    return PumpDeviceState(
      hasCommand: json['hasCommand'] as bool? ?? false,
      commandId: json['commandId'] as String?,
      deviceId: json['deviceId'] as String? ?? 'esp32-nft-01',
      desiredPumpState: desired,
      desiredPumpOn: json['desiredPumpOn'] as bool? ?? desired == 'ON',
      ackStatus: json['ackStatus'] as String? ?? 'idle',
      actualPumpOn: json['actualPumpOn'] as bool?,
      actualRelayState: json['actualRelayState'] as String?,
      hardwareConnected: json['hardwareConnected'] as bool?,
      note: json['note'] as String?,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      ackAt: DateTime.tryParse(json['ackAt']?.toString() ?? ''),
    );
  }
}
