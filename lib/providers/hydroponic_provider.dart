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
  }) : apiDataSource = apiDataSource ??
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

  /// Target state perintah pompa berikutnya saat menekan tombol pompa di Mode Backend API.
  bool get effectivePumpControlState {
    if (!isBackendMode) return _pumpOn;
    if (_pumpDeviceState.hasCommand) return _pumpDeviceState.desiredPumpOn;
    return _snapshot.pumpOn;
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
      _pumpDeviceState = bundle.pumpState;
      _logPumpAckIfChanged(bundle.pumpState, bundle.snapshot.isSimulated);

      _hasTelemetryData = bundle.hasData;
      if (bundle.hasData) {
        _snapshot = bundle.snapshot;
        _pumpOn = bundle.snapshot.pumpOn;
        _remoteHistory = bundle.history;
        _flowHistory
          ..clear()
          ..addAll(bundle.history.map((e) => e.flowLpm));
      } else {
        _snapshot = bundle.snapshot;
        _pumpOn = bundle.pumpState.actualPumpOn ?? false;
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
    final relayText =
        state.actualRelayState ?? (state.actualPumpOn == true ? 'RELAY_ON' : 'RELAY_OFF');

    _addHistoryItem(
      ActivityItem(
        id: 'ack-${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        category: category,
        title: 'Konfirmasi ESP32: ${state.ackStatus}',
        description: state.note ??
            'Perintah ${state.desiredPumpState} (${state.commandId})',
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
      _pumpDeviceState = PumpDeviceState.idle();
      _initSimulationFlowHistory();
      _startTimer();
      notifyListeners();
    } else {
      _snapshot = HydroponicSnapshot.empty();
      _pumpOn = false;
      _hasTelemetryData = false;
      _remoteHistory = [];
      _flowHistory.clear();
      _pumpDeviceState = PumpDeviceState.idle();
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

  /// Uji koneksi HTTP ke server backend (sekaligus menyimpan URL bila valid).
  Future<BackendConnectionResult> testBackendConnection([String? rawUrl]) async {
    if (rawUrl != null) {
      if (!ApiHydroponicDataSource.isValidBaseUrl(rawUrl)) {
        const result = BackendConnectionResult(
          success: false,
          message: 'Format Base URL tidak valid (contoh: http://192.168.1.16:8000)',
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
    if (_isSendingPumpCommand) {
      return 'Perintah sebelumnya masih diproses...';
    }

    final targetOn = !effectivePumpControlState;
    final desiredStr = targetOn ? 'ON' : 'OFF';

    _isSendingPumpCommand = true;
    notifyListeners();

    try {
      final state = await apiDataSource.sendPumpCommand(pumpOn: targetOn);
      if (_isDisposed) return '';

      _pumpDeviceState = state;
      _backendError = null;
      final message =
          'Perintah pompa $desiredStr dikirim (${state.ackStatus})';
      _lastSnackbarMessage = message;

      _addHistoryItem(
        ActivityItem(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          timestamp: DateTime.now(),
          category: ActivityCategory.pump,
          title: 'Perintah pompa $desiredStr dikirim',
          description:
              'Menunggu konfirmasi ESP32 (${state.commandId ?? '-'})',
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

    // Catat log perubahan skenario
    ActivityItem logItem;
    if (newScenario == SimulationScenario.lowWater) {
      logItem = ActivityItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
        category: ActivityCategory.warn,
        title: 'Air tandon rendah (simulasi)',
        description: 'Periksa ketinggian air di tandon',
        formattedValue: 'RAW 912 ADC',
      );
    } else if (newScenario == SimulationScenario.noFlow) {
      logItem = ActivityItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
        category: ActivityCategory.warn,
        title: 'Aliran tidak terdeteksi (simulasi)',
        description: 'Pompa simulasi ON tetapi debit 0',
        formattedValue: '0,00 L/min',
      );
    } else {
      logItem = ActivityItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
        category: ActivityCategory.system,
        title: 'Skenario diubah ke Normal',
        description: 'Diubah dari halaman Pengaturan',
        formattedValue: '',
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
    super.dispose();
  }
}
