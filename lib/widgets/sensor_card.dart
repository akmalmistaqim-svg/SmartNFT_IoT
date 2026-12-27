import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Sel metrik sensor ringkas pada grid garis tipis Beranda (tanpa kotak ikon pastel ganda).
class SensorCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String unit;
  final String note;
  final Color iconBg;
  final Color iconFg;
  final Widget? badgeWidget;
  final bool isWarning;
  final bool isDanger;
  final bool embedded;

  const SensorCard({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.unit,
    required this.note,
    this.iconBg = AppColors.primarySoft,
    this.iconFg = AppColors.primary,
    this.badgeWidget,
    this.isWarning = false,
    this.isDanger = false,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg = isDanger
        ? AppColors.dangerCardBg
        : (isWarning ? AppColors.warningCardBg : AppColors.surface);
    final Color accentColor = isDanger
        ? AppColors.dangerText
        : (isWarning ? AppColors.warningText : iconFg);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: embedded
          ? BoxDecoration(color: bg)
          : BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDanger
                    ? AppColors.danger
                    : (isWarning ? AppColors.warning : AppColors.cardBorder),
                width: 1,
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: accentColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 27,
                    height: 1.08,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.7,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isDanger
                        ? AppColors.dangerText
                        : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (badgeWidget != null)
            badgeWidget!
          else
            Text(
              note,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: AppColors.textMuted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}
