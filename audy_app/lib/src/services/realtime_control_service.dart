import 'dart:async';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

enum RemoteControlAction {
  leftEar,
  rightEar,
  nose,
  leftArm,
  rightArm,
  tummy,
  correctMimic,
  incorrectMimic,
  mimicHappy,
  mimicSad,
  mimicAngry,
  mimicScared,
}

extension RemoteControlActionWireName on RemoteControlAction {
  String get wireName => switch (this) {
    RemoteControlAction.leftEar => 'left_ear',
    RemoteControlAction.rightEar => 'right_ear',
    RemoteControlAction.nose => 'nose',
    RemoteControlAction.leftArm => 'left_arm',
    RemoteControlAction.rightArm => 'right_arm',
    RemoteControlAction.tummy => 'tummy',
    RemoteControlAction.mimicHappy => 'mimic_happy',
    RemoteControlAction.mimicSad => 'mimic_sad',
    RemoteControlAction.mimicAngry => 'mimic_angry',
    RemoteControlAction.mimicScared => 'mimic_scared',
    RemoteControlAction.correctMimic => 'correct_mimic',
    RemoteControlAction.incorrectMimic => 'incorrect_mimic',
  };

  String? get expression => switch (this) {
    RemoteControlAction.mimicHappy => 'Happy',
    RemoteControlAction.mimicSad => 'Sad',
    RemoteControlAction.mimicAngry => 'Angry',
    RemoteControlAction.mimicScared => 'Scared',
    _ => null,
  };

  static RemoteControlAction? fromWireName(String value) {
    for (final action in RemoteControlAction.values) {
      if (action.wireName == value) return action;
    }
    return null;
  }
}

class RealtimeControlEvent {
  const RealtimeControlEvent({
    required this.id,
    required this.action,
    required this.sentAt,
    this.confirm,
  });

  final String id;
  final RemoteControlAction action;
  final DateTime sentAt;
  final void Function()? confirm;

  Map<String, dynamic> toJson() => {
    'id': id,
    'action': action.wireName,
    'sent_at': sentAt.toUtc().toIso8601String(),
  };

  static RealtimeControlEvent? fromJson(Map<String, dynamic> json) {
    final body = json['payload'] is Map
        ? Map<String, dynamic>.from(json['payload'] as Map)
        : json;
    final id = body['id'];
    final actionName = body['action'];
    final sentAtValue = body['sent_at'];
    if (id is! String || actionName is! String || sentAtValue is! String) {
      return null;
    }

    final action = RemoteControlActionWireName.fromWireName(actionName);
    final sentAt = DateTime.tryParse(sentAtValue);
    if (action == null || sentAt == null) return null;

    return RealtimeControlEvent(id: id, action: action, sentAt: sentAt);
  }
}

String selectMimicEmotion({
  required String correctEmotion,
  required bool isCorrect,
  required List<String> availableEmotions,
  Random? random,
}) {
  if (isCorrect) return correctEmotion;

  final alternatives = availableEmotions
      .where((emotion) => emotion != correctEmotion)
      .toList(growable: false);
  if (alternatives.isEmpty) {
    throw ArgumentError('At least one incorrect emotion is required.');
  }

  return alternatives[(random ?? Random()).nextInt(alternatives.length)];
}

class RealtimeControlService {
  RealtimeControlService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  static final RealtimeControlService instance = RealtimeControlService();
  static const _alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const _timeout = Duration(seconds: 6);
  final _random = Random.secure();
  final SupabaseClient _client;
  final _events = StreamController<RealtimeControlEvent>.broadcast();
  final _seen = <String>{};
  RealtimeChannel? _receiver;
  RealtimeChannel? _sender;
  String? _pairedCode;
  Completer<bool>? _joined;
  final _pending = <String, Completer<void>>{};
  String? _code;
  String? _handle;
  String? _owner;
  StreamSubscription<AuthState>? _authChanges;

  Stream<RealtimeControlEvent> get events => _events.stream;
  String _token() => List.generate(
    16,
    (_) => _alphabet[_random.nextInt(_alphabet.length)],
  ).join();
  static String normalize(String text) => text.trim();
  static bool validCode(String code) => RegExp(r'^[0-9]{4}$').hasMatch(code);
  String _topic(String handle) => 'audy-controls-v3-$handle';

  Future<String> deviceCode() async {
    final owner = _client.auth.currentUser?.id;
    if (_owner != owner) await _clearReceiver();
    _owner = owner;
    final handle = _handle ??= _token();
    final code = await _client
        .rpc<String>('reserve_control_code', params: {'device_handle': handle})
        .timeout(_timeout);
    if (_handle != handle ||
        _client.auth.currentUser?.id != owner ||
        !validCode(code)) {
      throw StateError('Device code unavailable');
    }
    _code = code;
    if (_receiver != null) return code;
    _authChanges ??= _client.auth.onAuthStateChange.listen((state) {
      if (_owner != _client.auth.currentUser?.id) _clearReceiver();
    });
    final channel = _receiver = _client.channel(_topic(handle));
    channel
        .onBroadcast(
          event: 'control',
          callback: (payload) {
            if (_handle != handle || _owner != _client.auth.currentUser?.id)
              return;
            final event = RealtimeControlEvent.fromJson(payload);
            if (event == null || !_seen.add(event.id)) return;
            if (_seen.length > 256) _seen.remove(_seen.first);
            _events.add(
              RealtimeControlEvent(
                id: event.id,
                action: event.action,
                sentAt: event.sentAt,
                confirm: () {
                  if (_handle == handle) {
                    unawaited(
                      channel
                          .httpSend(
                            event: 'received',
                            payload: {'id': event.id},
                          )
                          .catchError((Object _) {}),
                    );
                  }
                },
              ),
            );
          },
        )
        .subscribe();
    return code;
  }

  Future<void> _clearReceiver() async {
    _code = null;
    _handle = null;
    _seen.clear();
    final channel = _receiver;
    _receiver = null;
    if (channel != null) await _client.removeChannel(channel);
  }

  Future<void> unpair() async {
    final channel = _sender;
    _sender = null;
    _pairedCode = null;
    _joined = null;
    if (channel != null) await _client.removeChannel(channel);
  }

  Future<RealtimeChannel> _connect(String code) async {
    if (_pairedCode != code || _sender == null) {
      await unpair();
      final handle = await _client
          .rpc<String?>('resolve_control_code', params: {'device_code': code})
          .timeout(_timeout);
      if (handle == null || handle == _handle)
        throw StateError('Device code unavailable');
      _pairedCode = code;
      final channel = _sender = _client.channel(_topic(handle));
      _joined = Completer<bool>();
      channel
          .onBroadcast(
            event: 'received',
            callback: (payload) {
              final body = payload['payload'] ?? payload;
              if (body is Map) _pending.remove(body['id'])?.complete();
            },
          )
          .subscribe((status, error) {
            if (channel != _sender) return;
            final ready = status == RealtimeSubscribeStatus.subscribed;
            if (_joined!.isCompleted) _joined = Completer<bool>();
            _joined!.complete(ready);
          });
    }
    if (!await _joined!.future.timeout(_timeout)) {
      throw StateError('Could not connect');
    }
    return _sender!;
  }

  Future<void> send(
    RemoteControlAction action, {
    required String target,
  }) async {
    final code = normalize(target);
    if (!validCode(code) || code == _code) {
      throw const FormatException('Invalid device code');
    }
    final channel = await _connect(code);
    final event = RealtimeControlEvent(
      id: _token(),
      action: action,
      sentAt: DateTime.now().toUtc(),
    );
    final received = _pending[event.id] = Completer<void>();
    try {
      await channel.httpSend(
        event: 'control',
        payload: event.toJson(),
        timeout: _timeout,
      );
      await received.future.timeout(_timeout);
    } finally {
      _pending.remove(event.id);
    }
  }

  Future<void> dispose() async {
    await _clearReceiver();
    await unpair();
    await _authChanges?.cancel();
    await _events.close();
  }
}
