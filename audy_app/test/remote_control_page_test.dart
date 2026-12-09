import 'dart:async';

import 'package:audy_app/src/core/app_strings.dart';
import 'package:audy_app/src/features/remote_control/remote_control_page.dart';
import 'package:audy_app/src/services/realtime_control_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'one tap sends to three distinct codes and identifies a missing confirmation',
    (tester) async {
      List<String>? targets;
      final pending = Completer<List<String>>();
      await tester.pumpWidget(
        MaterialApp(
          home: RemoteControlPage(
            playTap: () {},
            sendControl: (_) async {},
            translate: (key, params) =>
                AppStrings.format(AppStrings.get(key, 'en'), params ?? {}),
            greetThree: (codes) {
              targets = codes;
              return pending.future;
            },
          ),
        ),
      );
      final heading = find.text('Three-bear greeting');
      await tester.ensureVisible(heading);
      await tester.tap(heading);
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      for (final (index, code) in ['0012', '0012', '3456'].indexed) {
        await tester.ensureVisible(fields.at(index));
        await tester.enterText(fields.at(index), code);
      }
      await tester.pump();
      final greet = find.widgetWithText(FilledButton, 'Greet all three');
      expect(tester.widget<FilledButton>(greet).onPressed, isNull);
      await tester.enterText(fields.at(1), '2345');
      await tester.pump();
      await tester.ensureVisible(greet);
      await tester.tap(greet);
      await tester.pump();
      expect(targets, ['0012', '2345', '3456']);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      pending.complete(['2345']);
      await tester.pumpAndSettle();
      expect(find.textContaining('No confirmation from 2345'), findsOneWidget);
    },
  );
  for (final language in ['en', 'th']) {
    testWidgets('fits a narrow phone with large $language text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final actions = <RemoteControlAction>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: RemoteControlPage(
            sendControl: (action) async => actions.add(action),
            playTap: () {},
            translate: (key, params) =>
                AppStrings.format(AppStrings.get(key, language), params ?? {}),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final lastControl = find.text(
        AppStrings.get('control_incorrect_mimic', language),
      );
      await tester.ensureVisible(lastControl);
      await tester.pumpAndSettle();
      final button = find.ancestor(
        of: lastControl,
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(lastControl);
      await tester.pumpAndSettle();
      expect(actions, [RemoteControlAction.incorrectMimic]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('prevents duplicate sends while a request is pending', (
    tester,
  ) async {
    final pending = Completer<void>();
    final actions = <RemoteControlAction>[];
    await tester.pumpWidget(
      MaterialApp(
        home: RemoteControlPage(
          sendControl: (action) {
            actions.add(action);
            return pending.future;
          },
          playTap: () {},
          translate: (key, _) => key,
        ),
      ),
    );
    await tester.tap(find.text('control_left_ear'));
    await tester.pump();
    await tester.tap(find.text('control_right_ear'));
    expect(actions, [RemoteControlAction.leftEar]);
    expect(find.text('control_sending'), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('control_sent'), findsOneWidget);
  });

  testWidgets('shows a friendly failure and allows retry', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: RemoteControlPage(
          sendControl: (_) async {
            if (++attempts == 1) throw Exception('internal network details');
          },
          playTap: () {},
          translate: (key, _) => key,
        ),
      ),
    );
    await tester.tap(find.text('control_left_ear'));
    await tester.pumpAndSettle();
    expect(find.text('control_send_failed'), findsOneWidget);
    expect(find.textContaining('internal network details'), findsNothing);
    await tester.tap(find.text('control_left_ear'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('control_sent'), findsOneWidget);
  });

  testWidgets('can leave the page while a send completes', (tester) async {
    final pending = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: RemoteControlPage(
          sendControl: (_) => pending.future,
          playTap: () {},
          translate: (key, _) => key,
        ),
      ),
    );
    await tester.tap(find.text('control_left_ear'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    pending.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows eleven controls and confirms a sent action', (
    tester,
  ) async {
    final sentActions = <RemoteControlAction>[];
    const labels = <String, String>{
      'back': 'Back',
      'control_page_title': 'App Controls',
      'control_page_instruction': 'Tap a button.',
      'control_robot_section': 'Robot controls',
      'control_mimic_section': 'Mimic emotion',
      'control_left_ear': 'Left Ear',
      'control_right_ear': 'Right Ear',
      'control_nose': 'Nose',
      'control_left_arm': 'Left Arm',
      'control_right_arm': 'Right Arm',
      'control_tummy': 'Tummy',
      'control_correct_mimic': 'Correct Mimic Emotion',
      'control_incorrect_mimic': 'Incorrect Mimic Emotion',
      'control_ready': 'Ready to send a control.',
      'control_sending': 'Sending…',
      'control_sent': 'Sent: {action}',
      'control_send_failed': 'Could not send.',
    };

    await tester.pumpWidget(
      MaterialApp(
        home: RemoteControlPage(
          sendControl: (action) async => sentActions.add(action),
          playTap: () {},
          translate: (key, params) {
            var value = labels[key] ?? key;
            params?.forEach((name, replacement) {
              value = value.replaceAll('{$name}', replacement);
            });
            return value;
          },
        ),
      ),
    );

    expect(find.text('Left Ear'), findsOneWidget);
    expect(find.text('Right Ear'), findsOneWidget);
    expect(find.text('Nose'), findsOneWidget);
    expect(find.text('Left Arm'), findsOneWidget);
    expect(find.text('Right Arm'), findsOneWidget);
    expect(find.text('Tummy'), findsOneWidget);
    expect(find.text('Correct Mimic Emotion'), findsNothing);
    for (final action in [
      RemoteControlAction.mimicHappy,
      RemoteControlAction.mimicSad,
      RemoteControlAction.mimicAngry,
      RemoteControlAction.mimicScared,
    ]) {
      final button = find.text(action.expression!.toLowerCase());
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(sentActions.last, action);
    }
    sentActions.clear();
    await tester.ensureVisible(find.text('Left Ear'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect Mimic Emotion'), findsOneWidget);

    await tester.tap(find.text('Left Ear'));
    await tester.pumpAndSettle();

    expect(sentActions, [RemoteControlAction.leftEar]);
    expect(find.text('Sent: Left Ear'), findsOneWidget);
  });
}
