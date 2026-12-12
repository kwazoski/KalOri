/// Outcome summary for any local-to-cloud or cloud-to-local sync operation.
class SyncResult {
  const SyncResult({
    required this.itemsProcessed,
    required this.message,
  });

  final int itemsProcessed;
  final String message;
}

/// Unified model log telemetry record (sourced from Cloud Firestore or local SQLite).
class ModelTelemetryRecord {
  const ModelTelemetryRecord({
    required this.predictedLabel,
    required this.finalLabel,
    required this.confidence,
    required this.wasCorrected,
    required this.inferenceMs,
    required this.timestamp,
    this.isFromCloud = false,
  });

  final String predictedLabel;
  final String finalLabel;
  final double confidence;
  final bool wasCorrected;
  final int inferenceMs;
  final DateTime timestamp;
  final bool isFromCloud;
}

/// Offline-first synchronization contract between local Drift SQLite and Firebase.
abstract class CloudSyncRepository {
  bool get isCloudAvailable;

  /// Publishes all local `foods` and `portion_sizes` to Firestore `foods/{slug}` (Admin only).
  Future<SyncResult> publishFoodCatalogToCloud({String? adminEmail});

  /// Pulls master `foods` catalog from Firestore into local Drift SQLite.
  Future<SyncResult> pullFoodCatalogFromCloud();

  /// Uploads user profile & journal entries to `users/{uid}/...`.
  Future<SyncResult> backupUserJournalToCloud(String uid);

  /// Restores journal entries from `users/{uid}/journal_entries` into local SQLite.
  Future<SyncResult> restoreUserJournalFromCloud(String uid);

  /// Uploads local `model_logs` (and optional corrected food images to Storage) to Firestore.
  Future<SyncResult> uploadModelLogsTelemetry(String uid);

  /// Fetches recent model telemetry from Firestore (if cloud admin) or local SQLite fallback.
  Future<List<ModelTelemetryRecord>> fetchModelTelemetry({
    bool preferCloud = false,
    int limit = 200,
  });
}
