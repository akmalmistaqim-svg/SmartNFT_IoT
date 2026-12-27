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

  const MonitoringScreen({super.key, this.scrollController});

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

        final bool effectivePumpOn = provider.pumpOn;

        final bool airValid = hasData && snapshot.isSensorValid('dht22');
        final bool waterValid = hasData && snapshot.isSensorValid('ds18b20');
        final bool tdsValid = hasData && snapshot.isSensorValid('tds');
        final bool levelValid = hasData && snapshot.isSensorValid('waterLevel');
        final bool flowValid = hasData && snapshot.isSensorValid('flow');
        final tdsVoltageText = snapshot.tdsVoltage?.toStringAsFixed(3) ?? '--';
        final offlineAfterSeconds = provider.deviceStatus.offlineAfterSeconds;

        final String badgeLabel = !isBackend
            ? 'DEMO'
            : (!hasData
                  ? 'KOSONG'
                  : (snapshot.isSimulated ? 'SIM' : 'ESP32'));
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
                    subtitle: isBackend ? 'Data perangkat' : 'Data simulasi',
                    icon: Icons.show_chart_rounded,
                    badgeText: badgeLabel,
                    badgeBgColor: badgeColor,
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Banner hanya muncul saat simulasi, error, offline, atau belum ada data
                        if (!isBackend &&
                            provider.scenario ==
                                SimulationScenario.esp32Offline) ...[
                          const SizedBox(height: 6),
                          const DemoBanner(
                            title: 'Simulasi · ESP32 offline',
                            description: 'Perangkat demo tidak mengirim data.',
                            icon: Icons.developer_board_off_rounded,
                            backgroundColor: AppColors.warningBg,
                            borderColor: AppColors.warning,
                            foregroundColor: AppColors.warningText,
                          ),
                        ] else if (!isBackend) ...[
                          const SizedBox(height: 6),
                          const DemoBanner(),
                        ] else if (provider.backendError != null) ...[
                          const SizedBox(height: 6),
                          DemoBanner(
                            title: 'Server terputus',
                            description: provider.backendError!,
                            icon: Icons.cloud_off_rounded,
                            backgroundColor: AppColors.dangerBg,
                            borderColor: AppColors.danger,
                            foregroundColor: AppColors.dangerText,
                          ),
                        ] else if (hasData &&
                            !provider.deviceStatus.isOnline &&
                            provider.deviceStatus.lastSeen != null) ...[
                          const SizedBox(height: 6),
                          DemoBanner(
                            title: 'ESP32 offline',
                            description:
                                'Belum ada data baru > $offlineAfterSeconds detik.',
                            icon: Icons.developer_board_off_rounded,
                            backgroundColor: AppColors.warningBg,
                            borderColor: AppColors.warning,
                            foregroundColor: AppColors.warningText,
                          ),
                        ] else if (!hasData) ...[
                          const SizedBox(height: 6),
                          const DemoBanner(
                            title: 'Menunggu data alat',
                            description:
                                'Pastikan ESP32 menyala dan satu Wi-Fi.',
                            icon: Icons.hourglass_top_rounded,
                            backgroundColor: AppColors.warningBg,
                            borderColor: AppColors.warning,
                            foregroundColor: AppColors.warningText,
                          ),
                        ] else if (snapshot.isSimulated) ...[
                          const SizedBox(height: 6),
                          const DemoBanner(
                            title: 'Simulasi ESP32',
                            description: 'Alat masih mengirim data contoh.',
                            icon: Icons.developer_board_rounded,
                          ),
                        ],
                        const SizedBox(height: 12),
                        _buildSensorHealthList(snapshot),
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
                            Expanded(
                              child: Text(
                                'Detail sensor',
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              timeString,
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
                          badgeLabel: _detailBadge(
                            hasData,
                            airValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          badgeColor: _detailBadgeColor(
                            hasData,
                            airValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          calibrationNote: !hasData
                              ? 'Belum ada data'
                              : (!airValid
                                    ? 'Sensor tidak terbaca'
                                    : (snapshot.isSimulated
                                          ? 'Simulasi 27–34 °C'
                                          : 'Aktif')),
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
                          badgeLabel: _detailBadge(
                            hasData,
                            airValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          badgeColor: _detailBadgeColor(
                            hasData,
                            airValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          calibrationNote: !hasData
                              ? 'Belum ada data'
                              : (!airValid
                                    ? 'Sensor tidak terbaca'
                                    : (snapshot.isSimulated
                                          ? 'Simulasi 50–85%'
                                          : 'Aktif')),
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
                          badgeLabel: _detailBadge(
                            hasData,
                            waterValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          badgeColor: _detailBadgeColor(
                            hasData,
                            waterValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          calibrationNote: !hasData
                              ? 'Belum ada data'
                              : (!waterValid
                                    ? 'Sensor tidak terbaca'
                                    : (snapshot.isSimulated
                                          ? 'Simulasi 23–31 °C'
                                          : 'Aktif')),
                        ),
                        const SizedBox(height: 12),

                        // Kartu 4: TDS RAW dan tegangan ADC
                        SensorDetailCard(
                          icon: Icons.science_rounded,
                          title: 'TDS',
                          hardwareModel: 'TDS V1.0 · GPIO35',
                          value: tdsValid && snapshot.tdsRaw != null
                              ? NumberFormat(
                                  '#,###',
                                  'id_ID',
                                ).format(snapshot.tdsRaw)
                              : '--',
                          unit: 'ADC',
                          badgeLabel: _detailBadge(
                            hasData,
                            tdsValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          badgeColor: _detailBadgeColor(
                            hasData,
                            tdsValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          calibrationNote: !hasData
                              ? 'Belum ada data'
                              : (!tdsValid
                                    ? 'Sensor tidak aktif'
                                    : '$tdsVoltageText V · belum kalibrasi'),
                        ),
                        const SizedBox(height: 12),

                        // Kartu 5: Water Level RAW tanpa persen atau kategori
                        SensorDetailCard(
                          icon: Icons.propane_tank_rounded,
                          iconBg: AppColors.waterSoft,
                          iconFg: AppColors.waterAccent,
                          title: 'Level air',
                          hardwareModel: 'Analog · GPIO34',
                          value: levelValid
                              ? NumberFormat(
                                  '#,###',
                                  'id_ID',
                                ).format(snapshot.waterSensorRaw)
                              : '--',
                          unit: 'ADC',
                          badgeLabel: _detailBadge(
                            hasData,
                            levelValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          badgeColor: _detailBadgeColor(
                            hasData,
                            levelValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          calibrationNote: !hasData
                              ? 'Belum ada data'
                              : (!levelValid
                                    ? 'Sensor tidak aktif'
                                    : 'RAW · belum kalibrasi'),
                        ),
                        const SizedBox(height: 12),

                        // Kartu 6: Debit Aliran
                        SensorDetailCard(
                          icon: Icons.waves_rounded,
                          iconBg: AppColors.waterSoft,
                          iconFg: AppColors.waterAccent,
                          title: 'Debit aliran',
                          hardwareModel: effectivePumpOn
                              ? 'YF-S201 · pompa ON'
                              : 'YF-S201 · pompa OFF',
                          value: flowValid
                              ? snapshot.flowLpm
                                    .toStringAsFixed(2)
                                    .replaceAll('.', ',')
                              : '--',
                          unit: 'L/min',
                          badgeLabel: _detailBadge(
                            hasData,
                            flowValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          badgeColor: _detailBadgeColor(
                            hasData,
                            flowValid,
                            snapshot.isSimulated,
                            isBackend,
                          ),
                          calibrationNote: !hasData
                              ? 'Belum ada data'
                              : (!flowValid
                                    ? 'Sensor tidak aktif'
                                    : '450 pulsa/L · belum kalibrasi'),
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

  Widget _buildSensorHealthList(HydroponicSnapshot snapshot) {
    const sensors = <(String, String)>[
      ('DHT22', 'dht22'),
      ('DS18B20', 'ds18b20'),
      ('TDS', 'tds'),
      ('Water level', 'waterLevel'),
      ('Flow', 'flow'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 8,
        children: sensors.map((sensor) {
          final status = snapshot.sensorStatus(sensor.$2);
          final label = switch (status) {
            'disabled' => 'Nonaktif',
            'suspected_disconnected' => 'Sinyal lemah',
            'disconnected' => 'Terputus',
            'recovering' => 'Memulih',
            _ => 'Normal',
          };
          final problem =
              status == 'disconnected' || status == 'suspected_disconnected';
          final disabled = status == 'disabled';
          final recovering = status == 'recovering';
          final dotColor = problem
              ? AppColors.danger
              : disabled
              ? AppColors.textMuted
              : recovering
              ? AppColors.warning
              : AppColors.primary;
          final textColor = problem
              ? AppColors.dangerText
              : disabled
              ? AppColors.textSecondary
              : AppColors.textPrimary;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${sensor.$1} · $label',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: problem ? FontWeight.w600 : FontWeight.w500,
                  color: textColor,
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  String _detailBadge(
    bool hasData,
    bool valid,
    bool isSimulated,
    bool isBackend,
  ) {
    if (!isBackend) return 'DEMO';
    if (!hasData) return 'KOSONG';
    if (!valid) return 'ERROR';
    return isSimulated ? 'SIM' : 'ESP32';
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
