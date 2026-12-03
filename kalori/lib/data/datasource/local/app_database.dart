import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Master table of recognized foods and their nutrition per 100g.
class Foods extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get modelClassName => text().unique()();
  TextColumn get category => text()();
  RealColumn get defaultPortionG => real()();
  RealColumn get caloriesPer100g => real()();
  RealColumn get proteinPer100g => real()();
  RealColumn get carbsPer100g => real()();
  RealColumn get fatPer100g => real()();
  RealColumn get fiberPer100g => real().nullable()();
  TextColumn get dataSource => text()();
  BoolColumn get verified => boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().withDefault(const Constant(''))();
}

/// Standard portion sizes (e.g., Kecil/Sedang/Besar) linked to a food.
class PortionSizes extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get foodId => integer().references(Foods, #id, onDelete: KeyAction.cascade)();
  TextColumn get label => text()();
  RealColumn get grams => real()();
}

/// Daily food journal entries.
class JournalEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get date => text()(); // YYYY-MM-DD
  TextColumn get mealTime => text()(); // Sarapan, Makan Siang, Makan Malam, Camilan
  IntColumn get foodId => integer().references(Foods, #id)();
  RealColumn get portionGrams => real()();
  RealColumn get calories => real()();
  RealColumn get protein => real()();
  RealColumn get carbs => real()();
  RealColumn get fat => real()();
  TextColumn get photoPath => text().nullable()();
  RealColumn get confidence => real().nullable()();
  BoolColumn get wasManuallyCorrected => boolean().withDefault(const Constant(false))();
  TextColumn get initialPrediction => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Local user profile for calorie target calculation.
class UserProfiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get age => integer()();
  RealColumn get weightKg => real()();
  RealColumn get heightCm => real()();
  TextColumn get gender => text()();
  TextColumn get activityLevel => text()();
  TextColumn get goal => text()();
  RealColumn get targetCalories => real()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

/// Logs of on-device TFLite inference results for accuracy monitoring.
class ModelLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  DateTimeColumn get timestamp => dateTime().withDefault(currentDateAndTime)();
  TextColumn get predictedLabel => text()();
  TextColumn get top3Json => text()();
  RealColumn get confidence => real()();
  TextColumn get finalLabel => text()();
  BoolColumn get wasCorrected => boolean().withDefault(const Constant(false))();
  IntColumn get inferenceMs => integer()();
}

@DriftDatabase(tables: [Foods, PortionSizes, JournalEntries, UserProfiles, ModelLogs])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'kalori_db');
  }
}
