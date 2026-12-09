import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';

import 'package:audy_app/src/services/bluetooth_service.dart';
import 'package:audy_app/src/services/interactive_input_service.dart';
import 'package:audy_app/src/services/realtime_control_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('pairing codes use exactly four digits and preserve leading zeros', () {
    for (final code in ['0000', '0042', '9999']) {
      expect(RealtimeControlService.validCode(code), isTrue);
    }
    for (final code in ['123', '12345', '12-A', 'ABCD', '12 3']) {
      expect(RealtimeControlService.validCode(code), isFalse);
    }
  });

  group('RealtimeControlEvent', () {
    test('round-trips every action', () {
      for (final action in RemoteControlAction.values) {
        final original = RealtimeControlEvent(
          id: 'event-${action.wireName}',
          action: action,
          sentAt: DateTime.utc(2026, 7, 22, 10, 30),
        );

        final decoded = RealtimeControlEvent.fromJson(original.toJson());

        expect(decoded, isNotNull);
        expect(decoded!.id, original.id);
        expect(decoded.action, action);
        expect(decoded.sentAt, original.sentAt);
      }
    });

    test('rejects malformed events', () {
      expect(RealtimeControlEvent.fromJson({'action': 'nose'}), isNull);
      expect(
        RealtimeControlEvent.fromJson({
          'id': 'event',
          'action': 'unknown',
          'sent_at': '2026-07-22T10:30:00Z',
        }),
        isNull,
      );
    });

    test('accepts the broadcast payload envelope', () {
      final event = RealtimeControlEvent.fromJson({
        'payload': {
          'id': 'remote-event',
          'action': 'tummy',
          'sent_at': '2026-07-22T10:30:00Z',
        },
      });
      expect(event?.action, RemoteControlAction.tummy);
    });
  });

  test(
    'paired clients exchange a command and screen receipt; another device stays idle',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final topics = <WebSocket, Set<String>>{};
      final sockets = <WebSocket>[];
      final receiversJoined = Completer<void>();
      var arrivals = 0;
      final handles = <String, String>{};
      server.listen((request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          final socket = await WebSocketTransformer.upgrade(request);
          sockets.add(socket);
          final subscriptions = topics[socket] = {};
          socket.listen((raw) {
            final message = jsonDecode(raw as String) as Map;
            if (message['event'] == 'phx_join') {
              subscriptions.add(message['topic'] as String);
              arrivals++;
            } else if (message['event'] == 'phx_leave') {
              subscriptions.remove(message['topic']);
              return; // The client closes the socket immediately after leaving.
            }
            if (socket.readyState != WebSocket.open) return;
            socket.add(
              jsonEncode({
                ...message,
                'event': 'phx_reply',
                'payload': {'status': 'ok', 'response': {}},
              }),
            );
            if (arrivals >= 2 && !receiversJoined.isCompleted) {
              receiversJoined.complete();
            }
          }, onDone: () => topics.remove(socket));
          return;
        }
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        if (request.uri.path.contains('/rpc/')) {
          final String? value;
          if (request.uri.path.endsWith('/reserve_control_code')) {
            final handle = body['device_handle'] as String;
            value = handles.putIfAbsent(
              handle,
              () => (42 + handles.length).toString().padLeft(4, '0'),
            );
          } else {
            value = handles.entries
                .where((e) => e.value == body['device_code'])
                .firstOrNull
                ?.key;
          }
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(value));
          await request.response.close();
          return;
        }
        for (final m in body['messages'] as List) {
          final topic = 'realtime:${m['topic']}';
          for (final peer in topics.entries.where(
            (p) => p.value.contains(topic),
          )) {
            final frame = jsonEncode({
              'topic': topic,
              'event': 'broadcast',
              'ref': null,
              'payload': {
                'type': 'broadcast',
                'event': m['event'],
                'payload': m['payload'],
              },
            });
            peer.key.add(frame);
            if (m['event'] == 'control') {
              peer.key.add(frame); // Duplicate delivery.
            }
          }
        }
        request.response.statusCode = 202;
        await request.response.close();
      });
      final clients = List.generate(
        4,
        (_) => SupabaseClient('http://127.0.0.1:${server.port}', 'test-key'),
      );
      final greetings = List.filled(4, 0);
      var offlineBear = -1;
      final services = [
        for (final (index, client) in clients.indexed)
          RealtimeControlService(
            client: client,
            onGreeting: () async {
              greetings[index]++;
              return index != offlineBear;
            },
          ),
      ];
      addTearDown(() async {
        for (final service in services) {
          await service.dispose();
        }
        for (final client in clients) {
          await client.dispose();
        }
        for (final socket in sockets) {
          await socket.close();
        }
        await server.close(force: true);
      });
      final target = await services[1].deviceCode();
      expect(target, '0042');
      expect(await services[1].deviceCode(), target);
      final secondCode = await services[2].deviceCode();
      final thirdCode = await services[3].deviceCode();
      expect(secondCode, isNot(target));
      final handled = <RemoteControlAction>[];
      final others = <RealtimeControlEvent>[];
      services[1].events.listen((event) {
        handled.add(event.action);
        if (event.action != RemoteControlAction.nose) event.confirm?.call();
      });
      services[2].events.listen(others.add);
      await receiversJoined.future.timeout(const Duration(seconds: 4));
      for (final action in [
        RemoteControlAction.mimicHappy,
        RemoteControlAction.mimicSad,
        RemoteControlAction.mimicAngry,
        RemoteControlAction.mimicScared,
        RemoteControlAction.incorrectMimic,
      ]) {
        await services.first.send(action, target: target);
        expect(handled.last, action);
      }
      expect(handled, hasLength(5));
      expect(others, isEmpty);
      final codes = [target, secondCode, thirdCode];
      expect(await services.first.greetThree(codes), isEmpty);
      expect(greetings, [0, 1, 1, 1]);
      await expectLater(
        services.first.greetThree([target, target, thirdCode]),
        throwsFormatException,
      );
      await expectLater(services[1].greetThree(codes), throwsFormatException);
      offlineBear = 2;
      expect(await services.first.greetThree(codes), [secondCode]);
      expect(greetings, [0, 2, 2, 2]);
      expect(handled, hasLength(5));
      expect(others, isEmpty);
      await expectLater(
        services.first.send(RemoteControlAction.nose, target: target),
        throwsA(isA<TimeoutException>()),
      );
      await expectLater(
        services[1].send(RemoteControlAction.nose, target: target),
        throwsFormatException,
      );
    },
  );

  test('keeps BLE and remote inputs after rapid screen changes', () async {
    final bluetooth = StreamController<AudyBleMessage>.broadcast();
    final realtime = StreamController<RealtimeControlEvent>.broadcast();
    addTearDown(bluetooth.close);
    addTearDown(realtime.close);
    final service = InteractiveInputService(
      bluetoothMessages: bluetooth.stream,
      realtimeEvents: realtime.stream,
    );
    final first = service.incomingMessages.listen((_) {});
    unawaited(first.cancel());
    final received = <AudyBleMessage>[];
    final second = service.incomingMessages.listen(received.add);
    addTearDown(second.cancel);
    await Future<void>.delayed(Duration.zero);

    bluetooth.add(
      AudyBleMessage(channel: 'ears', value: 1, receivedAt: DateTime.utc(2026)),
    );
    realtime.add(
      RealtimeControlEvent(
        id: 'remote',
        action: RemoteControlAction.rightArm,
        sentAt: DateTime.utc(2026),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(received.map((message) => message.channel), ['ears', 'force']);
    expect(received.map((message) => message.value), [1, 2]);
    await second.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(bluetooth.hasListener, isFalse);
    expect(realtime.hasListener, isFalse);
  });

  test('maps remote controls to existing game input channels', () {
    final expected = <RemoteControlAction, (String, int)>{
      RemoteControlAction.leftEar: ('ears', 1),
      RemoteControlAction.rightEar: ('ears', 2),
      RemoteControlAction.nose: ('nose', 1),
      RemoteControlAction.leftArm: ('force', 1),
      RemoteControlAction.rightArm: ('force', 2),
      RemoteControlAction.tummy: ('tummy', 1),
    };

    for (final entry in expected.entries) {
      final message = InteractiveInputService.messageFor(
        RealtimeControlEvent(
          id: 'event',
          action: entry.key,
          sentAt: DateTime.utc(2026, 7, 22),
        ),
      );

      expect(message, isNotNull);
      expect(message!.channel, entry.value.$1);
      expect(message.value, entry.value.$2);
    }
  });

  test('does not convert mimic controls into hardware input', () {
    for (final action in [
      RemoteControlAction.correctMimic,
      RemoteControlAction.incorrectMimic,
    ]) {
      final message = InteractiveInputService.messageFor(
        RealtimeControlEvent(
          id: 'event',
          action: action,
          sentAt: DateTime.utc(2026, 7, 22),
        ),
      );

      expect(message, isNull);
    }
  });

  group('selectMimicEmotion', () {
    const emotions = ['Happy', 'Sad', 'Angry', 'Calm'];

    test('returns the target for a correct mimic', () {
      expect(
        selectMimicEmotion(
          correctEmotion: 'Happy',
          isCorrect: true,
          availableEmotions: emotions,
        ),
        'Happy',
      );
    });

    test('never returns the target for an incorrect mimic', () {
      final random = Random(42);

      for (var index = 0; index < 100; index++) {
        expect(
          selectMimicEmotion(
            correctEmotion: 'Happy',
            isCorrect: false,
            availableEmotions: emotions,
            random: random,
          ),
          isNot('Happy'),
        );
      }
    });
  });
}
