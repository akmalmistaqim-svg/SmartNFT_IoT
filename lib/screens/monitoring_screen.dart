import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/sensor_data.dart';
import '../models/simulation_scenario.dart';
import '../providers/hydroponic_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_header.dart';
import '../widgets/demo_banner.dart';
import '../widgets/monitoring_chart.dart';
import '../widgets/sensor_detail_card.dart';

/// Halaman Monitoring Sensor — Menyajikan visualisasi grafik interaktif dan
/// rincian teknis lengkap setiap modul sensor fisik dalam sistem NFT.
class MonitoringScreen extends StatelessWidget {
  final ScrollController? scrollController;

  const MonitoringScreen({
    super.key,
    this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<HydroponicProvider>(
      builder: (context, provider, child) {
        final snapshot = provider.snapshot;
        final isBackend = provider.isBackendMode;
        final hasData = provider.hasTelemetryData;
        final timeRef = isBackend && provider.lastSyncAt != null
            ? provider.lastSyncAt!
            : snapshot.timestamp;
        final timeString = DateFormat('HH:mm:ss').format(timeRef);

        final bool isLowWater = isBackend
            ? (hasData &&
                snapshot.isSensorValid('waterLevel') &&
                snapshot.systemStatus == SystemStatus.needCheck)
            : provider.scenario == SimulationScenario.lowWater;

        final bool effectivePumpOn = isBackend
            ? (provider.pumpDeviceState.actualPumpOn ??
                (hasData ? snapshot.pumpOn : false))
            : provider.pumpOn;

        final bool airValid = hasData && snapshot.isSensorValid('dht22');
        final bool waterValid = hasData && snapshot.isSensorValid('ds18b20');
        final bool tdsValid = hasData && snapshot.isSensorValid('tds');
        final bool levelValid = hasData && snapshot.isSensorValid('waterLevel');
        final bool flowValid = hasData && snapshot.isSensorValid('flow');

        final String badgeLabel = !isBackend
            ? 'DEMO'
            : (!hasData
                ? 'EMPTY'
                : (snapshot.isSimulated ? 'API·SIM' : 'ESP32'));
        final Color badgeColor = !isBackend
            ? AppColors.primaryDark
            : (hasData && !snapshot.isSimulated
                ? AppColors.primary
                : AppColors.primaryDark);

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Header Card ber-body terstruktur
                  AppHeader(
                    title: 'Monitoring Sensor',
                    subtitle: isBackend
                        ? 'Data dari server backend lokal (:8000)'
                        : 'Data simulasi untuk pratinjau aplikasi',
                    icon: Icons.show_chart_rounded,
                    badgeText: badgeLabel,
                    badgeBgColor: badgeColor,
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 6),

                        // Banner Mode Monitoring
                        if (!isBackend)
                          const DemoBanner(
                            description: 'Nilai belum berasal dari ESP32.',
                          )
                        else if (provider.backendError != null)
                          DemoBanner(
                            title: 'KONEKSI BACKEND TERPUTUS',
                            description: provider.backendError!,
                            icon: Icons.cloud_off_rounded,
                            backgroundColor: AppColors.dangerBg,
                            borderColor: AppColors.danger,
                            foregroundColor: AppColors.dangerText,
                          )
                        else if (!hasData)
                          const DemoBanner(
                            title: 'MODE BACKEND · BELUM ADA DATA',
                            description:
                                'Menunggu ESP32 mengirim pembacaan pertama ke /api/telemetry.',
                            icon: Icons.hourglass_top_rounded,
                            backgroundColor: AppColors.warningBg,
                            borderColor: AppColors.warning,
                            foregroundColor: AppColors.warningText,
                          )
                        else
                          DemoBanner(
                            title: snapshot.isSimulated
                                ? 'MODE BACKEND · SIMULASI ESP32'
                                : 'MODE BACKEND · DATA SENSOR ESP32',
                            description: snapshot.isSimulated
                                ? 'ESP32 sedang mengirim data simulasi via backend lokal.'
                                : 'Menampilkan pembacaan terbaru dari ESP32 via backend lokal.',
                            icon: snapshot.isSimulated
                                ? Icons.developer_board_rounded
                                : Icons.sensors_rounded,
                          ),
                        const SizedBox(height: 16),

                        // Grafik interaktif lengkap
                        MonitoringChart(
                          currentSnapshot: snapshot,
                          remoteHistory: provider.remoteHistory,
                          isBackendMode: isBackend,
                          hasTelemetryData: hasData,
                        ),
                        const SizedBox(height: 20),

                        // Bagian Detail Sensor
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Detail sensor',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            Text(
                              'Diperbarui $timeString',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // Kartu 1: Suhu Udara
                        SensorDetailCard(
                          icon: Icons.device_thermostat_rounded,
                          title: 'Suhu udara',
                          hardwareModel: 'DHT22',
                          value: airValid
                              ? snapshot.airTemperatureC
                                  .toStringAsFixed(1)
                                  .replaceAll('.', ',')
                              : '--',
                          unit: '°C',
                          badgeLabel: _detailBadge(hasData, airValid, snapshot.isSimulated, isBackend),
                          badgeColor: _detailBadgeColor(hasData, airValid, snapshot.isSimulated, isBackend),
                          calibrationNote: !hasData
                              ? 'Belum ada data dari backend'
                              : (!airValid
                                  ? 'Sensor DHT22 tidak aktif / NaN'
                                  : (snapshot.isSimulated
                                      ? 'Rentang simulasi 27–34 °C'
                                      : 'Pembacaan aktif DHT22')),
                        ),
                        const SizedBox(height: 12),

                        // Kartu 2: Kelembapan Udara
                        SensorDetailCard(
                          icon: Icons.cloud_queue_rounded,
                          title: 'Kelembapan udara',
                          hardwareModel: 'DHT22',
                          value: airValid
                              ? snapshot.humidityPercent.toStringAsFixed(0)
                              : '--',
                          unit: '%',
                          badgeLabel: _detailBadge(hasData, airValid, snapshot.isSimulated, isBackend),
                          badgeColor: _detailBadgeColor(hasData, airValid, snapshot.isSimulated, isBackend),
                          calibrationNote: !hasData
                              ? 'Belum ada data dari backend'
                              : (!airValid
                                  ? 'Sensor DHT22 tidak aktif / NaN'
                                  : (snapshot.isSimulated
                                      ? 'Rentang simulasi 50–85%'
                                      : 'Pembacaan aktif DHT22')),
                        ),
                        const SizedBox(height: 12),

                        // Kartu 3: Suhu Air
                        SensorDetailCard(
                          icon: Icons.water_drop_rounded,
                          iconBg: AppColors.waterSoft,
                          iconFg: AppColors.waterAccent,
                          title: 'Suhu air',
                          hardwareModel: 'DS18B20',
                          value: waterValid
                              ? snapshot.waterTemperatureC
                                  .toStringAsFixed(1)
                                  .replaceAll('.', ',')
                              : '--',
                          unit: '°C',
                          badgeLabel: _detailBadge(hasData, waterValid, snapshot.isSimulated, isBackend),
                          badgeColor: _detailBadgeColor(hasData, waterValid, snapshot.isSimulated, isBackend),
                          calibrationNote: !hasData
                              ? 'Belum ada data dari backend'
                              : (!waterValid
                                  ? 'Sensor DS18B20 tidak aktif / -127°C'
                                  : (snapshot.isSimulated
                                      ? 'Rentang simulasi 23–31 °C'
                                      : 'Pembacaan aktif DS18B20')),
                        ),
                        const SizedBox(height: 12),

                        // Kartu 4: TDS
                        SensorDetailCard(
                          icon: Icons.science_rounded,
                          title: 'TDS',
                          hardwareModel: 'TDS Meter V1.0',
                          value: tdsValid
                              ? snapshot.tdsPpm.toStringAsFixed(0)
                              : '--',
                          unit: 'ppm',
                          badgeLabel: _detailBadge(hasData, tdsValid, snapshot.isSimulated, isBackend),
                          badgeColor: _detailBadgeColor(hasData, tdsValid, snapshot.isSimulated, isBackend),
                          calibrationNote: !hasData
                              ? 'Belum ada data dari backend'
                              : (!tdsValid
                                  ? 'Sensor TDS tidak aktif / RAW 0'
                                  : 'Belum terkalibrasi · rentang 400–900 ppm'),
                        ),
                        const SizedBox(height: 12),

                        // Kartu 5: Kondisi Air Tandon
                        SensorDetailCard(
                          icon: Icons.propane_tank_rounded,
                          iconBg: isLowWater
                              ? AppColors.warningBg
                              : AppColors.waterSoft,
                          iconFg: isLowWater
                              ? AppColors.warningText
                              : AppColors.waterAccent,
                          title: 'Kondisi air tandon',
                          hardwareModel: 'Water Sensor analog · RAW',
                          value: levelValid
                              ? NumberFormat('#,###', 'id_ID')
                                  .format(snapshot.waterSensorRaw)
                              : '--',
                          unit: 'ADC',
                          badgeLabel: _detailBadge(hasData, levelValid, snapshot.isSimulated, isBackend),
                          badgeColor: _detailBadgeColor(hasData, levelValid, snapshot.isSimulated, isBackend),
                          calibrationNote: !hasData
                              ? 'Belum ada data dari backend'
                              : (!levelValid
                                  ? 'Sensor belum aktif / GPIO27 ADC2'
                                  : 'Belum dikalibrasi, tidak dikonversi ke %'),
                          statusPill: levelValid
                              ? Container(
                                  height: 22,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8),
                                  decoration: BoxDecoration(
                                    color: isLowWater
                                        ? AppColors.warningBg
                                        : AppColors.primarySoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isLowWater
                                            ? Icons.warning_rounded
                                            : Icons.circle,
                                        size: isLowWater ? 12 : 6,
                                        color: isLowWater
                                            ? AppColors.warningText
                                            : AppColors.success,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        snapshot.waterLevelStatus,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: isLowWater
                                              ? AppColors.warningText
                                              : AppColors.primaryDark,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(height: 12),

                        // Kartu 6: Debit Aliran
                        SensorDetailCard(
                          icon: Icons.waves_rounded,
                          iconBg: AppColors.waterSoft,
                          iconFg: AppColors.waterAccent,
                          title: 'Debit aliran',
                          hardwareModel: effectivePumpOn
                              ? (isBackend
                                  ? 'YF-S201 · pompa ON'
                                  : 'YF-S201 · pompa simulasi ON')
                              : (isBackend
                                  ? 'YF-S201 · pompa OFF'
                                  : 'YF-S201 · pompa simulasi OFF'),
                          value: flowValid
                              ? snapshot.flowLpm
                                  .toStringAsFixed(2)
                                  .replaceAll('.', ',')
                              : '--',
                          unit: 'L/min',
                          badgeLabel: _detailBadge(hasData, flowValid, snapshot.isSimulated, isBackend),
                          badgeColor: _detailBadgeColor(hasData, flowValid, snapshot.isSimulated, isBackend),
                          calibrationNote: !hasData
                              ? 'Belum ada data dari backend'
                              : (!flowValid
                                  ? 'Sensor aliran belum diaktifkan'
                                  : 'Perlu kalibrasi · rentang 0,8–2,0 L/min'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _detailBadge(
    bool hasData,
    bool valid,
    bool isSimulated,
    bool isBackend,
  ) {
    if (!isBackend) return 'DEMO';
    if (!hasData) return 'EMPTY';
    if (!valid) return 'INVALID';
    return isSimulated ? 'API·SIM' : 'ESP32';
  }

  Color _detailBadgeColor(
    bool hasData,
    bool valid,
    bool isSimulated,
    bool isBackend,
  ) {
    if (!isBackend) return AppColors.primaryDark;
    if (!hasData || !valid) return AppColors.warningText;
    return isSimulated ? AppColors.primaryDark : AppColors.primary;
  }
}
