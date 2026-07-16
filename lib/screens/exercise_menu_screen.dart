import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors.dart';
import '../services/auth_service.dart';
import '../models/user.dart';
import 'exercise_selection_screen.dart';

class ExerciseMenuScreen extends StatelessWidget {
  const ExerciseMenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthService>().currentUser;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.darkText),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildGreetingHeader(),
              const SizedBox(height: 18),
              _buildWelcomeMessage(user),
              const SizedBox(height: 24),
              _buildExerciseChoiceSection(context),
              const SizedBox(height: 24),
              _buildQuickLinksSection(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGreetingHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const CircleAvatar(
          radius: 18,
          backgroundColor: AppColors.primaryRed,
          child: Icon(Icons.close, color: Colors.white, size: 18),
        ),
        const Text(
          'GREETINGS',
          style: TextStyle(
            fontSize: 12,
            letterSpacing: 1.4,
            color: AppColors.lightGrey,
          ),
        ),
        const SizedBox(width: 36),
      ],
    );
  }

  Widget _buildWelcomeMessage(User? user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Hello, ${user?.name ?? 'User'}',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'Ready for your next session?',
          style: TextStyle(fontSize: 16, color: AppColors.lightGrey),
        ),
      ],
    );
  }

  Widget _buildExerciseChoiceSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'CHOOSE YOUR EXERCISE',
          style: TextStyle(
            fontSize: 12,
            letterSpacing: 1.4,
            color: AppColors.lightGrey,
          ),
        ),
        const SizedBox(height: 12),
        _ExerciseCard(
          title: 'UPPER BODY\nEXERCISE',
          icon: Icons.fitness_center,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const ExerciseSelectionScreen(category: ExerciseCategory.upperBody),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _ExerciseCard(
          title: 'LOWER BODY\nEXERCISE',
          icon: Icons.fitness_center,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const ExerciseSelectionScreen(category: ExerciseCategory.lowerBody),
            ),
          ),
        ),
      ],
    );
  }
  Widget _buildQuickLinksSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MenuButton(
          label: 'STATS (?)',
          onTap: () => Navigator.pushNamed(context, '/workout-history'),
        ),
        const SizedBox(height: 12),
        _MenuButton(
          label: 'ABOUT US',
          onTap: () => Navigator.pushNamed(context, '/about-us'),
        ),
      ],
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.lightGrey.withValues(alpha: 0.35)),
          boxShadow: [
            BoxShadow(
              color: AppColors.redWithOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5),
        ),
      ),
    );
  }
}

class _ExerciseCard extends StatelessWidget {
  const _ExerciseCard({required this.title, required this.icon, this.onTap});

  final String title;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: AppColors.redWithOpacity(0.06),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 32, color: AppColors.primaryRed),
            const SizedBox(height: 20),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}
