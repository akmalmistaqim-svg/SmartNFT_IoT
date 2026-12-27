import 'package:flutter/material.dart';
import '../models/sensor_data.dart';
import '../theme/app_colors.dart';

/// Strip ringkasan status operasional sistem hidroponik.
/// Memakai aksen garis samping tegas agar jelas tanpa menumpuk kotak ikon besar.
class StatusCard extends StatelessWidget {
  final SystemStatus status;
  final int? rawWaterAdc;
  final bool isBackendWaiting;
  final String? backendError;

  const StatusCard({
    super.key,
    required this.status,
    this.rawWaterAdc,
    this.isBackendWaiting = false,
    this.backendError,
  });

  @override
  Widget build(BuildContext context) {
    final Color cardBg;
    final Color accentColor;
    final Color titleColor;
    final String labelText;
    final String descText;
    final bool isAlert;

    if (backendError != null) {
      cardBg = AppColors.dangerCardBg;
      accentColor = AppColors.danger;
      titleColor = AppColors.dangerText;
      labelText = 'Server tidak terjangkau';
      descText = backendError!;
      isAlert = true;
    } else if (isBackendWaiting) {
      cardBg = AppColors.warningCardBg;
      accentColor = AppColors.warning;
      titleColor = AppColors.warningText;
      labelText = 'Menunggu ESP32';
      descText = 'Server aktif, menunggu data pertama dari alat.';
      isAlert = true;
    } else {
      labelText = status.label;
      descText = status.description;
      switch (status) {
        case SystemStatus.normal:
          cardBg = AppColors.surface;
          accentColor = AppColors.success;
          titleColor = AppColors.primaryDark;
          isAlert = false;
          break;
        case SystemStatus.pumpOff:
          cardBg = AppColors.surface;
          accentColor = AppColors.heroInactiveDot;
          titleColor = AppColors.textPrimary;
          isAlert = false;
          break;
        case SystemStatus.needCheck:
          cardBg = AppColors.warningCardBg;
          accentColor = AppColors.warning;
          titleColor = AppColors.warningText;
          isAlert = true;
          break;
        case SystemStatus.flowError:
          cardBg = AppColors.dangerCardBg;
          accentColor = AppColors.danger;
          titleColor = AppColors.dangerText;
          isAlert = true;
          break;
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isAlert ? accentColor.withValues(alpha: 0.45) : AppColors.cardBorder,
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accentColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(13, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: accentColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            labelText,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: titleColor,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: Text(
                        descText,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    if (!isBackendWaiting &&
                        backendError == null &&
                        status == SystemStatus.needCheck &&
                        rawWaterAdc != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        margin: const EdgeInsets.only(left: 16),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warningBg,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'Level air RAW',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.warningText,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$rawWaterAdc ADC · Rendah',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.warningText,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
