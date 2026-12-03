import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/sensor_data.dart';
import '../models/simulation_scenario.dart';
import '../providers/hydroponic_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/activity_item_tile.dart';
import '../widgets/app_header.dart';
import '../widgets/demo_banner.dart';
import '../widgets/mini_flow_chart.dart';
import '../widgets/pump_control_card.dart';
import '../widgets/sensor_card.dart';
import '../widgets/status_card.dart';

/// Halaman Beranda (Dashboard) — Layar utama aplikasi Smart NFT Hidroponik.
/// Menampilkan ringkasan status sistem, kontrol pompa, kartu sensor,
/// grafik aliran mini, dan 3 aktivitas terbaru (mendukung Mode Simulasi & Backend API).
class DashboardScreen extends StatelessWidget {
  final Function(int)? onNavigateTab;
  final ScrollController? scrollController;

  const DashboardScreen({
    super.key,
    this.onNavigateTab,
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

        final bool isNoFlow = isBackend
            ? (hasData && snapshot.systemStatus == SystemStatus.flowError)
            : (provider.scenario == SimulationScenario.noFlow ||
                (provider.pumpOn && snapshot.flowLpm == 0.0));

        final recentActivities = provider.allHistory.take(3).toList();

        // Nilai & status sensor aman terhadap null / sensor invalid
        final bool airValid = hasData && snapshot.isSensorValid('dht22');
        final bool waterValid = hasData && snapshot.isSensorValid('ds18b20');
        final bool tdsValid = hasData && snapshot.isSensorValid('tds');
        final bool levelValid = hasData && snapshot.isSensorValid('waterLevel');
        final bool flowValid = hasData && snapshot.isSensorValid('flow');

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. App Header dengan status badge dinamis
                  _buildHeader(provider),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),

                        // 2. Banner Penanda Mode Aktif
                        _buildModeBanner(provider),
                        const SizedBox(height: 16),

                        // 3. Salam & Waktu Update
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Selamat datang',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineMedium
                                  ?.copyWith(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Pantau kondisi hidroponikmu hari ini',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyLarge
                                  ?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(
                                  Icons.access_time_rounded,
                                  size: 14,
                                  color: AppColors.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    isBackend
                                        ? 'Sinkronisasi $timeString · tiap ${provider.intervalSeconds} detik'
                                        : 'Diperbarui $timeString · tiap ${provider.intervalSeconds} detik',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // 4. Kartu Status Sistem
                        StatusCard(
                          status: snapshot.systemStatus,
                          rawWaterAdc:
                              isLowWater ? snapshot.waterSensorRaw : null,
                          isBackendWaiting: isBackend &&
                              provider.backendError == null &&
                              !hasData,
                          backendError:
                              isBackend ? provider.backendError : null,
                        ),
                        const SizedBox(height: 16),

                        // 5. Kartu Kontrol Pompa (Simulasi atau Backend API + ACK)
                        PumpControlCard(
                          pumpOn: effectivePumpOn,
                          flowLpm: flowValid ? snapshot.flowLpm : 0.0,
                          isBackendMode: isBackend,
                          pumpDeviceState:
                              isBackend ? provider.pumpDeviceState : null,
                          desiredPumpOn: isBackend
                              ? provider.effectivePumpControlState
                              : null,
                          isSendingCommand: provider.isSendingPumpCommand,
                          onToggle: () async {
                            final msg = await provider.togglePump();
                            if (context.mounted && msg.isNotEmpty) {
                              ScaffoldMessenger.of(context)
                                  .hideCurrentSnackBar();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Row(
                                    children: [
                                      Icon(
                                        msg.startsWith('Gagal')
                                            ? Icons.error_outline_rounded
                                            : Icons.check_circle_rounded,
                                        color: msg.startsWith('Gagal')
                                            ? AppColors.danger
                                            : AppColors.secondary,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(msg)),
                                    ],
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 20),

                        // 6. Ringkasan Sensor
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Ringkasan sensor',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            InkWell(
                              onTap: () => onNavigateTab?.call(1),
                              borderRadius: BorderRadius.circular(8),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      'Detail',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Grid 6 Sensor Adaptif
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth;
                            final bool isSmallScreen = width < 330;

                            return GridView.count(
                              crossAxisCount: isSmallScreen ? 1 : 2,
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                              childAspectRatio: isSmallScreen ? 2.8 : 1.22,
                              children: [
                                // 1. Suhu Udara
                                SensorCard(
                                  icon: Icons.device_thermostat_rounded,
                                  title: 'Suhu udara',
                                  value: airValid
                                      ? snapshot.airTemperatureC
                                          .toStringAsFixed(1)
                                          .replaceAll('.', ',')
                                      : '--',
                                  unit: '°C',
                                  note: _sensorNote(
                                    'DHT22',
                                    hasData,
                                    airValid,
                                    snapshot.isSimulated,
                                  ),
                                ),

                                // 2. Kelembapan Udara
                                SensorCard(
                                  icon: Icons.cloud_queue_rounded,
                                  title: 'Kelembapan',
                                  value: airValid
                                      ? snapshot.humidityPercent
                                          .toStringAsFixed(0)
                                      : '--',
                                  unit: '%',
                                  note: _sensorNote(
                                    'DHT22',
                                    hasData,
                                    airValid,
                                    snapshot.isSimulated,
                                  ),
                                ),

                                // 3. Suhu Air
                                SensorCard(
                                  icon: Icons.water_drop_rounded,
                                  iconBg: AppColors.waterSoft,
                                  iconFg: AppColors.waterAccent,
                                  title: 'Suhu air',
                                  value: waterValid
                                      ? snapshot.waterTemperatureC
                                          .toStringAsFixed(1)
                                          .replaceAll('.', ',')
                                      : '--',
                                  unit: '°C',
                                  note: _sensorNote(
                                    'DS18B20',
                                    hasData,
                                    waterValid,
                                    snapshot.isSimulated,
                                  ),
                                ),

                                // 4. TDS
                                SensorCard(
                                  icon: Icons.science_rounded,
                                  title: 'TDS',
                                  value: tdsValid
                                      ? snapshot.tdsPpm.toStringAsFixed(0)
                                      : '--',
                                  unit: 'ppm',
                                  note: _sensorNote(
                                    'TDS Meter',
                                    hasData,
                                    tdsValid,
                                    snapshot.isSimulated,
                                  ),
                                ),

                                // 5. Air Tandon (RAW ADC)
                                SensorCard(
                                  icon: Icons.propane_tank_rounded,
                                  iconBg: isLowWater
                                      ? AppColors.warningBg
                                      : AppColors.waterSoft,
                                  iconFg: isLowWater
                                      ? AppColors.warningText
                                      : AppColors.waterAccent,
                                  isWarning: isLowWater,
                                  title: 'Air tandon',
                                  value: levelValid
                                      ? NumberFormat('#,###', 'id_ID')
                                          .format(snapshot.waterSensorRaw)
                                      : '--',
                                  unit: 'ADC',
                                  note: hasData
                                      ? snapshot.waterLevelStatus
                                      : 'Belum ada data',
                                  badgeWidget: levelValid
                                      ? Container(
                                          height: 22,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isLowWater
                                                ? AppColors.warningBg
                                                : AppColors.primarySoft,
                                            borderRadius:
                                                BorderRadius.circular(999),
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
                                              Flexible(
                                                child: Text(
                                                  snapshot.waterLevelStatus,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: isLowWater
                                                        ? AppColors.warningText
                                                        : AppColors.primaryDark,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      : null,
                                ),

                                // 6. Debit Aliran
                                SensorCard(
                                  icon: Icons.waves_rounded,
                                  iconBg: isNoFlow
                                      ? AppColors.dangerBg
                                      : AppColors.waterSoft,
                                  iconFg: isNoFlow
                                      ? AppColors.dangerText
                                      : AppColors.waterAccent,
                                  isDanger: isNoFlow,
                                  title: 'Debit aliran',
                                  value: flowValid
                                      ? snapshot.flowLpm
                                          .toStringAsFixed(1)
                                          .replaceAll('.', ',')
                                      : '--',
                                  unit: 'L/min',
                                  note: _sensorNote(
                                    'YF-S201',
                                    hasData,
                                    flowValid,
                                    snapshot.isSimulated,
                                  ),
                                  badgeWidget: isNoFlow
                                      ? Container(
                                          height: 22,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.dangerBg,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: const Center(
                                            child: Text(
                                              'Tidak terdeteksi',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.dangerText,
                                              ),
                                            ),
                                          ),
                                        )
                                      : null,
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 20),

                        // 7. Grafik Ringkas Debit Aliran
                        MiniFlowChart(
                          flowHistory: provider.flowHistory,
                          currentFlow: snapshot.flowLpm,
                          hasData: hasData && provider.flowHistory.isNotEmpty,
                          subtitle: isBackend
                              ? 'Data backend lokal · ${provider.flowHistory.length} titik terakhir'
                              : 'Data simulasi · 1 titik tiap ${provider.intervalSeconds} detik',
                          onSeeMonitoring: () => onNavigateTab?.call(1),
                        ),
                        const SizedBox(height: 20),

                        // 8. Aktivitas Terbaru
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Aktivitas terbaru',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            InkWell(
                              onTap: () => onNavigateTab?.call(2),
                              borderRadius: BorderRadius.circular(8),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      'Lihat semua',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: AppColors.cardBorder,
                              width: 1,
                            ),
                          ),
                          child: recentActivities.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 24),
                                  child: Center(
                                    child: Text(
                                      'Belum ada aktivitas tercatat',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                )
                              : Column(
                                  children: [
                                    for (int i = 0;
                                        i < recentActivities.length;
                                        i++)
                                      ActivityItemTile(
                                        item: recentActivities[i],
                                        showDivider:
                                            i < recentActivities.length - 1,
                                      ),
                                  ],
                                ),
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

  Widget _buildHeader(HydroponicProvider provider) {
    if (!provider.isBackendMode) {
      return const AppHeader();
    }

    if (provider.backendError != null) {
      return const AppHeader(
        subtitle: 'Mode Backend API · Terputus',
        badgeText: 'OFFLINE',
        badgeBgColor: AppColors.dangerText,
        badgeDotColor: Colors.white,
      );
    }

    if (!provider.hasTelemetryData) {
      return const AppHeader(
        subtitle: 'Mode Backend API · Menunggu ESP32',
        badgeText: 'API',
        badgeBgColor: AppColors.warningText,
        badgeDotColor: Colors.white,
      );
    }

    if (provider.snapshot.isSimulated) {
      return const AppHeader(
        subtitle: 'Backend API · ESP32 Simulasi',
        badgeText: 'API · SIM',
        badgeBgColor: AppColors.primaryDark,
        badgeDotColor: AppColors.warning,
      );
    }

    return const AppHeader(
      subtitle: 'Backend API · Terhubung ESP32',
      badgeText: 'ESP32',
      badgeBgColor: AppColors.primary,
      badgeDotColor: AppColors.secondary,
    );
  }

  Widget _buildModeBanner(HydroponicProvider provider) {
    if (!provider.isBackendMode) {
      return const DemoBanner();
    }

    if (provider.backendError != null) {
      return DemoBanner(
        title: 'BACKEND TIDAK TERJANGKAU',
        description: '${provider.backendError} (${provider.backendUrl})',
        icon: Icons.cloud_off_rounded,
        backgroundColor: AppColors.dangerBg,
        borderColor: AppColors.danger,
        foregroundColor: AppColors.dangerText,
      );
    }

    if (!provider.hasTelemetryData) {
      return const DemoBanner(
        title: 'MODE BACKEND · MENUNGGU TELEMETRI',
        description:
            'Server lokal aktif, belum ada data sensor/simulasi dari ESP32.',
        icon: Icons.hourglass_top_rounded,
        backgroundColor: AppColors.warningBg,
        borderColor: AppColors.warning,
        foregroundColor: AppColors.warningText,
      );
    }

    if (provider.snapshot.isSimulated) {
      return const DemoBanner(
        title: 'MODE BACKEND · DATA SIMULASI ESP32',
        description:
            'Data diterima dari backend lokal; ESP32 masih berjalan pada SIMULATION_MODE.',
        icon: Icons.developer_board_rounded,
        backgroundColor: AppColors.primarySoft,
        borderColor: AppColors.primary,
        foregroundColor: AppColors.primaryDark,
      );
    }

    return const DemoBanner(
      title: 'MODE BACKEND · TELEMETRI ESP32',
      description:
          'Menampilkan pembacaan terbaru dari ESP32 melalui server backend lokal.',
      icon: Icons.sensors_rounded,
      backgroundColor: AppColors.primarySoft,
      borderColor: AppColors.primary,
      foregroundColor: AppColors.primaryDark,
    );
  }

  String _sensorNote(
    String sensorName,
    bool hasData,
    bool valid,
    bool isSimulated,
  ) {
    if (!hasData) return '$sensorName · belum ada data';
    if (!valid) return '$sensorName · tidak terbaca';
    return isSimulated ? '$sensorName · simulasi' : '$sensorName · ESP32';
  }
}
