import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/datasource/local/app_database.dart';
import '../../../data/repositories/database_providers.dart';
import '../../../data/repositories/firestore_sync_repository.dart';
import '../../../domain/repositories/cloud_sync_repository.dart';

/// Pair of `(predictedLabel -> finalLabel)` manual corrections with count.
class ConfusionPairStat {
  const ConfusionPairStat({
    required this.predictedLabel,
    required this.finalLabel,
    required this.count,
  });

  final String predictedLabel;
  final String finalLabel;
  final int count;
}

/// Aggregated AI model performance telemetry for the Admin Panel.
class AdminModelTelemetrySummary {
  const AdminModelTelemetrySummary({
    required this.totalScans,
    required this.uncorrectedScans,
    required this.manualCorrections,
    required this.accuracyPercent,
    required this.avgConfidencePercent,
    required this.avgInferenceMs,
    required this.topConfusions,
    required this.records,
  });

  final int totalScans;
  final int uncorrectedScans;
  final int manualCorrections;
  final double accuracyPercent;
  final double avgConfidencePercent;
  final double avgInferenceMs;
  final List<ConfusionPairStat> topConfusions;
  final List<ModelTelemetryRecord> records;
}

/// Pure function summarizing [ModelTelemetryRecord] items for unit testing & UI.
AdminModelTelemetrySummary summarizeModelTelemetry(
  List<ModelTelemetryRecord> records,
) {
  if (records.isEmpty) {
    return const AdminModelTelemetrySummary(
      totalScans: 0,
      uncorrectedScans: 0,
      manualCorrections: 0,
      accuracyPercent: 0.0,
      avgConfidencePercent: 0.0,
      avgInferenceMs: 0.0,
      topConfusions: [],
      records: [],
    );
  }

  int uncorrected = 0;
  double totalConf = 0;
  int totalMs = 0;
  final Map<String, int> pairCounts = {};

  for (final r in records) {
    if (!r.wasCorrected) {
      uncorrected++;
    } else {
      final key = '${r.predictedLabel}|||${r.finalLabel}';
      pairCounts[key] = (pairCounts[key] ?? 0) + 1;
    }
    totalConf += r.confidence;
    totalMs += r.inferenceMs;
  }

  final confusions = pairCounts.entries.map((e) {
    final parts = e.key.split('|||');
    return ConfusionPairStat(
      predictedLabel: parts.first,
      finalLabel: parts.length > 1 ? parts[1] : '',
      count: e.value,
    );
  }).toList()
    ..sort((a, b) => b.count.compareTo(a.count));

  final n = records.length;
  return AdminModelTelemetrySummary(
    totalScans: n,
    uncorrectedScans: uncorrected,
    manualCorrections: n - uncorrected,
    accuracyPercent: (uncorrected / n) * 100.0,
    avgConfidencePercent: (totalConf / n) * 100.0,
    avgInferenceMs: totalMs / n,
    topConfusions: confusions.take(5).toList(),
    records: records,
  );
}

final adminTelemetryProvider =
    FutureProvider<AdminModelTelemetrySummary>((ref) async {
  final syncRepo = ref.watch(cloudSyncRepositoryProvider);
  final records = await syncRepo.fetchModelTelemetry(
    preferCloud: syncRepo.isCloudAvailable,
    limit: 200,
  );
  return summarizeModelTelemetry(records);
});

final adminControllerProvider = Provider<AdminController>((ref) {
  return AdminController(
    ref.watch(appDatabaseProvider),
    ref.watch(cloudSyncRepositoryProvider),
  );
});

class AdminController {
  AdminController(this._db, this._syncRepo);

  final AppDatabase _db;
  final CloudSyncRepository _syncRepo;

  /// Updates food nutrition values and TKPI verification status in local SQLite.
  Future<void> updateFoodNutrition({
    required int foodId,
    required String name,
    required String category,
    required double defaultPortionG,
    required double caloriesPer100g,
    required double proteinPer100g,
    required double carbsPer100g,
    required double fatPer100g,
    double? fiberPer100g,
    required String dataSource,
    required bool verified,
    required String notes,
  }) async {
    await (_db.update(_db.foods)..where((t) => t.id.equals(foodId))).write(
      FoodsCompanion(
        name: Value(name.trim()),
        category: Value(category.trim()),
        defaultPortionG: Value(defaultPortionG),
        caloriesPer100g: Value(caloriesPer100g),
        proteinPer100g: Value(proteinPer100g),
        carbsPer100g: Value(carbsPer100g),
        fatPer100g: Value(fatPer100g),
        fiberPer100g: Value(fiberPer100g),
        dataSource: Value(dataSource.trim()),
        verified: Value(verified),
        notes: Value(notes.trim()),
      ),
    );
  }

  /// Quickly toggles `verified` flag on a food item.
  Future<void> toggleFoodVerified(Food food) async {
    await (_db.update(_db.foods)..where((t) => t.id.equals(food.id))).write(
      FoodsCompanion(verified: Value(!food.verified)),
    );
  }

  Future<SyncResult> publishCatalogToCloud({String? adminEmail}) {
    return _syncRepo.publishFoodCatalogToCloud(adminEmail: adminEmail);
  }

  Future<SyncResult> pullCatalogFromCloud() {
    return _syncRepo.pullFoodCatalogFromCloud();
  }

  Future<SyncResult> uploadTelemetryToCloud(String uid) {
    return _syncRepo.uploadModelLogsTelemetry(uid);
  }
}
