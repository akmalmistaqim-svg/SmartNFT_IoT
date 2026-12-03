import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/activity_log.dart';
import '../theme/app_colors.dart';

/// Item baris riwayat aktivitas yang seragam di Beranda dan Riwayat.
class ActivityItemTile extends StatelessWidget {
  final ActivityItem item;
  final bool showDivider;

  const ActivityItemTile({
    super.key,
    required this.item,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    Color iconBg;
    Color iconFg;
    IconData iconData;
    String tagLabel;
    Color tagBg;
    Color tagFg;

    switch (item.category) {
      case ActivityCategory.sensor:
        iconBg = AppColors.waterSoft;
        iconFg = AppColors.waterAccent;
        iconData = Icons.show_chart_rounded;
        tagLabel = 'Sensor';
        tagBg = AppColors.waterSoft;
        tagFg = AppColors.waterAccent;
        break;
      case ActivityCategory.pump:
        iconBg = AppColors.primarySoft;
        iconFg = AppColors.primary;
        iconData = Icons.power_settings_new_rounded;
        tagLabel = 'Pompa';
        tagBg = AppColors.primarySoft;
        tagFg = AppColors.primaryDark;
        break;
      case ActivityCategory.warn:
        iconBg = AppColors.warningBg;
        iconFg = AppColors.warningText;
        iconData = Icons.warning_rounded;
        tagLabel = 'Peringatan';
        tagBg = AppColors.warningBg;
        tagFg = AppColors.warningText;
        break;
      case ActivityCategory.system:
      case ActivityCategory.all:
        iconBg = AppColors.chipInactive;
        iconFg = AppColors.textSecondary;
        iconData = Icons.settings_rounded;
        tagLabel = 'Sistem';
        tagBg = AppColors.chipInactive;
        tagFg = AppColors.textMuted;
        break;
    }

    final formattedTime = DateFormat('HH:mm').format(item.timestamp);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon container 36x36
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Icon(
                    iconData,
                    size: 18,
                    color: iconFg,
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Konten teks
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            style: const TextStyle(
                              fontSize: 14,
                              height: 18 / 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formattedTime,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.description,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 16 / 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Baris Tag / Chips
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          height: 20,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: tagBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Center(
                            child: Text(
                              tagLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: tagFg,
                              ),
                            ),
                          ),
                        ),
                        if (item.formattedValue.isNotEmpty)
                          Container(
                            height: 20,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppColors.cardBorder,
                                width: 1,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                item.formattedValue,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(),
      ],
    );
  }
}

