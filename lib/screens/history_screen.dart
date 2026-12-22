import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/activity_log.dart';
import '../providers/hydroponic_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/activity_item_tile.dart';
import '../widgets/app_header.dart';
import '../widgets/confirmation_dialog.dart';

/// Halaman Riwayat Aktivitas — Mencatat riwayat pembacaan, perubahan pompa simulasi,
/// dan peringatan insiden demo secara lokal di perangkat.
class HistoryScreen extends StatelessWidget {
  final Function(int)? onNavigateTab;
  final ScrollController? scrollController;

  const HistoryScreen({super.key, this.onNavigateTab, this.scrollController});

  @override
  Widget build(BuildContext context) {
    return Consumer<HydroponicProvider>(
      builder: (context, provider, child) {
        final currentFilter = provider.historyFilter;
        final items = provider.history;
        final hasItems = items.isNotEmpty;

        final filterDefs = [
          (ActivityCategory.all, 'Semua', provider.countAll),
          (ActivityCategory.sensor, 'Sensor', provider.countSensor),
          (ActivityCategory.pump, 'Pompa', provider.countPump),
          (ActivityCategory.warn, 'Peringatan', provider.countWarn),
        ];

        String todayStr;
        try {
          todayStr = DateFormat(
            'EEEE, d MMM yyyy',
            'id_ID',
          ).format(DateTime.now());
        } catch (_) {
          todayStr = DateFormat('EEEE, d MMM yyyy').format(DateTime.now());
        }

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
                    title: 'Riwayat Aktivitas',
                    subtitle: provider.isBackendMode
                        ? 'Log perangkat & pompa'
                        : 'Log simulasi lokal',
                    icon: Icons.history_rounded,
                    showBadge: false,
                    trailing: provider.allHistory.isNotEmpty
                        ? OutlinedButton.icon(
                            onPressed: () async {
                              final confirmed =
                                  await ConfirmationDialog.showClearHistoryDialog(
                                    context,
                                    isBackendMode: provider.isBackendMode,
                                  );
                              if (confirmed == true) {
                                await provider.clearHistory();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Riwayat aktivitas telah dibersihkan.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: AppColors.dangerText,
                            ),
                            label: const Text(
                              'Hapus',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.dangerText,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(
                                color: AppColors.danger,
                                width: 1,
                              ),
                              backgroundColor: AppColors.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                          )
                        : null,
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 10),

                        // Filter Kategori Chips
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: filterDefs.map((def) {
                              final cat = def.$1;
                              final label = def.$2;
                              final count = def.$3;
                              final isSelected = cat == currentFilter;

                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: GestureDetector(
                                  onTap: () => provider.setHistoryFilter(cat),
                                  child: Container(
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? AppColors.primary
                                          : AppColors.surface,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.primary
                                            : AppColors.cardBorder,
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          label,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: isSelected
                                                ? Colors.white
                                                : AppColors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          constraints: const BoxConstraints(
                                            minWidth: 20,
                                          ),
                                          height: 20,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? Colors.white.withValues(
                                                    alpha: 0.22,
                                                  )
                                                : AppColors.chipInactive,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Center(
                                            child: Text(
                                              '$count',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: isSelected
                                                    ? Colors.white
                                                    : AppColors.textMuted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Tampilan Kosong (Empty State) jika tidak ada item
                        if (!hasItems)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 48,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppColors.cardBorder,
                                width: 1,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                // Ilustrasi Icon Kosong
                                Container(
                                  width: 80,
                                  height: 80,
                                  decoration: const BoxDecoration(
                                    color: AppColors.primarySoft,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Center(
                                    child: Icon(
                                      Icons.assignment_outlined,
                                      size: 40,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                const Text(
                                  'Belum ada aktivitas',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  provider.isBackendMode
                                      ? 'Aktivitas alat akan muncul di sini.'
                                      : 'Aktivitas simulasi akan muncul di sini.',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 20),
                                ElevatedButton.icon(
                                  onPressed: () => onNavigateTab?.call(0),
                                  icon: const Icon(
                                    Icons.home_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Kembali ke Beranda'),
                                  style: ElevatedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    backgroundColor: AppColors.primary,
                                    elevation: 0,
                                    minimumSize: const Size(0, 48),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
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
                              ],
                            ),
                          )
                        else ...[
                          // Header Tanggal
                          Text(
                            'Hari ini · $todayStr',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 8),

                          // Daftar Kartu Riwayat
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
                              children: [
                                for (int i = 0; i < items.length; i++)
                                  ActivityItemTile(
                                    item: items[i],
                                    showDivider: i < items.length - 1,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Keterangan batas penyimpanan
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 16,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  provider.isBackendMode
                                      ? 'Menyimpan hingga 500 catatan terakhir di HP.'
                                      : 'Data simulasi. Disimpan lokal di HP (maks. 500 catatan).',
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        fontSize: 12,
                                        height: 16 / 12,
                                        color: AppColors.textSecondary,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ],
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
}
