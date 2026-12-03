import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/calorie_calculator.dart';
import '../../../core/widgets/state_views.dart';
import '../../../data/repositories/database_providers.dart';
import '../application/scan_controller.dart';

class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  int _sensorOrientation = 90;
  bool _cameraReady = false;
  bool _flashOn = false;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeCamera();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      _disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() => _cameraError = 'Kamera tidak tersedia di perangkat ini.');
        }
        return;
      }

      final backCam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      _sensorOrientation = backCam.sensorOrientation;

      final ctrl = CameraController(
        backCam,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await ctrl.initialize();
      await ctrl.startImageStream((image) {
        ref
            .read(scanControllerProvider.notifier)
            .processLiveFrame(image, _sensorOrientation);
      });

      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _cameraController = ctrl;
        _cameraReady = true;
        _cameraError = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _cameraError = 'Izin kamera dibutuhkan: $e');
      }
    }
  }

  Future<void> _disposeCamera() async {
    final ctrl = _cameraController;
    _cameraController = null;
    _cameraReady = false;
    if (ctrl != null) {
      if (ctrl.value.isStreamingImages) {
        await ctrl.stopImageStream();
      }
      await ctrl.dispose();
    }
  }

  Future<void> _resumeStreamIfNeeded() async {
    final ctrl = _cameraController;
    if (ctrl != null &&
        ctrl.value.isInitialized &&
        !ctrl.value.isStreamingImages) {
      await ctrl.startImageStream((image) {
        ref
            .read(scanControllerProvider.notifier)
            .processLiveFrame(image, _sensorOrientation);
      });
    }
  }

  Future<void> _toggleFlash() async {
    final ctrl = _cameraController;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final next = !_flashOn;
    await ctrl.setFlashMode(next ? FlashMode.torch : FlashMode.off);
    setState(() => _flashOn = next);
  }

  @override
  Widget build(BuildContext context) {
    final scanState = ref.watch(scanControllerProvider);
    final controller = ref.read(scanControllerProvider.notifier);

    if (scanState.imagePath != null) {
      return _CapturedResultView(
        scanState: scanState,
        controller: controller,
        onRetake: () {
          controller.reset();
          _resumeStreamIfNeeded();
        },
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_cameraReady && _cameraController != null)
            Center(child: CameraPreview(_cameraController!))
          else if (_cameraError != null)
            _CameraFallbackView(
              message: _cameraError!,
              onRetry: _initCamera,
              onPickGallery: () =>
                  controller.pickAndClassify(ImageSource.gallery),
            )
          else
            const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),

          // Center Framing Box
          if (_cameraReady)
            Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.75),
                    width: 2.5,
                  ),
                ),
              ),
            ),

          // Top Controls (Flash & Live Scan Toggle)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton.filledTonal(
                    onPressed: _toggleFlash,
                    icon: Icon(_flashOn ? Icons.flash_on : Icons.flash_off),
                  ),
                  FilterChip(
                    selected: scanState.liveScanEnabled,
                    onSelected: (_) => controller.toggleLiveScan(),
                    avatar: Icon(
                      scanState.liveScanEnabled
                          ? Icons.sensors
                          : Icons.sensors_off,
                      size: 18,
                    ),
                    label: Text(
                      scanState.liveScanEnabled
                          ? 'Live Scan ON'
                          : 'Live Scan OFF',
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Live Nutrition Overlay + Action Buttons
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (scanState.liveScanEnabled && scanState.liveResult != null)
                  _LivePredictionOverlay(scanState: scanState),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton.filledTonal(
                      iconSize: 28,
                      onPressed: () =>
                          controller.pickAndClassify(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      tooltip: 'Galeri',
                    ),
                    GestureDetector(
                      onTap: _cameraReady && _cameraController != null
                          ? () =>
                              controller.captureFromLiveCamera(_cameraController!)
                          : null,
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4),
                          color: AppTheme.primaryGreen,
                        ),
                        child: const Icon(
                          Icons.camera_alt,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      iconSize: 28,
                      onPressed: () => context.go('/nutrition'),
                      icon: const Icon(Icons.restaurant_menu_outlined),
                      tooltip: 'Daftar Gizi',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LivePredictionOverlay extends StatelessWidget {
  const _LivePredictionOverlay({required this.scanState});

  final ScanState scanState;

  @override
  Widget build(BuildContext context) {
    final result = scanState.liveResult!;
    final best = result.best;
    final food = scanState.liveFood;
    final pct = (best.confidence * 100).toStringAsFixed(0);

    final nutrition = food != null
        ? CalorieCalculator.computeForPortion(
            portionGrams: food.defaultPortionG,
            caloriesPer100g: food.caloriesPer100g,
            proteinPer100g: food.proteinPer100g,
            carbsPer100g: food.carbsPer100g,
            fatPer100g: food.fatPer100g,
          )
        : null;

    return Card(
      color: Colors.black.withValues(alpha: 0.78),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppTheme.primaryGreen.withValues(alpha: 0.8)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    food?.name ?? best.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryGreen,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$pct% • ${result.inferenceMs}ms',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            if (nutrition != null && food != null) ...[
              const SizedBox(height: 8),
              Text(
                'Perkiraan 1 porsi (${food.defaultPortionG.toStringAsFixed(0)}g): '
                '${nutrition.calories.toStringAsFixed(0)} kkal',
                style: const TextStyle(
                  color: Color(0xFF4ADE80),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Protein ${nutrition.protein.toStringAsFixed(1)}g  •  '
                'Karbo ${nutrition.carbs.toStringAsFixed(1)}g  •  '
                'Lemak ${nutrition.fat.toStringAsFixed(1)}g',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CameraFallbackView extends StatelessWidget {
  const _CameraFallbackView({
    required this.message,
    required this.onRetry,
    required this.onPickGallery,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onPickGallery;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.videocam_off, color: Colors.white70, size: 56),
          const SizedBox(height: 16),
          Text(
            message,
            style: const TextStyle(color: Colors.white),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba Kamera'),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: onPickGallery,
                icon: const Icon(Icons.photo_library),
                label: const Text('Pilih Galeri'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CapturedResultView extends ConsumerWidget {
  const _CapturedResultView({
    required this.scanState,
    required this.controller,
    required this.onRetake,
  });

  final ScanState scanState;
  final ScanController controller;
  final VoidCallback onRetake;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foodsAsync = ref.watch(foodsStreamProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hasil Scan'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: onRetake,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.file(
              File(scanState.imagePath!),
              height: 220,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 16),
          if (scanState.isProcessing)
            const LoadingView(message: 'Menganalisis makanan...')
          else if (scanState.errorMessage != null)
            ErrorView(message: scanState.errorMessage!)
          else if (scanState.result != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Prediksi AI (Top 3)',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${scanState.result!.inferenceMs} ms',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...scanState.result!.topPredictions.map((pred) {
                      final pct = (pred.confidence * 100).toStringAsFixed(1);
                      final isSelected =
                          scanState.selectedFood?.modelClassName == pred.label;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            final matched = foodsAsync.valueOrNull
                                ?.where((f) => f.modelClassName == pred.label)
                                .firstOrNull;
                            if (matched != null) controller.selectFood(matched);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : theme.dividerColor,
                                width: isSelected ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  pred.label,
                                  style: TextStyle(
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                Text(
                                  '$pct%',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    foodsAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (_, _) => const SizedBox.shrink(),
                      data: (foods) => DropdownButtonFormField<int>(
                        initialValue: scanState.selectedFood?.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Koreksi manual jika kurang tepat',
                        ),
                        items: foods
                            .map(
                              (f) => DropdownMenuItem(
                                value: f.id,
                                child: Text(f.name),
                              ),
                            )
                            .toList(),
                        onChanged: (foodId) {
                          final picked =
                              foods.where((f) => f.id == foodId).firstOrNull;
                          if (picked != null) controller.selectFood(picked);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (scanState.selectedFood != null)
              _PortionAndSaveCard(
                scanState: scanState,
                controller: controller,
                onSaved: onRetake,
              ),
          ],
        ],
      ),
    );
  }
}

class _PortionAndSaveCard extends ConsumerWidget {
  const _PortionAndSaveCard({
    required this.scanState,
    required this.controller,
    required this.onSaved,
  });

  final ScanState scanState;
  final ScanController controller;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final food = scanState.selectedFood!;
    final portionsAsync = ref.watch(portionSizesProvider(food.id));
    final nutrition = CalorieCalculator.computeForPortion(
      portionGrams: scanState.selectedGrams,
      caloriesPer100g: food.caloriesPer100g,
      proteinPer100g: food.proteinPer100g,
      carbsPer100g: food.carbsPer100g,
      fatPer100g: food.fatPer100g,
      fiberPer100g: food.fiberPer100g,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Porsi & Waktu Makan',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 10),
            portionsAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) => const SizedBox.shrink(),
              data: (portions) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: portions.map((p) {
                  return ChoiceChip(
                    label: Text('${p.label} (${p.grams.toStringAsFixed(0)}g)'),
                    selected: scanState.selectedGrams == p.grams,
                    onSelected: (_) => controller.selectGrams(p.grams),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MealTime>(
              initialValue: scanState.selectedMealTime,
              decoration: const InputDecoration(labelText: 'Waktu Makan'),
              items: MealTime.values
                  .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                  .toList(),
              onChanged: (m) {
                if (m != null) controller.selectMealTime(m);
              },
            ),
            const SizedBox(height: 16),
            Text(
              'Estimasi: ${nutrition.calories.toStringAsFixed(0)} kkal '
              '(P: ${nutrition.protein.toStringAsFixed(1)}g • '
              'K: ${nutrition.carbs.toStringAsFixed(1)}g • '
              'L: ${nutrition.fat.toStringAsFixed(1)}g)',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  final ok = await controller.saveToJournal();
                  if (ok && context.mounted) {
                    onSaved();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Berhasil disimpan ke Jurnal Harian!'),
                      ),
                    );
                    context.go('/journal');
                  }
                },
                icon: const Icon(Icons.check),
                label: const Text('Simpan ke Jurnal'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
