import 'package:flutter/material.dart';
import '../models/sensor_data.dart';
import '../theme/app_colors.dart';

/// Kartu ringkasan status operasional sistem hidroponik (PRD FR-05).
/// Menyesuaikan tampilan warna, border, dan ikon sesuai keadaan simulasi maupun backend.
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
    Color cardBg;
    Color borderColor;
    Color iconBg;
    Color iconFg;
    Color titleColor;
    IconData iconData;
    String labelText;
    String descText;

    if (backendError != null) {
      cardBg = AppColors.dangerCardBg;
      borderColor = AppColors.danger;
      iconBg = AppColors.dangerBg;
      iconFg = AppColors.dangerText;
      titleColor = AppColors.dangerText;
      iconData = Icons.cloud_off_rounded;
      labelText = 'Server tidak terjangkau';
      descText = backendError!;
    } else if (isBackendWaiting) {
      cardBg = AppColors.warningCardBg;
      borderColor = AppColors.warning;
      iconBg = AppColors.warningBg;
      iconFg = AppColors.warningText;
      titleColor = AppColors.warningText;
      iconData = Icons.hourglass_top_rounded;
      labelText = 'Menunggu ESP32';
      descText = 'Server aktif, menunggu data pertama dari alat.';
    } else {
      labelText = status.label;
      descText = status.description;
      switch (status) {
        case SystemStatus.normal:
          cardBg = AppColors.surface;
          borderColor = AppColors.cardBorder;
          iconBg = AppColors.primarySoft;
          iconFg = AppColors.primary;
          titleColor = AppColors.primary;
          iconData = Icons.check_circle_rounded;
          break;

        case SystemStatus.pumpOff:
          cardBg = AppColors.surface;
          borderColor = AppColors.cardBorder;
          iconBg = AppColors.chipInactive;
          iconFg = AppColors.textSecondary;
          titleColor = AppColors.textPrimary;
          iconData = Icons.pause_circle_rounded;
          break;

        case SystemStatus.needCheck:
          cardBg = AppColors.warningCardBg;
          borderColor = AppColors.warning;
          iconBg = AppColors.warningBg;
          iconFg = AppColors.warningText;
          titleColor = AppColors.warningText;
          iconData = Icons.warning_rounded;
          break;

        case SystemStatus.flowError:
          cardBg = AppColors.dangerCardBg;
          borderColor = AppColors.danger;
          iconBg = AppColors.dangerBg;
          iconFg = AppColors.dangerText;
          titleColor = AppColors.dangerText;
          iconData = Icons.cancel_rounded;
          break;
      }
    }

    final bool highlightBorder = backendError != null ||
        isBackendWaiting ||
        status == SystemStatus.needCheck ||
        status == SystemStatus.flowError;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: borderColor,
          width: highlightBorder ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon container 44x44
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: Icon(
                    iconData,
                    color: iconFg,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Title and Description
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'STATUS SISTEM',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      labelText,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: titleColor,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      descText,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            height: 18 / 13,
                            color: AppColors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Jika kondisi air rendah, tampilkan badge info tambahan seperti di desain
          if (!isBackendWaiting &&
              backendError == null &&
              status == SystemStatus.needCheck &&
              rawWaterAdc != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.warningBg,
                borderRadius: BorderRadius.circular(12),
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
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
