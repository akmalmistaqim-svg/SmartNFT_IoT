import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Banner penanda sumber data aktif (`MODE DEMO · DATA SIMULASI`, `MODE BACKEND`, dsb).
class DemoBanner extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;

  const DemoBanner({
    super.key,
    this.title = 'MODE DEMO · DATA SIMULASI',
    this.description = 'Semua nilai adalah contoh, bukan hasil sensor asli.',
    this.icon = Icons.science_rounded,
    this.backgroundColor = AppColors.primarySoft,
    this.borderColor = AppColors.primary,
    this.foregroundColor = AppColors.primaryDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: borderColor,
          width: 1,
          strokeAlign: BorderSide.strokeAlignInside,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 20,
            color: foregroundColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                  fontSize: 12,
                  height: 16 / 12,
                  color: foregroundColor,
                ),
                children: [
                  TextSpan(
                    text: '$title\n',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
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
    );
  }
}
