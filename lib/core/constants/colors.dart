import 'package:flutter/material.dart';

/// InsideTeam brand color palette and theme colors
class AppColors {
  AppColors._();

  // Brand palette, from design/logo-kit. Teal marks everything that can be
  // pressed or is selected; yellow is a small highlight only.
  static const Color teal = Color(0xFF0F766E);
  static const Color tealDark = Color(0xFF134E4A);
  static const Color tealLight = Color(0xFFF0FDFA);
  static const Color tealBorder = Color(0xFF99F6E4);
  static const Color tealOnDark = Color(0xFF2DD4BF);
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
  static const Color successGreen = Color(0xFF16A34A);

  // Role badge colors
  static const Color staffBadgeBg = Color(0xFFCCFBF1); // Light teal
  static const Color staffBadgeText = teal;
  static const Color adminBadgeBg = Color(0xFFFEF3C7); // Light amber
  static const Color adminBadgeText = Color(0xFFB45309);
}
