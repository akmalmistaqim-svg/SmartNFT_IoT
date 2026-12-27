import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/activity_log.dart';
import '../theme/app_colors.dart';

/// Baris log aktivitas bergaya bersih (indikator titik warna + tipografi rapat).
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
    final Color dotColor;
    final String tagLabel;
    final Color tagFg;

    switch (item.category) {
      case ActivityCategory.sensor:
        dotColor = AppColors.waterAccent;
        tagLabel = 'Sensor';
        tagFg = AppColors.waterAccent;
        break;
      case ActivityCategory.pump:
        dotColor = AppColors.primary;
        tagLabel = 'Pompa';
        tagFg = AppColors.primaryDark;
        break;
      case ActivityCategory.warn:
        dotColor = AppColors.warning;
        tagLabel = 'Peringatan';
        tagFg = AppColors.warningText;
        break;
      case ActivityCategory.system:
      case ActivityCategory.all:
        dotColor = AppColors.textSecondary;
        tagLabel = 'Sistem';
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
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 12),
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
                              fontSize: 13.5,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formattedTime,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.description,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          tagLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tagFg,
                          ),
                        ),
                        if (item.formattedValue.isNotEmpty) ...[
                          const Text(
                            '·',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Text(
                            item.formattedValue,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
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
