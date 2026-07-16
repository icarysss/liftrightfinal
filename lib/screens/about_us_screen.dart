import 'package:flutter/material.dart';
import '../theme/app_colors_enhanced.dart';
import '../widgets/bubble_effects.dart';

class AboutUsScreen extends StatelessWidget {
  const AboutUsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode ? const Color(0xFF121212) : AppColorsEnhanced.offWhite;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;
    final secondaryTextColor = isDarkMode ? const Color(0xFFBBBBBB) : AppColorsEnhanced.lightGrey;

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
          'About Us',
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
            // Logo/Header
            Center(
              child: Column(
                children: [
                  Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      color: AppColorsEnhanced.primaryRed,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Center(
                      child: Text(
                        'LR',
                        style: TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'LIFTRIGHT',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'v1.0.0',
                    style: TextStyle(
                      fontSize: 14,
                      color: secondaryTextColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            // About Section
            _buildSectionTitle('About LIFTRIGHT', isDarkMode, textColor),
            const SizedBox(height: 12),
            Text(
              'LIFTRIGHT is your ultimate fitness companion designed to help you achieve your workout goals. Our app provides intelligent workout tracking, performance analytics, and personalized guidance to maximize your training results.',
              style: TextStyle(
                fontSize: 14,
                color: secondaryTextColor,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 24),

            // Mission Section
            _buildSectionTitle('Our Mission', isDarkMode, textColor),
            const SizedBox(height: 12),
            Text(
              'To empower fitness enthusiasts with cutting-edge technology that makes strength training more effective, engaging, and accessible to everyone.',
              style: TextStyle(
                fontSize: 14,
                color: secondaryTextColor,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 24),

            // Features Section
            _buildSectionTitle('Key Features', isDarkMode, textColor),
            const SizedBox(height: 12),
            _buildFeatureItem('📊 Real-time Workout Tracking', isDarkMode, secondaryTextColor),
            _buildFeatureItem('📈 Performance Analytics', isDarkMode, secondaryTextColor),
            _buildFeatureItem('🔗 Bluetooth Device Integration', isDarkMode, secondaryTextColor),
            _buildFeatureItem('🌙 Dark Mode Support', isDarkMode, secondaryTextColor),
            _buildFeatureItem('💾 Secure Data Storage', isDarkMode, secondaryTextColor),
            _buildFeatureItem('📱 Cross-Platform Compatible', isDarkMode, secondaryTextColor),
            const SizedBox(height: 24),

            // Tech Stack
            _buildSectionTitle('Technology', isDarkMode, textColor),
            const SizedBox(height: 12),
            _buildTechItem('Flutter', 'Cross-platform mobile framework', isDarkMode, secondaryTextColor),
            _buildTechItem('SQLite', 'Secure local data persistence', isDarkMode, secondaryTextColor),
            _buildTechItem('Bluetooth LE', 'Device connectivity', isDarkMode, secondaryTextColor),
            const SizedBox(height: 24),

            // Team Section
            _buildSectionTitle('Team', isDarkMode, textColor),
            const SizedBox(height: 12),
            Text(
              'LIFTRIGHT is built by a dedicated team of fitness enthusiasts and software developers passionate about creating the best workout experience possible.',
              style: TextStyle(
                fontSize: 14,
                color: secondaryTextColor,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 24),

            // Contact Section
            _buildSectionTitle('Get in Touch', isDarkMode, textColor),
            const SizedBox(height: 12),
            BubbleCard(
              glowColor: AppColorsEnhanced.primaryRed,
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Opening email client...')),
                );
              },
              child: Container(
                decoration: BoxDecoration(
                  color: isDarkMode ? const Color(0xFF1E1E1E) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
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
                      const Text(
                        'Email',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColorsEnhanced.primaryRed,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'support@liftright.app',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Footer
            Center(
              child: Column(
                children: [
                  Text(
                    'Made with ❤️ for fitness lovers',
                    style: TextStyle(
                      fontSize: 14,
                      color: secondaryTextColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '© 2026 LIFTRIGHT. All rights reserved.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDarkMode ? const Color(0xFF666666) : const Color(0xFFCCCCCC),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, bool isDarkMode, Color textColor) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: textColor,
      ),
    );
  }

  Widget _buildFeatureItem(String feature, bool isDarkMode, Color textColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              feature,
              style: TextStyle(
                fontSize: 14,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTechItem(String title, String description, bool isDarkMode, Color textColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              color: AppColorsEnhanced.primaryRed,
              borderRadius: BorderRadius.circular(50),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
