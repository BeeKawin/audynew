/// Sound effect constants for AUDY app
/// All sound files should be placed in assets/sounds/
class AppSounds {
  const AppSounds._();

  static const String welcome = 'assets/sounds/Welcome.mp3';

  // Game feedback sounds
  static const String correct = 'assets/sounds/correct.mp3';
  static const String wrong = 'assets/sounds/wrong.mp3';
  static const String tap = 'assets/sounds/tap.mp3';
  static const String soundtrack = 'assets/sounds/soundtrack.mp3';

  // Camera sounds
  static const String cameraShutter = 'assets/sounds/camera_shutter.mp3';

  // Progress sounds
  static const String roundComplete = 'assets/sounds/round_complete.mp3';
  static const String gameComplete = 'assets/sounds/game_complete.mp3';
  static const String points = 'assets/sounds/points.mp3';
  static const String bearCongrats = 'assets/sounds/bear_congrats.mp3';
  static const String bearTryAgain = 'assets/sounds/bear_tryagain.mp3';

  // Reading/pronunciation sounds
  static const String tryAgain = 'assets/sounds/try_again.mp3';

  // Game instruction sounds
  static const String instructionEmotionClassify =
      'assets/sounds/instruction_emotion_classify.mp3';
  static const String instructionEmotionMimic =
      'assets/sounds/instruction_emotion_mimic.mp3';
  static const String instructionMiniPuzzlePattern =
      'assets/sounds/instruction_minipuzzle_pattern.mp3';
  static const String instructionMiniPuzzleOddOneOut =
      'assets/sounds/instruction_minipuzzle_odd_one_out.mp3';
  static const String instructionMiniPuzzlePuzzle =
      'assets/sounds/instruction_minipuzzle_puzzle.mp3';
  static const String instructionReadPronounce =
      'assets/sounds/instruction_read_pronounce.mp3';
  static const String flashcardInstruction =
      'assets/sounds/flashcard_instruction.mp3';
  static const String flashcardTransition =
      'assets/sounds/flashcard_transition.mp3';
  static const String fruitCatchIntro = 'assets/sounds/fruitcatch_intro.mp3';

  static const String levelUp = 'assets/sounds/level_up.mp3';

  // Meltdown screen sound uses audioplayers.AssetSource, which is relative
  // to the assets directory rather than Flutter's full asset key.
  static const String relaxingMusic = 'sounds/relaxing.mp3';

  static const Map<String, String> englishVoiceClips = {
    bearCongrats: 'assets/sounds/EN_bear_congrats.wav',
    bearTryAgain: 'assets/sounds/EN_bear_tryagain.wav',
    instructionEmotionClassify: 'assets/sounds/EN_emotion_classify.wav',
    instructionMiniPuzzlePattern:
        'assets/sounds/EN_instruction_minipuzzle_pattern.wav',
    instructionMiniPuzzleOddOneOut:
        'assets/sounds/EN_minipuzzle_odd_one_out.wav',
    instructionMiniPuzzlePuzzle:
        'assets/sounds/EN_instruction_minipuzzle_puzzle.wav',
    flashcardInstruction: 'assets/sounds/EN_flashcard_instruction.wav',
    fruitCatchIntro: 'assets/sounds/EN_fruitcatch_intro.wav',
    'assets/sounds/socialchat_intro.mp3':
        'assets/sounds/EN_socialchat_intro.wav',
    'assets/sounds/emotion_transition.mp3':
        'assets/sounds/EN_emotion_transition.wav',
    'assets/sounds/awesome.mp3': 'assets/sounds/EN_awesome.wav',
    'assets/sounds/great.mp3': 'assets/sounds/EN_great.wav',
    'assets/sounds/super.mp3': 'assets/sounds/EN_super.wav',
  };

  /// Native playback requires each source to be loaded before the first cue.
  static final List<String> allSounds = [
    welcome,
    correct,
    wrong,
    tap,
    cameraShutter,
    roundComplete,
    gameComplete,
    points,
    tryAgain,
    instructionEmotionMimic,
    instructionReadPronounce,
    flashcardTransition,
    levelUp,
    soundtrack,
    ...englishVoiceClips.keys,
    ...englishVoiceClips.values,
  ];
}
