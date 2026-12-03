import 'package:flutter/material.dart';

/// Design tokens and color palette for Smart NFT Hidroponik.
/// Direct implementation of the UI/UX Design System.
class AppColors {
  AppColors._();

  // Primary greens
  static const Color primary = Color(0xFF247A4B); // Tombol utama, nav aktif
  static const Color primaryDark = Color(0xFF174D32); // Judul, badge DEMO
  static const Color primarySoft = Color(0xFFE8F3EC); // Latar ikon, chip aktif
  static const Color secondary = Color(0xFFB9E4C9); // Border tombol outline

  // Background and Surfaces
  static const Color background = Color(0xFFF5F8F5); // Latar halaman
  static const Color surface = Color(0xFFFFFFFF); // Kartu, bottom nav
  static const Color cardBorder = Color(0xFFE1E9E2); // Garis batas kartu

  // Text colors
  static const Color textPrimary = Color(0xFF183329); // Teks utama, snackbar
  static const Color textSecondary = Color(0xFF5F6E66); // Label & keterangan
  static const Color textMuted = Color(0xFF4A5852); // Teks redup

  // Status colors
  static const Color success = Color(0xFF2E9D62); // Titik status normal
  static const Color successBg = Color(0xFFE8F3EC);
  static const Color successText = Color(0xFF174D32);

  static const Color warning = Color(0xFFE6A23C); // Border perlu diperiksa
  static const Color warningBg = Color(0xFFFDF3E2);
  static const Color warningCardBg = Color(0xFFFFFBF3);
  static const Color warningText = Color(0xFF8A5A0E);

  static const Color danger = Color(0xFFD9534F); // Border gangguan
  static const Color dangerBg = Color(0xFFFBEAEA);
  static const Color dangerCardBg = Color(0xFFFFF8F8);
  static const Color dangerText = Color(0xFFB03A36);
  static const Color dangerBorder = Color(0xFFE8B4B2);

  // Water / Cyan accents
  static const Color waterAccent = Color(0xFF1D6672); // Aksen sensor air
  static const Color waterSoft = Color(0xFFE2F0F2); // Latar ikon sensor air

  // Neutral chips & inactive items
  static const Color chipInactive = Color(0xFFEEF2EF);
  static const Color chipBorder = Color(0xFFE1E9E2);

  // Snackbar & Dialog overlay
  static const Color snackbarBg = Color(0xFF183329);
  static const Color dialogBackdrop = Color(0x73183329); // rgba(24, 51, 41, 0.45)
}

