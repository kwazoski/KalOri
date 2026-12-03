import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasource/local/app_database.dart';
import '../../data/datasource/local/database_seeder.dart';

/// Singleton Drift database provider.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Database seeder provider.
final databaseSeederProvider = Provider<DatabaseSeeder>((ref) {
  return DatabaseSeeder(ref.watch(appDatabaseProvider));
});

/// Watches all foods ordered alphabetically.
final foodsStreamProvider = StreamProvider<List<Food>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.foods)..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();
});

/// Fetches portion sizes for a specific food ID.
final portionSizesProvider = FutureProvider.family<List<PortionSize>, int>((ref, foodId) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.portionSizes)..where((t) => t.foodId.equals(foodId))).get();
});

/// Watches journal entries for a specific date (YYYY-MM-DD).
final journalEntriesByDateProvider =
    StreamProvider.family<List<JournalEntry>, String>((ref, dateStr) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.journalEntries)
        ..where((t) => t.date.equals(dateStr))
        ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
      .watch();
});

/// Watches the active local user profile.
final userProfileProvider = StreamProvider<UserProfile?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.userProfiles)..limit(1)).watchSingleOrNull();
});
