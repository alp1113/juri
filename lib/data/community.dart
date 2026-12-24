import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Small community features use the same account lifetime as RemoteTakes.
class CommunityService extends ChangeNotifier {
  final SupabaseClient client;
  final String? accountId;
  bool active = true;
  List<Map<String, dynamic>> activity = [];
  bool moderator = false;
  bool loading = false;
  String? error;
  CommunityService(this.client) : accountId = client.auth.currentUser?.id;
  bool get current => active && client.auth.currentUser?.id == accountId;
  int get unread => activity.where((a) => a['read_at'] == null).length;
  void deactivate() {
    active = false;
    activity = [];
  }

  void _member() {
    if (!current || accountId == null) {
      throw StateError('Sign in to contribute');
    }
  }

  Future<void> refresh() async {
    if (!current || accountId == null || loading) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final rows = await client
          .from('activity')
          .select(
            '*, actor:profiles!activity_actor_id_fkey(username,supported_club_id)',
          )
          .order('created_at', ascending: false)
          .limit(100);
      if (!current) return;
      activity = rows;
      moderator = await client.rpc<bool>('is_moderator');
    } catch (_) {
      if (current) error = 'Bildirimler yüklenemedi. Yeniden dene.';
    }
    if (current) {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> markRead(String id) async {
    _member();
    final at = DateTime.now().toUtc().toIso8601String();
    await client
        .from('activity')
        .update({'read_at': at})
        .eq('id', id)
        .eq('recipient_id', accountId!);
    if (!current) return;
    activity = [
      for (final a in activity)
        if (a['id'] == id) {...a, 'read_at': at} else a,
    ];
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> matchReplies(String id) async {
    final rows = await client
        .from('match_replies')
        .select('*, profiles!match_replies_user_id_fkey(username)')
        .eq('match_review_id', id)
        .order('created_at')
        .order('id')
        .limit(200);
    return current ? rows : [];
  }

  Future<void> replyToMatch(String id, String body, String clubId) async {
    _member();
    await client.from('match_replies').insert({
      'match_review_id': id,
      'user_id': accountId,
      'supporter_club_id': clubId,
      'body': body.trim(),
    });
  }

  Future<void> report(String id, String kind, String reason) async {
    _member();
    final column = switch (kind) {
      'review' => 'review_id',
      'reply' => 'reply_id',
      'match' => 'match_review_id',
      'match_reply' => 'match_reply_id',
      _ => throw ArgumentError.value(kind),
    };
    try {
      await client.from('reports').insert({
        column: id,
        'reporter_id': accountId,
        'reason': reason,
      });
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> queue() async {
    _member();
    final result = await client.rpc<List<dynamic>>('moderation_queue');
    return current ? result.cast<Map<String, dynamic>>() : [];
  }

  Future<void> resolve(String id, String action) async {
    _member();
    await client.rpc(
      'resolve_report',
      params: {'p_report_id': id, 'p_action': action},
    );
  }

  Future<({Map<String, int> counts, String? mine})> poll(String matchId) async {
    final rows = await client.rpc<List<dynamic>>(
      'poll_results',
      params: {'p_match_id': matchId},
    );
    String? mine;
    if (accountId != null && current) {
      final row = await client
          .from('poll_votes')
          .select('player_id')
          .eq('match_id', matchId)
          .eq('user_id', accountId!)
          .maybeSingle();
      mine = row?['player_id'] as String?;
    }
    if (!current) throw StateError('Account changed');
    return (
      counts: {
        for (final r in rows) '${r['player_id']}': (r['votes'] as num).toInt(),
      },
      mine: mine,
    );
  }

  Future<void> vote(String matchId, String playerId) async {
    _member();
    await client.from('poll_votes').upsert({
      'match_id': matchId,
      'user_id': accountId,
      'player_id': playerId,
    }, onConflict: 'match_id,user_id');
  }
}
