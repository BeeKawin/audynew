import 'package:flutter/material.dart';

import '../../core/audy_theme.dart';
import '../../core/audy_ui.dart';
import '../../core/emotion_character_widget.dart';
import '../../services/bluetooth_service.dart';
import '../../services/sound_service.dart';
import '../../state/audy_controller.dart';

class MimicResultScreen extends StatefulWidget {
  const MimicResultScreen({
    super.key,
    required this.capturedImage,
    required this.expectedEmotion,
    required this.detectedEmotion,
    required this.confidence,
  }) : manualMatch = null;
  const MimicResultScreen.manual({
    super.key,
    required this.expectedEmotion,
    required String? selectedEmotion,
    required bool isMatch,
  }) : manualMatch = isMatch,
       detectedEmotion = selectedEmotion,
       capturedImage = null,
       confidence = null;

  final bool? manualMatch;
  final ImageProvider? capturedImage;
  final String expectedEmotion;
  final String? detectedEmotion;
  final double? confidence;

  @override
  State<MimicResultScreen> createState() => _MimicResultScreenState();
}

class _MimicResultScreenState extends State<MimicResultScreen> {
  bool _isContinuing = false;

  bool get isMatch {
    return widget.manualMatch ??
        (widget.detectedEmotion?.toLowerCase() ==
            widget.expectedEmotion.toLowerCase());
  }

  @override
  void initState() {
    super.initState();
    // Play correct/wrong sound based on result
    if (isMatch) {
      SoundService.instance.playCorrect();
    } else if (widget.manualMatch == false || widget.detectedEmotion != null) {
      SoundService.instance.playWrong();
    }
  }

  Future<void> _handleContinue() async {
    if (_isContinuing) return;

    setState(() => _isContinuing = true);

    final controller = AudyScope.of(context);
    final generation = controller.studentAccountGeneration;
    final navigator = Navigator.of(context);
    final isFinalRound =
        controller.mimicCurrentRound >= controller.mimicTotalRounds;

    if (isMatch) {
      // Add points silently (no celebration here, shown at complete screen)
      await controller.addPoints(5);
    }
    if (!mounted || controller.studentAccountGeneration != generation) return;

    if (isFinalRound || isMatch) {
      await _sendRoundBleSignal(isFinalRound: isFinalRound);
    }
    if (!mounted || controller.studentAccountGeneration != generation) return;
    controller.completeEmotionRound(
      isMatch: isMatch,
      confidence: widget.confidence,
      manualExpression: widget.manualMatch == true
          ? widget.detectedEmotion
          : null,
      outcome: widget.manualMatch != null
          ? (isMatch ? 'manual_match' : 'manual_different')
          : widget.detectedEmotion == null
          ? 'uncertain'
          : isMatch
          ? 'match'
          : 'different',
    );
    navigator.pop(true);
  }

  Future<void> _sendRoundBleSignal({required bool isFinalRound}) async {
    try {
      final bluetooth = AudyBluetoothService.instance;
      if (isFinalRound) {
        await bluetooth.setArms(4);
        await bluetooth.pulseEmotion(2);
        await bluetooth.setLed(11);
      } else {
        await bluetooth.pulseEmotion(1);
      }
    } catch (e) {
      debugPrint('MimicResultScreen: BLE round signal skipped - $e');
    }
  }

  void _handleContinueTap() {
    SoundService.instance.playTap();
    _handleContinue();
  }

  @override
  Widget build(BuildContext context) {
    final tr = AudyScope.of(context).tr;
    return PopScope(
      canPop: !_isContinuing,
      child: AudyResponsivePage(
        scrollable: false,
        builder: (context, adaptive) {
          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          InkWell(
                            onTap: _isContinuing
                                ? null
                                : () {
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
                      if (widget.capturedImage != null)
                        Container(
                          width: 200,
                          height: 200,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              AudySpacing.radiusXLarge,
                            ),
                            boxShadow: AudyShadows.cardShadow,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              AudySpacing.radiusXLarge,
                            ),
                            child: Image(
                              image: widget.capturedImage!,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      const SizedBox(height: AudySpacing.sectionGap),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AudySpacing.cardPadding,
                          vertical: AudySpacing.elementGap,
                        ),
                        decoration: BoxDecoration(
                          color: AudyColors.backgroundCard,
                          borderRadius: BorderRadius.circular(
                            AudySpacing.radiusLarge,
                          ),
                          boxShadow: [AudyShadows.soft],
                        ),
                        child: Column(
                          children: [
                            _EmotionRow(
                              label: tr('emotion_target'),
                              emotion: widget.expectedEmotion,
                            ),
                            if (widget.manualMatch == false)
                              Text(tr('emotion_manual_different'))
                            else ...[
                              const SizedBox(height: AudySpacing.elementGap),
                              _EmotionRow(
                                label: tr(
                                  widget.manualMatch == null
                                      ? 'emotion_reading'
                                      : 'emotion_manual_reading',
                                ),
                                emotion: widget.detectedEmotion ?? 'uncertain',
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AudySpacing.sectionGap),
                      _FeedbackSection(
                        isMatch: isMatch,
                        expectedEmotion: widget.manualMatch == true
                            ? widget.detectedEmotion!
                            : widget.expectedEmotion,
                        uncertain:
                            widget.manualMatch == null &&
                            widget.detectedEmotion == null,
                      ),
                    ],
                  ),
                ),
              ),
              if (!isMatch)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _isContinuing
                      ? null
                      : () => Navigator.pop(context, false),
                  child: Text(tr('try_again')),
                ),
              const SizedBox(height: AudySpacing.elementGap),
              SizedBox(
                width: double.infinity,
                height: AudySpacing.buttonHeight + 12,
                child: ElevatedButton(
                  onPressed: _isContinuing ? null : _handleContinueTap,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isMatch
                        ? AudyColors.mintGreen
                        : AudyColors.skyBlue,
                    foregroundColor: AudyColors.textOnColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AudySpacing.radiusXLarge,
                      ),
                    ),
                    elevation: 4,
                  ),
                  child: Text(tr('continue'), style: AudyTypography.buttonText),
                ),
              ),
              const SizedBox(height: AudySpacing.sectionGap),
            ],
          );
        },
      ),
    );
  }
}

class _EmotionRow extends StatelessWidget {
  const _EmotionRow({required this.label, required this.emotion});

  final String label;
  final String emotion;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        EmotionCharacterWidget(emotion: emotion, size: 56),
        const SizedBox(width: AudySpacing.elementGap),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AudyTypography.bodySmall.copyWith(
                color: AudyColors.textLight,
              ),
            ),
            Text(
              AudyScope.of(context).tr(emotion.toLowerCase()),
              style: AudyTypography.headingSmall,
            ),
          ],
        ),
      ],
    );
  }
}

class _FeedbackSection extends StatelessWidget {
  const _FeedbackSection({
    required this.isMatch,
    required this.uncertain,
    required this.expectedEmotion,
  });

  final bool isMatch;
  final bool uncertain;
  final String expectedEmotion;

  @override
  Widget build(BuildContext context) {
    if (isMatch) {
      return Column(
        children: [
          Icon(
            Icons.celebration_rounded,
            size: 64,
            color: AudyColors.mintGreen,
          ),
          const SizedBox(height: AudySpacing.smallGap),
          Text(
            AudyScope.of(context).tr('wonderful'),
            style: AudyTypography.displayMedium.copyWith(
              color: AudyColors.mintGreen,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            AudyScope.of(context).tr(
              'emotion_match',
              params: {
                'emotion': AudyScope.of(
                  context,
                ).tr(expectedEmotion.toLowerCase()),
              },
            ),
            style: AudyTypography.bodyLarge,
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    return Column(
      children: [
        Icon(
          Icons.sentiment_satisfied_alt_rounded,
          size: 64,
          color: AudyColors.warning,
        ),
        const SizedBox(height: AudySpacing.smallGap),
        Text(
          AudyScope.of(
            context,
          ).tr(uncertain ? 'emotion_unsure' : 'emotion_good_try'),
          style: AudyTypography.displayMedium.copyWith(
            color: AudyColors.warning,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          AudyScope.of(context).tr('emotion_next'),
          style: AudyTypography.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
