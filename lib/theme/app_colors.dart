import 'package:flutter/material.dart';

class AppColors {
  // Primary Red - Deep, rich red
  static const Color primaryRed = Color(0xFFC41E3A);

  // Secondary Red - Brighter red for accents
  static const Color secondaryRed = Color(0xFFE74C3C);

  // Cream - Warm, light cream background
  static const Color cream = Color(0xFFFFF8DC);

  // Off-white - Very light background
  static const Color offWhite = Color(0xFFFFFAF6);

  // Dark text
  static const Color darkText = Color(0xFF2C2C2C);

  // Light grey for secondary text
  static const Color lightGrey = Color(0xFF757575);

  // Input background
  static const Color inputBackground = Color(0xFFF5E6E8);

  // Red with opacity for shadows
  static Color redWithOpacity(double opacity) =>
      primaryRed.withValues(alpha: opacity);

  // Cream with opacity
  static Color creamWithOpacity(double opacity) =>
      cream.withValues(alpha: opacity);
}
