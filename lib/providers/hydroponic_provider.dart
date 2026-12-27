import 'dart:async';

import 'package:flutter/material.dart';

import '../models/activity_log.dart';
import '../models/data_source_mode.dart';
import '../models/sensor_data.dart';
import '../models/simulation_scenario.dart';
import '../services/api_hydroponic_data_source.dart';
import '../services/hydroponic_data_source.dart';
import '../services/storage_service.dart';

/// Provider utama pengelola state hidroponik, simulasi offline, koneksi backend API,
/// timer pembaruan berkala, kontrol pompa, dan riwayat aktivitas.
class HydroponicProvider extends ChangeNotifier {
  final HydroponicDataSource dataSource;
  final ApiHydroponicDataSource apiDataSource;
  final StorageService storageService;

  Timer? _timer;
  int _tick = 0;
  bool _isDisposed = false;

  late HydroponicSnapshot _snapshot;
  bool _pumpOn = true;
  SimulationScenario _scenario = SimulationScenario.normal;
  int _intervalSeconds = 3;

  // State sumber data & backend API
  DataSourceMode _sourceMode = DataSourceMode.simulation;
  String _backendUrl = StorageService.defaultBackendUrl;
  bool _hasTelemetryData = true;
  List<HydroponicSnapshot> _remoteHistory = [];
  PumpDeviceState _pumpDeviceState = PumpDeviceState.idle();
  bool _isSyncing = false;
  bool _isSendingPumpCommand = false;
  bool _pumpAckTimedOut = false;
  Timer? _pumpAckTimer;
  String? _activePumpCommandId;
  DeviceStatus _deviceStatus = DeviceStatus.unknown();
  bool _isProvisioning = false;
  bool _isScanningWifi = false;
  bool _isDiscoveringBackend = false;
  bool _isSendingDeviceCommand = false;
  List<WifiScanNetwork> _scannedWifiNetworks = const [];
  ProvisioningReply? _provisioningReply;
  String? _provisioningError;
  DeviceActionState _deviceActionState = DeviceActionState.idle();
  String? _deviceCommandError;
  final Set<int> _loggedSensorEventIds = {};
  bool _isTestingConnection = false;
  String? _backendError;
  String? _connectionCheckMessage;
  bool? _connectionCheckSuccess;
  DateTime? _lastSyncAt;
  String? _lastLoggedAckKey;

  // Buffer data untuk mini flow chart di Beranda (20 titik terakhir)
  final List<double> _flowHistory = [];

  // Buffer riwayat aktivitas
  List<ActivityItem> _history = [];

  // Filter kategori riwayat yang sedang aktif
  ActivityCategory _historyFilter = ActivityCategory.all;

  // Feedback pesan snackbar
  String? _lastSnackbarMessage;

  HydroponicProvider({
    required this.dataSource,
    required this.storageService,
    ApiHydroponicDataSource? apiDataSource,
  }) : apiDataSource =
           apiDataSource ??
           ApiHydroponicDataSource(baseUrl: storageService.loadBackendUrl()) {
    _init();
  }

  // Getters umum
  HydroponicSnapshot get snapshot => _snapshot;
  bool get pumpOn => _pumpOn;
  SimulationScenario get scenario => _scenario;
  int get intervalSeconds => _intervalSeconds;
  List<double> get flowHistory => List.unmodifiable(_flowHistory);
  List<ActivityItem> get history => _getFilteredHistory();
  List<ActivityItem> get allHistory => List.unmodifiable(_history);
  ActivityCategory get historyFilter => _historyFilter;
  String? get lastSnackbarMessage => _lastSnackbarMessage;

  // Getters mode Backend API
  DataSourceMode get sourceMode => _sourceMode;
  bool get isBackendMode => _sourceMode == DataSourceMode.backendApi;
  String get backendUrl => _backendUrl;
  bool get hasTelemetryData => !isBackendMode || _hasTelemetryData;
  List<HydroponicSnapshot> get remoteHistory =>
      List.unmodifiable(_remoteHistory);
  PumpDeviceState get pumpDeviceState => _pumpDeviceState;
  bool get isSyncing => _isSyncing;
  bool get isSendingPumpCommand => _isSendingPumpCommand;
  bool get isTestingConnection => _isTestingConnection;
  String? get backendError => _backendError;
  String? get connectionCheckMessage => _connectionCheckMessage;
  bool? get connectionCheckSuccess => _connectionCheckSuccess;
  DateTime? get lastSyncAt => _lastSyncAt;
  DeviceStatus get deviceStatus => _deviceStatus;
  bool get isDeviceOnline => _deviceStatus.isOnline;
  bool get isPumpAckTimedOut => _pumpAckTimedOut;
  bool get isPumpAckPending =>
      _pumpDeviceState.ackStatus == 'pending' && !_pumpAckTimedOut;
  bool get canSendPumpCommand => !_isSendingPumpCommand && !isPumpAckPending;
  bool get isProvisioning => _isProvisioning;
  bool get isScanningWifi => _isScanningWifi;
  bool get isDiscoveringBackend => _isDiscoveringBackend;
  bool get isSendingDeviceCommand => _isSendingDeviceCommand;
  List<WifiScanNetwork> get scannedWifiNetworks =>
      List.unmodifiable(_scannedWifiNetworks);
  ProvisioningReply? get provisioningReply => _provisioningReply;
  String? get provisioningError => _provisioningError;
  DeviceActionState get deviceActionState => _deviceActionState;
  String? get deviceCommandError => _deviceCommandError;

  /// API key hanya berada di memori sesi; tidak ditulis ke SharedPreferences.
  int _apiKeyResetCounter = 0;
  String get apiControlKey => apiDataSource.apiControlKey;
  int get apiKeyResetCounter => _apiKeyResetCounter;

  void setApiControlKey(String value) {
    apiDataSource.updateApiControlKey(value);
  }

  void clearApiControlKey() {
    if (apiDataSource.apiControlKey.isEmpty) return;
    apiDataSource.updateApiControlKey('');
    _apiKeyResetCounter++;
    if (!_isDisposed) notifyListeners();
  }

  /// Target state perintah pompa berikutnya saat menekan tombol pompa di Mode Backend API.
  bool get effectivePumpControlState {
    if (!isBackendMode) return _pumpOn;
    return _pumpOn;
  }

  // Hitungan untuk masing-masing filter
  int get countAll => _history.length;
  int get countSensor =>
      _history.where((e) => e.category == ActivityCategory.sensor).length;
  int get countPump =>
      _history.where((e) => e.category == ActivityCategory.pump).length;
  int get countWarn =>
      _history.where((e) => e.category == ActivityCategory.warn).length;

  void _init() {
    _intervalSeconds = storageService.loadInterval();
    _scenario = storageService.loadScenario();
    _history = storageService.loadHistory();
    _sourceMode = storageService.loadDataSourceMode();
    _backendUrl = storageService.loadBackendUrl();
    apiDataSource.updateBaseUrl(_backendUrl);

    if (isBackendMode) {
      _snapshot = HydroponicSnapshot.empty();
      _pumpOn = false;
      _hasTelemetryData = false;
      _flowHistory.clear();
      _remoteHistory = [];
      unawaited(syncFromBackend());
    } else {
      _snapshot = dataSource.getCurrentSnapshot();
      _pumpOn = _snapshot.pumpOn;
      _hasTelemetryData = true;
      _initSimulationFlowHistory();
    }

    _startTimer();
  }

  void _initSimulationFlowHistory() {
    _flowHistory.clear();
    for (int i = 0; i < 20; i++) {
      _flowHistory.add(1.38 + (i % 5) * 0.02);
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      Duration(seconds: _intervalSeconds),
      (_) => _onTimerTick(),
    );
  }

  void _onTimerTick() {
    if (_isDisposed) return;

    if (isBackendMode) {
      unawaited(syncFromBackend());
      return;
    }

    _tick++;
    final next = dataSource.getNextSnapshot(
      pumpOn: _pumpOn,
      scenario: _scenario,
      tick: _tick,
    );

    _snapshot = next;
    _hasTelemetryData = true;

    // Perbarui riwayat mini chart flow (maksimal 20 titik)
    _flowHistory.add(next.flowLpm);
    if (_flowHistory.length > 20) {
      _flowHistory.removeAt(0);
    }

    notifyListeners();
  }

  /// Mengambil data telemetri terbaru + riwayat 20 titik + state pompa dari backend.
  Future<void> syncFromBackend() async {
    if (_isDisposed || !isBackendMode || _isSyncing) return;

    _isSyncing = true;
    try {
      final bundle = await apiDataSource.fetchLatestBundle(limit: 20);
      if (_isDisposed || !isBackendMode) return;

      _backendError = null;
      _lastSyncAt = DateTime.now();
      _deviceStatus = bundle.deviceStatus;
      _updatePumpDeviceState(
        bundle.pumpState,
        snapshot: bundle.snapshot,
        hasTelemetryData: bundle.hasData,
      );
      _recordSensorNotifications(
        bundle.deviceStatus.notifications,
        bundle.snapshot.isSimulated,
      );

      _hasTelemetryData = bundle.hasData;
      if (bundle.hasData) {
        _snapshot = bundle.snapshot;
        _remoteHistory = bundle.history;
        _flowHistory
          ..clear()
          ..addAll(bundle.history.map((e) => e.flowLpm));
      } else {
        _snapshot = bundle.snapshot;
        _remoteHistory = [];
        _flowHistory.clear();
      }
    } catch (e) {
      if (_isDisposed || !isBackendMode) return;
      _backendError = e.toString();
    } finally {
      _isSyncing = false;
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  void _updatePumpDeviceState(
    PumpDeviceState state, {
    required HydroponicSnapshot snapshot,
    required bool hasTelemetryData,
  }) {
    _pumpDeviceState = state;
    if (state.ackStatus == 'pending') {
      if (_activePumpCommandId != state.commandId) {
        _activePumpCommandId = state.commandId;
        _pumpAckTimedOut = false;
      }
      _armPumpAckTimeout(state);
      return;
    }
    _pumpAckTimer?.cancel();
    _pumpAckTimer = null;
    _activePumpCommandId = null;
    _pumpAckTimedOut = false;
    if (state.hasCommand && state.actualPumpOn != null) {
      final ackTime = state.ackAt;
      final telemetryOverridesAfterReboot =
          hasTelemetryData &&
          ackTime != null &&
          snapshot.timestamp.difference(ackTime).inSeconds >= 3 &&
          snapshot.pumpOn != state.actualPumpOn;
      // Hanya ACK ESP32 (atau telemetri yang jauh lebih baru pasca-reboot) yang mengubah state aktual.
      _pumpOn = telemetryOverridesAfterReboot
          ? snapshot.pumpOn
          : state.actualPumpOn!;
    } else if (hasTelemetryData) {
      // Saat belum ada perintah maupun saat perintah terakhir timeout/tanpa actualPumpOn,
      // ikuti telemetri terbaru yang masuk setelah perintah tersebut.
      final referenceTime = state.createdAt ?? state.ackAt;
      final isFreshAfterCommand =
          !state.hasCommand ||
          referenceTime == null ||
          snapshot.timestamp.difference(referenceTime).inSeconds >= 0;
      if (isFreshAfterCommand) {
        _pumpOn = snapshot.pumpOn;
      }
    }
    _logPumpAckIfChanged(state, snapshot.isSimulated);
  }

  void _armPumpAckTimeout(PumpDeviceState state) {
    _pumpAckTimer?.cancel();
    final createdAt = state.createdAt ?? DateTime.now();
    final elapsed = DateTime.now().difference(createdAt).inMilliseconds;
    final remaining = (10000 - elapsed).clamp(0, 10000);
    if (remaining == 0) {
      _markPumpAckTimeout(state.commandId);
      return;
    }
    _pumpAckTimer = Timer(Duration(milliseconds: remaining), () {
      if (_isDisposed ||
          _pumpDeviceState.commandId != state.commandId ||
          _pumpDeviceState.ackStatus != 'pending') {
        return;
      }
      _markPumpAckTimeout(state.commandId);
    });
  }

  void _markPumpAckTimeout(String? commandId) {
    if (_pumpAckTimedOut || commandId == null) return;
    _pumpAckTimedOut = true;
    _addHistoryItem(
      ActivityItem(
        id: 'pump-timeout-$commandId',
        timestamp: DateTime.now(),
        category: ActivityCategory.warn,
        title: 'ACK pompa tidak diterima',
        description:
            'ESP32 belum mengonfirmasi perintah $commandId dalam 10 detik. Status aktual tetap ${_pumpOn ? 'ON' : 'OFF'}.',
        formattedValue: 'Timeout 10 detik',
        isSimulated: _snapshot.isSimulated,
      ),
    );
    if (!_isDisposed) notifyListeners();
    if (isBackendMode && !_isDisposed && !_isSyncing) {
      unawaited(syncFromBackend());
    }
  }

  void _recordSensorNotifications(List<SensorEvent> events, bool isSimulated) {
    for (final event in events) {
      if (event.eventId == 0 || !_loggedSensorEventIds.add(event.eventId)) {
        continue;
      }
      final isFault =
          event.status == 'disconnected' ||
          event.status == 'suspected_disconnected';
      _addHistoryItem(
        ActivityItem(
          id: 'sensor-event-${event.eventId}',
          timestamp: event.createdAt,
          category: isFault ? ActivityCategory.warn : ActivityCategory.sensor,
          title: event.message,
          description: '${event.sensorKey} · ${event.status}',
          formattedValue: event.severity.toUpperCase(),
          isSimulated: event.isSimulated || isSimulated,
        ),
      );
    }
  }

  void _logPumpAckIfChanged(PumpDeviceState state, bool isSimulated) {
    if (!state.hasCommand ||
        state.commandId == null ||
        state.ackStatus == 'pending' ||
        state.ackStatus == 'idle') {
      return;
    }

    final ackKey = '${state.commandId}:${state.ackStatus}';
    if (_lastLoggedAckKey == ackKey) return;
    _lastLoggedAckKey = ackKey;

    final category = state.ackStatus == 'hardware_not_connected'
        ? ActivityCategory.warn
        : ActivityCategory.pump;
    final relayText = state.actualPumpOn == null
        ? '-'
        : (state.actualPumpOn! ? 'ON' : 'OFF');
    final ackLabel = switch (state.ackStatus) {
      'command_received' => 'Pompa terkonfirmasi',
      'hardware_not_connected' => 'Relay belum terpasang',
      'timeout' => 'Perintah pompa timeout',
      'superseded' => 'Perintah diganti',
      _ => 'Status pompa: ${state.ackStatus}',
    };

    _addHistoryItem(
      ActivityItem(
        id: 'ack-${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        category: category,
        title: ackLabel,
        description:
            state.note ?? 'Perintah ${state.desiredPumpState} ke ESP32',
        formattedValue: relayText,
        isSimulated: isSimulated,
      ),
    );
  }

  /// Ubah sumber data antara Mode Simulasi Offline vs Mode Backend API / ESP32.
  Future<void> setDataSourceMode(DataSourceMode mode) async {
    if (_sourceMode == mode) return;
    _sourceMode = mode;
    await storageService.saveDataSourceMode(mode);

    _backendError = null;
    _connectionCheckMessage = null;
    _connectionCheckSuccess = null;

    _addHistoryItem(
      ActivityItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
        category: ActivityCategory.system,
        title: 'Sumber data: ${mode.label}',
        description: 'Diubah dari halaman Pengaturan',
        isSimulated: mode == DataSourceMode.simulation,
      ),
    );

    if (mode == DataSourceMode.simulation) {
      dataSource.reset();
      _tick = 0;
      _pumpOn = true;
      _snapshot = dataSource.getCurrentSnapshot();
      _hasTelemetryData = true;
      _pumpAckTimer?.cancel();
      _pumpAckTimedOut = false;
      _pumpDeviceState = PumpDeviceState.idle();
      _deviceStatus = DeviceStatus.unknown();
      _initSimulationFlowHistory();
      _startTimer();
      notifyListeners();
    } else {
      _snapshot = HydroponicSnapshot.empty();
      _pumpOn = false;
      _hasTelemetryData = false;
      _remoteHistory = [];
      _flowHistory.clear();
      _pumpAckTimer?.cancel();
      _pumpAckTimedOut = false;
      _pumpDeviceState = PumpDeviceState.idle();
      _deviceStatus = DeviceStatus.unknown();
      _startTimer();
      notifyListeners();
      await syncFromBackend();
    }
  }

  /// Simpan Base URL backend baru ke SharedPreferences.
  Future<bool> saveBackendUrl(String rawUrl) async {
    if (!ApiHydroponicDataSource.isValidBaseUrl(rawUrl)) {
      _connectionCheckSuccess = false;
      _connectionCheckMessage =
          'Format URL tidak valid. Contoh: http://192.168.1.16:8000';
      notifyListeners();
      return false;
    }

    final normalized = ApiHydroponicDataSource.normalizeBaseUrl(rawUrl);
    _backendUrl = normalized;
    apiDataSource.updateBaseUrl(normalized);
    await storageService.saveBackendUrl(normalized);

    _backendError = null;
    _connectionCheckSuccess = null;
    _connectionCheckMessage = null;
    notifyListeners();

    if (isBackendMode) {
      await syncFromBackend();
    }
    return true;
  }

  Future<ProvisioningReply> sendDeviceWifiConfig({
    required String ssid,
    required String password,
    required String backendBaseUrl,
  }) => _runProvisioning(
    () => apiDataSource.sendProvisioningConfig(
      ssid: ssid,
      password: password,
      backendBaseUrl: backendBaseUrl,
    ),
  );

  Future<ProvisioningReply> refreshDeviceProvisioningStatus() =>
      _runProvisioning(apiDataSource.getProvisioningStatus);

  Future<ProvisioningReply> finishDeviceProvisioning({
    bool allowDeferredConnect = false,
  }) => _runProvisioning(
    () => apiDataSource.finishProvisioning(
      allowDeferredConnect: allowDeferredConnect,
    ),
  );

  Future<List<WifiScanNetwork>> scanDeviceWifiNetworks() async {
    _isScanningWifi = true;
    _provisioningError = null;
    notifyListeners();
    try {
      final nets = await apiDataSource.scanProvisioningWifi();
      _scannedWifiNetworks = nets;
      return nets;
    } catch (error) {
      _provisioningError = error.toString();
      rethrow;
    } finally {
      _isScanningWifi = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  Future<BackendConnectionResult> discoverBackendUrl({
    List<String>? overrideCandidateUrls,
    bool skipUdp = false,
  }) async {
    _isDiscoveringBackend = true;
    _isTestingConnection = true;
    _connectionCheckSuccess = null;
    _connectionCheckMessage = 'Mencari server backend otomatis di jaringan…';
    notifyListeners();

    try {
      final discovered = await apiDataSource.discoverBackendServer(
        overrideCandidateUrls: overrideCandidateUrls,
        skipUdp: skipUdp,
      );
      if (_isDisposed) {
        return const BackendConnectionResult(
          success: false,
          message: 'Sesi dibatalkan.',
        );
      }
      if (discovered == null) {
        const result = BackendConnectionResult(
          success: false,
          message:
              'Server belum ditemukan otomatis. Pastikan backend berjalan di laptop & berada di Wi-Fi / Hotspot yang sama.',
        );
        _connectionCheckSuccess = false;
        _connectionCheckMessage = result.message;
        return result;
      }

      final normalized = ApiHydroponicDataSource.normalizeBaseUrl(discovered);
      _backendUrl = normalized;
      apiDataSource.updateBaseUrl(normalized);
      await storageService.saveBackendUrl(normalized);
      _backendError = null;
      _connectionCheckSuccess = true;
      _connectionCheckMessage = 'Server ditemukan otomatis: $normalized';

      if (isBackendMode) {
        await syncFromBackend();
      }
      return BackendConnectionResult(
        success: true,
        message: 'Server ditemukan otomatis: $normalized',
      );
    } finally {
      _isDiscoveringBackend = false;
      _isTestingConnection = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  Future<DeviceActionState> triggerRemoteSetupAp({
    Duration pollDelay = const Duration(milliseconds: 1100),
    int maxPollAttempts = 6,
  }) => _runRemoteDeviceCommand(
    action: 'open_setup_ap',
    pollDelay: pollDelay,
    maxPollAttempts: maxPollAttempts,
  );

  Future<DeviceActionState> triggerRemoteOtaCheck({
    String? otaBaseUrl,
    Duration pollDelay = const Duration(milliseconds: 1100),
    int maxPollAttempts = 6,
  }) => _runRemoteDeviceCommand(
    action: 'check_ota',
    otaBaseUrl: otaBaseUrl,
    pollDelay: pollDelay,
    maxPollAttempts: maxPollAttempts,
  );

  Future<DeviceActionState> _runRemoteDeviceCommand({
    required String action,
    String? otaBaseUrl,
    Duration pollDelay = const Duration(milliseconds: 1100),
    int maxPollAttempts = 6,
  }) async {
    _isSendingDeviceCommand = true;
    _deviceCommandError = null;
    notifyListeners();
    try {
      var latest = await apiDataSource.sendDeviceCommand(
        action: action,
        otaBaseUrl: otaBaseUrl,
      );
      _deviceActionState = latest;
      if (!_isDisposed) notifyListeners();

      for (var i = 0; i < maxPollAttempts && !_isDisposed; i++) {
        if (latest.ackStatus != 'pending') break;
        await Future<void>.delayed(pollDelay);
        if (_isDisposed) break;
        try {
          latest = await apiDataSource.fetchLatestDeviceCommand();
          _deviceActionState = latest;
          if (!_isDisposed) notifyListeners();
        } catch (_) {
          // Abaikan error polling sesaat; biarkan loop mencoba ulang.
        }
      }

      if (action == 'open_setup_ap' && latest.ackStatus == 'executed') {
        _pumpOn = false;
      }

      _addHistoryItem(
        ActivityItem(
          id: 'dev-${DateTime.now().millisecondsSinceEpoch}',
          timestamp: DateTime.now(),
          category: ActivityCategory.system,
          title: action == 'open_setup_ap'
              ? 'Perintah buka SmartNFT-Setup'
              : 'Cek update firmware OTA',
          description:
              latest.note ?? 'Status perintah (${latest.ackStatus})',
          formattedValue: latest.ackStatus.toUpperCase(),
          isSimulated: false,
        ),
      );
      return latest;
    } catch (error) {
      _deviceCommandError = error.toString();
      rethrow;
    } finally {
      _isSendingDeviceCommand = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  Future<ProvisioningReply> _runProvisioning(
    Future<ProvisioningReply> Function() action,
  ) async {
    _isProvisioning = true;
    _provisioningError = null;
    notifyListeners();
    try {
      final reply = await action();
      _provisioningReply = reply;
      return reply;
    } catch (error) {
      _provisioningError = error.toString();
      rethrow;
    } finally {
      _isProvisioning = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  /// Uji koneksi HTTP ke server backend (sekaligus menyimpan URL bila valid).
  Future<BackendConnectionResult> testBackendConnection([
    String? rawUrl,
  ]) async {
    if (rawUrl != null) {
      if (!ApiHydroponicDataSource.isValidBaseUrl(rawUrl)) {
        const result = BackendConnectionResult(
          success: false,
          message:
              'Format Base URL tidak valid (contoh: http://10.136.131.10:8000)',
        );
        _connectionCheckSuccess = false;
        _connectionCheckMessage = result.message;
        notifyListeners();
        return result;
      }
      final normalized = ApiHydroponicDataSource.normalizeBaseUrl(rawUrl);
      _backendUrl = normalized;
      apiDataSource.updateBaseUrl(normalized);
      await storageService.saveBackendUrl(normalized);
    }

    _isTestingConnection = true;
    notifyListeners();

    final result = await apiDataSource.checkConnection();
    if (_isDisposed) return result;

    _isTestingConnection = false;
    _connectionCheckSuccess = result.success;
    _connectionCheckMessage = result.message;
    if (result.success) {
      _backendError = null;
    }
    notifyListeners();

    if (result.success && isBackendMode) {
      await syncFromBackend();
    }
    return result;
  }

  /// Toggle status pompa: simulasi lokal ATAU kirim `POST /api/pump/command` ke backend.
  Future<String> togglePump() async {
    if (isPumpAckPending) {
      return 'Menunggu ACK; perintah pompa berikutnya dikunci sementara.';
    }
    if (isBackendMode) {
      return _togglePumpBackend();
    }

    _pumpOn = !_pumpOn;
    final message = _pumpOn
        ? 'Pompa simulasi dinyalakan'
        : 'Pompa simulasi dimatikan';

    _lastSnackbarMessage = message;

    // Catat ke riwayat
    final item = ActivityItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
      category: ActivityCategory.pump,
      title: message,
      description: _pumpOn
          ? 'Debit simulasi naik setelah jeda singkat'
          : 'Debit simulasi turun ke 0',
      formattedValue: _pumpOn ? '1,42 L/min' : '0,00 L/min',
    );
    _addHistoryItem(item);

    // Paksa update snapshot berikutnya
    _onTimerTick();

    return message;
  }

  Future<String> _togglePumpBackend() async {
    if (!canSendPumpCommand) {
      return isPumpAckPending
          ? 'Menunggu konfirmasi ESP32 sebelum perintah berikutnya.'
          : 'Perintah sebelumnya masih dikirim...';
    }

    final targetOn = !effectivePumpControlState;
    final desiredStr = targetOn ? 'ON' : 'OFF';

    _isSendingPumpCommand = true;
    notifyListeners();

    try {
      final state = await apiDataSource.sendPumpCommand(pumpOn: targetOn);
      if (_isDisposed) return '';

      _backendError = null;
      _updatePumpDeviceState(
        state,
        snapshot: _snapshot,
        hasTelemetryData: _hasTelemetryData,
      );
      final message = 'Perintah pompa $desiredStr dikirim (${state.ackStatus})';
      _lastSnackbarMessage = message;

      _addHistoryItem(
        ActivityItem(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          timestamp: DateTime.now(),
          category: ActivityCategory.pump,
          title: 'Perintah pompa $desiredStr dikirim',
          description: 'Menunggu konfirmasi ESP32 (${state.commandId ?? '-'})',
          formattedValue: 'ack: ${state.ackStatus}',
          isSimulated: _snapshot.isSimulated,
        ),
      );

      _isSendingPumpCommand = false;
      notifyListeners();

      // Sinkronkan segera agar status terbaru cepat terlihat
      unawaited(syncFromBackend());
      return message;
    } catch (e) {
      if (_isDisposed) return '';
      _isSendingPumpCommand = false;
      _backendError = e.toString();
      final errMsg = 'Gagal mengirim perintah pompa: $e';
      _lastSnackbarMessage = errMsg;
      notifyListeners();
      return errMsg;
    }
  }

  /// Ubah skenario simulasi (aktif untuk Mode Simulasi Offline).
  Future<void> setScenario(SimulationScenario newScenario) async {
    if (_scenario == newScenario) return;
    _scenario = newScenario;
    await storageService.saveScenario(newScenario);

    if (!isBackendMode) {
      _tick = 0;
      if (newScenario == SimulationScenario.flowPumpOff) {
        _pumpOn = false;
      } else if (newScenario == SimulationScenario.normal ||
          newScenario == SimulationScenario.noFlow) {
        _pumpOn = true;
      }
      _pumpAckTimer?.cancel();
      _pumpAckTimedOut = false;
      _activePumpCommandId = null;
      if (newScenario == SimulationScenario.ackTimeout) {
        _activePumpCommandId = 'SIM-ACK-TIMEOUT';
        _pumpDeviceState = PumpDeviceState(
          hasCommand: true,
          commandId: _activePumpCommandId,
          desiredPumpState: _pumpOn ? 'OFF' : 'ON',
          desiredPumpOn: !_pumpOn,
          ackStatus: 'pending',
          note: 'SIMULASI: tidak ada ACK ESP32',
          createdAt: DateTime.now(),
        );
        _armPumpAckTimeout(_pumpDeviceState);
      } else {
        _pumpDeviceState = PumpDeviceState.idle();
      }
    }

    // Catat perubahan skenario dengan label SIMULASI yang jelas.
    ActivityItem logItem;
    if (newScenario.isDanger || newScenario.isWarning) {
      logItem = ActivityItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
        category: ActivityCategory.warn,
        title: newScenario.label,
        description: newScenario.description,
        formattedValue: 'SIMULASI',
      );
    } else if (newScenario == SimulationScenario.noFlow) {
      logItem = ActivityItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
        category: ActivityCategory.warn,
        title: newScenario.label,
        description: newScenario.description,
        formattedValue: 'SIMULASI',
      );
    } else {
      logItem = ActivityItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
        category: ActivityCategory.system,
        title: newScenario.label,
        description: newScenario.description,
        formattedValue: 'SIMULASI',
      );
    }
    _addHistoryItem(logItem);

    if (!isBackendMode) {
      _onTimerTick();
    } else {
      notifyListeners();
    }
  }

  /// Ubah interval pembaruan / polling (3s, 5s, 10s).
  Future<void> setIntervalSeconds(int seconds) async {
    if (_intervalSeconds == seconds) return;
    _intervalSeconds = seconds;
    await storageService.saveInterval(seconds);
    _startTimer();
    notifyListeners();
  }

  /// Ubah filter kategori riwayat.
  void setHistoryFilter(ActivityCategory filter) {
    _historyFilter = filter;
    notifyListeners();
  }

  List<ActivityItem> _getFilteredHistory() {
    if (_historyFilter == ActivityCategory.all) {
      return List.unmodifiable(_history);
    }
    return _history.where((item) => item.category == _historyFilter).toList();
  }

  void _addHistoryItem(ActivityItem item) {
    _history.insert(0, item);
    if (_history.length > StorageService.maxHistoryCount) {
      _history.removeLast();
    }
    storageService.saveHistory(_history);
    notifyListeners();
  }

  /// Reset simulasi ke kondisi awal (Normal, Pompa ON).
  Future<void> resetSimulation() async {
    dataSource.reset();
    _pumpOn = true;
    _scenario = SimulationScenario.normal;
    _tick = 0;
    await storageService.saveScenario(SimulationScenario.normal);

    if (!isBackendMode) {
      _snapshot = dataSource.getCurrentSnapshot();
      _hasTelemetryData = true;
      _initSimulationFlowHistory();
    }

    _startTimer();
    notifyListeners();
  }

  /// Hapus seluruh riwayat aktivitas.
  Future<void> clearHistory() async {
    _history.clear();
    _lastLoggedAckKey = null;
    await storageService.clearHistory();
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _timer?.cancel();
    _pumpAckTimer?.cancel();
    super.dispose();
  }
}
