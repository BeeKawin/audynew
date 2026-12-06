import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/web_stats_sync.dart';
import '../models/game_session_model.dart';
import '../models/progress_model.dart';
import 'storage_repository.dart';

/// Durable, account-scoped delivery. Only scores and labels enter this table.
class EmotionSessionRepository {
  EmotionSessionRepository(this.storage);
  final StorageRepository storage;

  Future<bool> save(
    GameSessionData session,
    String child,
    String? assignment,
    List<Map<String, dynamic>> rounds, {
    required ProgressData progress,
  }) async {
    final db = storage.local.db;
    final play = session.sessionStartedAt.toUtc().toIso8601String();
    final payload = jsonEncode({
      'stats': {
        'points': progress.learningPoints,
        'games': progress.gamesPlayed,
        'streak': progress.dayStreak,
      },
      'play_started': play,
      'play_ended': session.sessionEndedAt.toUtc().toIso8601String(),
      'assigned_task': assignment,
      'rounds': rounds,
      'earned_stars': session.starsEarned,
    });
    return db.transaction(() async {
      final existing = await db
          .customSelect(
            'SELECT 1 FROM emotion_plays WHERE child = ? AND play = ?',
            variables: [Variable(child), Variable(play)],
          )
          .getSingleOrNull();
      if (existing != null) return false;
      await storage.saveGameSession(session);
      await storage.saveProgress(progress);
      await db.customStatement(
        'INSERT INTO emotion_plays (child,play,payload) VALUES (?,?,?)',
        [child, play, payload],
      );
      return true;
    });
  }

  Future<void> sync(String child) async {
    final client = Supabase.instance.client;
    final db = storage.local.db;
    if (client.auth.currentUser?.id != child) return;
    final pending = await db
        .customSelect(
          'SELECT play,payload FROM emotion_plays WHERE child = ? AND synced = 0 ORDER BY play',
          variables: [Variable(child)],
        )
        .get();
    for (final row in pending) {
      if (client.auth.currentUser?.id != child) return;
      final payload =
          jsonDecode(row.read<String>('payload')) as Map<String, dynamic>;
      final stats = payload.remove('stats') as Map;
      await client
          .rpc(
            'complete_emotion_play',
            params: {...payload, 'expected_child': child},
          )
          .timeout(const Duration(seconds: 8));
      if (client.auth.currentUser?.id != child) return;
      await WebStatsSync(client)
          .save(
            child,
            learningPoints: stats['points'] as int,
            gamesPlayed: stats['games'] as int,
            dayStreak: stats['streak'] as int,
          )
          .timeout(const Duration(seconds: 8));
      await db.customStatement(
        'UPDATE emotion_plays SET synced=1 WHERE child=? AND play=?',
        [child, row.read<String>('play')],
      );
    }
  }
}

class EmotionAssignmentLaunch {
  const EmotionAssignmentLaunch(this.id, this.completed);
  final String? id;
  final void Function() completed;
}
