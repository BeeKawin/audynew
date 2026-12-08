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

  /// All sounds that should be preloaded at app start
  static const List<String> allSounds = [
    welcome,
    correct,
    wrong,
    tap,
    cameraShutter,
    roundComplete,
    gameComplete,
    bearCongrats,
    bearTryAgain,
    points,
    tryAgain,
    instructionEmotionClassify,
    instructionEmotionMimic,
    instructionMiniPuzzlePattern,
    instructionMiniPuzzleOddOneOut,
    instructionMiniPuzzlePuzzle,
    instructionReadPronounce,
    flashcardInstruction,
    flashcardTransition,
    fruitCatchIntro,
    levelUp,
    soundtrack,
  ];
}
