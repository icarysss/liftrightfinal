/// Core validation functions for user input and data
library;

/// Validates email format
bool isValidEmail(String email) {
  final regex = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
  );
  return regex.hasMatch(email);
}

/// Validates password strength
/// Requires: min 8 chars, 1 uppercase, 1 lowercase, 1 number
bool isValidPassword(String password) {
  if (password.length < 8) return false;
  if (!password.contains(RegExp(r'[A-Z]'))) return false;
  if (!password.contains(RegExp(r'[a-z]'))) return false;
  if (!password.contains(RegExp(r'[0-9]'))) return false;
  return true;
}

/// Validates phone number format (basic)
bool isValidPhoneNumber(String phone) {
  return phone.replaceAll(RegExp(r'\D'), '').length >= 10;
}

/// Validates height (cm) is in reasonable range
bool isValidHeight(double height) {
  return height >= 100 && height <= 250;
}

/// Validates weight (kg) is in reasonable range
bool isValidWeight(double weight) {
  return weight >= 30 && weight <= 300;
}

/// Validates age is in reasonable range
bool isValidAge(int age) {
  return age >= 13 && age <= 120;
}

/// Validates non-empty string
bool isNonEmpty(String value) {
  return value.trim().isNotEmpty;
}

/// Validates positive number
bool isPositive(num value) {
  return value > 0;
}
