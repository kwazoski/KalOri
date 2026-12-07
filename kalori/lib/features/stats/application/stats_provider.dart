import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_constants.dart';
import '../../../data/datasource/local/app_database.dart';
import '../../../data/repositories/database_providers.dart';

/// Daily aggregated calorie intake.
class DailyCaloriePoint {
  const DailyCaloriePoint({
    required this.date,
    required this.calories,
  });

  final DateTime date;
  final double calories;
}

/// Aggregated statistics for a 7-day or 30-day period.
class NutritionStatsSummary {
  const NutritionStatsSummary({
    required this.daysCount,
    required this.dailyPoints,
    required this.averageCalories,
    required this.maxCalories,
    required this.totalProtein,
    required this.totalCarbs,
    required this.totalFat,
    required this.targetCalories,
    required this.daysOnTarget,
    required this.totalScans,
    required this.uncorrectedScans,
  });

  final int daysCount;
  final List<DailyCaloriePoint> dailyPoints;
  final double averageCalories;
  final double maxCalories;
  final double totalProtein;
  final double totalCarbs;
  final double totalFat;
  final double targetCalories;
  final int daysOnTarget;
  final int totalScans;
  final int uncorrectedScans;

  double get totalMacroGrams => totalProtein + totalCarbs + totalFat;
  double get aiAcceptanceRate =>
      totalScans == 0 ? 0.0 : (uncorrectedScans / totalScans) * 100.0;
}

/// Pure aggregation helper for unit testing and Riverpod provider.
NutritionStatsSummary aggregateStatsForPeriod({
  required List<JournalEntry> entries,
  required List<ModelLog> logs,
  required int days,
  required double targetCalories,
  DateTime? referenceDate,
}) {
  final now = referenceDate ?? DateTime.now();
  final endDay = DateTime(now.year, now.month, now.day);
  final dateFmt = DateFormat('yyyy-MM-dd');

  final Map<String, double> calByDate = {};
  double totalProtein = 0;
  double totalCarbs = 0;
  double totalFat = 0;

  // Build valid date keys for the window
  final orderedDays = List.generate(
    days,
    (i) => endDay.subtract(Duration(days: days - 1 - i)),
  );
  final validKeys = {for (final d in orderedDays) dateFmt.format(d)};

  for (final e in entries) {
    if (!validKeys.contains(e.date)) continue;
    calByDate[e.date] = (calByDate[e.date] ?? 0) + e.calories;
    totalProtein += e.protein;
    totalCarbs += e.carbs;
    totalFat += e.fat;
  }

  final points = orderedDays.map((d) {
    final key = dateFmt.format(d);
    return DailyCaloriePoint(date: d, calories: calByDate[key] ?? 0.0);
  }).toList();

  final loggedDays = points.where((p) => p.calories > 0).toList();
  final avgCal = loggedDays.isEmpty
      ? 0.0
      : loggedDays.fold<double>(0, (s, p) => s + p.calories) /
          loggedDays.length;
  final maxCal = points.fold<double>(
    0,
    (m, p) => p.calories > m ? p.calories : m,
  );
  final onTarget = loggedDays
      .where((p) => p.calories >= targetCalories * 0.8 && p.calories <= targetCalories * 1.1)
      .length;

  final uncorrected = logs.where((l) => !l.wasCorrected).length;

  return NutritionStatsSummary(
    daysCount: days,
    dailyPoints: points,
    averageCalories: avgCal,
    maxCalories: maxCal,
    totalProtein: totalProtein,
    totalCarbs: totalCarbs,
    totalFat: totalFat,
    targetCalories: targetCalories,
    daysOnTarget: onTarget,
    totalScans: logs.length,
    uncorrectedScans: uncorrected,
  );
}

final statsRangeDaysProvider = StateProvider<int>((ref) => 7);

final allJournalEntriesProvider = StreamProvider<List<JournalEntry>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.journalEntries).watch();
});

final allModelLogsProvider = StreamProvider<List<ModelLog>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.modelLogs).watch();
});

final nutritionStatsProvider = Provider<AsyncValue<NutritionStatsSummary>>((ref) {
  final entriesAsync = ref.watch(allJournalEntriesProvider);
  final logsAsync = ref.watch(allModelLogsProvider);
  final profileAsync = ref.watch(userProfileProvider);
  final days = ref.watch(statsRangeDaysProvider);

  if (entriesAsync.isLoading || logsAsync.isLoading) {
    return const AsyncValue.loading();
  }
  if (entriesAsync.hasError) {
    return AsyncValue.error(entriesAsync.error!, entriesAsync.stackTrace!);
  }
  if (logsAsync.hasError) {
    return AsyncValue.error(logsAsync.error!, logsAsync.stackTrace!);
  }

  final target =
      profileAsync.valueOrNull?.targetCalories ?? AppConstants.defaultCalorieTarget;

  return AsyncValue.data(
    aggregateStatsForPeriod(
      entries: entriesAsync.value ?? const [],
      logs: logsAsync.value ?? const [],
      days: days,
      targetCalories: target,
    ),
  );
});
