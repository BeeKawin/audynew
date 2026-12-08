import 'package:audy_app/src/core/app_sounds.dart';
import 'package:audy_app/src/services/sound_service.dart';
import 'package:audy_app/src/state/audy_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/audy_test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeAudyTestEnvironment);

  test(
    'each bundled English recording has a playable Thai counterpart',
    () async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      final englishRecordings = assets.where(
        (path) => path.startsWith('assets/sounds/EN_') && path.endsWith('.wav'),
      );
      expect(englishRecordings, isNotEmpty);
      expect(
        AppSounds.englishVoiceClips.values,
        unorderedEquals(englishRecordings),
      );

      for (final pair in AppSounds.englishVoiceClips.entries) {
        expect(assets, contains(pair.key));
        expect(AppSounds.allSounds, containsAll([pair.key, pair.value]));
      }
    },
  );

  test(
    'voice cues follow the saved language and both language controls',
    () async {
      SharedPreferences.setMockInitialValues({'app.language': 'th'});
      final controller = AudyController();
      addTearDown(controller.dispose);
      final sounds = SoundService.instance;
      const cue = AppSounds.instructionEmotionClassify;

      await controller.init();
      expect(sounds.resolveAssetPath(cue), cue);

      controller.setLanguage('en');
      expect(
        sounds.resolveAssetPath(cue),
        'assets/sounds/EN_emotion_classify.wav',
      );
      expect(sounds.resolveAssetPath(AppSounds.welcome), AppSounds.welcome);
      expect(sounds.resolveAssetPath(AppSounds.tap), AppSounds.tap);

      await controller.saveAppSettings(
        controller.appSettings.copyWith(language: 'th'),
      );
      expect(sounds.resolveAssetPath(cue), cue);
    },
  );
}
