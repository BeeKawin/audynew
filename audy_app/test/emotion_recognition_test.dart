import 'dart:ui' as ui;

import 'package:audy_app/src/services/emotion_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'scoring keeps all model outputs, rejects unused labels and weak predictions',
    () {
      for (final entry in {
        4: 'Angry',
        6: 'Scared',
        1: 'Happy',
        3: 'Sad',
      }.entries) {
        final logits = List<double>.filled(8, 0)..[entry.key] = 10;
        expect(EmotionResult.fromLogits(logits).detectedEmotion, entry.value);
      }
      for (final withheld in [0, 2, 5, 7]) {
        final logits = List<double>.filled(8, 0)..[withheld] = 10;
        expect(EmotionResult.fromLogits(logits).detectedEmotion, isNull);
      }
      expect(
        EmotionResult.fromLogits(List.filled(8, 0)).detectedEmotion,
        isNull,
      );
      expect(
        () => EmotionResult.fromLogits([double.nan]),
        throwsFormatException,
      );
    },
  );

  test(
    'bundled models run locally and classify a detected prompt face',
    () async {
      final photo = await rootBundle.load('assets/images/happy1.jpg');
      final result = await EmotionService.detectEmotion(
        photo.buffer.asUint8List(photo.offsetInBytes, photo.lengthInBytes),
      );
      expect(result.detectedEmotion, 'Happy');
      expect(result.confidenceScore, greaterThan(0.98));

      final codec = await ui.instantiateImageCodec(
        photo.buffer.asUint8List(photo.offsetInBytes, photo.lengthInBytes),
      );
      final face = (await codec.getNextFrame()).image;
      codec.dispose();
      for (final count in [0, 2]) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawColor(const ui.Color(0xff888888), ui.BlendMode.src);
        for (var i = 0; i < count; i++) {
          canvas.drawImageRect(
            face,
            ui.Rect.fromLTWH(
              0,
              0,
              face.width.toDouble(),
              face.height.toDouble(),
            ),
            ui.Rect.fromLTWH(i * 320.0, 0, 320, 240),
            ui.Paint(),
          );
        }
        final picture = recorder.endRecording();
        final frame = await picture.toImage(640, 240);
        final encoded = (await frame.toByteData(
          format: ui.ImageByteFormat.png,
        ))!;
        expect(
          await EmotionService.guidance(
            encoded.buffer.asUint8List(
              encoded.offsetInBytes,
              encoded.lengthInBytes,
            ),
          ),
          count == 0
              ? FaceGuidanceStatus.noFace
              : FaceGuidanceStatus.multipleFaces,
        );
        frame.dispose();
        picture.dispose();
      }
      face.dispose();
    },
    skip: !const bool.fromEnvironment('TEST_NATIVE_ONNX'),
  );
}
