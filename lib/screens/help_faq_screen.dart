import 'package:flutter/material.dart';
import '../theme/app_colors_enhanced.dart';
import '../widgets/bubble_effects.dart';

class HelpFaqScreen extends StatefulWidget {
  const HelpFaqScreen({super.key});

  @override
  State<HelpFaqScreen> createState() => _HelpFaqScreenState();
}

class _HelpFaqScreenState extends State<HelpFaqScreen> {
  final List<FAQItem> faqItems = [
    FAQItem(
      question: 'How do I track my workouts?',
      answer: 'Navigate to the Home screen, select an exercise, and follow the workout tracking flow. The app will guide you through sets and reps.',
    ),
    FAQItem(
      question: 'Can I edit my profile after registration?',
      answer: 'Yes! Go to Settings, click on your profile, and update your information including name, age, height, weight, and fitness level.',
    ),
    FAQItem(
      question: 'How do I connect my fitness device?',
      answer: 'During exercise tracking, tap "Connect Device" to pair your Bluetooth device with the app. Make sure your device is nearby and in pairing mode.',
    ),
    FAQItem(
      question: 'What devices are supported?',
      answer: 'We support most Bluetooth fitness trackers and smartwatches including Fitbit, Apple Watch, Garmin, and other standard BLE devices.',
    ),
    FAQItem(
      question: 'How is my data stored?',
      answer: 'Your data is securely stored on your device and synced to our servers. All data is encrypted and never shared with third parties.',
    ),
    FAQItem(
      question: 'Can I export my workout history?',
      answer: 'Yes! From the Workout History screen, you can view all your past workouts and export them in CSV format.',
    ),
    FAQItem(
      question: 'Is there a dark mode?',
      answer: 'Yes! Go to Settings and toggle Dark Mode to switch between light and dark themes throughout the app.',
    ),
    FAQItem(
      question: 'How do I reset my password?',
      answer: 'On the login screen, tap "Forgot Password" and follow the recovery process sent to your registered email.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode ? const Color(0xFF121212) : AppColorsEnhanced.offWhite;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;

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
          'Help & FAQ',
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
            Text(
              'Frequently Asked Questions',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            const SizedBox(height: 16),
            ...faqItems.map((item) => _buildFAQItem(item, isDarkMode)),
            const SizedBox(height: 32),
            _buildContactSection(isDarkMode, textColor),
          ],
        ),
      ),
    );
  }

  Widget _buildFAQItem(FAQItem item, bool isDarkMode) {
    return StatefulBuilder(
      builder: (context, setState) {
        return BubbleCard(
          glowColor: AppColorsEnhanced.primaryRed,
          onTap: () {
            setState(() {
              item.isExpanded = !item.isExpanded;
            });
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item.question,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: isDarkMode ? Colors.white : AppColorsEnhanced.darkText,
                          ),
                        ),
                      ),
                      Icon(
                        item.isExpanded ? Icons.expand_less : Icons.expand_more,
                        color: AppColorsEnhanced.primaryRed,
                      ),
                    ],
                  ),
                  if (item.isExpanded) ...[
                    const SizedBox(height: 12),
                    Text(
                      item.answer,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDarkMode ? const Color(0xFFBBBBBB) : AppColorsEnhanced.lightGrey,
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContactSection(bool isDarkMode, Color textColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Still need help?',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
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
              child: Row(
                children: [
                  const Icon(Icons.email, color: AppColorsEnhanced.primaryRed),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Email us',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'support@liftright.app',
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
            ),
          ),
        ),
      ],
    );
  }
}

class FAQItem {
  final String question;
  final String answer;
  bool isExpanded;

  FAQItem({
    required this.question,
    required this.answer,
    this.isExpanded = false,
  });
}
