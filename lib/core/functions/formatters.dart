/// Data formatting utilities
library;

/// Format number to 2 decimal places
String formatDecimal(num value, {int decimals = 2}) {
  return value.toStringAsFixed(decimals);
}

/// Format timestamp to readable date
String formatDate(int timestampMs) {
  final date = DateTime.fromMillisecondsSinceEpoch(timestampMs);
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

/// Format timestamp to readable time
String formatTime(int timestampMs) {
  final datetime = DateTime.fromMillisecondsSinceEpoch(timestampMs);
  return '${datetime.hour.toString().padLeft(2, '0')}:${datetime.minute.toString().padLeft(2, '0')}:${datetime.second.toString().padLeft(2, '0')}';
}

/// Format timestamp to human-readable datetime
String formatDateTime(int timestampMs) {
  return '${formatDate(timestampMs)} ${formatTime(timestampMs)}';
}

/// Format bytes to human readable size (KB, MB, GB)
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(2)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Format duration to readable string
String formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60);
  
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Format weight in kg/lbs based on preference
String formatWeight(double kg, {bool isMetric = true}) {
  if (isMetric) return '${kg.toStringAsFixed(1)} kg';
  final lbs = kg * 2.20462;
  return '${lbs.toStringAsFixed(1)} lbs';
}

/// Format height in cm/inches based on preference
String formatHeight(double cm, {bool isMetric = true}) {
  if (isMetric) return '${cm.toStringAsFixed(0)} cm';
  final inches = cm / 2.54;
  return '${inches.toStringAsFixed(1)} in';
}

/// Format calories
String formatCalories(double calories) {
  return '${calories.toStringAsFixed(0)} kcal';
}
