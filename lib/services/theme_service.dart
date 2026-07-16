import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeService extends ChangeNotifier {
  static final ThemeService _instance = ThemeService._internal();
  factory ThemeService() => _instance;
  ThemeService._internal();

  bool _isDarkMode = false;
  late SharedPreferences _prefs;

  bool get isDarkMode => _isDarkMode;
  Brightness get brightness => _isDarkMode ? Brightness.dark : Brightness.light;

  // Initialize theme preference from storage
  Future<void> initialize() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _isDarkMode = _prefs.getBool('darkMode') ?? false;
      notifyListeners();
    } catch (e) {
      _isDarkMode = false;
    }
  }

  // Toggle dark mode
  Future<void> toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;
    try {
      await _prefs.setBool('darkMode', _isDarkMode);
    } catch (e) {
      // Handle error silently
    }
    notifyListeners();
  }

  // Set dark mode explicitly
  Future<void> setDarkMode(bool isDark) async {
    if (_isDarkMode == isDark) return;
    _isDarkMode = isDark;
    try {
      await _prefs.setBool('darkMode', _isDarkMode);
    } catch (e) {
      // Handle error silently
    }
    notifyListeners();
  }
}
