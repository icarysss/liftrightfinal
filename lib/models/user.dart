class User {
  final int? id;
  final String email;
  final String password;
  final String name;
  final int? age;
  final String? sex;
  final double? height;
  final double? weight;
  final String heightUnit;
  final String weightUnit;
  final int activityLevel;
  final int fitnessLevel;
  final String? createdAt;
  final String? updatedAt;

  User({
    this.id,
    required this.email,
    required this.password,
    required this.name,
    this.age,
    this.sex,
    this.height,
    this.weight,
    this.heightUnit = 'cm',
    this.weightUnit = 'kg',
    this.activityLevel = 0,
    this.fitnessLevel = 0,
    this.createdAt,
    this.updatedAt,
  });

  // Convert from Map (database row) to User object
  factory User.fromMap(Map<String, dynamic> map) {
    return User(
      // Handle both 'id' and 'user_id' field names for compatibility
      id: map['user_id'] ?? map['id'],
      email: map['email'],
      password: map['password_hash'] ?? map['password'] ?? '',
      name: map['name'],
      age: map['age'],
      sex: map['sex'],
      // Handle both field naming conventions (height_cm vs height, weight_kg vs weight)
      height: (map['height_cm'] ?? map['height']) as double?,
      weight: (map['weight_kg'] ?? map['weight']) as double?,
      heightUnit: map['height_unit'] ?? 'cm',
      weightUnit: map['weight_unit'] ?? 'kg',
      activityLevel: map['activity_level'] ?? 0,
      fitnessLevel: map['fitness_level'] ?? 0,
      createdAt: map['created_at'],
      updatedAt: map['updated_at'],
    );
  }

  // Convert User object to Map (for database insertion/update)
  Map<String, dynamic> toMap() {
    return {
      // Use database field names
      'user_id': id,
      'email': email,
      'password_hash': password,
      'name': name,
      'age': age,
      'sex': sex,
      'height_cm': height,
      'weight_kg': weight,
      'activity_level': activityLevel,
      'fitness_level': fitnessLevel,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  // Create a copy of User with some fields updated
  User copyWith({
    int? id,
    String? email,
    String? password,
    String? name,
    int? age,
    String? sex,
    double? height,
    double? weight,
    String? heightUnit,
    String? weightUnit,
    int? activityLevel,
    int? fitnessLevel,
    String? createdAt,
    String? updatedAt,
  }) {
    return User(
      id: id ?? this.id,
      email: email ?? this.email,
      password: password ?? this.password,
      name: name ?? this.name,
      age: age ?? this.age,
      sex: sex ?? this.sex,
      height: height ?? this.height,
      weight: weight ?? this.weight,
      heightUnit: heightUnit ?? this.heightUnit,
      weightUnit: weightUnit ?? this.weightUnit,
      activityLevel: activityLevel ?? this.activityLevel,
      fitnessLevel: fitnessLevel ?? this.fitnessLevel,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  // Convert height based on unit
  double? get heightInCm {
    if (height == null) return null;
    return heightUnit == 'in' ? height! * 2.54 : height;
  }

  double? get heightInInches {
    if (height == null) return null;
    return heightUnit == 'in' ? height : height! / 2.54;
  }

  // Convert weight based on unit
  double? get weightInKg {
    if (weight == null) return null;
    return weightUnit == 'lbs' ? weight! * 0.453592 : weight;
  }

  double? get weightInLbs {
    if (weight == null) return null;
    return weightUnit == 'lbs' ? weight : weight! / 0.453592;
  }

  // Calculate BMI
  double? get bmi {
    final weightKg = weightInKg;
    final heightM = heightInCm != null ? heightInCm! / 100 : null;

    if (weightKg == null || heightM == null || heightM == 0) return null;
    return weightKg / (heightM * heightM);
  }

  // Get BMI category
  String? get bmiCategory {
    final bmiValue = bmi;
    if (bmiValue == null) return null;

    if (bmiValue < 18.5) return 'Underweight';
    if (bmiValue < 25) return 'Normal';
    if (bmiValue < 30) return 'Overweight';
    return 'Obese';
  }

  // Get activity level description
  String get activityLevelDescription {
    switch (activityLevel) {
      case 0: return 'Sedentary';
      case 1: return 'Lightly Active';
      case 2: return 'Moderately Active';
      case 3: return 'Very Active';
      default: return 'Unknown';
    }
  }

  // Get fitness level description
  String get fitnessLevelDescription {
    switch (fitnessLevel) {
      case 0: return 'Beginner';
      case 1: return 'Intermediate';
      case 2: return 'Advanced';
      case 3: return 'Expert';
      default: return 'Unknown';
    }
  }

  @override
  String toString() {
    return 'User(id: $id, email: $email, name: $name, age: $age, sex: $sex)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is User && other.id == id && other.email == email;
  }

  @override
  int get hashCode => id.hashCode ^ email.hashCode;
}