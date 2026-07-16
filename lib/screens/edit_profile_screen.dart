import 'package:flutter/material.dart';
import '../theme/app_colors_enhanced.dart';
import '../widgets/bubble_effects.dart';
import '../services/auth_service.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();

  String? _selectedSex;
  bool _isHeightCm = true;
  bool _isWeightKg = true;
  int _selectedActivity = 0;
  int _selectedFitness = 0;

  bool _isLoading = false;

  static const _activityOptions = [
    'Sedentary (little/no exercise)',
    'Lightly active (light exercise 1-3 days/week)',
    'Moderately active (moderate exercise 3-5 days/week)',
    'Very active (hard exercise 6-7 days/week)',
    'Extremely active (very hard exercise & physical job)',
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
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    final user = AuthService().currentUser;
    if (user != null) {
      _nameController.text = user.name;
      _ageController.text = user.age?.toString() ?? '';
      _heightController.text = user.height?.toString() ?? '';
      _weightController.text = user.weight?.toString() ?? '';
      _selectedSex = user.sex;
      _isHeightCm = user.heightUnit == 'cm';
      _isWeightKg = user.weightUnit == 'kg';
      _selectedActivity = user.activityLevel;
      _selectedFitness = user.fitnessLevel;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final result = await AuthService().updateProfile(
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

    setState(() => _isLoading = false);

    if (result.success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated successfully!')),
        );
        Navigator.pop(context);
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.error ?? 'Failed to update profile')),
        );
      }
    }
  }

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
          'Edit Profile',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isLoading ? null : _saveProfile,
            child: Text(
              'Save',
              style: TextStyle(
                color: AppColorsEnhanced.primaryRed,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Personal Information
              Text(
                'Personal Information',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 16),

              // Name
              TextFormField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'Full Name',
                  hintText: 'Enter your full name',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Name is required';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Age
              TextFormField(
                controller: _ageController,
                decoration: InputDecoration(
                  labelText: 'Age',
                  hintText: 'Enter your age',
                ),
                keyboardType: TextInputType.number,
                validator: (value) {
                  if (value != null && value.isNotEmpty) {
                    final age = int.tryParse(value);
                    if (age == null || age < 13 || age > 120) {
                      return 'Please enter a valid age (13-120)';
                    }
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Sex
              DropdownButtonFormField<String>(
                initialValue: _selectedSex,
                decoration: const InputDecoration(
                  labelText: 'Sex',
                ),
                items: ['Male', 'Female', 'Other', 'Prefer not to say']
                    .map((sex) => DropdownMenuItem(
                          value: sex,
                          child: Text(sex),
                        ))
                    .toList(),
                onChanged: (value) {
                  setState(() => _selectedSex = value);
                },
              ),
              const SizedBox(height: 24),

              // Physical Information
              Text(
                'Physical Information',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 16),

              // Height
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _heightController,
                      decoration: InputDecoration(
                        labelText: 'Height',
                        hintText: _isHeightCm ? 'cm' : 'inches',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 16),
                  ToggleButtons(
                    isSelected: [_isHeightCm, !_isHeightCm],
                    onPressed: (index) {
                      setState(() => _isHeightCm = index == 0);
                    },
                    children: const [
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text('cm'),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text('in'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Weight
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _weightController,
                      decoration: InputDecoration(
                        labelText: 'Weight',
                        hintText: _isWeightKg ? 'kg' : 'lbs',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 16),
                  ToggleButtons(
                    isSelected: [_isWeightKg, !_isWeightKg],
                    onPressed: (index) {
                      setState(() => _isWeightKg = index == 0);
                    },
                    children: const [
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text('kg'),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text('lbs'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Fitness Information
              Text(
                'Fitness Information',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 16),

              // Activity Level
              DropdownButtonFormField<int>(
                initialValue: _selectedActivity,
                decoration: const InputDecoration(
                  labelText: 'Activity Level',
                ),
                items: List.generate(
                  _activityOptions.length,
                  (index) => DropdownMenuItem(
                    value: index,
                    child: Text(_activityOptions[index]),
                  ),
                ),
                onChanged: (value) {
                  setState(() => _selectedActivity = value ?? 0);
                },
              ),
              const SizedBox(height: 16),

              // Fitness Level
              DropdownButtonFormField<int>(
                initialValue: _selectedFitness,
                decoration: const InputDecoration(
                  labelText: 'Fitness Level',
                ),
                items: List.generate(
                  _fitnessOptions.length,
                  (index) => DropdownMenuItem(
                    value: index,
                    child: Text(_fitnessOptions[index]),
                  ),
                ),
                onChanged: (value) {
                  setState(() => _selectedFitness = value ?? 0);
                },
              ),
              const SizedBox(height: 32),

              // Save Button
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _isLoading ? null : _saveProfile,
                  child: _isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save Changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
