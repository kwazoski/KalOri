import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/calorie_calculator.dart';
import '../../../data/datasource/local/app_database.dart';
import '../../../data/repositories/database_providers.dart';

/// Currently selected date on the Journal screen (defaults to today).
final selectedJournalDateProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// Controller for manual CRUD operations on [JournalEntries].
final journalControllerProvider = Provider<JournalController>((ref) {
  return JournalController(ref.watch(appDatabaseProvider));
});

class JournalController {
  JournalController(this._db);

  final AppDatabase _db;

  Future<int> addEntry({
    required DateTime date,
    required MealTime mealTime,
    required Food food,
    required double portionGrams,
  }) async {
    final nutrition = CalorieCalculator.computeForPortion(
      portionGrams: portionGrams,
      caloriesPer100g: food.caloriesPer100g,
      proteinPer100g: food.proteinPer100g,
      carbsPer100g: food.carbsPer100g,
      fatPer100g: food.fatPer100g,
      fiberPer100g: food.fiberPer100g,
    );

    final dateStr = DateFormat('yyyy-MM-dd').format(date);

    return _db.into(_db.journalEntries).insert(
          JournalEntriesCompanion.insert(
            date: dateStr,
            mealTime: mealTime.label,
            foodId: food.id,
            portionGrams: portionGrams,
            calories: nutrition.calories,
            protein: nutrition.protein,
            carbs: nutrition.carbs,
            fat: nutrition.fat,
          ),
        );
  }

  Future<void> updateEntry({
    required JournalEntry entry,
    required Food food,
    required MealTime mealTime,
    required double portionGrams,
  }) async {
    final nutrition = CalorieCalculator.computeForPortion(
      portionGrams: portionGrams,
      caloriesPer100g: food.caloriesPer100g,
      proteinPer100g: food.proteinPer100g,
      carbsPer100g: food.carbsPer100g,
      fatPer100g: food.fatPer100g,
      fiberPer100g: food.fiberPer100g,
    );

    await (_db.update(_db.journalEntries)..where((t) => t.id.equals(entry.id)))
        .write(
      JournalEntriesCompanion(
        mealTime: Value(mealTime.label),
        foodId: Value(food.id),
        portionGrams: Value(portionGrams),
        calories: Value(nutrition.calories),
        protein: Value(nutrition.protein),
        carbs: Value(nutrition.carbs),
        fat: Value(nutrition.fat),
      ),
    );
  }

  Future<void> deleteEntry(int id) async {
    await (_db.delete(_db.journalEntries)..where((t) => t.id.equals(id))).go();
  }

  Future<int> restoreEntry(JournalEntry entry) async {
    return _db.into(_db.journalEntries).insert(
          JournalEntriesCompanion.insert(
            date: entry.date,
            mealTime: entry.mealTime,
            foodId: entry.foodId,
            portionGrams: entry.portionGrams,
            calories: entry.calories,
            protein: entry.protein,
            carbs: entry.carbs,
            fat: entry.fat,
            photoPath: Value(entry.photoPath),
            confidence: Value(entry.confidence),
            wasManuallyCorrected: Value(entry.wasManuallyCorrected),
            initialPrediction: Value(entry.initialPrediction),
          ),
        );
  }
}
