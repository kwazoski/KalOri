/// Application-wide constants for KalOri.
class AppConstants {
  AppConstants._();

  static const String appName = 'KalOri';
  static const String appTagline = 'Kenali makananmu, hitung kalorimu.';
  static const String appVersion = '1.0.0';

  static const String nutritionSeedAsset = 'assets/data/food_nutrition_seed.json';
  static const String labelsAsset = 'assets/models/labels.txt';
  static const String modelMetadataAsset = 'assets/models/model_metadata.json';
  static const String modelAsset = 'assets/models/food_model.tflite';

  static const double defaultCalorieTarget = 2000.0;
}

/// Meal timing categories in Bahasa Indonesia.
enum MealTime {
  breakfast('Sarapan'),
  lunch('Makan Siang'),
  dinner('Makan Malam'),
  snack('Camilan');

  const MealTime(this.label);
  final String label;

  static MealTime fromLabel(String value) {
    return MealTime.values.firstWhere(
      (e) => e.label == value || e.name == value,
      orElse: () => MealTime.lunch,
    );
  }
}

/// User physical activity level for TDEE calculation.
enum ActivityLevel {
  sedentary('Jarang Olahraga', 1.2),
  light('Olahraga Ringan (1-3x/minggu)', 1.375),
  moderate('Olahraga Sedang (3-5x/minggu)', 1.55),
  active('Aktif (6-7x/minggu)', 1.725),
  veryActive('Sangat Aktif (Atlet/Pekerja Fisik)', 1.9);

  const ActivityLevel(this.label, this.multiplier);
  final String label;
  final double multiplier;
}

/// User weight/nutrition goal.
enum NutritionGoal {
  lose('Turun Berat Badan', -400.0),
  maintain('Jaga Berat Badan', 0.0),
  gain('Naik Berat Badan', 400.0);

  const NutritionGoal(this.label, this.calorieOffset);
  final String label;
  final double calorieOffset;
}
