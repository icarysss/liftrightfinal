import 'package:flutter/material.dart';

/// Neutral/slate tones for the post-workout stats module, kept local to
/// this module rather than added to the app's shared theme file - the
/// brief for this feature calls for this exact palette and this widget set
/// is meant to be a self-contained, drop-in module that doesn't require
/// touching shared app theming to use.
class SlatePalette {
  SlatePalette._();

  static const Color slate50 = Color(0xFFF8FAFC);
  static const Color slate100 = Color(0xFFF1F5F9);
  static const Color slate200 = Color(0xFFE2E8F0);
  static const Color slate300 = Color(0xFFCBD5E1);
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate500 = Color(0xFF64748B);
  static const Color slate600 = Color(0xFF475569);
  static const Color slate700 = Color(0xFF334155);
  static const Color slate800 = Color(0xFF1E293B);
  static const Color slate900 = Color(0xFF0F172A);

  /// Background for the screen itself.
  static Color background(bool isDarkMode) => isDarkMode ? slate900 : slate50;

  /// Background for cards/containers sitting on [background].
  static Color surface(bool isDarkMode) => isDarkMode ? slate800 : Colors.white;

  /// Hairline borders on [surface] containers.
  static Color border(bool isDarkMode) => isDarkMode ? slate700 : slate200;

  /// Primary (heading-weight) text.
  static Color textPrimary(bool isDarkMode) => isDarkMode ? slate50 : slate800;

  /// Secondary (muted/remarks) text.
  static Color textSecondary(bool isDarkMode) => isDarkMode ? slate400 : slate500;

  /// Subtle fill for pills/badges/placeholders.
  static Color subtleFill(bool isDarkMode) => isDarkMode ? slate700 : slate100;
}
