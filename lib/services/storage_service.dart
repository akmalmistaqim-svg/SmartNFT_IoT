import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/activity_log.dart';
import '../models/data_source_mode.dart';
import '../models/simulation_scenario.dart';

/// Layanan penyimpanan lokal menggunakan SharedPreferences.
/// Menyimpan riwayat aktivitas (maksimal 500 data), interval, skenario demo,
/// mode sumber data (Simulasi vs Backend API), dan Base URL Backend.
class StorageService {
  static const String _keyHistory = 'hydro_history_v1';
  static const String _keyInterval = 'hydro_interval_v1';
  static const String _keyScenario = 'hydro_scenario_v1';
  static const String _keySourceMode = 'hydro_source_mode_v1';
  static const String _keyBackendUrl = 'hydro_backend_url_v1';

  static const String defaultBackendUrl = 'http://10.136.131.10:8000';
  static const int maxHistoryCount = 500;

  final SharedPreferences _prefs;

  StorageService(this._prefs);

  static Future<StorageService> init() async {
    final prefs = await SharedPreferences.getInstance();
    return StorageService(prefs);
  }

  /// Memuat riwayat aktivitas yang tersimpan
  List<ActivityItem> loadHistory() {
    final jsonList = _prefs.getStringList(_keyHistory);
    if (jsonList == null || jsonList.isEmpty) {
      return _generateInitialHistory();
    }
    try {
      return jsonList
          .map((itemStr) => ActivityItem.fromJson(jsonDecode(itemStr)))
          .toList();
    } catch (_) {
      return _generateInitialHistory();
    }
  }

  /// Menyimpan riwayat aktivitas (dibatasi 500 entri terbaru)
  Future<void> saveHistory(List<ActivityItem> items) async {
    final capped = items.take(maxHistoryCount).toList();
    final jsonList = capped.map((item) => jsonEncode(item.toJson())).toList();
    await _prefs.setStringList(_keyHistory, jsonList);
  }

  /// Menghapus seluruh riwayat aktivitas
  Future<void> clearHistory() async {
    await _prefs.remove(_keyHistory);
  }

  /// Memuat interval pembaruan (default: 3 detik)
  int loadInterval() {
    return _prefs.getInt(_keyInterval) ?? 3;
  }

  /// Menyimpan interval pembaruan
  Future<void> saveInterval(int seconds) async {
    await _prefs.setInt(_keyInterval, seconds);
  }

  /// Memuat skenario yang tersimpan
  SimulationScenario loadScenario() {
    final id = _prefs.getString(_keyScenario) ?? 'normal';
    return SimulationScenario.fromId(id);
  }

  /// Menyimpan skenario
  Future<void> saveScenario(SimulationScenario scenario) async {
    await _prefs.setString(_keyScenario, scenario.id);
  }

  /// Memuat mode sumber data (default: Mode Simulasi Offline)
  DataSourceMode loadDataSourceMode() {
    final id = _prefs.getString(_keySourceMode) ?? DataSourceMode.simulation.id;
    return DataSourceMode.fromId(id);
  }

  /// Menyimpan mode sumber data
  Future<void> saveDataSourceMode(DataSourceMode mode) async {
    await _prefs.setString(_keySourceMode, mode.id);
  }

  /// Memuat Base URL Backend yang tersimpan
  String loadBackendUrl() {
    return _prefs.getString(_keyBackendUrl) ?? defaultBackendUrl;
  }

  /// Menyimpan Base URL Backend
  Future<void> saveBackendUrl(String url) async {
    await _prefs.setString(_keyBackendUrl, url);
  }

  /// Data riwayat awal jika belum pernah disimpan sebelumnya (sesuai acuan desain)
  List<ActivityItem> _generateInitialHistory() {
    final now = DateTime.now();
    return [
      ActivityItem(
        id: 'init-1',
        timestamp: now.subtract(const Duration(minutes: 2)),
        category: ActivityCategory.sensor,
        title: 'Data sensor diperbarui',
        description: 'Suhu udara dan kelembapan (DHT22)',
        formattedValue: '29,4 °C · 68%',
      ),
      ActivityItem(
        id: 'init-2',
        timestamp: now.subtract(const Duration(minutes: 5)),
        category: ActivityCategory.pump,
        title: 'Pompa simulasi dinyalakan',
        description: 'Debit simulasi naik setelah jeda singkat',
        formattedValue: '1,42 L/min',
      ),
      ActivityItem(
        id: 'init-3',
        timestamp: now.subtract(const Duration(minutes: 8)),
        category: ActivityCategory.system,
        title: 'Skenario diubah ke Normal',
        description: 'Diubah dari halaman Pengaturan',
        formattedValue: '',
      ),
      ActivityItem(
        id: 'init-4',
        timestamp: now.subtract(const Duration(minutes: 12)),
        category: ActivityCategory.warn,
        title: 'Aliran tidak terdeteksi (simulasi)',
        description: 'Pompa simulasi ON tetapi debit 0',
        formattedValue: '0,00 L/min',
      ),
      ActivityItem(
        id: 'init-5',
        timestamp: now.subtract(const Duration(minutes: 18)),
        category: ActivityCategory.pump,
        title: 'Pompa simulasi dimatikan',
        description: 'Debit simulasi turun ke 0',
        formattedValue: '0,00 L/min',
      ),
      ActivityItem(
        id: 'init-6',
        timestamp: now.subtract(const Duration(minutes: 25)),
        category: ActivityCategory.warn,
        title: 'Air tandon rendah (simulasi)',
        description: 'Periksa ketinggian air di tandon',
        formattedValue: 'RAW 912 ADC',
      ),
      ActivityItem(
        id: 'init-7',
        timestamp: now.subtract(const Duration(minutes: 32)),
        category: ActivityCategory.sensor,
        title: 'Suhu air diperbarui',
        description: 'DS18B20',
        formattedValue: '26,8 °C',
      ),
      ActivityItem(
        id: 'init-8',
        timestamp: now.subtract(const Duration(minutes: 40)),
        category: ActivityCategory.sensor,
        title: 'TDS diperbarui',
        description: 'TDS Meter V1.0 · belum terkalibrasi',
        formattedValue: '648 ppm',
      ),
      ActivityItem(
        id: 'init-9',
        timestamp: now.subtract(const Duration(minutes: 48)),
        category: ActivityCategory.sensor,
        title: 'Debit aliran diperbarui',
        description: 'YF-S201',
        formattedValue: '1,38 L/min',
      ),
    ];
  }
}
