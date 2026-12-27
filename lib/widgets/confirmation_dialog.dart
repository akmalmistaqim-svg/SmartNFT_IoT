import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Dialog konfirmasi tindakan sensitif (Reset Simulasi & Hapus Riwayat)
/// yang dirancang persis sesuai spesifikasi UI/UX Design System.
class ConfirmationDialog extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String content;
  final String cancelText;
  final String confirmText;
  final Color confirmButtonColor;
  final VoidCallback onConfirm;

  const ConfirmationDialog({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.title,
    required this.content,
    this.cancelText = 'Batal',
    required this.confirmText,
    required this.confirmButtonColor,
    required this.onConfirm,
  });

  static Future<bool?> showResetDialog(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierColor: AppColors.dialogBackdrop,
      builder: (ctx) => ConfirmationDialog(
        icon: Icons.refresh_rounded,
        iconBg: AppColors.primarySoft,
        iconFg: AppColors.primary,
        title: 'Reset simulasi?',
        content:
            'Nilai sensor, status pompa, dan skenario akan dikembalikan ke kondisi awal (Normal, Pompa ON). Catatan riwayat tidak akan terhapus.',
        confirmText: 'Reset',
        confirmButtonColor: AppColors.primary,
        onConfirm: () => Navigator.of(ctx).pop(true),
      ),
    );
  }

  static Future<bool?> showClearHistoryDialog(
    BuildContext context, {
    bool isBackendMode = false,
  }) {
    return showDialog<bool>(
      context: context,
      barrierColor: AppColors.dialogBackdrop,
      builder: (ctx) => ConfirmationDialog(
        icon: Icons.delete_outline_rounded,
        iconBg: AppColors.dangerBg,
        iconFg: AppColors.dangerText,
        title: 'Hapus semua riwayat?',
        content: isBackendMode
            ? 'Semua catatan aktivitas di HP akan dihapus. Tindakan ini tidak bisa dibatalkan.'
            : 'Semua catatan simulasi di HP akan dihapus. Tindakan ini tidak bisa dibatalkan.',
        confirmText: 'Hapus',
        confirmButtonColor: AppColors.dangerText,
        onConfirm: () => Navigator.of(ctx).pop(true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Icon container 40x40
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Icon(
                  icon,
                  size: 20,
                  color: iconFg,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Title
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),

            // Content
            Text(
              content,
              style: const TextStyle(
                fontSize: 13.5,
                height: 20 / 13.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 22),

            // Action Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(cancelText),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: onConfirm,
                  style: ElevatedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: confirmButtonColor,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(confirmText),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

