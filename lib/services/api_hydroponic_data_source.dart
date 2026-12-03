import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/sensor_data.dart';
import '../models/simulation_scenario.dart';
import 'hydroponic_data_source.dart';

/// Pengecualian khusus ketika komunikasi dengan backend API lokal gagal.
class ApiException implements Exception {
  final String message;
  const ApiException(this.message);

  @override
  String toString() => message;
}

/// Implementasi `HydroponicDataSource` yang terhubung ke backend REST API lokal
/// (`backend/main.py` pada port 8000).
class ApiHydroponicDataSource extends HydroponicDataSource {
  String _baseUrl;
  final http.Client _client;
  final Duration timeout;
  final String deviceId;

  HydroponicSnapshot _current = HydroponicSnapshot.empty();

  ApiHydroponicDataSource({
    String baseUrl = 'http://192.168.1.16:8000',
    http.Client? client,
    this.timeout = const Duration(seconds: 4),
    this.deviceId = 'esp32-nft-01',
  })  : _baseUrl = normalizeBaseUrl(baseUrl),
        _client = client ?? http.Client();

  @override
  bool get isRemote => true;

  String get baseUrl => _baseUrl;

  void updateBaseUrl(String rawUrl) {
    _baseUrl = normalizeBaseUrl(rawUrl);
  }

  /// Menormalkan input Base URL (menambahkan skema `http://` jika belum ada dan
  /// menghapus garis miring di akhir).
  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return 'http://192.168.1.16:8000';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static bool isValidBaseUrl(String raw) {
    final normalized = normalizeBaseUrl(raw);
    final uri = Uri.tryParse(normalized);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  @override
  HydroponicSnapshot getCurrentSnapshot() => _current;

  @override
  HydroponicSnapshot getNextSnapshot({
    required bool pumpOn,
    required SimulationScenario scenario,
    required int tick,
  }) {
    return _current;
  }

  @override
  void reset() {
    _current = HydroponicSnapshot.empty();
  }

  Uri _buildUri(String path, [Map<String, String>? queryParams]) {
    final uri = Uri.parse('$_baseUrl$path');
    if (queryParams == null || queryParams.isEmpty) return uri;
    return uri.replace(queryParameters: queryParams);
  }

  @override
  Future<BackendConnectionResult> checkConnection() async {
    if (!isValidBaseUrl(_baseUrl)) {
      return const BackendConnectionResult(
        success: false,
        message: 'Format Base URL tidak valid.',
      );
    }

    try {
      final res = await _client.get(_buildUri('/')).timeout(timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final service = decoded['service']?.toString() ?? 'Backend API';
          return BackendConnectionResult(
            success: true,
            message: 'Terhubung ke $service',
          );
        }
        return const BackendConnectionResult(
          success: true,
          message: 'Terhubung ke backend lokal',
        );
      }
      return BackendConnectionResult(
        success: false,
        message: 'Server merespons HTTP ${res.statusCode}',
      );
    } on TimeoutException {
      return const BackendConnectionResult(
        success: false,
        message: 'Koneksi timeout. Pastikan server laptop aktif dan Wi-Fi sama.',
      );
    } on SocketException catch (e) {
      return BackendConnectionResult(
        success: false,
        message: 'Tidak dapat menjangkau $_baseUrl (${e.message})',
      );
    } catch (e) {
      return BackendConnectionResult(
        success: false,
        message: 'Gagal menguji koneksi: $e',
      );
    }
  }

  /// Mengambil data telemetri terbaru beserta riwayat maksimal [limit] titik
  /// dari `GET /api/telemetry/latest`.
  @override
  Future<RemoteTelemetryBundle> fetchLatestBundle({int limit = 20}) async {
    if (!isValidBaseUrl(_baseUrl)) {
      throw const ApiException('Base URL backend tidak valid.');
    }

    try {
      final res = await _client
          .get(_buildUri('/api/telemetry/latest', {'limit': '$limit'}))
          .timeout(timeout);

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiException('Server error HTTP ${res.statusCode}');
      }

      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic>) {
        throw const ApiException('Format respons backend tidak valid.');
      }

      final hasData = body['hasData'] as bool? ?? false;
      final rawPumpState = body['pumpState'];
      final pumpState = rawPumpState is Map<String, dynamic>
          ? PumpDeviceState.fromJson(rawPumpState)
          : PumpDeviceState.idle();

      if (!hasData || body['latest'] == null) {
        final emptySnap = HydroponicSnapshot.empty(
          pumpOn: pumpState.actualPumpOn ?? false,
        );
        _current = emptySnap;
        return RemoteTelemetryBundle(
          hasData: false,
          snapshot: emptySnap,
          history: const [],
          pumpState: pumpState,
        );
      }

      final latestMap = body['latest'] as Map<String, dynamic>;
      final latestSnapshot = HydroponicSnapshot.fromJson(latestMap);
      _current = latestSnapshot;

      final rawHistory = body['history'];
      final historyList = <HydroponicSnapshot>[];
      if (rawHistory is List) {
        for (final entry in rawHistory) {
          if (entry is Map<String, dynamic>) {
            historyList.add(HydroponicSnapshot.fromJson(entry));
          }
        }
      }

      return RemoteTelemetryBundle(
        hasData: true,
        snapshot: latestSnapshot,
        history: historyList,
        pumpState: pumpState,
      );
    } on TimeoutException {
      throw const ApiException('Permintaan telemetri timeout.');
    } on SocketException {
      throw ApiException('Tidak terhubung ke $_baseUrl');
    } on FormatException {
      throw const ApiException('Respons JSON dari server tidak valid.');
    }
  }

  /// Mengirim perintah ON/OFF pompa ke `POST /api/pump/command`.
  @override
  Future<PumpDeviceState> sendPumpCommand({required bool pumpOn}) async {
    if (!isValidBaseUrl(_baseUrl)) {
      throw const ApiException('Base URL backend tidak valid.');
    }

    try {
      final res = await _client
          .post(
            _buildUri('/api/pump/command'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'desiredPumpState': pumpOn ? 'ON' : 'OFF',
              'deviceId': deviceId,
              'requestedBy': 'mobile',
            }),
          )
          .timeout(timeout);

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiException('Gagal mengirim perintah (HTTP ${res.statusCode})');
      }

      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic>) {
        throw const ApiException('Format respons perintah pompa tidak valid.');
      }

      return PumpDeviceState.fromJson(body);
    } on TimeoutException {
      throw const ApiException('Pengiriman perintah pompa timeout.');
    } on SocketException {
      throw ApiException('Server backend di $_baseUrl tidak dapat dijangkau.');
    } on FormatException {
      throw const ApiException('Respons JSON perintah pompa tidak valid.');
    }
  }
}
