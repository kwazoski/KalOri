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
    this.livePortions = const [],
    this.livePortionGrams = 100.0,
    this.result,
    this.selectedFood,
    this.selectedGrams = 100.0,
    this.selectedMealTime = MealTime.lunch,
    this.errorMessage,
  });

  static const double liveConfidenceThreshold = 0.45;

  final String? imagePath;
  final bool isProcessing;
  final bool liveScanEnabled;
  final ClassificationResult? liveResult;
  final Food? liveFood;
  final List<PortionSize> livePortions;
  final double livePortionGrams;
  final ClassificationResult? result;
  final Food? selectedFood;
  final double selectedGrams;
  final MealTime selectedMealTime;
  final String? errorMessage;

  bool get hasConfidentLiveMatch =>
      liveResult != null &&
      liveResult!.best.confidence >= liveConfidenceThreshold &&
      liveFood != null;

  ScanState copyWith({
    String? imagePath,
    bool clearImagePath = false,
    bool? isProcessing,
    bool? liveScanEnabled,
    ClassificationResult? liveResult,
    Food? liveFood,
    List<PortionSize>? livePortions,
    double? livePortionGrams,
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
      livePortions: livePortions ?? this.livePortions,
      livePortionGrams: livePortionGrams ?? this.livePortionGrams,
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
  static const Duration _liveThrottle = Duration(milliseconds: 900);
  final List<List<double>> _probHistory = [];

  void toggleLiveScan() {
    state = state.copyWith(liveScanEnabled: !state.liveScanEnabled);
  }

  void selectLiveGrams(double grams) {
    state = state.copyWith(livePortionGrams: grams);
  }

  /// Processes a live camera stream frame with 3-frame probability smoothing.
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

      final rawResult = await _classifier.classifyCameraFrame(frame);
      if (!mounted || state.imagePath != null) return;

      // Smooth probabilities across last 3 frames
      ClassificationResult smoothedResult = rawResult;
      if (rawResult.allProbabilities.isNotEmpty) {
        _probHistory.add(rawResult.allProbabilities);
        if (_probHistory.length > 3) _probHistory.removeAt(0);
        final avgProbs = averageProbabilities(_probHistory);
        final labels = await _classifier.getLabels();
        smoothedResult = ClassificationResult(
          topPredictions: extractTopKPredictions(avgProbs, labels, k: 3),
          inferenceMs: rawResult.inferenceMs,
          allProbabilities: avgProbs,
        );
      }

      final bestLabel = smoothedResult.best.label;
      final foodChanged = state.liveFood?.modelClassName != bestLabel;

      Food? matchedFood = state.liveFood;
      List<PortionSize> portions = state.livePortions;
      double portionGrams = state.livePortionGrams;

      if (foodChanged || matchedFood == null) {
        matchedFood = await (_db.select(_db.foods)
              ..where((t) => t.modelClassName.equals(bestLabel)))
            .getSingleOrNull();
        if (matchedFood != null) {
          portions = await (_db.select(_db.portionSizes)
                ..where((t) => t.foodId.equals(matchedFood!.id)))
              .get();
          portionGrams = matchedFood.defaultPortionG;
        }
      }

      if (!mounted) return;
      state = state.copyWith(
        liveResult: smoothedResult,
        liveFood: matchedFood,
        livePortions: portions,
        livePortionGrams: portionGrams,
      );
    } catch (_) {
      // Ignore transient frame errors during live stream
    } finally {
      _isFrameBusy = false;
    }
  }

  /// 1-tap save directly from the live CV Nutrition HUD.
  Future<bool> saveLiveToJournal() async {
    final food = state.liveFood;
    final result = state.liveResult;
    if (food == null || result == null) return false;

    return _persistEntry(
      food: food,
      result: result,
      grams: state.livePortionGrams,
      mealTime: state.selectedMealTime,
      photoPath: null,
    );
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

    return _persistEntry(
      food: food,
      result: result,
      grams: state.selectedGrams,
      mealTime: state.selectedMealTime,
      photoPath: state.imagePath,
    );
  }

  Future<bool> _persistEntry({
    required Food food,
    required ClassificationResult result,
    required double grams,
    required MealTime mealTime,
    required String? photoPath,
  }) async {
    final nutrition = CalorieCalculator.computeForPortion(
      portionGrams: grams,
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
              mealTime: mealTime.label,
              foodId: food.id,
              portionGrams: grams,
              calories: nutrition.calories,
              protein: nutrition.protein,
              carbs: nutrition.carbs,
              fat: nutrition.fat,
              photoPath: Value(photoPath),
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
    _probHistory.clear();
    state = state.copyWith(
      clearImagePath: true,
      clearResult: true,
      clearError: true,
      isProcessing: false,
    );
  }
}
