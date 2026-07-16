import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../widgets/bubble_effects.dart';
import '../services/auth_service.dart';
import '../services/theme_service.dart';
import '../services/accessibility_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool notificationsEnabled = true;
  late AccessibilityService _accessibilityService;

  @override
  void initState() {
    super.initState();
    _accessibilityService = Provider.of<AccessibilityService>(context, listen: false);
  }

  @override
  Widget build(BuildContext context) {
    final themeService = Provider.of<ThemeService>(context);
    final user = context.watch<AuthService>().currentUser;
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode ? const Color(0xFF121212) : AppColorsEnhanced.offWhite;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: BubbleIcon(
          icon: Icons.arrow_back,
          color: textColor,
          onTap: () => Navigator.pop(context),
        ),
        title: Text(
          'Settings',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Profile section
            Text(
              'Profile',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            const SizedBox(height: 12),
            BubbleCard(
              glowColor: AppColorsEnhanced.primaryRed,
              onTap: () => Navigator.pushNamed(context, '/edit-profile'),
              child: Container(
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColorsEnhanced.borderGrey,
                    width: 1,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      BubbleIcon(
                        icon: Icons.person,
                        size: 48,
                        color: AppColorsEnhanced.primaryRed,
                        onTap: () => Navigator.pushNamed(context, '/edit-profile'),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.name ?? 'User',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              user?.email ?? 'user@email.com',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                                color: isDarkMode ? const Color(0xFF888888) : AppColorsEnhanced.lightGrey,
                              ),
                            ),
                          ],
                        ),
                      ),
                      BubbleIcon(
                        icon: Icons.edit,
                        color: AppColorsEnhanced.primaryRed,
                        onTap: () => Navigator.pushNamed(context, '/edit-profile'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Preferences
            Text(
              'Preferences',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            const SizedBox(height: 12),
            _buildSettingItem(
              'Notifications',
              'Receive workout reminders',
              Icons.notifications,
              notificationsEnabled,
              (value) {
                setState(() => notificationsEnabled = value);
              },
              isDarkMode: isDarkMode,
              cardColor: cardColor,
              textColor: textColor,
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              'Dark Mode',
              'Use dark theme throughout the app',
              Icons.dark_mode,
              themeService.isDarkMode,
              (value) => themeService.setDarkMode(value),
              isDarkMode: isDarkMode,
              cardColor: cardColor,
              textColor: textColor,
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              'Text-to-Speech',
              'Enable voice guidance',
              Icons.volume_up,
              _accessibilityService.isTtsEnabled,
              (value) => setState(() => _accessibilityService.setTtsEnabled(value)),
              isDarkMode: isDarkMode,
              cardColor: cardColor,
              textColor: textColor,
            ),
            const SizedBox(height: 8),
            _buildSettingItem(
              'Speech-to-Text',
              'Enable voice input',
              Icons.mic,
              _accessibilityService.isSttEnabled,
              (value) => setState(() => _accessibilityService.setSttEnabled(value)),
              isDarkMode: isDarkMode,
              cardColor: cardColor,
              textColor: textColor,
            ),
            const SizedBox(height: 8),
            _buildTextScaleSlider(cardColor, textColor, isDarkMode),
            const SizedBox(height: 24),

            // Support
            Text(
              'Support & Info',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            const SizedBox(height: 12),
            _buildSettingButton(
              'Help & FAQ',
              'Get help and answers',
              Icons.help,
              onTap: () => Navigator.pushNamed(context, '/help-faq'),
              isDarkMode: isDarkMode,
              cardColor: cardColor,
              textColor: textColor,
            ),
            const SizedBox(height: 8),
            _buildSettingButton(
              'About LIFTRIGHT',
              'Version 1.0.0',
              Icons.info,
              onTap: () => Navigator.pushNamed(context, '/about-us'),
              isDarkMode: isDarkMode,
              cardColor: cardColor,
              textColor: textColor,
            ),
            const SizedBox(height: 24),

            // Logout
            BubbleButton(
              glowColor: AppColorsEnhanced.errorRed,
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    backgroundColor: cardColor,
                    title: Text(
                      'Log Out',
                      style: TextStyle(color: textColor),
                    ),
                    content: Text(
                      'Are you sure you want to log out?',
                      style: TextStyle(color: textColor),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(
                          'Cancel',
                          style: TextStyle(color: AppColorsEnhanced.primaryRed),
                        ),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColorsEnhanced.errorRed,
                        ),
                        child: const Text('Log Out'),
                      ),
                    ],
                  ),
                );

                if (confirmed == true) {
                  await _handleLogout();
                }
              },
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: null, // Handled by BubbleButton
                  icon: const Icon(Icons.logout),
                  label: const Text('Log Out'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColorsEnhanced.errorRed,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Future<void> _handleLogout() async {
    await AuthService().logout();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      '/',
      (route) => false,
    );
  }

  Widget _buildTextScaleSlider(Color cardColor, Color textColor, bool isDarkMode) {
    return BubbleCard(
      glowColor: AppColorsEnhanced.primaryRed,
      child: Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColorsEnhanced.borderGrey,
            width: 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.text_fields,
                    color: AppColorsEnhanced.primaryRed,
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Text Size',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                        Text(
                          'Adjust text size for better readability',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDarkMode ? const Color(0xFF888888) : AppColorsEnhanced.lightGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Slider(
                value: _accessibilityService.textScale,
                min: 0.8,
                max: 2.0,
                divisions: 6,
                label: _accessibilityService.textScale.toStringAsFixed(1),
                onChanged: (value) {
                  setState(() {
                    _accessibilityService.setTextScale(value);
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingItem(
    String title,
    String subtitle,
    IconData icon,
    bool value,
    ValueChanged<bool> onChanged, {
    required bool isDarkMode,
    required Color cardColor,
    required Color textColor,
  }) {
    return BubbleCard(
      glowColor: AppColorsEnhanced.primaryRed,
      onTap: () => onChanged(!value),
      child: Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColorsEnhanced.borderGrey,
            width: 1,
          ),
        ),
        child: ListTile(
          leading: BubbleIcon(
            icon: icon,
            color: AppColorsEnhanced.primaryRed,
            onTap: () => onChanged(!value),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: isDarkMode ? const Color(0xFF888888) : AppColorsEnhanced.lightGrey,
            ),
          ),
          trailing: Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColorsEnhanced.primaryRed,
          ),
        ),
      ),
    );
  }

  Widget _buildSettingButton(
    String title,
    String subtitle,
    IconData icon, {
    required VoidCallback onTap,
    required bool isDarkMode,
    required Color cardColor,
    required Color textColor,
  }) {
    return BubbleCard(
      glowColor: AppColorsEnhanced.primaryRed,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColorsEnhanced.borderGrey,
            width: 1,
          ),
        ),
        child: ListTile(
          onTap: onTap,
          leading: BubbleIcon(
            icon: icon,
            color: AppColorsEnhanced.primaryRed,
            onTap: onTap,
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: isDarkMode ? const Color(0xFF888888) : AppColorsEnhanced.lightGrey,
            ),
          ),
          trailing: BubbleIcon(
            icon: Icons.arrow_forward_ios,
            size: 16,
            color: isDarkMode ? const Color(0xFF888888) : AppColorsEnhanced.lightGrey,
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}
