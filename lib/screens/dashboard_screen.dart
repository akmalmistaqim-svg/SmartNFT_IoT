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

  const DashboardScreen({super.key, this.onNavigateTab, this.scrollController});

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

        // Klasifikasi air hanya ada pada skenario simulasi yang diberi label DEMO.
        final bool isLowWater =
            !isBackend && provider.scenario == SimulationScenario.lowWater;

        // Perubahan dari perintah pompa hanya mengikuti ACK ESP32.
        final bool effectivePumpOn = provider.pumpOn;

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
        final tdsVoltageText = snapshot.tdsVoltage?.toStringAsFixed(3);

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
                        // 2. Banner Penanda (disembunyikan saat perangkat asli terhubung normal)
                        if (_buildModeBanner(provider) case final banner?) ...[
                          const SizedBox(height: 8),
                          banner,
                        ],
                        const SizedBox(height: 12),

                        // 3. Baris judul ringkas & waktu sinkron
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(
                              child: Text(
                                'Selamat datang',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.4,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$timeString · ${provider.intervalSeconds} dtk',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // 4. Panel Hero Kontrol Pompa (fokus utama layar)
                        PumpControlCard(
                          pumpOn: effectivePumpOn,
                          flowLpm: flowValid ? snapshot.flowLpm : 0.0,
                          isBackendMode: isBackend,
                          pumpDeviceState:
                              isBackend ||
                                  provider.scenario ==
                                      SimulationScenario.ackTimeout
                              ? provider.pumpDeviceState
                              : null,
                          desiredPumpOn: isBackend
                              ? provider.effectivePumpControlState
                              : null,
                          isSendingCommand: provider.isSendingPumpCommand,
                          isPumpAckPending: provider.isPumpAckPending,
                          isPumpAckTimedOut: provider.isPumpAckTimedOut,
                          isSimulatedAck:
                              !isBackend &&
                              provider.scenario ==
                                  SimulationScenario.ackTimeout,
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
                                  duration: Duration(
                                    seconds: msg.startsWith('Gagal') ? 4 : 2,
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 12),

                        // 5. Strip Status Sistem
                        StatusCard(
                          status: snapshot.systemStatus,
                          rawWaterAdc: isLowWater
                              ? snapshot.waterSensorRaw
                              : null,
                          isBackendWaiting:
                              isBackend &&
                              provider.backendError == null &&
                              !hasData,
                          backendError: isBackend
                              ? provider.backendError
                              : null,
                        ),
                        const SizedBox(height: 20),

                        // 6. Ringkasan Sensor
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Ringkasan sensor',
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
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

                        // Grid 6 Sensor terpadu dengan garis pemisah tipis (tanpa tumpukan 6 kartu)
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final bool isSmallScreen =
                                constraints.maxWidth < 310;
                            final cards = [
                              // 1. Suhu Udara
                              SensorCard(
                                embedded: !isSmallScreen,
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
                                  snapshot.sensorStatus('dht22'),
                                ),
                              ),
                              // 2. Kelembapan Udara
                              SensorCard(
                                embedded: !isSmallScreen,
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
                                  snapshot.sensorStatus('dht22'),
                                ),
                              ),
                              // 3. Suhu Air
                              SensorCard(
                                embedded: !isSmallScreen,
                                icon: Icons.water_drop_rounded,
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
                                  snapshot.sensorStatus('ds18b20'),
                                ),
                              ),
                              // 4. TDS RAW, tanpa konversi PPM
                              SensorCard(
                                embedded: !isSmallScreen,
                                icon: Icons.science_rounded,
                                title: 'TDS',
                                value: tdsValid && snapshot.tdsRaw != null
                                    ? NumberFormat(
                                        '#,###',
                                        'id_ID',
                                      ).format(snapshot.tdsRaw)
                                    : '--',
                                unit: 'ADC',
                                note: tdsValid && tdsVoltageText != null
                                    ? '$tdsVoltageText V · RAW'
                                    : _sensorNote(
                                        'TDS',
                                        hasData,
                                        tdsValid,
                                        snapshot.isSimulated,
                                        snapshot.sensorStatus('tds'),
                                      ),
                              ),
                              // 5. Water Level ADC RAW tanpa persen/kategori
                              SensorCard(
                                embedded: !isSmallScreen,
                                icon: Icons.propane_tank_rounded,
                                iconFg: AppColors.waterAccent,
                                title: 'Level air',
                                value: levelValid
                                    ? NumberFormat(
                                        '#,###',
                                        'id_ID',
                                      ).format(snapshot.waterSensorRaw)
                                    : '--',
                                unit: 'ADC',
                                note: levelValid
                                    ? 'RAW · belum kalibrasi'
                                    : _sensorNote(
                                        'Level air',
                                        hasData,
                                        levelValid,
                                        snapshot.isSimulated,
                                        snapshot.sensorStatus('waterLevel'),
                                      ),
                              ),
                              // 6. Debit Aliran
                              SensorCard(
                                embedded: !isSmallScreen,
                                icon: Icons.waves_rounded,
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
                                  snapshot.sensorStatus('flow'),
                                ),
                                badgeWidget: isNoFlow
                                    ? const Text(
                                        'Tidak terdeteksi',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.dangerText,
                                        ),
                                      )
                                    : null,
                              ),
                            ];

                            if (isSmallScreen) {
                              return Column(
                                children: [
                                  for (int i = 0; i < cards.length; i++) ...[
                                    cards[i],
                                    if (i < cards.length - 1)
                                      const SizedBox(height: 10),
                                  ],
                                ],
                              );
                            }

                            return Container(
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.cardBorder,
                                  width: 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  for (int r = 0; r < cards.length; r += 2) ...[
                                    if (r > 0) const Divider(),
                                    IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(child: cards[r]),
                                          Container(
                                            width: 1,
                                            color: AppColors.divider,
                                          ),
                                          Expanded(child: cards[r + 1]),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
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
                              ? '${provider.flowHistory.length} titik terakhir'
                              : 'Simulasi · tiap ${provider.intervalSeconds} dtk',
                          onSeeMonitoring: () => onNavigateTab?.call(1),
                        ),
                        const SizedBox(height: 20),

                        // 8. Aktivitas Terbaru
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Aktivitas terbaru',
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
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
                            borderRadius: BorderRadius.circular(14),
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
                                    for (
                                      int i = 0;
                                      i < recentActivities.length;
                                      i++
                                    )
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
      if (provider.scenario == SimulationScenario.esp32Offline) {
        return const AppHeader(
          subtitle: 'Simulasi · ESP32 offline',
          badgeText: 'DEMO',
          badgeBgColor: AppColors.warningText,
          badgeDotColor: Colors.white,
        );
      }
      return const AppHeader(subtitle: 'Mode simulasi');
    }

    if (provider.backendError != null) {
      return const AppHeader(
        subtitle: 'Server terputus',
        badgeText: 'OFFLINE',
        badgeBgColor: AppColors.dangerText,
        badgeDotColor: Colors.white,
      );
    }

    if (provider.hasTelemetryData &&
        !provider.deviceStatus.isOnline &&
        provider.deviceStatus.lastSeen != null) {
      return const AppHeader(
        subtitle: 'ESP32 offline',
        badgeText: 'OFFLINE',
        badgeBgColor: AppColors.warningText,
        badgeDotColor: Colors.white,
      );
    }

    if (!provider.hasTelemetryData) {
      return const AppHeader(
        subtitle: 'Menunggu ESP32',
        badgeText: 'MENUNGGU',
        badgeBgColor: AppColors.warningText,
        badgeDotColor: Colors.white,
      );
    }

    if (provider.snapshot.isSimulated) {
      return const AppHeader(
        subtitle: 'Simulasi dari ESP32',
        badgeText: 'SIM',
        badgeBgColor: AppColors.primaryDark,
        badgeDotColor: AppColors.warning,
      );
    }

    return const AppHeader(
      subtitle: 'Terhubung ke ESP32',
      badgeText: 'ESP32',
      badgeBgColor: AppColors.primary,
      badgeDotColor: AppColors.secondary,
    );
  }

  Widget? _buildModeBanner(HydroponicProvider provider) {
    if (!provider.isBackendMode) {
      if (provider.scenario == SimulationScenario.esp32Offline) {
        return const DemoBanner(
          title: 'Simulasi · ESP32 offline',
          description: 'Perangkat demo tidak mengirim data.',
          icon: Icons.developer_board_off_rounded,
          backgroundColor: AppColors.warningBg,
          borderColor: AppColors.warning,
          foregroundColor: AppColors.warningText,
        );
      }
      return const DemoBanner();
    }

    if (provider.backendError != null) {
      return DemoBanner(
        title: 'Server tidak terjangkau',
        description: provider.backendUrl,
        icon: Icons.cloud_off_rounded,
        backgroundColor: AppColors.dangerBg,
        borderColor: AppColors.danger,
        foregroundColor: AppColors.dangerText,
      );
    }

    if (provider.hasTelemetryData &&
        !provider.deviceStatus.isOnline &&
        provider.deviceStatus.lastSeen != null) {
      final age = provider.deviceStatus.ageSeconds?.round();
      return DemoBanner(
        title: 'ESP32 offline',
        description: age == null
            ? 'Alat belum mengirim data terbaru.'
            : 'Data terakhir $age detik lalu.',
        icon: Icons.developer_board_off_rounded,
        backgroundColor: AppColors.warningBg,
        borderColor: AppColors.warning,
        foregroundColor: AppColors.warningText,
      );
    }

    if (!provider.hasTelemetryData) {
      return const DemoBanner(
        title: 'Menunggu data alat',
        description: 'Pastikan ESP32 menyala dan satu Wi-Fi.',
        icon: Icons.hourglass_top_rounded,
        backgroundColor: AppColors.warningBg,
        borderColor: AppColors.warning,
        foregroundColor: AppColors.warningText,
      );
    }

    if (provider.snapshot.isSimulated) {
      return const DemoBanner(
        title: 'Simulasi ESP32',
        description: 'Alat masih mengirim data contoh.',
        icon: Icons.developer_board_rounded,
        backgroundColor: AppColors.primarySoft,
        borderColor: AppColors.primary,
        foregroundColor: AppColors.primaryDark,
      );
    }

    // Saat perangkat asli terhubung normal, tidak perlu banner tambahan.
    return null;
  }

  String _sensorNote(
    String sensorName,
    bool hasData,
    bool valid,
    bool isSimulated,
    String sensorStatus,
  ) {
    if (!hasData) return '$sensorName · kosong';
    switch (sensorStatus) {
      case 'disabled':
        return '$sensorName · nonaktif';
      case 'suspected_disconnected':
        return '$sensorName · lemah';
      case 'disconnected':
        return '$sensorName · terputus';
      case 'recovering':
        return '$sensorName · pulih';
    }
    if (!valid) return '$sensorName · error';
    return isSimulated ? '$sensorName · simulasi' : sensorName;
  }
}
