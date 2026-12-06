import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;

import 'emotion_service_native.dart'
    if (dart.library.js_interop) 'emotion_service_web.dart'
    as runtime;

enum FaceGuidanceStatus {
  unsupported,
  noFace,
  tooFar,
  notCentered,
  multipleFaces,
  ready,
}

class EmotionResult {
  const EmotionResult(this.detectedEmotion, this.confidenceScore);
  final String? detectedEmotion;
  final double confidenceScore;

  static const _ferLabels = [
    null,
    'Happy',
    null,
    'Sad',
    'Angry',
    null,
    'Scared',
    null,
  ];
  static const _alignedLabels = [
    'Angry',
    null,
    'Scared',
    'Happy',
    null,
    'Sad',
    null,
  ];

  static EmotionResult fromLogits(
    List<double> logits, {
    List<String?> labels = _ferLabels,
    double threshold = 0.75,
  }) {
    if (logits.length != labels.length || logits.any((x) => !x.isFinite)) {
      throw const FormatException('Invalid expression output');
    }
    final top = logits.reduce(math.max);
    final score =
        1 / logits.fold<double>(0, (sum, x) => sum + math.exp(x - top));
    return EmotionResult(
      score >= threshold ? labels[logits.indexOf(top)] : null,
      score,
    );
  }
}

class FaceFrameException implements Exception {
  const FaceFrameException(this.status);
  final FaceGuidanceStatus status;
  @override
  String toString() => status.name;
}

class _Face {
  const _Face(this.box, this.landmarks, this.score);
  final List<ui.Offset> landmarks;
  final ui.Rect box;
  final double score;
}

enum _PixelFormat { bgr, gray, normalizedRgb }

class EmotionService {
  static Future<void> discardCapture(String path) =>
      runtime.discardCapture(path);

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 480,
      allowUpscaling: false,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<FaceGuidanceStatus> guidance(Uint8List bytes) async {
    final image = await _decode(bytes);
    try {
      await _locate(image);
      return FaceGuidanceStatus.ready;
    } on FaceFrameException catch (e) {
      return e.status;
    } finally {
      image.dispose();
    }
  }

  static Future<EmotionResult> detectEmotion(Uint8List bytes) async {
    final image = await _decode(bytes);
    try {
      final face = await _locate(image);
      // FER+ expects an unnormalized 64x64 grayscale crop of the detected face.
      final box = face.box.intersect(
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      );
      if (box.isEmpty) {
        throw const FaceFrameException(FaceGuidanceStatus.noFace);
      }
      final sx = 64 / box.width, sy = 64 / box.height;
      final matrix = Float64List.fromList([
        sx,
        0,
        0,
        0,
        0,
        sy,
        0,
        0,
        0,
        0,
        1,
        0,
        -sx * box.left,
        -sy * box.top,
        0,
        1,
      ]);
      final input = await _pixels(image, 64, matrix, format: _PixelFormat.gray);
      final logits = await runtime.runEmotionModel('expression', input, 64);
      final primary = EmotionResult.fromLogits(logits, threshold: 0.50);
      if (primary.detectedEmotion == null || primary.confidenceScore >= 0.75) {
        return primary;
      }
      // Borderline FER+ readings require independent agreement from an aligned RGB face.
      final uncertain = EmotionResult(null, primary.confidenceScore);
      try {
        final aligned = await _pixels(
          image,
          112,
          _align(face.landmarks),
          format: _PixelFormat.normalizedRgb,
        );
        final scores = await runtime.runEmotionModel(
          'aligned_expression',
          aligned,
          112,
        );
        final confirmation = EmotionResult.fromLogits(
          scores,
          labels: EmotionResult._alignedLabels,
          threshold: 0.98,
        );
        return confirmation.detectedEmotion == primary.detectedEmotion
            ? confirmation
            : uncertain;
      } catch (_) {
        return uncertain;
      }
    } finally {
      image.dispose();
    }
  }

  static Future<_Face> _locate(ui.Image image) async {
    const size = 320;
    final scale = size / math.max(image.width, image.height);
    final matrix = Float64List.fromList([
      scale,
      0,
      0,
      0,
      0,
      scale,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
    ]);
    final input = await _pixels(image, size, matrix, format: _PixelFormat.bgr);
    final output = await runtime.runEmotionModel('face', input, size);
    final candidates = <_Face>[];
    var offset = 0;
    for (final stride in [8, 16, 32]) {
      final cells = size ~/ stride;
      for (var i = 0; i < cells * cells; i++, offset += 16) {
        final score = math.sqrt(
          output[offset].clamp(0.0, 1.0) * output[offset + 1].clamp(0.0, 1.0),
        );
        if (!score.isFinite || score < 0.82) continue;
        final col = i % cells;
        final row = i ~/ cells;
        final step = stride / scale;
        final center = ui.Offset(
          (col + output[offset + 2]) * step,
          (row + output[offset + 3]) * step,
        );
        final box = ui.Rect.fromCenter(
          center: center,
          width: math.exp(output[offset + 4]) * step,
          height: math.exp(output[offset + 5]) * step,
        );
        final points = List.generate(
          5,
          (j) => ui.Offset(
            (col + output[offset + 6 + 2 * j]) * step,
            (row + output[offset + 7 + 2 * j]) * step,
          ),
        );
        candidates.add(_Face(box, points, score));
      }
    }
    if (candidates.isEmpty) {
      throw const FaceFrameException(FaceGuidanceStatus.noFace);
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));
    final face = candidates.first;
    for (final other in candidates.skip(1)) {
      final intersection = face.box.intersect(other.box);
      final area = intersection.isEmpty
          ? 0.0
          : intersection.width * intersection.height;
      final union =
          face.box.width * face.box.height +
          other.box.width * other.box.height -
          area;
      if (area / union < 0.30) {
        throw const FaceFrameException(FaceGuidanceStatus.multipleFaces);
      }
    }
    if (math.max(face.box.width / image.width, face.box.height / image.height) <
        0.18) {
      throw const FaceFrameException(FaceGuidanceStatus.tooFar);
    }
    if ((face.box.center.dx / image.width - 0.5).abs() > 0.24 ||
        (face.box.center.dy / image.height - 0.5).abs() > 0.24) {
      throw const FaceFrameException(FaceGuidanceStatus.notCentered);
    }
    return face;
  }

  // Map YuNet's eyes, nose and mouth corners onto MobileFaceNet's reference face.
  static Float64List _align(List<ui.Offset> landmarks) {
    const reference = [
      ui.Offset(38.2946, 51.6963),
      ui.Offset(73.5318, 51.5014),
      ui.Offset(56.0252, 71.7366),
      ui.Offset(41.5493, 92.3655),
      ui.Offset(70.7299, 92.2041),
    ];
    final sourceCenter = landmarks.reduce((a, b) => a + b) / 5;
    final targetCenter = reference.reduce((a, b) => a + b) / 5;
    var dot = 0.0, cross = 0.0, variance = 0.0;
    for (var i = 0; i < 5; i++) {
      final p = landmarks[i] - sourceCenter, q = reference[i] - targetCenter;
      dot += p.dx * q.dx + p.dy * q.dy;
      cross += p.dx * q.dy - p.dy * q.dx;
      variance += p.distanceSquared;
    }
    if (variance < 1) throw const FaceFrameException(FaceGuidanceStatus.tooFar);
    final a = dot / variance, b = cross / variance;
    return Float64List.fromList([
      a,
      b,
      0,
      0,
      -b,
      a,
      0,
      0,
      0,
      0,
      1,
      0,
      targetCenter.dx - a * sourceCenter.dx + b * sourceCenter.dy,
      targetCenter.dy - b * sourceCenter.dx - a * sourceCenter.dy,
      0,
      1,
    ]);
  }

  static Future<Float32List> _pixels(
    ui.Image source,
    int size,
    Float64List matrix, {
    required _PixelFormat format,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..transform(matrix);
    canvas.drawImage(
      source,
      ui.Offset.zero,
      ui.Paint()..filterQuality = ui.FilterQuality.low,
    );
    final picture = recorder.endRecording();
    final raster = await picture.toImage(size, size);
    picture.dispose();
    try {
      final bytes = (await raster.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return await compute(_toTensor, (bytes: bytes, format: format));
    } finally {
      raster.dispose();
    }
  }

  static Float32List _toTensor(({ByteData bytes, _PixelFormat format}) frame) {
    final bytes = frame.bytes;
    final grayscale = frame.format == _PixelFormat.gray;
    final count = bytes.lengthInBytes ~/ 4;
    final tensor = Float32List((grayscale ? 1 : 3) * count);
    for (var i = 0; i < count; i++) {
      final r = bytes.getUint8(i * 4),
          g = bytes.getUint8(i * 4 + 1),
          b = bytes.getUint8(i * 4 + 2);
      if (grayscale) {
        tensor[i] = 0.299 * r + 0.587 * g + 0.114 * b;
      } else if (frame.format == _PixelFormat.normalizedRgb) {
        tensor[i] = r / 127.5 - 1;
        tensor[count + i] = g / 127.5 - 1;
        tensor[2 * count + i] = b / 127.5 - 1;
      } else {
        tensor[i] = b.toDouble();
        tensor[count + i] = g.toDouble();
        tensor[2 * count + i] = r.toDouble();
      }
    }
    return tensor;
  }
}
