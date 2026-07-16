import 'package:flutter/material.dart';
import '../theme/app_colors_enhanced.dart';
import '../services/auth_service.dart';

class AboutYouScreen extends StatefulWidget {
  const AboutYouScreen({super.key});

  @override
  State<AboutYouScreen> createState() => _AboutYouScreenState();
}

class _AboutYouScreenState extends State<AboutYouScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _selectedSex;
  bool _isHeightCm = true;
  bool _isWeightKg = true;
  int _selectedActivity = 0;
  int _selectedFitness = 0;

  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  static const _activityOptions = [
    'Sedentary (little/no exercise)',
    'Lightly active (light exercise 1-3 days/week)',
    'Moderately active (exercise 3-5 days/week)',
    'Very active (hard exercise 6-7 days/week)',
  ];
  
  static const _fitnessOptions = [
    'Beginner (new to fitness)',
    'Intermediate (some experience)',
    'Advanced (experienced lifter)',
    'Expert (competitive level)',
  ];

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeIn),
    );

    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic),
    );

    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _ageController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  Future<void> _handleSignup() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final authResult = await AuthService().register(
        email: _emailController.text.trim().toLowerCase(),
        password: _passwordController.text,
        name: _nameController.text.trim(),
        age: _ageController.text.isNotEmpty ? int.tryParse(_ageController.text) : null,
        sex: _selectedSex,
        height: _heightController.text.isNotEmpty ? double.tryParse(_heightController.text) : null,
        weight: _weightController.text.isNotEmpty ? double.tryParse(_weightController.text) : null,
        heightUnit: _isHeightCm ? 'cm' : 'in',
        weightUnit: _isWeightKg ? 'kg' : 'lbs',
        activityLevel: _selectedActivity,
        fitnessLevel: _selectedFitness,
      );

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (authResult.success) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Account created successfully! 🎉'),
            backgroundColor: AppColorsEnhanced.successGreen,
            duration: const Duration(seconds: 2),
          ),
        );

        Future.delayed(const Duration(milliseconds: 800), () {
          if (!mounted) return;
          Navigator.pushNamedAndRemoveUntil(
            context,
            '/home',
            (route) => false,
          );
        });
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(authResult.error ?? 'Registration failed'),
            backgroundColor: AppColorsEnhanced.errorRed,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: ${e.toString()}'),
          backgroundColor: AppColorsEnhanced.errorRed,
        ),
      );
    }
  }

  Widget _buildPremiumInputField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColorsEnhanced.darkText,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            obscureText: label.contains('PASSWORD') && _obscurePassword,
            validator: validator,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                color: AppColorsEnhanced.mutedText,
                fontSize: 14,
              ),
              prefixIcon: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Icon(icon, color: AppColorsEnhanced.primaryRed, size: 20),
              ),
              suffixIcon: label.contains('PASSWORD')
                  ? IconButton(
                      icon: Icon(
                        _obscurePassword ? Icons.visibility_off : Icons.visibility,
                        color: AppColorsEnhanced.mutedText,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey, width: 1.5),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey, width: 1.5),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColorsEnhanced.primaryRed, width: 2),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColorsEnhanced.errorRed, width: 1.5),
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            ),
            style: const TextStyle(
              fontSize: 15,
              color: AppColorsEnhanced.darkText,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColorsEnhanced.darkText,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            gradient: AppColorsEnhanced.primaryGradient,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsEnhanced.offWhite,
      appBar: AppBar(
        backgroundColor: AppColorsEnhanced.offWhite,
        elevation: 0,
        leading: Container(
          margin: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 8,
              ),
            ],
          ),
          child: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: AppColorsEnhanced.darkText),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        title: const Text(
          'Create Account',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColorsEnhanced.darkText,
          ),
        ),
        centerTitle: true,
      ),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Account Information Section
                  _buildSectionHeader('Account Information'),
                  const SizedBox(height: 16),
                  _buildPremiumInputField(
                    controller: _emailController,
                    label: 'EMAIL ADDRESS',
                    hint: 'your@email.com',
                    icon: Icons.mail_outline,
                    keyboardType: TextInputType.emailAddress,
                    validator: (value) {
                      if (value?.isEmpty ?? true) return 'Email is required';
                      if (!value!.contains('@')) return 'Please enter a valid email';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  _buildPremiumInputField(
                    controller: _passwordController,
                    label: 'PASSWORD',
                    hint: 'Minimum 6 characters',
                    icon: Icons.lock_outline,
                    validator: (value) {
                      if (value?.isEmpty ?? true) return 'Password is required';
                      if ((value?.length ?? 0) < 6) return 'Password must be at least 6 characters';
                      return null;
                    },
                  ),
                  const SizedBox(height: 28),

                  // Personal Information Section
                  _buildSectionHeader('Personal Information'),
                  const SizedBox(height: 16),
                  _buildPremiumInputField(
                    controller: _nameController,
                    label: 'FULL NAME',
                    hint: 'John Doe',
                    icon: Icons.person_outline,
                    validator: (value) {
                      if (value?.isEmpty ?? true) return 'Name is required';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'AGE',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColorsEnhanced.darkText,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.08),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: TextFormField(
                                controller: _ageController,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  hintText: '25',
                                  prefixIcon: const Icon(Icons.cake_outlined, color: AppColorsEnhanced.primaryRed, size: 20),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey)),
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey, width: 1.5)),
                                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.primaryRed, width: 2)),
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'GENDER',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColorsEnhanced.darkText,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() => _selectedSex = 'M'),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        color: _selectedSex == 'M' ? AppColorsEnhanced.primaryRed : Colors.white,
                                        border: Border.all(
                                          color: _selectedSex == 'M' ? AppColorsEnhanced.primaryRed : AppColorsEnhanced.borderGrey,
                                          width: 1.5,
                                        ),
                                        boxShadow: [
                                          if (_selectedSex == 'M')
                                            BoxShadow(color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.15), blurRadius: 12)
                                        ],
                                      ),
                                      child: Text(
                                        'M',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: _selectedSex == 'M' ? Colors.white : AppColorsEnhanced.darkText,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() => _selectedSex = 'F'),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        color: _selectedSex == 'F' ? AppColorsEnhanced.primaryRed : Colors.white,
                                        border: Border.all(
                                          color: _selectedSex == 'F' ? AppColorsEnhanced.primaryRed : AppColorsEnhanced.borderGrey,
                                          width: 1.5,
                                        ),
                                        boxShadow: [
                                          if (_selectedSex == 'F')
                                            BoxShadow(color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.15), blurRadius: 12)
                                        ],
                                      ),
                                      child: Text(
                                        'F',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: _selectedSex == 'F' ? Colors.white : AppColorsEnhanced.darkText,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Physical Metrics Section
                  _buildSectionHeader('Physical Metrics'),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'HEIGHT',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColorsEnhanced.darkText,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.08),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _heightController,
                                      keyboardType: TextInputType.number,
                                      decoration: InputDecoration(
                                        hintText: _isHeightCm ? '180' : '5.9',
                                        prefixIcon: const Icon(Icons.straighten, color: AppColorsEnhanced.primaryRed, size: 20),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey)),
                                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey, width: 1.5)),
                                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.primaryRed, width: 2)),
                                        filled: true,
                                        fillColor: Colors.white,
                                        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      color: AppColorsEnhanced.primaryRedLight,
                                    ),
                                    child: Row(
                                      children: [
                                        GestureDetector(
                                          onTap: () => setState(() => _isHeightCm = true),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(10),
                                              color: _isHeightCm ? AppColorsEnhanced.primaryRed : Colors.transparent,
                                            ),
                                            child: Text('CM', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: _isHeightCm ? Colors.white : AppColorsEnhanced.darkText)),
                                          ),
                                        ),
                                        GestureDetector(
                                          onTap: () => setState(() => _isHeightCm = false),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(10),
                                              color: !_isHeightCm ? AppColorsEnhanced.primaryRed : Colors.transparent,
                                            ),
                                            child: Text('IN', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: !_isHeightCm ? Colors.white : AppColorsEnhanced.darkText)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'WEIGHT',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColorsEnhanced.darkText,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.08),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _weightController,
                                      keyboardType: TextInputType.number,
                                      decoration: InputDecoration(
                                        hintText: _isWeightKg ? '75' : '165',
                                        prefixIcon: const Icon(Icons.scale, color: AppColorsEnhanced.primaryRed, size: 20),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey)),
                                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.borderGrey, width: 1.5)),
                                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColorsEnhanced.primaryRed, width: 2)),
                                        filled: true,
                                        fillColor: Colors.white,
                                        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      color: AppColorsEnhanced.primaryRedLight,
                                    ),
                                    child: Row(
                                      children: [
                                        GestureDetector(
                                          onTap: () => setState(() => _isWeightKg = true),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(10),
                                              color: _isWeightKg ? AppColorsEnhanced.primaryRed : Colors.transparent,
                                            ),
                                            child: Text('KG', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: _isWeightKg ? Colors.white : AppColorsEnhanced.darkText)),
                                          ),
                                        ),
                                        GestureDetector(
                                          onTap: () => setState(() => _isWeightKg = false),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(10),
                                              color: !_isWeightKg ? AppColorsEnhanced.primaryRed : Colors.transparent,
                                            ),
                                            child: Text('LBS', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: !_isWeightKg ? Colors.white : AppColorsEnhanced.darkText)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),

                  // Fitness Profile Section
                  _buildSectionHeader('Fitness Profile'),
                  const SizedBox(height: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ACTIVITY LEVEL',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColorsEnhanced.darkText,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: List.generate(
                          _activityOptions.length,
                          (index) => GestureDetector(
                            onTap: () => setState(() => _selectedActivity = index),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                color: _selectedActivity == index
                                    ? AppColorsEnhanced.primaryRed
                                    : Colors.white,
                                border: Border.all(
                                  color: _selectedActivity == index
                                      ? AppColorsEnhanced.primaryRed
                                      : AppColorsEnhanced.borderGrey,
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  if (_selectedActivity == index)
                                    BoxShadow(
                                      color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.2),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    )
                                ],
                              ),
                              child: Text(
                                _activityOptions[index],
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _selectedActivity == index
                                      ? Colors.white
                                      : AppColorsEnhanced.darkText,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'FITNESS LEVEL',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColorsEnhanced.darkText,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: List.generate(
                          _fitnessOptions.length,
                          (index) => GestureDetector(
                            onTap: () => setState(() => _selectedFitness = index),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                color: _selectedFitness == index
                                    ? AppColorsEnhanced.primaryRed
                                    : Colors.white,
                                border: Border.all(
                                  color: _selectedFitness == index
                                      ? AppColorsEnhanced.primaryRed
                                      : AppColorsEnhanced.borderGrey,
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  if (_selectedFitness == index)
                                    BoxShadow(
                                      color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.2),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    )
                                ],
                              ),
                              child: Text(
                                _fitnessOptions[index],
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _selectedFitness == index
                                      ? Colors.white
                                      : AppColorsEnhanced.darkText,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),

                  // Sign Up Button
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.25),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        )
                      ],
                    ),
                    child: FilledButton(
                      onPressed: _isLoading ? null : _handleSignup,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColorsEnhanced.primaryRed,
                        disabledBackgroundColor: AppColorsEnhanced.lightGrey,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: _isLoading
                          ? SizedBox(
                              height: 24,
                              child: CircularProgressIndicator(
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white.withValues(alpha: 0.8)),
                                strokeWidth: 2.5,
                              ),
                            )
                          : const Text(
                              'CREATE ACCOUNT',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: RichText(
                      text: TextSpan(
                        text: 'Already have an account? ',
                        style: const TextStyle(
                          color: AppColorsEnhanced.mutedText,
                          fontSize: 13,
                        ),
                        children: [
                          TextSpan(
                            text: 'Login',
                            style: const TextStyle(
                              color: AppColorsEnhanced.primaryRed,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                            ),
                            // Can add gesture recognizer here if needed
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
