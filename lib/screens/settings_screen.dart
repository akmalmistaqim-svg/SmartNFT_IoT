import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/data_source_mode.dart';
import '../models/simulation_scenario.dart';
import '../providers/hydroponic_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_header.dart';
import '../widgets/confirmation_dialog.dart';

/// Halaman Pengaturan — Mengatur sumber data (Simulasi Offline vs Backend API),
/// Base URL Backend + tes koneksi, interval pembaruan, skenario demo,
/// tindakan reset/hapus riwayat, serta informasi status aplikasi.
class SettingsScreen extends StatefulWidget {
  final ScrollController? scrollController;

  const SettingsScreen({
    super.key,
    this.scrollController,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlController;
  String? _lastSyncedUrl;

  @override
  void initState() {
    super.initState();
    final provider = context.read<HydroponicProvider>();
    _lastSyncedUrl = provider.backendUrl;
    _urlController = TextEditingController(text: provider.backendUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<HydroponicProvider>(
      builder: (context, provider, child) {
        if (_lastSyncedUrl != provider.backendUrl &&
            _urlController.text.trim() != provider.backendUrl) {
          _lastSyncedUrl = provider.backendUrl;
          _urlController.text = provider.backendUrl;
        }

        final currentScenario = provider.scenario;
        final currentInterval = provider.intervalSeconds;
        final isBackend = provider.isBackendMode;
        const intervals = [3, 5, 10];

        // Skenario info untuk preview badge
        String previewText;
        Color previewBg;
        Color previewFg;
        Color previewDot;

        switch (currentScenario) {
          case SimulationScenario.normal:
            previewText = provider.pumpOn ? 'Normal' : 'Pompa OFF';
            previewBg =
                provider.pumpOn ? AppColors.primarySoft : AppColors.chipInactive;
            previewFg =
                provider.pumpOn ? AppColors.primaryDark : AppColors.textPrimary;
            previewDot =
                provider.pumpOn ? AppColors.success : AppColors.textSecondary;
            break;
          case SimulationScenario.lowWater:
            previewText = 'Perlu diperiksa';
            previewBg = AppColors.warningBg;
            previewFg = AppColors.warningText;
            previewDot = AppColors.warning;
            break;
          case SimulationScenario.noFlow:
            previewText = 'Aliran tidak terdeteksi';
            previewBg = AppColors.dangerBg;
            previewFg = AppColors.dangerText;
            previewDot = AppColors.danger;
            break;
        }

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: widget.scrollController,
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Header Card ber-body terstruktur
                  const AppHeader(
                    title: 'Pengaturan',
                    subtitle: 'Atur sumber data, koneksi backend, dan simulasi',
                    icon: Icons.tune_rounded,
                    showBadge: false,
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 12),

                        // Seksi 0: SUMBER DATA & KONEKSI BACKEND
                        _buildSectionHeader('SUMBER DATA & KONEKSI'),
                        const SizedBox(height: 8),

                        // Pilihan Mode Sumber Data
                        Column(
                          children: DataSourceMode.values.map((mode) {
                            final isSelected = mode == provider.sourceMode;
                            final IconData modeIcon =
                                mode == DataSourceMode.simulation
                                    ? Icons.science_rounded
                                    : Icons.dns_rounded;

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                onTap: () => provider.setDataSourceMode(mode),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isSelected
                                          ? AppColors.primary
                                          : AppColors.cardBorder,
                                      width: isSelected ? 1.5 : 1.0,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? AppColors.primarySoft
                                              : AppColors.background,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Center(
                                          child: Icon(
                                            modeIcon,
                                            size: 20,
                                            color: isSelected
                                                ? AppColors.primary
                                                : AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              mode.label,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              mode.description,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isSelected
                                                ? AppColors.primary
                                                : AppColors.cardBorder,
                                            width: 2,
                                          ),
                                        ),
                                        child: isSelected
                                            ? Center(
                                                child: Container(
                                                  width: 10,
                                                  height: 10,
                                                  decoration:
                                                      const BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: AppColors.primary,
                                                  ),
                                                ),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),

                        // Konfigurasi Base URL Backend (disimpan ke SharedPreferences)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isBackend
                                  ? AppColors.secondary
                                  : AppColors.cardBorder,
                              width: 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.link_rounded,
                                    size: 18,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'Alamat Server Backend (Base URL)',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _urlController,
                                keyboardType: TextInputType.url,
                                autocorrect: false,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'http://192.168.1.16:8000',
                                  hintStyle: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                  filled: true,
                                  fillColor: AppColors.background,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppColors.cardBorder,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppColors.cardBorder,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppColors.primary,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'HP fisik (Wi-Fi sama): pakai IPv4 laptop (`ipconfig`). Emulator Android: http://10.0.2.2:8000',
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 15 / 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: OutlinedButton.icon(
                                        onPressed: () async {
                                          FocusScope.of(context).unfocus();
                                          final ok = await provider
                                              .saveBackendUrl(_urlController.text);
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .hideCurrentSnackBar();
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  ok
                                                      ? 'Base URL disimpan: ${provider.backendUrl}'
                                                      : 'Format Base URL tidak valid.',
                                                ),
                                                duration:
                                                    const Duration(seconds: 2),
                                              ),
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.save_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('Simpan URL'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              AppColors.primaryDark,
                                          side: const BorderSide(
                                            color: AppColors.secondary,
                                            width: 1.5,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          textStyle: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: ElevatedButton.icon(
                                        onPressed: provider.isTestingConnection
                                            ? null
                                            : () async {
                                                FocusScope.of(context).unfocus();
                                                final res = await provider
                                                    .testBackendConnection(
                                                        _urlController.text);
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .hideCurrentSnackBar();
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                    SnackBar(
                                                      content: Text(res.message),
                                                      duration: const Duration(
                                                          seconds: 3),
                                                    ),
                                                  );
                                                }
                                              },
                                        icon: provider.isTestingConnection
                                            ? const SizedBox(
                                                width: 16,
                                                height: 16,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const Icon(
                                                Icons.wifi_find_rounded,
                                                size: 18,
                                              ),
                                        label: Text(
                                          provider.isTestingConnection
                                              ? 'Menguji...'
                                              : 'Uji Koneksi',
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.primary,
                                          foregroundColor: Colors.white,
                                          elevation: 0,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          textStyle: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (provider.connectionCheckMessage != null) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        provider.connectionCheckSuccess == true
                                            ? AppColors.primarySoft
                                            : AppColors.dangerBg,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        provider.connectionCheckSuccess == true
                                            ? Icons.check_circle_rounded
                                            : Icons.error_outline_rounded,
                                        size: 16,
                                        color:
                                            provider.connectionCheckSuccess ==
                                                    true
                                                ? AppColors.primaryDark
                                                : AppColors.dangerText,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          provider.connectionCheckMessage!,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color:
                                                provider.connectionCheckSuccess ==
                                                        true
                                                    ? AppColors.primaryDark
                                                    : AppColors.dangerText,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Seksi 1: MODE SIMULASI / INTERVAL PEMBARUAN
                        _buildSectionHeader('MODE SIMULASI'),
                        const SizedBox(height: 8),

                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: AppColors.cardBorder,
                              width: 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Status aktif
                              Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: isBackend
                                          ? AppColors.primary
                                          : AppColors.primaryDark,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        isBackend
                                            ? Icons.sync_rounded
                                            : Icons.science_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isBackend
                                              ? 'Polling Backend aktif'
                                              : 'Simulasi aktif',
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          isBackend
                                              ? 'Mengambil data dari server lokal'
                                              : 'Data dibuat otomatis di perangkat',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    height: 26,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primarySoft,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.circle,
                                          size: 6,
                                          color: AppColors.success,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          'Berjalan',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.primaryDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              const Divider(),
                              const SizedBox(height: 14),

                              // Pilihan Interval
                              const Text(
                                'Interval pembaruan',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),

                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: intervals.map((sec) {
                                    final isSelected = sec == currentInterval;
                                    return Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            provider.setIntervalSeconds(sec),
                                        child: Container(
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? Colors.white
                                                : Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            boxShadow: isSelected
                                                ? [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                              alpha: 0.06),
                                                      blurRadius: 4,
                                                      offset:
                                                          const Offset(0, 1),
                                                    ),
                                                  ]
                                                : null,
                                          ),
                                          child: Center(
                                            child: Text(
                                              '$sec dtk',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: isSelected
                                                    ? AppColors.textPrimary
                                                    : AppColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                isBackend
                                    ? 'Sinkronisasi backend dijalankan setiap $currentInterval detik.'
                                    : 'Nilai sensor simulasi diperbarui setiap $currentInterval detik.',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Seksi 2: SKENARIO DEMO
                        _buildSectionHeader('SKENARIO DEMO'),
                        const SizedBox(height: 8),

                        if (isBackend)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text(
                              'Catatan: Pilihan skenario demo hanya memengaruhi Mode Simulasi Offline.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),

                        Column(
                          children: SimulationScenario.values.map((sc) {
                            final isSelected = sc == currentScenario;
                            IconData scIcon;
                            Color iconBg;
                            Color iconFg;

                            switch (sc) {
                              case SimulationScenario.normal:
                                scIcon = Icons.check_circle_outline_rounded;
                                iconBg = isSelected
                                    ? AppColors.primarySoft
                                    : AppColors.background;
                                iconFg = isSelected
                                    ? AppColors.primary
                                    : AppColors.textSecondary;
                                break;
                              case SimulationScenario.lowWater:
                                scIcon = Icons.warning_amber_rounded;
                                iconBg = isSelected
                                    ? AppColors.warningBg
                                    : AppColors.background;
                                iconFg = isSelected
                                    ? AppColors.warningText
                                    : AppColors.textSecondary;
                                break;
                              case SimulationScenario.noFlow:
                                scIcon = Icons.water_drop_outlined;
                                iconBg = isSelected
                                    ? AppColors.dangerBg
                                    : AppColors.background;
                                iconFg = isSelected
                                    ? AppColors.dangerText
                                    : AppColors.textSecondary;
                                break;
                            }

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                onTap: () => provider.setScenario(sc),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? (sc == SimulationScenario.lowWater
                                            ? AppColors.warningCardBg
                                            : sc == SimulationScenario.noFlow
                                                ? AppColors.dangerCardBg
                                                : Colors.white)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isSelected
                                          ? (sc == SimulationScenario.lowWater
                                              ? AppColors.warning
                                              : sc == SimulationScenario.noFlow
                                                  ? AppColors.danger
                                                  : AppColors.primary)
                                          : AppColors.cardBorder,
                                      width: isSelected ? 1.5 : 1.0,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: iconBg,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Center(
                                          child: Icon(
                                            scIcon,
                                            size: 20,
                                            color: iconFg,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              sc.label,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              sc.description,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Custom Radio Indicator
                                      Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isSelected
                                                ? AppColors.primary
                                                : AppColors.cardBorder,
                                            width: 2,
                                          ),
                                        ),
                                        child: isSelected
                                            ? Center(
                                                child: Container(
                                                  width: 10,
                                                  height: 10,
                                                  decoration:
                                                      const BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: AppColors.primary,
                                                  ),
                                                ),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 4),

                        // Preview Status di Beranda
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.cardBorder,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Text(
                                  'Status di Beranda (Simulasi)',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                height: 24,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: previewBg,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: previewDot,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      previewText,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: previewFg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Seksi 3: TINDAKAN
                        _buildSectionHeader('TINDAKAN'),
                        const SizedBox(height: 8),

                        SizedBox(
                          height: 52,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final confirmed =
                                  await ConfirmationDialog.showResetDialog(
                                      context);
                              if (confirmed == true) {
                                await provider.resetSimulation();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Row(
                                        children: [
                                          Icon(
                                            Icons.check_circle_rounded,
                                            color: AppColors.secondary,
                                            size: 18,
                                          ),
                                          SizedBox(width: 10),
                                          Text(
                                            'Simulasi berhasil direset ke kondisi awal',
                                          ),
                                        ],
                                      ),
                                      duration: Duration(seconds: 2),
                                    ),
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                            label: const Text('Reset Simulasi'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primaryDark,
                              backgroundColor: Colors.white,
                              side: const BorderSide(
                                color: AppColors.secondary,
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        SizedBox(
                          height: 52,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final confirmed =
                                  await ConfirmationDialog.showClearHistoryDialog(
                                      context);
                              if (confirmed == true) {
                                await provider.clearHistory();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Row(
                                        children: [
                                          Icon(
                                            Icons.check_circle_rounded,
                                            color: AppColors.secondary,
                                            size: 18,
                                          ),
                                          SizedBox(width: 10),
                                          Text('Riwayat berhasil dihapus'),
                                        ],
                                      ),
                                      duration: Duration(seconds: 2),
                                    ),
                                  );
                                }
                              }
                            },
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 20,
                            ),
                            label: const Text('Hapus Riwayat'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.dangerText,
                              backgroundColor: Colors.white,
                              side: const BorderSide(
                                color: AppColors.dangerBorder,
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Seksi 4: TENTANG APLIKASI
                        _buildSectionHeader('TENTANG APLIKASI'),
                        const SizedBox(height: 8),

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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: AppColors.primary,
                                        borderRadius:
                                            BorderRadius.circular(12),
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.eco_rounded,
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    const Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Smart NFT Hidroponik',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                          SizedBox(height: 1),
                                          Text(
                                            'Versi 1.1.0 (Simulasi + Backend API)',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Divider(),
                              _buildInfoRow(
                                'Sumber data',
                                isBackend
                                    ? 'Backend API Lokal'
                                    : 'Simulasi lokal',
                              ),
                              const Divider(),
                              _buildInfoRow(
                                'Status backend / ESP32',
                                !isBackend
                                    ? 'Mode Offline aktif'
                                    : (provider.backendError != null
                                        ? 'Terputus'
                                        : (provider.hasTelemetryData
                                            ? (provider.snapshot.isSimulated
                                                ? 'ESP32 Simulasi'
                                                : 'ESP32 Aktif')
                                            : 'Menunggu telemetri')),
                              ),
                              const Divider(),
                              _buildInfoRow(
                                'Base URL',
                                isBackend ? provider.backendUrl : 'Tidak dipakai',
                              ),
                              const Divider(),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.info_outline_rounded,
                                      size: 16,
                                      color: AppColors.textSecondary,
                                    ),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Mendukung simulasi offline maupun integrasi REST API lokal (:8000) dengan firmware SmartNFT_SafeOTA.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 16 / 12,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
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
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
        letterSpacing: 0.6,
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
