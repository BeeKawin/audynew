import 'dart:async';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_sounds.dart';
import 'bluetooth_service.dart';
import 'sound_service.dart';

enum RemoteControlAction {
  greeting,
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
    RemoteControlAction.greeting => 'bear_greeting',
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

class _ControlPeer {
  RealtimeChannel? channel;
  Completer<bool> joined = Completer<bool>();
  final pending = <String, Completer<bool>>{};
}

class RealtimeControlService {
  RealtimeControlService({SupabaseClient? client, this.onGreeting})
    : _client = client ?? Supabase.instance.client;

  static final RealtimeControlService instance = RealtimeControlService(
    onGreeting: () async {
      if (!await AudyBluetoothService.instance.playGreeting()) return false;
      SoundService.instance.play(AppSounds.welcome);
      return true;
    },
  );
  final Future<bool> Function()? onGreeting;
  static const _alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const _timeout = Duration(seconds: 6);
  final _random = Random.secure();
  final SupabaseClient _client;
  final _events = StreamController<RealtimeControlEvent>.broadcast();
  final _seen = <String>{};
  RealtimeChannel? _receiver;
  final _peers = <String, _ControlPeer>{};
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
      if (_owner != _client.auth.currentUser?.id) {
        unawaited(_clearReceiver());
        unawaited(unpair());
      }
    });
    final channel = _receiver = _client.channel(_topic(handle));
    channel
        .onBroadcast(
          event: 'control',
          callback: (payload) async {
            if (_handle != handle || _owner != _client.auth.currentUser?.id) {
              return;
            }
            final event = RealtimeControlEvent.fromJson(payload);
            if (event == null || !_seen.add(event.id)) return;
            if (_seen.length > 256) _seen.remove(_seen.first);
            void acknowledge(bool accepted) {
              if (_handle == handle) {
                unawaited(
                  channel
                      .httpSend(
                        event: 'received',
                        payload: {'id': event.id, 'accepted': accepted},
                      )
                      .catchError((Object _) {}),
                );
              }
            }

            if (event.action == RemoteControlAction.greeting) {
              try {
                acknowledge(await onGreeting?.call() == true);
              } catch (_) {
                acknowledge(false);
              }
              return;
            }
            _events.add(
              RealtimeControlEvent(
                id: event.id,
                action: event.action,
                sentAt: event.sentAt,
                confirm: () => acknowledge(true),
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

  Future<void> unpair() => _keepPeers({});

  Future<void> _keepPeers(Set<String> codes) async {
    final removed = _peers.keys.where((code) => !codes.contains(code)).toList();
    await Future.wait(removed.map(_removePeer));
  }

  Future<void> _removePeer(String code) async {
    final peer = _peers.remove(code);
    if (peer == null) return;
    if (!peer.joined.isCompleted) peer.joined.complete(false);
    for (final receipt in peer.pending.values) {
      if (!receipt.isCompleted) receipt.complete(false);
    }
    final channel = peer.channel;
    if (channel != null) await _client.removeChannel(channel);
  }

  Future<_ControlPeer> _connect(String code) async {
    final existing = _peers[code];
    final peer = existing ?? _ControlPeer();
    if (existing == null) {
      _peers[code] = peer;
      try {
        final handle = await _client
            .rpc<String?>('resolve_control_code', params: {'device_code': code})
            .timeout(_timeout);
        if (handle == null || handle == _handle || _peers[code] != peer) {
          throw StateError('Device code unavailable');
        }
        final channel = peer.channel = _client.channel(_topic(handle));
        channel
            .onBroadcast(
              event: 'received',
              callback: (payload) {
                final body = payload['payload'] ?? payload;
                if (body is Map) {
                  peer.pending
                      .remove(body['id'])
                      ?.complete(body['accepted'] != false);
                }
              },
            )
            .subscribe((status, error) {
              if (_peers[code] != peer) return;
              final ready = status == RealtimeSubscribeStatus.subscribed;
              if (peer.joined.isCompleted) peer.joined = Completer<bool>();
              peer.joined.complete(ready);
            });
      } catch (_) {
        if (_peers[code] == peer) await _removePeer(code);
        rethrow;
      }
    }
    final ready = await peer.joined.future.timeout(
      _timeout,
      onTimeout: () => false,
    );
    if (!ready || _peers[code] != peer) {
      if (_peers[code] == peer) await _removePeer(code);
      throw StateError('Could not connect');
    }
    return peer;
  }

  Future<void> send(
    RemoteControlAction action, {
    required String target,
  }) async {
    final code = normalize(target);
    if (!validCode(code) || code == _code) {
      throw const FormatException('Invalid device code');
    }
    await _keepPeers({code});
    await _sendOn(await _connect(code), action);
  }

  /// Join the three receiver channels before sending so pairing delays don't
  /// stagger the greetings. Each device acknowledges its own bear's writes.
  Future<List<String>> greetThree(List<String> targets) async {
    final codes = targets.map(normalize).toSet();
    if (targets.length != 3 ||
        codes.length != 3 ||
        codes.contains(_code) ||
        !codes.every(validCode)) {
      throw const FormatException('Enter three distinct receiver codes');
    }
    await _keepPeers(codes);
    final peers = await Future.wait(
      codes.map((code) async {
        try {
          return (code, await _connect(code));
        } catch (_) {
          return (code, null);
        }
      }),
    );
    final results = await Future.wait(
      peers.map((entry) async {
        final (code, peer) = entry;
        try {
          if (peer == null || _peers[code] != peer) return code;
          await _sendOn(peer, RemoteControlAction.greeting);
          return null;
        } catch (_) {
          return code;
        }
      }),
    );
    return results.whereType<String>().toList();
  }

  Future<void> _sendOn(_ControlPeer peer, RemoteControlAction action) async {
    final event = RealtimeControlEvent(
      id: _token(),
      action: action,
      sentAt: DateTime.now().toUtc(),
    );
    final received = peer.pending[event.id] = Completer<bool>();
    try {
      await peer.channel!.httpSend(
        event: 'control',
        payload: event.toJson(),
        timeout: _timeout,
      );
      if (!await received.future.timeout(_timeout)) {
        throw StateError('Device did not accept the control');
      }
    } finally {
      peer.pending.remove(event.id);
    }
  }

  Future<void> dispose() async {
    await _clearReceiver();
    await unpair();
    await _authChanges?.cancel();
    await _events.close();
  }
}
