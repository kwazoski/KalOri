import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../../../core/constants/app_constants.dart';

/// Single predicted class with confidence score in [0.0, 1.0].
class PredictionItem {
  const PredictionItem({
    required this.label,
    required this.confidence,
  });

  final String label;
  final double confidence;

  Map<String, dynamic> toJson() => {
        'label': label,
        'confidence': confidence,
      };
}

/// Full result returned by [FoodClassifierService].
class ClassificationResult {
  const ClassificationResult({
    required this.topPredictions,
    required this.inferenceMs,
    this.allProbabilities = const [],
  });

  final List<PredictionItem> topPredictions;
  final int inferenceMs;
  final List<double> allProbabilities;

  PredictionItem get best => topPredictions.first;
}

/// Raw camera frame data transferable across Dart Isolates.
class CameraFrameData {
  const CameraFrameData({
    required this.width,
    required this.height,
    required this.sensorOrientation,
    required this.isBgra8888,
    required this.planes,
    required this.bytesPerRow,
    required this.bytesPerPixel,
  });

  final int width;
  final int height;
  final int sensorOrientation;
  final bool isBgra8888;
  final List<Uint8List> planes;
  final List<int> bytesPerRow;
  final List<int?> bytesPerPixel;
}

/// Extracts top-K predictions sorted by descending confidence.
List<PredictionItem> extractTopKPredictions(
  List<double> probabilities,
  List<String> labels, {
  int k = 3,
}) {
  final count = probabilities.length < labels.length
      ? probabilities.length
      : labels.length;
  final indexed = List.generate(
    count,
    (i) => PredictionItem(label: labels[i], confidence: probabilities[i]),
  )..sort((a, b) => b.confidence.compareTo(a.confidence));

  return indexed.take(k).toList();
}

/// Averages probability vectors across recent frames to stabilize live predictions.
List<double> averageProbabilities(List<List<double>> history) {
  if (history.isEmpty) return const [];
  final len = history.first.length;
  final sums = List<double>.filled(len, 0.0);
  for (final vec in history) {
    final n = vec.length < len ? vec.length : len;
    for (var i = 0; i < n; i++) {
      sums[i] += vec[i];
    }
  }
  final count = history.length.toDouble();
  return sums.map((s) => s / count).toList();
}

/// Decodes an encoded image (JPEG/PNG), bakes EXIF orientation so phone camera
/// photos are upright, center-crops to a 1:1 square (matching Keras
/// `crop_to_aspect_ratio=True`), and converts to RGB [Float32List] in [0, 255].
Float32List preprocessEncodedImageToRgbFloat32(
  Uint8List imageBytes, {
  int targetSize = FoodClassifierService.inputSize,
}) {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) {
    throw const FormatException('Gagal membaca file gambar.');
  }

  final upright = img.bakeOrientation(decoded);
  final cropped = img.copyResizeCropSquare(
    upright,
    size: targetSize,
    interpolation: img.Interpolation.linear,
  );

  final inputBuffer = Float32List(1 * targetSize * targetSize * 3);
  var offset = 0;
  for (var y = 0; y < targetSize; y++) {
    for (var x = 0; x < targetSize; x++) {
      final pixel = cropped.getPixel(x, y);
      inputBuffer[offset++] = pixel.r.toDouble();
      inputBuffer[offset++] = pixel.g.toDouble();
      inputBuffer[offset++] = pixel.b.toDouble();
    }
  }
  return inputBuffer;
}

/// Converts a YUV420 or BGRA8888 [CameraFrameData] into a center-cropped,
/// orientation-corrected 224x224 RGB [Float32List] in [0.0, 255.0].
Float32List convertCameraFrameToRgbFloat32(
  CameraFrameData frame, {
  int targetSize = FoodClassifierService.inputSize,
}) {
  final buffer = Float32List(1 * targetSize * targetSize * 3);
  final srcW = frame.width;
  final srcH = frame.height;

  final cropSize = srcW < srcH ? srcW : srcH;
  final cropX0 = (srcW - cropSize) ~/ 2;
  final cropY0 = (srcH - cropSize) ~/ 2;

  var outIdx = 0;
  for (var dy = 0; dy < targetSize; dy++) {
    for (var dx = 0; dx < targetSize; dx++) {
      late final int uNorm;
      late final int vNorm;
      switch (frame.sensorOrientation) {
        case 90:
          uNorm = dy;
          vNorm = targetSize - 1 - dx;
        case 180:
          uNorm = targetSize - 1 - dx;
          vNorm = targetSize - 1 - dy;
        case 270:
          uNorm = targetSize - 1 - dy;
          vNorm = dx;
        default:
          uNorm = dx;
          vNorm = dy;
      }

      final sx = (cropX0 + (uNorm * cropSize) ~/ targetSize).clamp(0, srcW - 1);
      final sy = (cropY0 + (vNorm * cropSize) ~/ targetSize).clamp(0, srcH - 1);

      if (frame.isBgra8888) {
        final plane = frame.planes[0];
        final offset = (sy * frame.bytesPerRow[0] + sx * 4)
            .clamp(0, plane.length - 4);
        buffer[outIdx++] = plane[offset + 2].toDouble(); // R
        buffer[outIdx++] = plane[offset + 1].toDouble(); // G
        buffer[outIdx++] = plane[offset].toDouble(); // B
      } else {
        final yPlane = frame.planes[0];
        final uPlane = frame.planes[1];
        final vPlane = frame.planes[2];
        final yStride = frame.bytesPerRow[0];
        final uvStride = frame.bytesPerRow[1];
        final uvPixelStride = frame.bytesPerPixel[1] ?? 1;

        final yIndex = (sy * yStride + sx).clamp(0, yPlane.length - 1);
        final uvIndex = ((sy >> 1) * uvStride + (sx >> 1) * uvPixelStride)
            .clamp(0, uPlane.length - 1);
        final vIndex = uvIndex.clamp(0, vPlane.length - 1);

        final yVal = yPlane[yIndex];
        final uVal = uPlane[uvIndex] - 128;
        final vVal = vPlane[vIndex] - 128;

        final r = (yVal + ((1436 * vVal) >> 10)).clamp(0, 255);
        final g =
            (yVal - ((352 * uVal + 731 * vVal) >> 10)).clamp(0, 255);
        final b = (yVal + ((1814 * uVal) >> 10)).clamp(0, 255);

        buffer[outIdx++] = r.toDouble();
        buffer[outIdx++] = g.toDouble();
        buffer[outIdx++] = b.toDouble();
      }
    }
  }
  return buffer;
}

/// On-device TFLite image classifier running inference inside a background Isolate.
class FoodClassifierService {
  static const int inputSize = 224;

  Uint8List? _cachedModelBytes;
  List<String>? _cachedLabels;

  Future<void> _ensureAssetsLoaded() async {
    if (_cachedModelBytes == null) {
      final data = await rootBundle.load(AppConstants.modelAsset);
      _cachedModelBytes = data.buffer.asUint8List();
    }
    if (_cachedLabels == null) {
      final rawLabels = await rootBundle.loadString(AppConstants.labelsAsset);
      _cachedLabels = rawLabels
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
  }

  /// Returns cached labels after ensuring assets are loaded.
  Future<List<String>> getLabels() async {
    await _ensureAssetsLoaded();
    return _cachedLabels!;
  }

  /// Classifies an image file at [imagePath] inside a background Isolate.
  Future<ClassificationResult> classifyImage(String imagePath) async {
    await _ensureAssetsLoaded();
    final modelBytes = _cachedModelBytes!;
    final labels = _cachedLabels!;
    final imageBytes = await File(imagePath).readAsBytes();

    return Isolate.run(
      () => _runFileInferenceInIsolate(
        modelBytes: modelBytes,
        imageBytes: imageBytes,
        labels: labels,
      ),
    );
  }

  /// Classifies a live [CameraFrameData] inside a background Isolate.
  Future<ClassificationResult> classifyCameraFrame(
    CameraFrameData frame,
  ) async {
    await _ensureAssetsLoaded();
    final modelBytes = _cachedModelBytes!;
    final labels = _cachedLabels!;

    return Isolate.run(
      () => _runFrameInferenceInIsolate(
        modelBytes: modelBytes,
        frame: frame,
        labels: labels,
      ),
    );
  }

  static ClassificationResult _runFileInferenceInIsolate({
    required Uint8List modelBytes,
    required Uint8List imageBytes,
    required List<String> labels,
  }) {
    final stopwatch = Stopwatch()..start();
    final inputBuffer = preprocessEncodedImageToRgbFloat32(imageBytes);
    return _invokeTflite(modelBytes, inputBuffer, labels, stopwatch);
  }

  static ClassificationResult _runFrameInferenceInIsolate({
    required Uint8List modelBytes,
    required CameraFrameData frame,
    required List<String> labels,
  }) {
    final stopwatch = Stopwatch()..start();
    final inputBuffer = convertCameraFrameToRgbFloat32(frame);
    return _invokeTflite(modelBytes, inputBuffer, labels, stopwatch);
  }

  static ClassificationResult _invokeTflite(
    Uint8List modelBytes,
    Float32List inputBuffer,
    List<String> labels,
    Stopwatch stopwatch,
  ) {
    final interpreter = Interpreter.fromBuffer(modelBytes);
    try {
      final input = inputBuffer.reshape([1, inputSize, inputSize, 3]);
      final output = List.generate(1, (_) => List.filled(labels.length, 0.0));
      interpreter.run(input, output);
      stopwatch.stop();

      final probs = output.first.map((e) => (e as num).toDouble()).toList();
      final top3 = extractTopKPredictions(probs, labels, k: 3);

      return ClassificationResult(
        topPredictions: top3,
        inferenceMs: stopwatch.elapsedMilliseconds,
        allProbabilities: probs,
      );
    } finally {
      interpreter.close();
    }
  }
}
