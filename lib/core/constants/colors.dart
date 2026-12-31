import 'package:flutter/material.dart';

/// InsideTeam brand color palette and theme colors
class AppColors {
  AppColors._();

  // Brand palette, from design/logo-kit. Orange marks everything that can be
  // pressed or is selected. It is dark enough for small white text on top.
  static const Color brand = Color(0xFFD1450B);
  static const Color brandDark = Color(0xFF7C2D12);
  static const Color brandLight = Color(0xFFFFF7ED);
  static const Color brandBorder = Color(0xFFFED7AA);
  static const Color brandOnDark = Color(0xFFFB923C);
  static const Color warmAmber = Color(0xFFFBBF24);
  static const Color navy = Color(0xFF0F172A);
  static const Color offWhite = Color(0xFFF8FAFC);
  static const Color darkText = Color(0xFF1E293B);

  // Supportive UI colors
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color textMuted = Color(0xFF64748B);
  static const Color textSubtle = Color(0xFF94A3B8);
  static const Color borderLight = Color(0xFFE2E8F0);
  static const Color borderCard = Color(0xFFEEF2F6);

  // Status colours: only for meaning, never for decoration.
  static const Color errorRed = Color(0xFFEF4444);
  static const Color inProgress = Color(0xFF475569);
  static const Color successGreen = Color(0xFF16A34A);

  // Role badge colors
  static const Color staffBadgeBg = Color(0xFFE2E8F0); // Light slate
  static const Color staffBadgeText = Color(0xFF334155);
  static const Color adminBadgeBg = Color(0xFFFEF3C7); // Light amber
  static const Color adminBadgeText = Color(0xFFB45309);
}
