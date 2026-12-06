import 'package:audy_app/src/state/audy_controller.dart';
import 'package:flutter/services.dart';
import 'package:drift/native.dart';
import 'package:audy_app/src/data/database/database.dart';
import 'package:audy_app/src/data/repositories/storage_repository.dart';
import 'package:audy_app/src/data/repositories/emotion_session_repository.dart';
import 'package:audy_app/src/data/datasources/local_data_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'flutter_tts',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (_) async => 1,
      );
    }
    messenger.setMockStreamHandler(
      const EventChannel('xyz.luan/audioplayers.global/events'),
      MockStreamHandler.inline(onListen: (_, sink) {}),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugin.csdcorp.com/speech_to_text'),
          (_) async => true,
        );
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugin.csdcorp.com/speech_to_text'),
          null,
        );
  });

  test('completing an emotion round advances both games together', () {
    final controller = AudyController();
    addTearDown(controller.dispose);

    controller.completeEmotionRound(isMatch: true, confidence: 0.9);

    expect(controller.mimicCurrentRound, 2);
    expect(controller.classifyCurrentRound, 2);
    expect(controller.mimicScore, 1);
  });

  test('incorrect mimic still advances the combined emotion round', () {
    final controller = AudyController();
    addTearDown(controller.dispose);

    controller.completeEmotionRound(isMatch: false, confidence: 0.4);

    expect(controller.mimicCurrentRound, 2);
    expect(controller.classifyCurrentRound, 2);
    expect(controller.mimicScore, 0);
  });

  test(
    'one assigned game saves one session and one assignment step, including skipped camera',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final storage = StorageRepository(LocalDataSource(db));
      final controller = AudyController(storage: storage)
        ..startEmotionSession();
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });
      var credits = 0;
      final assignment = EmotionAssignmentLaunch(null, () => credits++);
      final start = DateTime.now();
      final before = controller.gamesPlayed;
      for (final outcome in ['match', 'uncertain', 'unavailable']) {
        await controller.submitClassifyAnswer(
          controller.currentClassifyQuestion.correctAnswer,
        );
        controller.completeEmotionRound(
          isMatch: outcome == 'match',
          confidence: 0.99,
          outcome: outcome,
        );
      }
      await Future.wait([
        controller.finishEmotionGame(start, assignment),
        controller.finishEmotionGame(start, assignment),
      ]);
      expect(credits, 1);
      expect(controller.gamesPlayed, before + 1);
      final session = (await storage.getGameSessions()).single;
      expect(session.gameType, 'emotion');
      expect(session.totalActions, 4);
      expect(session.correctActions, 4);
      expect(
        (await db.customSelect('SELECT * FROM emotion_plays').get()).length,
        1,
      );
    },
  );

  test('combined rounds stay synchronized until completion', () {
    final controller = AudyController();
    addTearDown(controller.dispose);

    for (var completedRound = 1; completedRound <= 3; completedRound += 1) {
      controller.completeEmotionRound(isMatch: true, confidence: 0.9);

      expect(controller.mimicCurrentRound, completedRound + 1);
      expect(controller.classifyCurrentRound, completedRound + 1);
    }

    expect(controller.isMimicGameComplete, isTrue);
    expect(controller.isClassifyGameComplete, isTrue);

    controller.completeEmotionRound(isMatch: true, confidence: 0.9);
    expect(controller.mimicCurrentRound, 4);
    expect(controller.classifyCurrentRound, 4);
  });
}
