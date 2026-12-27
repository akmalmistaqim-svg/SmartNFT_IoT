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
  String _apiControlKey = '';
  static const String provisioningBaseUrl = 'http://192.168.4.1';

  HydroponicSnapshot _current = HydroponicSnapshot.empty();

  ApiHydroponicDataSource({
    String baseUrl = 'http://10.136.131.10:8000',
    http.Client? client,
    this.timeout = const Duration(seconds: 4),
    this.deviceId = 'esp32-nft-01',
  }) : _baseUrl = normalizeBaseUrl(baseUrl),
       _client = client ?? http.Client();

  @override
  bool get isRemote => true;

  String get baseUrl => _baseUrl;

  void updateBaseUrl(String rawUrl) {
    _baseUrl = normalizeBaseUrl(rawUrl);
  }

  /// Key opsional hanya disimpan di memori sesi aplikasi, tidak dicatat ke log.
  String get apiControlKey => _apiControlKey;

  void updateApiControlKey(String value) {
    _apiControlKey = value.trim();
  }

  Map<String, String> _pumpHeaders() => {
    'Content-Type': 'application/json',
    if (_apiControlKey.isNotEmpty) 'X-API-Key': _apiControlKey,
  };

  /// Menormalkan input Base URL (menambahkan skema `http://` jika belum ada dan
  /// menghapus garis miring di akhir).
  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return 'http://10.136.131.10:8000';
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
        message:
            'Koneksi timeout. Pastikan server laptop aktif dan Wi-Fi sama.',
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
      final rawDeviceStatus = body['deviceStatus'];
      final deviceStatus = rawDeviceStatus is Map<String, dynamic>
          ? DeviceStatus.fromJson(rawDeviceStatus)
          : DeviceStatus.unknown();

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
          deviceStatus: deviceStatus,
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
        deviceStatus: deviceStatus,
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
            headers: _pumpHeaders(),
            body: jsonEncode({
              'desiredPumpState': pumpOn ? 'ON' : 'OFF',
              'deviceId': deviceId,
              'requestedBy': 'mobile',
            }),
          )
          .timeout(timeout);

      if (res.statusCode == 401) {
        throw const ApiException(
          'API key belum diisi atau salah (HTTP 401). Isi di Pengaturan Lanjutan.',
        );
      }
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

  /// Mengirim perintah remote perangkat (`open_setup_ap` atau `check_ota`).
  Future<DeviceActionState> sendDeviceCommand({
    required String action,
    String? otaBaseUrl,
  }) async {
    if (!isValidBaseUrl(_baseUrl)) {
      throw const ApiException('Base URL backend tidak valid.');
    }
    final cleanOta = otaBaseUrl?.trim() ?? '';
    if (cleanOta.isNotEmpty && !isValidBaseUrl(cleanOta)) {
      throw const ApiException('URL Server OTA harus diawali http:// atau https://');
    }
    try {
      final res = await _client
          .post(
            _buildUri('/api/device/command'),
            headers: _pumpHeaders(),
            body: jsonEncode({
              'action': action,
              'deviceId': deviceId,
              if (cleanOta.isNotEmpty) 'otaBaseUrl': normalizeBaseUrl(cleanOta),
              'requestedBy': 'mobile',
            }),
          )
          .timeout(timeout);
      if (res.statusCode == 401) {
        throw const ApiException(
          'API key belum diisi atau salah (HTTP 401). Isi di Pengaturan Lanjutan.',
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiException('Gagal mengirim perintah perangkat (HTTP ${res.statusCode})');
      }
      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic>) {
        throw const ApiException('Format respons perintah perangkat tidak valid.');
      }
      return DeviceActionState.fromJson(body);
    } on TimeoutException {
      throw const ApiException('Pengiriman perintah ke backend timeout.');
    } on SocketException {
      throw ApiException('Server backend di $_baseUrl tidak dapat dijangkau.');
    } on FormatException {
      throw const ApiException('Respons JSON perintah perangkat tidak valid.');
    }
  }

  Future<DeviceActionState> fetchLatestDeviceCommand() async {
    if (!isValidBaseUrl(_baseUrl)) {
      throw const ApiException('Base URL backend tidak valid.');
    }
    try {
      final res = await _client
          .get(_buildUri('/api/device/command/latest', {'deviceId': deviceId}))
          .timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiException('Server error HTTP ${res.statusCode}');
      }
      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic>) {
        throw const ApiException('Format status perintah perangkat tidak valid.');
      }
      return DeviceActionState.fromJson(body);
    } on TimeoutException {
      throw const ApiException('Timeout membaca status perintah perangkat.');
    } on SocketException {
      throw ApiException('Tidak dapat menjangkau $_baseUrl');
    } on FormatException {
      throw const ApiException('Respons JSON status perintah perangkat tidak valid.');
    }
  }

  Uri _provisioningUri(String path) => Uri.parse('$provisioningBaseUrl$path');

  /// Read status only while the phone is connected to the ESP32 SoftAP.
  Future<ProvisioningReply> getProvisioningStatus() async {
    try {
      final response = await _client
          .get(_provisioningUri('/api/config/status'))
          .timeout(timeout);
      return _parseProvisioningReply(response);
    } on TimeoutException {
      throw const ApiException(
        'Timeout saat membaca status ESP32 SoftAP. Pastikan ponsel terhubung ke SmartNFT-Setup.',
      );
    } on SocketException {
      throw const ApiException('ESP32 SoftAP tidak terjangkau di 192.168.4.1.');
    }
  }

  Future<List<WifiScanNetwork>> scanProvisioningWifi() async {
    try {
      final response = await _client
          .get(_provisioningUri('/api/config/scan'))
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          'ESP32 gagal memindai Wi-Fi (HTTP ${response.statusCode}).',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const [];
      }
      final rawList = decoded['networks'];
      if (rawList is! List) return const [];
      return rawList
          .whereType<Map>()
          .map(
            (item) => WifiScanNetwork.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .where((net) => net.ssid.isNotEmpty)
          .toList();
    } on TimeoutException {
      throw const ApiException('Timeout memindai Wi-Fi sekitar ESP32.');
    } on SocketException {
      throw const ApiException('ESP32 SoftAP tidak terjangkau di 192.168.4.1.');
    } on FormatException {
      throw const ApiException('Respons pemindaian Wi-Fi ESP32 tidak valid.');
    }
  }

  /// Wi-Fi credentials dikirim langsung ke ESP32 dan tidak disimpan di app.
  Future<ProvisioningReply> sendProvisioningConfig({
    required String ssid,
    required String password,
    required String backendBaseUrl,
  }) async {
    final backend = backendBaseUrl.trim().isEmpty
        ? ''
        : normalizeBaseUrl(backendBaseUrl);
    if (ssid.trim().isEmpty || (backend.isNotEmpty && !isValidBaseUrl(backend))) {
      throw const ApiException('SSID dan format URL backend wajib valid.');
    }
    try {
      final response = await _client
          .post(
            _provisioningUri('/api/config'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'ssid': ssid.trim(),
              'password': password,
              'backendBaseUrl': backend,
            }),
          )
          .timeout(timeout);
      return _parseProvisioningReply(response);
    } on TimeoutException {
      throw const ApiException('Timeout saat mengirim konfigurasi ke ESP32.');
    } on SocketException {
      throw const ApiException('ESP32 SoftAP tidak terjangkau di 192.168.4.1.');
    }
  }

  Future<ProvisioningReply> finishProvisioning({
    bool allowDeferredConnect = false,
  }) async {
    try {
      final response = await _client
          .post(
            _provisioningUri('/api/config/finish'),
            headers: const {'Content-Type': 'application/json'},
            body: allowDeferredConnect
                ? jsonEncode({'allowDeferredConnect': true})
                : null,
          )
          .timeout(timeout);
      return _parseProvisioningReply(response);
    } on TimeoutException {
      throw const ApiException('Timeout saat menyelesaikan provisioning.');
    } on SocketException {
      throw const ApiException('ESP32 SoftAP tidak terjangkau di 192.168.4.1.');
    }
  }

  static String? parseDiscoveryBeacon(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      if (decoded['service']?.toString() != 'smart-nft-backend') return null;
      var candidate = decoded['url']?.toString().trim() ?? '';
      if (candidate.isEmpty) {
        final ip = decoded['ip']?.toString().trim() ?? '';
        final port = (decoded['port'] as num?)?.toInt() ?? 8000;
        if (ip.isEmpty) return null;
        candidate = 'http://$ip:$port';
      }
      if (!isValidBaseUrl(candidate)) return null;
      return normalizeBaseUrl(candidate);
    } on FormatException {
      return null;
    }
  }

  static List<String> buildSubnetCandidates(
    Iterable<String> localIps, {
    int port = 8000,
    int maxSubnets = 2,
  }) {
    final orderedIps = localIps.toList()
      ..sort((a, b) => _subnetPriority(a).compareTo(_subnetPriority(b)));
    final seenPrefixes = <String>{};
    final selfIps = orderedIps.toSet();
    final urls = <String>[];

    for (final ip in orderedIps) {
      final parts = ip.split('.');
      if (parts.length != 4) continue;
      if (parts[0] == '127') continue;
      final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
      if (!seenPrefixes.add(prefix)) continue;
      if (seenPrefixes.length > maxSubnets) break;
      for (var host = 1; host <= 254; host++) {
        final candidateIp = '$prefix.$host';
        if (selfIps.contains(candidateIp)) continue;
        urls.add('http://$candidateIp:$port');
      }
    }
    return urls;
  }

  static int _subnetPriority(String ip) {
    if (ip.startsWith('10.')) return 0; // Umum dipakai Android Hotspot modern
    if (ip.startsWith('192.168.43.')) return 1; // Hotspot Android klasik
    if (ip.startsWith('192.168.')) return 2;
    if (ip.startsWith('172.')) return 3;
    return 4;
  }

  Future<bool> _probeDiscoveryEndpoint(
    http.Client probeClient,
    String candidateUrl,
    Duration perHostTimeout,
  ) async {
    try {
      final response = await probeClient
          .get(Uri.parse('$candidateUrl/'))
          .timeout(perHostTimeout);
      if (response.statusCode != 200) return false;
      final decoded = jsonDecode(response.body);
      return decoded is Map &&
          decoded['status'] == 'ok' &&
          decoded['service'] == 'Smart NFT Hidroponik Local API';
    } catch (_) {
      return false;
    }
  }

  Future<String?> discoverBackendServer({
    Duration udpTimeout = const Duration(milliseconds: 3500),
    Duration probeTimeout = const Duration(milliseconds: 450),
    List<String>? overrideCandidateUrls,
    bool skipUdp = false,
  }) async {
    if (!skipUdp) {
      final udpHit = await _listenUdpDiscoveryBeacon(udpTimeout);
      if (udpHit != null &&
          await _probeDiscoveryEndpoint(_client, udpHit, const Duration(seconds: 2))) {
        return udpHit;
      }
    }

    List<String> candidates;
    http.Client probeClient;
    var ownsClient = false;
    if (overrideCandidateUrls != null) {
      candidates = overrideCandidateUrls;
      probeClient = _client;
    } else {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final localIps = [
        for (final iface in interfaces)
          for (final addr in iface.addresses) addr.address,
      ];
      candidates = buildSubnetCandidates(localIps);
      probeClient = http.Client();
      ownsClient = true;
    }

    try {
      const batchSize = 32;
      for (var i = 0; i < candidates.length; i += batchSize) {
        final chunk = candidates.sublist(
          i,
          (i + batchSize).clamp(0, candidates.length),
        );
        final results = await Future.wait(
          chunk.map((url) async {
            final ok = await _probeDiscoveryEndpoint(
              probeClient,
              url,
              probeTimeout,
            );
            return ok ? url : null;
          }),
        );
        for (final found in results) {
          if (found != null) return found;
        }
      }
      return null;
    } finally {
      if (ownsClient) probeClient.close();
    }
  }

  Future<String?> _listenUdpDiscoveryBeacon(Duration udpTimeout) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        42100,
        reuseAddress: true,
      );
      final completer = Completer<String?>();
      late final StreamSubscription<RawSocketEvent> sub;
      sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket?.receive();
        if (datagram == null) return;
        final raw = utf8.decode(datagram.data, allowMalformed: true);
        final found = parseDiscoveryBeacon(raw);
        if (found != null && !completer.isCompleted) {
          completer.complete(found);
        }
      });
      final result = await completer.future.timeout(
        udpTimeout,
        onTimeout: () => null,
      );
      await sub.cancel();
      return result;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  ProvisioningReply _parseProvisioningReply(http.Response response) {
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(response.body);
      body = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on FormatException {
      body = <String, dynamic>{};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        body['message']?.toString() ??
            'ESP32 merespons HTTP ${response.statusCode}.',
      );
    }
    return ProvisioningReply.fromJson(body);
  }
}

class WifiScanNetwork {
  final String ssid;
  final int rssi;
  final bool secured;

  const WifiScanNetwork({
    required this.ssid,
    required this.rssi,
    required this.secured,
  });

  factory WifiScanNetwork.fromJson(Map<String, dynamic> json) =>
      WifiScanNetwork(
        ssid: json['ssid']?.toString() ?? '',
        rssi: (json['rssi'] as num?)?.toInt() ?? -90,
        secured: json['secured'] as bool? ?? true,
      );
}

class ProvisioningReply {
  final String status;
  final String? message;
  final bool? configured;
  final bool? wifiConnected;
  final bool? apActive;
  final String? apSsid;
  final String? apIp;

  const ProvisioningReply({
    required this.status,
    this.message,
    this.configured,
    this.wifiConnected,
    this.apActive,
    this.apSsid,
    this.apIp,
  });

  factory ProvisioningReply.fromJson(Map<String, dynamic> json) =>
      ProvisioningReply(
        status: json['status']?.toString() ?? 'unknown',
        message: json['message']?.toString(),
        configured: json['configured'] as bool?,
        wifiConnected: json['wifiConnected'] as bool?,
        apActive: json['apActive'] as bool?,
        apSsid: json['apSsid']?.toString(),
        apIp: json['apIp']?.toString(),
      );
}
