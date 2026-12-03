import '../constants/app_constants.dart';

/// Nutrition values computed for a specific gram portion.
class ComputedNutrition {
  const ComputedNutrition({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
  });

  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double fiber;
}

/// Utility for nutrition scaling and BMR/TDEE calorie target calculations.
class CalorieCalculator {
  CalorieCalculator._();

  /// Scales per-100g nutrition values to [portionGrams].
  static ComputedNutrition computeForPortion({
    required double portionGrams,
    required double caloriesPer100g,
    required double proteinPer100g,
    required double carbsPer100g,
    required double fatPer100g,
    double? fiberPer100g,
  }) {
    final factor = portionGrams / 100.0;
    return ComputedNutrition(
      calories: (caloriesPer100g * factor),
      protein: (proteinPer100g * factor),
      carbs: (carbsPer100g * factor),
      fat: (fatPer100g * factor),
      fiber: ((fiberPer100g ?? 0.0) * factor),
    );
  }

  /// Calculates daily calorie target using Mifflin-St Jeor equation.
  /// [gender] expects 'Laki-laki' or 'Perempuan'.
  static double calculateDailyTarget({
    required int age,
    required double weightKg,
    required double heightCm,
    required String gender,
    required ActivityLevel activityLevel,
    required NutritionGoal goal,
  }) {
    final baseBmr = (10 * weightKg) + (6.25 * heightCm) - (5 * age);
    final bmr = gender.toLowerCase().contains('laki') ? baseBmr + 5 : baseBmr - 161;
    final tdee = bmr * activityLevel.multiplier;
    final target = tdee + goal.calorieOffset;
    return target < 1200 ? 1200 : target.roundToDouble();
  }
}
