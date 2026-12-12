import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/firebase/firebase_bootstrap.dart';
import '../../domain/repositories/cloud_sync_repository.dart';
import '../datasource/local/app_database.dart';
import 'database_providers.dart';

final cloudSyncRepositoryProvider = Provider<CloudSyncRepository>((ref) {
  final bootstrap = ref.watch(firebaseBootstrapProvider);
  final db = ref.watch(appDatabaseProvider);
  return FirestoreAndLocalSyncRepository(db, bootstrap.isConfigured);
});

/// Concrete [CloudSyncRepository] bridging local Drift SQLite and Cloud Firestore / Storage.
class FirestoreAndLocalSyncRepository implements CloudSyncRepository {
  FirestoreAndLocalSyncRepository(this._db, this._isFirebaseConfigured);

  final AppDatabase _db;
  final bool _isFirebaseConfigured;

  @override
  bool get isCloudAvailable => _isFirebaseConfigured;

  void _requireCloud() {
    if (!_isFirebaseConfigured) {
      throw StateError(
        'Cloud Firebase belum terhubung. Data Anda tetap aman tersimpan di SQLite lokal. '
        'Ikuti FIREBASE_SETUP.md untuk mengaktifkan sinkronisasi Cloud.',
      );
    }
  }

  static String _slugify(String modelClassName) {
    return modelClassName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  }

  @override
  Future<SyncResult> publishFoodCatalogToCloud({String? adminEmail}) async {
    _requireCloud();
    final firestore = FirebaseFirestore.instance;
    final foods = await _db.select(_db.foods).get();
    final allPortions = await _db.select(_db.portionSizes).get();

    final batch = firestore.batch();
    for (final food in foods) {
      final docRef = firestore.collection('foods').doc(_slugify(food.modelClassName));
      final portions = allPortions
          .where((p) => p.foodId == food.id)
          .map((p) => {'label': p.label, 'grams': p.grams})
          .toList();

      final payload = <String, dynamic>{
        'name': food.name,
        'modelClassName': food.modelClassName,
        'category': food.category,
        'defaultPortionG': food.defaultPortionG,
        'caloriesPer100g': food.caloriesPer100g,
        'proteinPer100g': food.proteinPer100g,
        'carbsPer100g': food.carbsPer100g,
        'fatPer100g': food.fatPer100g,
        'fiberPer100g': food.fiberPer100g,
        'dataSource': food.dataSource,
        'verified': food.verified,
        'notes': food.notes,
        'portions': portions,
        'updatedAt': Timestamp.now(),
      };
      if (adminEmail != null && adminEmail.isNotEmpty) {
        payload['updatedBy'] = adminEmail;
      }
      batch.set(docRef, payload);
    }

    await batch.commit();
    return SyncResult(
      itemsProcessed: foods.length,
      message: '${foods.length} data gizi makanan berhasil dipublikasikan ke Cloud Firestore.',
    );
  }

  @override
  Future<SyncResult> pullFoodCatalogFromCloud() async {
    _requireCloud();
    final snapshot = await FirebaseFirestore.instance.collection('foods').get();
    if (snapshot.docs.isEmpty) {
      return const SyncResult(
        itemsProcessed: 0,
        message: 'Katalog gizi di Cloud Firestore masih kosong.',
      );
    }

    int updated = 0;
    await _db.transaction(() async {
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final modelClass = (data['modelClassName'] as String?)?.trim() ?? '';
        if (modelClass.isEmpty) continue;

        final existing = await (_db.select(_db.foods)
              ..where((t) => t.modelClassName.equals(modelClass)))
            .getSingleOrNull();

        final companion = FoodsCompanion(
          name: Value((data['name'] as String?) ?? modelClass),
          modelClassName: Value(modelClass),
          category: Value((data['category'] as String?) ?? 'Lainnya'),
          defaultPortionG:
              Value((data['defaultPortionG'] as num?)?.toDouble() ?? 100.0),
          caloriesPer100g:
              Value((data['caloriesPer100g'] as num?)?.toDouble() ?? 0.0),
          proteinPer100g:
              Value((data['proteinPer100g'] as num?)?.toDouble() ?? 0.0),
          carbsPer100g:
              Value((data['carbsPer100g'] as num?)?.toDouble() ?? 0.0),
          fatPer100g: Value((data['fatPer100g'] as num?)?.toDouble() ?? 0.0),
          fiberPer100g: Value((data['fiberPer100g'] as num?)?.toDouble()),
          dataSource: Value((data['dataSource'] as String?) ?? 'Cloud Sync'),
          verified: Value((data['verified'] as bool?) ?? false),
          notes: Value((data['notes'] as String?) ?? ''),
        );

        late final int foodId;
        if (existing != null) {
          foodId = existing.id;
          await (_db.update(_db.foods)..where((t) => t.id.equals(foodId)))
              .write(companion);
        } else {
          foodId = await _db.into(_db.foods).insert(
                FoodsCompanion.insert(
                  name: companion.name.value,
                  modelClassName: companion.modelClassName.value,
                  category: companion.category.value,
                  defaultPortionG: companion.defaultPortionG.value,
                  caloriesPer100g: companion.caloriesPer100g.value,
                  proteinPer100g: companion.proteinPer100g.value,
                  carbsPer100g: companion.carbsPer100g.value,
                  fatPer100g: companion.fatPer100g.value,
                  fiberPer100g: companion.fiberPer100g,
                  dataSource: companion.dataSource.value,
                  verified: companion.verified,
                  notes: companion.notes,
                ),
              );
        }

        final rawPortions = data['portions'];
        if (rawPortions is List && rawPortions.isNotEmpty) {
          await (_db.delete(_db.portionSizes)
                ..where((t) => t.foodId.equals(foodId)))
              .go();
          for (final p in rawPortions) {
            if (p is Map) {
              final label = (p['label'] as String?) ?? '1 Porsi';
              final grams = (p['grams'] as num?)?.toDouble() ?? 100.0;
              await _db.into(_db.portionSizes).insert(
                    PortionSizesCompanion.insert(
                      foodId: foodId,
                      label: label,
                      grams: grams,
                    ),
                  );
            }
          }
        }
        updated++;
      }
    });

    return SyncResult(
      itemsProcessed: updated,
      message: '$updated data makanan berhasil diperbarui dari Cloud Firestore.',
    );
  }

  @override
  Future<SyncResult> backupUserJournalToCloud(String uid) async {
    _requireCloud();
    final firestore = FirebaseFirestore.instance;
    final entries = await _db.select(_db.journalEntries).get();
    final foods = await _db.select(_db.foods).get();
    final profile =
        await (_db.select(_db.userProfiles)..limit(1)).getSingleOrNull();

    final foodById = {for (final f in foods) f.id: f};
    final batch = firestore.batch();

    if (profile != null) {
      final profileRef = firestore
          .collection('users')
          .doc(uid)
          .collection('profile')
          .doc('main');
      batch.set(profileRef, {
        'age': profile.age,
        'weightKg': profile.weightKg,
        'heightCm': profile.heightCm,
        'gender': profile.gender,
        'activityLevel': profile.activityLevel,
        'goal': profile.goal,
        'targetCalories': profile.targetCalories,
        'updatedAt': Timestamp.fromDate(profile.updatedAt),
      });
    }

    for (final e in entries) {
      final food = foodById[e.foodId];
      final docId = '${e.date}_${e.id}';
      final ref = firestore
          .collection('users')
          .doc(uid)
          .collection('journal_entries')
          .doc(docId);

      batch.set(ref, {
        'date': e.date,
        'mealTime': e.mealTime,
        'foodModelClass': food?.modelClassName ?? 'Unknown',
        'foodName': food?.name ?? 'Makanan',
        'portionGrams': e.portionGrams,
        'calories': e.calories,
        'protein': e.protein,
        'carbs': e.carbs,
        'fat': e.fat,
        'confidence': e.confidence,
        'wasManuallyCorrected': e.wasManuallyCorrected,
        'initialPrediction': e.initialPrediction,
        'createdAt': Timestamp.fromDate(e.createdAt),
      });
    }

    await batch.commit();
    return SyncResult(
      itemsProcessed: entries.length,
      message: '${entries.length} catatan jurnal & profil berhasil di-backup ke Cloud.',
    );
  }

  @override
  Future<SyncResult> restoreUserJournalFromCloud(String uid) async {
    _requireCloud();
    final firestore = FirebaseFirestore.instance;
    final snap = await firestore
        .collection('users')
        .doc(uid)
        .collection('journal_entries')
        .get();

    if (snap.docs.isEmpty) {
      return const SyncResult(
        itemsProcessed: 0,
        message: 'Belum ada backup jurnal di akun Cloud Anda.',
      );
    }

    final foods = await _db.select(_db.foods).get();
    final foodByClass = {for (final f in foods) f.modelClassName: f};
    final existing = await _db.select(_db.journalEntries).get();
    final existingSignatures = {
      for (final e in existing)
        '${e.date}|${e.mealTime}|${e.foodId}|${e.portionGrams.toStringAsFixed(1)}'
    };

    int restored = 0;
    await _db.transaction(() async {
      for (final doc in snap.docs) {
        final d = doc.data();
        final modelCls = (d['foodModelClass'] as String?) ?? '';
        final food = foodByClass[modelCls] ?? (foods.isNotEmpty ? foods.first : null);
        if (food == null) continue;

        final date = (d['date'] as String?) ?? '';
        final mealTime = (d['mealTime'] as String?) ?? 'Makan Siang';
        final grams = (d['portionGrams'] as num?)?.toDouble() ?? 100.0;
        final sig = '$date|$mealTime|${food.id}|${grams.toStringAsFixed(1)}';
        if (existingSignatures.contains(sig)) continue;

        final createdTs = d['createdAt'];
        final createdAt =
            createdTs is Timestamp ? createdTs.toDate() : DateTime.now();

        await _db.into(_db.journalEntries).insert(
              JournalEntriesCompanion.insert(
                date: date,
                mealTime: mealTime,
                foodId: food.id,
                portionGrams: grams,
                calories: (d['calories'] as num?)?.toDouble() ?? 0.0,
                protein: (d['protein'] as num?)?.toDouble() ?? 0.0,
                carbs: (d['carbs'] as num?)?.toDouble() ?? 0.0,
                fat: (d['fat'] as num?)?.toDouble() ?? 0.0,
                confidence: Value((d['confidence'] as num?)?.toDouble()),
                wasManuallyCorrected:
                    Value((d['wasManuallyCorrected'] as bool?) ?? false),
                initialPrediction: Value(d['initialPrediction'] as String?),
                createdAt: Value(createdAt),
              ),
            );
        existingSignatures.add(sig);
        restored++;
      }
    });

    return SyncResult(
      itemsProcessed: restored,
      message: '$restored catatan jurnal baru dipulihkan dari Cloud.',
    );
  }

  /// Uploads a corrected food feedback photo to Firebase Storage `feedback_images/{uid}/`.
  Future<String?> uploadFeedbackPhoto({
    required String uid,
    required String localFilePath,
  }) async {
    _requireCloud();
    final file = File(localFilePath);
    if (!file.existsSync()) return null;
    final fileName = '${DateTime.now().millisecondsSinceEpoch}.jpg';
    final ref =
        FirebaseStorage.instance.ref().child('feedback_images/$uid/$fileName');
    await ref.putFile(file, SettableMetadata(contentType: 'image/jpeg'));
    return ref.getDownloadURL();
  }

  @override
  Future<SyncResult> uploadModelLogsTelemetry(String uid) async {
    _requireCloud();
    final firestore = FirebaseFirestore.instance;

    final logs = await (_db.select(_db.modelLogs)
          ..orderBy([(t) => OrderingTerm.desc(t.timestamp)])
          ..limit(100))
        .get();

    if (logs.isEmpty) {
      return const SyncResult(
        itemsProcessed: 0,
        message: 'Belum ada log inferensi lokal untuk diunggah.',
      );
    }

    final batch = firestore.batch();
    for (final log in logs) {
      final docId = '${uid}_${log.timestamp.millisecondsSinceEpoch}_${log.id}';
      final ref = firestore.collection('model_logs').doc(docId);
      batch.set(ref, {
        'uid': uid,
        'predictedLabel': log.predictedLabel,
        'finalLabel': log.finalLabel,
        'confidence': log.confidence,
        'wasCorrected': log.wasCorrected,
        'inferenceMs': log.inferenceMs,
        'top3Json': log.top3Json,
        'feedbackImageUrl': null,
        'timestamp': Timestamp.fromDate(log.timestamp),
      });
    }

    await batch.commit();
    return SyncResult(
      itemsProcessed: logs.length,
      message: '${logs.length} log telemetri AI berhasil diunggah ke Cloud Firestore.',
    );
  }

  @override
  Future<List<ModelTelemetryRecord>> fetchModelTelemetry({
    bool preferCloud = false,
    int limit = 200,
  }) async {
    if (preferCloud && _isFirebaseConfigured) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('model_logs')
            .limit(limit)
            .get();
        final records = snap.docs.map((doc) {
          final d = doc.data();
          final ts = d['timestamp'];
          return ModelTelemetryRecord(
            predictedLabel: (d['predictedLabel'] as String?) ?? '',
            finalLabel: (d['finalLabel'] as String?) ?? '',
            confidence: (d['confidence'] as num?)?.toDouble() ?? 0.0,
            wasCorrected: (d['wasCorrected'] as bool?) ?? false,
            inferenceMs: (d['inferenceMs'] as num?)?.toInt() ?? 0,
            timestamp: ts is Timestamp ? ts.toDate() : DateTime.now(),
            isFromCloud: true,
          );
        }).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

        if (records.isNotEmpty) return records;
      } catch (_) {
        // Fallback gracefully to local Drift logs if cloud read is denied or offline
      }
    }

    final localLogs = await (_db.select(_db.modelLogs)
          ..orderBy([(t) => OrderingTerm.desc(t.timestamp)])
          ..limit(limit))
        .get();

    return localLogs
        .map(
          (l) => ModelTelemetryRecord(
            predictedLabel: l.predictedLabel,
            finalLabel: l.finalLabel,
            confidence: l.confidence,
            wasCorrected: l.wasCorrected,
            inferenceMs: l.inferenceMs,
            timestamp: l.timestamp,
            isFromCloud: false,
          ),
        )
        .toList();
  }
}
