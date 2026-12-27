import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Strip pemberitahuan ramping dengan aksen garis kiri (tanpa kotak border berat).
class DemoBanner extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;

  const DemoBanner({
    super.key,
    this.title = 'Mode Simulasi',
    this.description = 'Menampilkan data contoh, bukan sensor asli.',
    this.icon = Icons.science_rounded,
    this.backgroundColor = AppColors.primarySoft,
    this.borderColor = AppColors.primary,
    this.foregroundColor = AppColors.primaryDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3.5, color: borderColor),
            Expanded(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(icon, size: 17, color: foregroundColor),
                    const SizedBox(width: 9),
                    Expanded(
                      child: RichText(
                        text: TextSpan(
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.32,
                            color: foregroundColor,
                          ),
                          children: [
                            TextSpan(
                              text: '$title — ',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(
                              text: description,
                              style: const TextStyle(
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
