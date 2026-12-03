import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/calorie_calculator.dart';
import '../../../data/datasource/local/app_database.dart';
import '../../../data/datasource/local/food_classifier_service.dart';
import '../../../data/repositories/database_providers.dart';

class ScanState {
  const ScanState({
    this.imagePath,
    this.isProcessing = false,
    this.liveScanEnabled = true,
    this.liveResult,
    this.liveFood,
    this.result,
    this.selectedFood,
    this.selectedGrams = 100.0,
    this.selectedMealTime = MealTime.lunch,
    this.errorMessage,
  });

  final String? imagePath;
  final bool isProcessing;
  final bool liveScanEnabled;
  final ClassificationResult? liveResult;
  final Food? liveFood;
  final ClassificationResult? result;
  final Food? selectedFood;
  final double selectedGrams;
  final MealTime selectedMealTime;
  final String? errorMessage;

  ScanState copyWith({
    String? imagePath,
    bool clearImagePath = false,
    bool? isProcessing,
    bool? liveScanEnabled,
    ClassificationResult? liveResult,
    Food? liveFood,
    ClassificationResult? result,
    bool clearResult = false,
    Food? selectedFood,
    double? selectedGrams,
    MealTime? selectedMealTime,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ScanState(
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      isProcessing: isProcessing ?? this.isProcessing,
      liveScanEnabled: liveScanEnabled ?? this.liveScanEnabled,
      liveResult: liveResult ?? this.liveResult,
      liveFood: liveFood ?? this.liveFood,
      result: clearResult ? null : (result ?? this.result),
      selectedFood: selectedFood ?? this.selectedFood,
      selectedGrams: selectedGrams ?? this.selectedGrams,
      selectedMealTime: selectedMealTime ?? this.selectedMealTime,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final foodClassifierProvider = Provider<FoodClassifierService>((ref) {
  return FoodClassifierService();
});

final scanControllerProvider =
    StateNotifierProvider<ScanController, ScanState>((ref) {
  return ScanController(
    classifier: ref.watch(foodClassifierProvider),
    db: ref.watch(appDatabaseProvider),
  );
});

class ScanController extends StateNotifier<ScanState> {
  ScanController({
    required this._classifier,
    required this._db,
  }) : super(const ScanState());

  final FoodClassifierService _classifier;
  final AppDatabase _db;
  final ImagePicker _picker = ImagePicker();

  bool _isFrameBusy = false;
  DateTime _lastFrameTime = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _liveThrottle = Duration(milliseconds: 1200);

  void toggleLiveScan() {
    state = state.copyWith(liveScanEnabled: !state.liveScanEnabled);
  }

  /// Processes a live camera stream frame with throttling to prevent jank.
  Future<void> processLiveFrame(
    CameraImage image,
    int sensorOrientation,
  ) async {
    if (!state.liveScanEnabled ||
        _isFrameBusy ||
        state.imagePath != null ||
        state.isProcessing) {
      return;
    }

    final now = DateTime.now();
    if (now.difference(_lastFrameTime) < _liveThrottle) return;

    _isFrameBusy = true;
    _lastFrameTime = now;

    try {
      final frame = CameraFrameData(
        width: image.width,
        height: image.height,
        sensorOrientation: sensorOrientation,
        isBgra8888: image.format.group == ImageFormatGroup.bgra8888,
        planes: image.planes.map((p) => Uint8List.fromList(p.bytes)).toList(),
        bytesPerRow: image.planes.map((p) => p.bytesPerRow).toList(),
        bytesPerPixel: image.planes.map((p) => p.bytesPerPixel).toList(),
      );

      final result = await _classifier.classifyCameraFrame(frame);
      if (!mounted || state.imagePath != null) return;

      final matchedFood = await (_db.select(_db.foods)
            ..where((t) => t.modelClassName.equals(result.best.label)))
          .getSingleOrNull();

      if (!mounted) return;
      state = state.copyWith(
        liveResult: result,
        liveFood: matchedFood,
      );
    } catch (_) {
      // Ignore transient frame errors during live stream
    } finally {
      _isFrameBusy = false;
    }
  }

  /// Captures a high-resolution photo from the live [CameraController] and classifies it.
  Future<void> captureFromLiveCamera(CameraController cameraController) async {
    if (!cameraController.value.isInitialized || state.isProcessing) return;
    try {
      state = state.copyWith(isProcessing: true, clearError: true);
      if (cameraController.value.isStreamingImages) {
        await cameraController.stopImageStream();
      }
      final file = await cameraController.takePicture();
      await _classifyFile(file.path);
    } catch (e) {
      state = state.copyWith(
        isProcessing: false,
        errorMessage: 'Gagal mengambil foto: $e',
      );
    }
  }

  /// Picks an image from Gallery or fallback system Camera.
  Future<void> pickAndClassify(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 90,
      );
      if (picked == null) return;
      await _classifyFile(picked.path);
    } catch (e) {
      state = state.copyWith(
        isProcessing: false,
        errorMessage: 'Gagal menganalisis gambar: $e',
      );
    }
  }

  Future<void> _classifyFile(String path) async {
    state = state.copyWith(
      imagePath: path,
      isProcessing: true,
      clearError: true,
    );

    final result = await _classifier.classifyImage(path);
    final matchedFood = await (_db.select(_db.foods)
          ..where((t) => t.modelClassName.equals(result.best.label)))
        .getSingleOrNull();

    state = state.copyWith(
      isProcessing: false,
      result: result,
      selectedFood: matchedFood,
      selectedGrams: matchedFood?.defaultPortionG ?? 100.0,
    );
  }

  void selectFood(Food food) {
    state = state.copyWith(
      selectedFood: food,
      selectedGrams: food.defaultPortionG,
    );
  }

  void selectGrams(double grams) {
    state = state.copyWith(selectedGrams: grams);
  }

  void selectMealTime(MealTime mealTime) {
    state = state.copyWith(selectedMealTime: mealTime);
  }

  /// Saves the scan result to `journal_entries` and logs inference to `model_logs`.
  Future<bool> saveToJournal() async {
    final food = state.selectedFood;
    final result = state.result;
    if (food == null || result == null) return false;

    final nutrition = CalorieCalculator.computeForPortion(
      portionGrams: state.selectedGrams,
      caloriesPer100g: food.caloriesPer100g,
      proteinPer100g: food.proteinPer100g,
      carbsPer100g: food.carbsPer100g,
      fatPer100g: food.fatPer100g,
      fiberPer100g: food.fiberPer100g,
    );

    final initialLabel = result.best.label;
    final wasCorrected = food.modelClassName != initialLabel;
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    await _db.transaction(() async {
      await _db.into(_db.journalEntries).insert(
            JournalEntriesCompanion.insert(
              date: todayStr,
              mealTime: state.selectedMealTime.label,
              foodId: food.id,
              portionGrams: state.selectedGrams,
              calories: nutrition.calories,
              protein: nutrition.protein,
              carbs: nutrition.carbs,
              fat: nutrition.fat,
              photoPath: Value(state.imagePath),
              confidence: Value(result.best.confidence),
              wasManuallyCorrected: Value(wasCorrected),
              initialPrediction: Value(initialLabel),
            ),
          );

      await _db.into(_db.modelLogs).insert(
            ModelLogsCompanion.insert(
              predictedLabel: initialLabel,
              top3Json: jsonEncode(
                result.topPredictions.map((e) => e.toJson()).toList(),
              ),
              confidence: result.best.confidence,
              finalLabel: food.modelClassName,
              wasCorrected: Value(wasCorrected),
              inferenceMs: result.inferenceMs,
            ),
          );
    });

    return true;
  }

  void reset() {
    state = state.copyWith(
      clearImagePath: true,
      clearResult: true,
      clearError: true,
      isProcessing: false,
    );
  }
}
