import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_constants.dart';
import 'app_database.dart';

/// Seeds the local Drift database from `assets/data/food_nutrition_seed.json`.
class DatabaseSeeder {
  DatabaseSeeder(this._db);

  final AppDatabase _db;

  /// Populates `foods` and `portion_sizes` if `foods` table is empty.
  Future<void> seedIfEmpty({String? jsonOverride}) async {
    final existingCount = await _db.select(_db.foods).get();
    if (existingCount.isNotEmpty) return;

    final rawJson = jsonOverride ?? await rootBundle.loadString(AppConstants.nutritionSeedAsset);
    final List<dynamic> items = jsonDecode(rawJson) as List<dynamic>;

    await _db.transaction(() async {
      for (final raw in items) {
        final item = raw as Map<String, dynamic>;
        final foodId = await _db.into(_db.foods).insert(
              FoodsCompanion.insert(
                name: item['name'] as String,
                modelClassName: item['model_class_name'] as String,
                category: item['category'] as String,
                defaultPortionG: (item['default_portion_g'] as num).toDouble(),
                caloriesPer100g: (item['calories_per_100g'] as num).toDouble(),
                proteinPer100g: (item['protein_per_100g'] as num).toDouble(),
                carbsPer100g: (item['carbs_per_100g'] as num).toDouble(),
                fatPer100g: (item['fat_per_100g'] as num).toDouble(),
                fiberPer100g: Value((item['fiber_per_100g'] as num?)?.toDouble()),
                dataSource: item['source'] as String,
                verified: Value((item['verified'] as bool?) ?? false),
                notes: Value((item['notes'] as String?) ?? ''),
              ),
            );

        final portions = item['portions'] as List<dynamic>? ?? [];
        for (final p in portions) {
          final portion = p as Map<String, dynamic>;
          await _db.into(_db.portionSizes).insert(
                PortionSizesCompanion.insert(
                  foodId: foodId,
                  label: portion['label'] as String,
                  grams: (portion['grams'] as num).toDouble(),
                ),
              );
        }
      }

      // Seed default user profile if none exists
      final profiles = await _db.select(_db.userProfiles).get();
      if (profiles.isEmpty) {
        await _db.into(_db.userProfiles).insert(
              UserProfilesCompanion.insert(
                age: 25,
                weightKg: 65.0,
                heightCm: 170.0,
                gender: 'Laki-laki',
                activityLevel: ActivityLevel.moderate.name,
                goal: NutritionGoal.maintain.name,
                targetCalories: AppConstants.defaultCalorieTarget,
              ),
            );
      }
    });
  }
}
