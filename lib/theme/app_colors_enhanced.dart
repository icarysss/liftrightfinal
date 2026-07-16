import 'package:flutter/material.dart';

class AppColorsEnhanced {
  // Primary colors
  static const Color primaryRed = Color(0xFFEF4444);
  static const Color primaryRedDark = Color(0xFFDC2626);
  static const Color primaryRedLight = Color(0xFFFEE2E2);

  // Secondary colors
  static const Color accentOrange = Color(0xFFF97316);
  static const Color accentBlue = Color(0xFF3B82F6);
  static const Color accentGreen = Color(0xFF10B981);
  static const Color accentPurple = Color(0xFF8B5CF6);

  // Background
  static const Color offWhite = Color(0xFFFAFAFA);
  static const Color white = Colors.white;
  static const Color darkBg = Color(0xFF0F172A);

  // Text colors
  static const Color darkText = Color(0xFF1F2937);
  static const Color lightText = Color(0xFF6B7280);
  static const Color mutedText = Color(0xFF9CA3AF);

  // Utility colors
  static const Color lightGrey = Color(0xFFD1D5DB);
  static const Color borderGrey = Color(0xFFE5E7EB);
  static const Color inputBackground = Color(0xFFF3F4F6);
  static const Color successGreen = Color(0xFF059669);
  static const Color warningYellow = Color(0xFFFCD34D);
  static const Color errorRed = Color(0xFFDC2626);

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primaryRed, accentOrange],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient coolGradient = LinearGradient(
    colors: [accentBlue, accentPurple],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient healthGradient = LinearGradient(
    colors: [accentGreen, accentBlue],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient warmGradient = LinearGradient(
    colors: [accentOrange, Color(0xFFEC4899)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Opacity colors
  static Color redWithOpacity(double opacity) =>
      primaryRed.withValues(alpha: opacity);
  static Color blueWithOpacity(double opacity) =>
      accentBlue.withValues(alpha: opacity);
  static Color greenWithOpacity(double opacity) =>
      accentGreen.withValues(alpha: opacity);
}
