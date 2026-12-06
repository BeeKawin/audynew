import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'emotion_service.dart';

class FaceGuidanceResult {
  const FaceGuidanceResult({required this.status, this.faceBox});

  final FaceGuidanceStatus status;
  final Rect? faceBox;
}

class FaceGuidanceService {
  FaceGuidanceService() {
    if (_isMobileSupported) {
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.fast,
          enableClassification: false,
          enableContours: false,
          enableLandmarks: false,
          minFaceSize: 0.12,
        ),
      );
    }
  }

  static const double _minimumFaceRatio = 0.18;
  static const double _centerToleranceRatio = 0.24;

  static const Map<DeviceOrientation, int> _deviceOrientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  FaceDetector? _faceDetector;

  bool get _isMobileSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  bool get isSupported => _isMobileSupported && _faceDetector != null;

  Future<FaceGuidanceResult> analyzeCameraImage({
    required CameraImage image,
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
  }) async {
    if (!isSupported) {
      return const FaceGuidanceResult(status: FaceGuidanceStatus.unsupported);
    }

    final inputImage = _inputImageFromCameraImage(
      image: image,
      camera: camera,
      deviceOrientation: deviceOrientation,
    );

    if (inputImage == null) {
      return const FaceGuidanceResult(status: FaceGuidanceStatus.unsupported);
    }

    try {
      final faces = await _faceDetector!.processImage(inputImage);
      final rotation = inputImage.metadata?.rotation;
      final sideways =
          Platform.isAndroid &&
          (rotation == InputImageRotation.rotation90deg ||
              rotation == InputImageRotation.rotation270deg);
      return _classifyFaces(
        faces,
        sideways
            ? Size(image.height.toDouble(), image.width.toDouble())
            : Size(image.width.toDouble(), image.height.toDouble()),
      );
    } catch (e) {
      debugPrint('FaceGuidanceService: camera face detection skipped - $e');
      return const FaceGuidanceResult(status: FaceGuidanceStatus.unsupported);
    }
  }

  InputImage? _inputImageFromCameraImage({
    required CameraImage image,
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
  }) {
    final rotation = _inputImageRotation(
      camera: camera,
      deviceOrientation: deviceOrientation,
    );
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;

    if (image.planes.length != 1) return null;

    final plane = image.planes.first;
    final metadata = InputImageMetadata(
      size: Size(image.width.toDouble(), image.height.toDouble()),
      rotation: rotation,
      format: format,
      bytesPerRow: plane.bytesPerRow,
    );

    return InputImage.fromBytes(
      bytes: Uint8List.fromList(plane.bytes),
      metadata: metadata,
    );
  }

  InputImageRotation? _inputImageRotation({
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
  }) {
    if (Platform.isIOS) {
      return InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    }

    final orientation = _deviceOrientations[deviceOrientation];
    if (orientation == null) return null;

    final rotationCompensation =
        camera.lensDirection == CameraLensDirection.front
        ? (camera.sensorOrientation + orientation) % 360
        : (camera.sensorOrientation - orientation + 360) % 360;

    return InputImageRotationValue.fromRawValue(rotationCompensation);
  }

  FaceGuidanceResult _classifyFaces(List<Face> faces, Size imageSize) {
    if (faces.isEmpty) {
      return const FaceGuidanceResult(status: FaceGuidanceStatus.noFace);
    }

    if (faces.length > 1) {
      return const FaceGuidanceResult(status: FaceGuidanceStatus.multipleFaces);
    }

    final faceBox = faces.single.boundingBox;
    final faceRatio = math.max(
      faceBox.width / imageSize.width,
      faceBox.height / imageSize.height,
    );

    if (faceRatio < _minimumFaceRatio) {
      return FaceGuidanceResult(
        status: FaceGuidanceStatus.tooFar,
        faceBox: faceBox,
      );
    }

    final imageCenter = Offset(imageSize.width / 2, imageSize.height / 2);
    final faceCenter = faceBox.center;
    final dx = (faceCenter.dx - imageCenter.dx).abs();
    final dy = (faceCenter.dy - imageCenter.dy).abs();

    if (dx > imageSize.width * _centerToleranceRatio ||
        dy > imageSize.height * _centerToleranceRatio) {
      return FaceGuidanceResult(
        status: FaceGuidanceStatus.notCentered,
        faceBox: faceBox,
      );
    }

    return FaceGuidanceResult(
      status: FaceGuidanceStatus.ready,
      faceBox: faceBox,
    );
  }

  Future<void> dispose() async {
    await _faceDetector?.close();
    _faceDetector = null;
  }
}
