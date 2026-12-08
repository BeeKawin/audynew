import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/audy_theme.dart';
import '../../core/audy_ui.dart';
import '../../core/emotion_character_widget.dart';
import '../../services/bluetooth_service.dart';
import '../../services/emotion_service.dart';
import '../../services/face_guidance_service.dart';
import '../../services/interactive_input_service.dart';
import '../../services/realtime_control_service.dart';
import '../../services/sound_service.dart';
import '../../state/audy_controller.dart';
import '../../widgets/robot_panel_layout.dart';
import '../../widgets/student_game_entry.dart';
import '../../widgets/virtual_robot_panel.dart';
import 'mimic_result_screen.dart';

class SelfieCaptureScreen extends StatefulWidget {
  const SelfieCaptureScreen({
    super.key,
    required this.targetEmotion,
    this.controlEvents,
  });

  final String targetEmotion;
  final Stream<RealtimeControlEvent>? controlEvents;

  @override
  State<SelfieCaptureScreen> createState() => _SelfieCaptureScreenState();
}

class _SelfieCaptureScreenState extends State<SelfieCaptureScreen> {
  static const Duration _faceAnalysisInterval = Duration(milliseconds: 600);

  final FaceGuidanceService _faceGuidance = FaceGuidanceService();

  CameraController? _cameraController;
  CameraDescription? _selectedCamera;
  StreamSubscription<AudyBleMessage>? _bleInputSub;
  FaceGuidanceResult _faceGuidanceResult = const FaceGuidanceResult(
    status: FaceGuidanceStatus.unsupported,
  );
  DateTime _lastFaceAnalysis = DateTime.fromMillisecondsSinceEpoch(0);
  StreamSubscription<RealtimeControlEvent>? _mimicControls;
  int _captureGeneration = 0;
  bool _manualResultOpen = false;
  bool _isCameraReady = false;
  bool _isAnalyzingFrame = false;
  bool _isProcessing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _bleInputSub = InteractiveInputService.instance.incomingMessages.listen(
      _handleBleInput,
    );
    _mimicControls =
        (widget.controlEvents ?? RealtimeControlService.instance.events).listen(
          _handleMimic,
        );
    _initCamera();
  }

  Future<void> _handleMimic(RealtimeControlEvent event) async {
    if (!_current || _manualResultOpen) return;
    final action = event.action;
    final approved = action.expression;
    if (approved == null &&
        action != RemoteControlAction.incorrectMimic &&
        action != RemoteControlAction.correctMimic) {
      return;
    }
    final isMatch = action != RemoteControlAction.incorrectMimic;
    _captureGeneration++;
    _manualResultOpen = true;
    _requestedPhoto = false;
    _readySince = null;
    setState(() => _isProcessing = true);
    try {
      await _stopFaceGuidanceStream();
      if (!mounted || !_current) return;
      final selected = approved ?? (isMatch ? widget.targetEmotion : null);
      final page = StudentGameGuard.capture(
        context,
        MimicResultScreen.manual(
          expectedEmotion: widget.targetEmotion,
          selectedEmotion: selected,
          isMatch: isMatch,
        ),
      );
      final result = Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => page),
      );
      event.confirm?.call();
      if (await result == true && mounted && _current) {
        Navigator.pop(context, true);
      }
    } finally {
      _manualResultOpen = false;
      if (_current) {
        setState(() => _isProcessing = false);
        if (_errorMessage == null) await _startFaceGuidanceStream();
      }
    }
  }

  void _handleBleInput(AudyBleMessage message) {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (message.channel != 'tummy' || message.value != 1) return;
    if (_isProcessing || !_isCameraReady) return;

    unawaited(_takePhoto());
  }

  void _triggerVirtualInput(String channel, int value) {
    _handleBleInput(
      AudyBleMessage(
        channel: channel,
        value: value,
        receivedAt: DateTime.now(),
      ),
    );
  }

  Timer? _webFrames;
  DateTime? _readySince;
  bool _manualCapture = false;
  bool _opening = false;
  bool _requestedPhoto = false;
  bool get _current => mounted && ModalRoute.of(context)?.isCurrent == true;
  String _tr(String key) => AudyScope.of(context).tr(key);

  Future<void> _initCamera() async {
    if (_opening) return;
    _opening = true;
    try {
      final previous = _cameraController;
      _cameraController = null;
      if (previous != null) await previous.dispose();
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        throw CameraException('CameraMissing', '');
      }
      _selectedCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        _selectedCamera!,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: _cameraImageFormatGroup(),
      );
      _cameraController = controller;
      await controller.initialize();
      if (!mounted) return;
      try {
        await controller.setFlashMode(FlashMode.off);
      } on CameraException {
        /* No torch. */
      }
      if (!mounted) return;
      setState(() {
        _isCameraReady = true;
        _errorMessage = null;
      });
      await _startFaceGuidanceStream();
    } catch (error) {
      if (mounted) {
        setState(() {
          _isCameraReady = false;
          final code = error is CameraException ? error.code.toLowerCase() : '';
          _errorMessage = _tr(
            code.contains('denied') || code.contains('restrict')
                ? 'emotion_camera_permission'
                : 'emotion_camera_missing',
          );
        });
      }
    } finally {
      _opening = false;
    }
  }

  Future<Uint8List> _readPhoto() async {
    final photo = await _cameraController!.takePicture();
    try {
      return await photo.readAsBytes();
    } finally {
      await EmotionService.discardCapture(photo.path);
    }
  }

  Future<void> _takePhoto([Uint8List? frame]) async {
    if (!_current || !_isCameraReady || _isProcessing) return;
    if (_isAnalyzingFrame && frame == null) {
      _requestedPhoto = true;
      return;
    }
    final generation = _captureGeneration;
    _requestedPhoto = false;
    SoundService.instance.playCameraShutter();
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    _readySince = null;
    await _stopFaceGuidanceStream();
    try {
      if (!mounted || generation != _captureGeneration || !_current) return;
      final bytes = frame ?? await _readPhoto();
      final result = await EmotionService.detectEmotion(
        bytes,
      ).timeout(const Duration(seconds: 35));
      if (!mounted || generation != _captureGeneration || !_current) return;
      final photo = MemoryImage(bytes);
      final page = StudentGameGuard.capture(
        context,
        MimicResultScreen(
          capturedImage: photo,
          expectedEmotion: widget.targetEmotion,
          detectedEmotion: result.detectedEmotion,
          confidence: result.confidenceScore,
        ),
      );
      bool? completed;
      try {
        completed = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => page),
        );
      } finally {
        await photo.evict();
      }
      if (!mounted || generation != _captureGeneration || !_current) return;
      if (completed == true) {
        Navigator.pop(context, true);
        return;
      }
    } on CameraException catch (_) {
      if (generation == _captureGeneration && _current) {
        setState(() {
          _isCameraReady = false;
          _errorMessage = _tr('emotion_camera_missing');
        });
      }
    } on FaceFrameException catch (error) {
      if (generation == _captureGeneration && _current) {
        setState(
          () => _faceGuidanceResult = FaceGuidanceResult(status: error.status),
        );
      }
    } catch (_) {
      if (generation == _captureGeneration && _current) {
        setState(() => _errorMessage = _tr('emotion_analysis_error'));
      }
    } finally {
      if (generation == _captureGeneration && _current) {
        setState(() => _isProcessing = false);
        if (_errorMessage == null) await _startFaceGuidanceStream();
      }
    }
  }

  void _skipCamera() {
    if (!_current || _isProcessing) return;
    AudyScope.of(context).completeEmotionRound(
      isMatch: false,
      confidence: 0,
      outcome: 'unavailable',
    );
    Navigator.pop(context, true);
  }

  ImageFormatGroup? _cameraImageFormatGroup() {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return ImageFormatGroup.nv21;
    if (Platform.isIOS) return ImageFormatGroup.bgra8888;
    return null;
  }

  Future<void> _startFaceGuidanceStream() async {
    final controller = _cameraController;
    if (controller == null || !_isCameraReady || _isProcessing || !_current) {
      return;
    }
    _readySince = null;
    if (kIsWeb) {
      _webFrames?.cancel();
      _webFrames = Timer.periodic(
        _faceAnalysisInterval,
        (_) => _analyzeWebFrame(),
      );
    } else if (_faceGuidance.isSupported) {
      try {
        if (!controller.value.isStreamingImages) {
          await controller.startImageStream(_handleCameraImage);
        }
      } catch (_) {
        if (mounted) setState(() => _manualCapture = true);
      }
    } else {
      setState(() => _manualCapture = true);
    }
  }

  Future<void> _stopFaceGuidanceStream() async {
    _webFrames?.cancel();
    _webFrames = null;
    final controller = _cameraController;
    if (controller != null && controller.value.isStreamingImages) {
      try {
        await controller.stopImageStream();
      } on CameraException {
        /* Already stopped. */
      }
    }
  }

  Future<void> _analyzeWebFrame() async {
    if (!_current || _isAnalyzingFrame || _isProcessing) return;
    final generation = _captureGeneration;
    _isAnalyzingFrame = true;
    try {
      final bytes = await _readPhoto();
      final status = await EmotionService.guidance(bytes);
      if (generation != _captureGeneration) return;
      if (_acceptGuidance(status) || _requestedPhoto) await _takePhoto(bytes);
    } catch (_) {
      if (generation != _captureGeneration) return;
      _webFrames?.cancel();
      if (_current) {
        setState(() {
          _manualCapture = true;
          _errorMessage = _tr('emotion_analysis_error');
        });
      }
    } finally {
      _isAnalyzingFrame = false;
    }
  }

  bool _acceptGuidance(FaceGuidanceStatus status) {
    if (!_current || _isProcessing) return false;
    setState(() {
      _faceGuidanceResult = FaceGuidanceResult(status: status);
      _manualCapture = status == FaceGuidanceStatus.unsupported;
    });
    if (status != FaceGuidanceStatus.ready) {
      _readySince = null;
      return false;
    }
    final now = DateTime.now();
    _readySince ??= now;
    return now.difference(_readySince!) >= const Duration(seconds: 1);
  }

  Future<void> _handleCameraImage(CameraImage image) async {
    if (!_current || _isProcessing || _isAnalyzingFrame) return;
    final now = DateTime.now();
    if (now.difference(_lastFaceAnalysis) < _faceAnalysisInterval) return;
    _lastFaceAnalysis = now;
    _isAnalyzingFrame = true;
    final generation = _captureGeneration;
    bool capture = false;
    try {
      final result = await _faceGuidance.analyzeCameraImage(
        image: image,
        camera: _selectedCamera!,
        deviceOrientation: _cameraController!.value.deviceOrientation,
      );
      if (generation != _captureGeneration) return;
      capture = _acceptGuidance(result.status);
    } finally {
      _isAnalyzingFrame = false;
    }
    if (capture || _requestedPhoto) await _takePhoto();
  }

  @override
  void dispose() {
    _webFrames?.cancel();
    _bleInputSub?.cancel();
    _mimicControls?.cancel();
    unawaited(_faceGuidance.dispose());
    unawaited(_cameraController?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AudyResponsivePage(
      scrollable: false,
      builder: (context, adaptive) {
        return ValueListenableBuilder<bool>(
          valueListenable: AudyBluetoothService.instance.connectionNotifier,
          builder: (context, isConnected, _) {
            return RobotPanelLayout(
              adaptive: adaptive,
              showPanel: !isConnected,
              panelBuilder: (isHorizontal) => VirtualRobotPanel(
                adaptive: adaptive,
                isHorizontal: isHorizontal,
                onTummyTap: () => _triggerVirtualInput('tummy', 1),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      InkWell(
                        onTap: () {
                          SoundService.instance.playTap();
                          Navigator.pop(context);
                        },
                        borderRadius: BorderRadius.circular(
                          AudySpacing.radiusMedium,
                        ),
                        child: SizedBox(
                          width: AudySpacing.touchTargetMin,
                          height: AudySpacing.touchTargetMin,
                          child: const Icon(
                            Icons.arrow_back_rounded,
                            size: AudySpacing.iconMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AudySpacing.elementGap),
                  Text(
                    AudyScope.of(context).tr(
                      'emotion_mimic_target',
                      params: {
                        'emotion': _tr(widget.targetEmotion.toLowerCase()),
                      },
                    ),
                    style: AudyTypography.headingMedium,
                  ),
                  const SizedBox(height: AudySpacing.smallGap),
                  EmotionCharacterWidget(
                    emotion: widget.targetEmotion,
                    size: 120,
                  ),
                  const SizedBox(height: AudySpacing.sectionGap),
                  if ((kIsWeb || _manualCapture) && _errorMessage == null)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: _isCameraReady && !_isProcessing
                          ? _takePhoto
                          : null,
                      icon: const Icon(Icons.camera_alt_rounded),
                      label: Text(
                        _tr(
                          _isProcessing
                              ? 'emotion_analyzing'
                              : 'emotion_take_photo',
                        ),
                      ),
                    ),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: AudyColors.backgroundSoft,
                        borderRadius: BorderRadius.circular(
                          AudySpacing.radiusXLarge,
                        ),
                        boxShadow: AudyShadows.cardShadow,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AudySpacing.radiusXLarge,
                        ),
                        child: _buildCameraView(),
                      ),
                    ),
                  ),
                  const SizedBox(height: AudySpacing.smallGap),
                  _buildGuidanceMessage(),
                  const SizedBox(height: AudySpacing.sectionGap),
                  if (_errorMessage != null)
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: AudyTypography.bodyMedium.copyWith(
                        color: AudyColors.error,
                      ),
                    ),
                  if (_errorMessage != null)
                    Wrap(
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: _isProcessing
                              ? null
                              : () async {
                                  if (!_isCameraReady) {
                                    await _initCamera();
                                    return;
                                  }
                                  await _takePhoto();
                                },
                          child: Text(_tr('try_again')),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: _skipCamera,
                          child: Text(_tr('emotion_skip')),
                        ),
                      ],
                    ),
                  if (_errorMessage == null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: AudySpacing.elementGap,
                        horizontal: AudySpacing.cardPadding,
                      ),
                      decoration: BoxDecoration(
                        color: _isProcessing
                            ? AudyColors.skyBlue.withValues(alpha: 0.2)
                            : AudyColors.backgroundSoft,
                        borderRadius: BorderRadius.circular(
                          AudySpacing.radiusXLarge,
                        ),
                        border: Border.all(
                          color: _isProcessing
                              ? AudyColors.skyBlue
                              : AudyColors.borderLight,
                          width: 2,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_isProcessing) ...[
                            const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  AudyColors.skyBlue,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              _tr('emotion_analyzing'),
                              style: AudyTypography.bodyLarge.copyWith(
                                color: AudyColors.skyBlue,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ] else ...[
                            const Icon(
                              Icons.face_retouching_natural_rounded,
                              size: 28,
                              color: AudyColors.mintGreen,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              _tr(
                                _manualCapture
                                    ? 'emotion_take_photo'
                                    : 'emotion_auto',
                              ),
                              style: AudyTypography.bodyLarge.copyWith(
                                color: AudyColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AudySpacing.sectionGap),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCameraView() {
    if (_errorMessage != null && !_isCameraReady) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.camera_alt_rounded,
              size: 80,
              color: AudyColors.textLight,
            ),
            SizedBox(height: 16),
            Text(
              _tr('emotion_camera_missing'),
              style: TextStyle(fontSize: 18, color: AudyColors.textLight),
            ),
          ],
        ),
      );
    }

    if (_isCameraReady && _cameraController != null) {
      return CameraPreview(_cameraController!);
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              valueColor: AlwaysStoppedAnimation<Color>(AudyColors.skyBlue),
            ),
          ),
          SizedBox(height: 16),
          Text(
            _tr('emotion_camera_start'),
            style: TextStyle(fontSize: 18, color: AudyColors.textLight),
          ),
        ],
      ),
    );
  }

  Widget _buildGuidanceMessage() {
    final message = _messageForStatus(_faceGuidanceResult.status);

    if (_errorMessage != null || message == null) {
      return const SizedBox(height: 36);
    }

    final isReady = _faceGuidanceResult.status == FaceGuidanceStatus.ready;
    final color = isReady ? AudyColors.mintGreen : AudyColors.warning;

    return SizedBox(
      height: 36,
      child: Center(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Row(
            key: ValueKey<String>(message),
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.face_rounded, size: 24, color: color),
              const SizedBox(width: 8),
              Text(
                message,
                style: AudyTypography.bodyMedium.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _messageForStatus(FaceGuidanceStatus status) {
    switch (status) {
      case FaceGuidanceStatus.unsupported:
        return null;
      case FaceGuidanceStatus.noFace:
        return _tr('emotion_no_face');
      case FaceGuidanceStatus.tooFar:
        return _tr('emotion_closer');
      case FaceGuidanceStatus.notCentered:
        return _tr('emotion_center');
      case FaceGuidanceStatus.multipleFaces:
        return _tr('emotion_one');
      case FaceGuidanceStatus.ready:
        return _tr('emotion_ready');
    }
  }
}
