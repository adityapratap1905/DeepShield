import 'package:flutter/material.dart';

/// DeepShield's midnight and glacier color system.
abstract class AppColors {
  AppColors._();

  static const Color backgroundDark = Color(0xFF07111F);
  static const Color backgroundLight = Color(0xFFF3F6FB);
  static const Color surfaceDark = Color(0xFF0C192B);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color cardDark = Color(0xFF101F33);
  static const Color cardLight = Color(0xFFFFFFFF);
  static const Color cardBorderDark = Color(0xFF1D3049);
  static const Color cardBorderLight = Color(0xFFE2E9F2);

  static const Color primary = Color(0xFF8DA8FF);
  static const Color primaryDim = Color(0xFF6D8CF0);
  static const Color primaryGlow = Color(0x338DA8FF);
  static const Color primaryContainer = Color(0xFF1A2B4A);
  static const Color primaryLight = Color(0xFF405CE6);
  static const Color primaryContainerLight = Color(0xFFE7ECFF);

  static const Color secondary = Color(0xFF50D8C4);
  static const Color secondaryDim = Color(0xFF1D9C91);
  static const Color secondaryGlow = Color(0x3350D8C4);
  static const Color secondaryContainer = Color(0xFF123A3D);

  static const Color danger = Color(0xFFFF6B79);
  static const Color dangerLight = Color(0xFFD94352);
  static const Color dangerGlow = Color(0x33FF6B79);
  static const Color dangerContainer = Color(0xFF3B202B);
  static const Color dangerContainerLight = Color(0xFFFFE9EC);

  static const Color warning = Color(0xFFFFC56B);
  static const Color warningLight = Color(0xFFB96A12);
  static const Color warningGlow = Color(0x33FFC56B);
  static const Color warningContainer = Color(0xFF3A2C1D);
  static const Color warningContainerLight = Color(0xFFFFF1D9);

  static const Color success = Color(0xFF50D8A3);
  static const Color successLight = Color(0xFF16855F);
  static const Color successGlow = Color(0x3350D8A3);
  static const Color successContainer = Color(0xFF15382E);
  static const Color successContainerLight = Color(0xFFE0F6EC);

  static const Color textPrimaryDark = Color(0xFFF3F6FC);
  static const Color textSecondaryDark = Color(0xFFA6B4C8);
  static const Color textTertiaryDark = Color(0xFF687A92);
  static const Color textPrimaryLight = Color(0xFF152238);
  static const Color textSecondaryLight = Color(0xFF61718A);
  static const Color textTertiaryLight = Color(0xFF8897AB);

  static const Color glassWhite = Color(0xCCFFFFFF);
  static const Color glassBorderLight = Color(0x99FFFFFF);
  static const Color glassDark = Color(0xCC101F33);
  static const Color glassBorderDark = Color(0x331A2A40);
  static const double glassBlurSigma = 22.0;

  static const Color dividerDark = Color(0xFF1D3049);
  static const Color dividerLight = Color(0xFFE6ECF3);
  static const Color shimmerBaseDark = Color(0xFF14243A);
  static const Color shimmerHighlightDark = Color(0xFF1C304A);
  static const Color shimmerBaseLight = Color(0xFFE7EDF5);
  static const Color shimmerHighlightLight = Color(0xFFF5F8FC);

  static const LinearGradient primaryGradientDark = LinearGradient(
    colors: [Color(0xFF8DA8FF), Color(0xFF54D6D1)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient primaryGradientLight = LinearGradient(
    colors: [Color(0xFF405CE6), Color(0xFF268CCB)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient primaryGradient = primaryGradientDark;
  static const LinearGradient dangerGradient = LinearGradient(
    colors: [Color(0xFFFF7883), Color(0xFFD94352)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient safeGradient = LinearGradient(
    colors: [Color(0xFF50D8A3), Color(0xFF168A88)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient safeGradientLight = LinearGradient(
    colors: [Color(0xFF24A875), Color(0xFF158E91)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Color threatColor(String level, {bool isDark = true}) {
    switch (level.toLowerCase()) {
      case 'safe':
        return isDark ? success : successLight;
      case 'low':
        return isDark ? warning : warningLight;
      case 'medium':
        return isDark ? const Color(0xFFFFA84D) : const Color(0xFFB96A12);
      case 'high':
      case 'critical':
      case 'dangerous':
      case 'fake':
        return isDark ? danger : dangerLight;
      default:
        return isDark ? textSecondaryDark : textSecondaryLight;
    }
  }

  static Color threatGlow(String level) {
    switch (level.toLowerCase()) {
      case 'safe':
        return successGlow;
      case 'low':
        return warningGlow;
      case 'medium':
        return const Color(0x33FFA84D);
      case 'high':
      case 'critical':
      case 'dangerous':
      case 'fake':
        return dangerGlow;
      default:
        return Colors.transparent;
    }
  }
}
