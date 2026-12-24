import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'feed_models.dart';
import 'local_state.dart';
import 'match_models.dart';
import 'staff_models.dart';
import 'repository.dart';

/// Everyone else's takes, and this device's copy of its own on the server.
///
/// The app stays offline-first: a rating is written to the phone immediately
/// and pushed afterwards, so a supporter can judge a match on the metro and
/// the take lands when there is signal. Nothing here is on the path between
/// tapping save and seeing the score.
class RemoteTakes extends ChangeNotifier {
  final SupabaseClient client;
  final FootballRepository football;
  RemoteTakes({required this.client, required this.football})
    : accountId = client.auth.currentUser?.id;
  final String? accountId;
  bool _active = true;
  bool get isCurrent => _active && client.auth.currentUser?.id == accountId;
  String? get _me => isCurrent ? accountId : null;
  void deactivate() {
    _active = false;
    clear();
  }

  /// Keyset pagination avoids both server row caps and offset shifts while
  /// new reviews arrive. An incomplete read never replaces cached aggregates.
  Future<List<Map<String, dynamic>>> _allRows(
    String table,
    String columns, {
    String? userId,
  }) async {
    final result = <Map<String, dynamic>>[];
    String? after;
    while (true) {
      if (!isCurrent) throw StateError('Account changed');
      var query = client.from(table).select(columns);
      if (userId != null) query = query.eq('user_id', userId);
      if (after != null) query = query.gt('id', after);
      // Ascending is required: a descending page plus `id > last` repeats
      // the same rows and never finishes.
      final page = await query.order('id', ascending: true).limit(500);
      if (!isCurrent) throw StateError('Account changed');
      if (page.isEmpty) return result;
      final next = '${page.last['id']}';
      if (after == next) {
        throw StateError('Pagination cursor did not advance');
      }
      result.addAll(page);
      after = next;
      if (page.length < 500) return result;
    }
  }

  List<Take> _takes = const [];
  List<MatchRating> matchTakes = const [];
  Map<String, int> _votes = <String, int>{};
  Map<String, int> _replyVotes = <String, int>{};
  final Map<String, List<Reply>> _threads = {};
  final Set<String> _published = {};
  final Set<String> _failed = {};
  bool _loading = false;
  bool _everLoaded = false;
  String? _failureKey;
  @visibleForTesting
  Object? lastFailure;

  /// Takes written by other supporters. The reader's own come from local
  /// state, which is authoritative for them and always current.
  List<Take> get takes => _takes;
  bool get loading => _loading;
  bool get everLoaded => _everLoaded;
  String? get failureKey => _failureKey;

  /// True once this appearance has been accepted by the server. Own cards
  /// still render from the phone copy; this is only the published caption.
  bool isPublished(String appearanceId) => _published.contains(appearanceId);

  /// True when the last push of this appearance was refused. That is the
  /// only case a signed-in take still wears the local-only caption.
  bool publishFailed(String appearanceId) => _failed.contains(appearanceId);

  /// Ratings of any kind that are on this phone and nowhere else.
  int get failedCount => _failed.length;

  void markPublishFailed(String appearanceId) {
    _failed.add(appearanceId);
    _published.remove(appearanceId);
    notifyListeners();
  }

  // One query serves two jobs: the written takes the feed shows, and every
  // rating behind the community scores. They are the same rows — a take is
  // just a rating with a reason — so fetching them twice would be silly.
  static const _columns =
      'id, user_id, appearance_id, match_id, player_id, club_id, '
      'supporter_club_id, genel_puan, attributes, body, like_count, '
      'dislike_count, reply_count, '
      'created_at, edited_at, profiles!reviews_author_profile_fkey ( username )';

  static const _replyColumns =
      'id, review_id, parent_id, user_id, supporter_club_id, body, depth, '
      'like_count, dislike_count, created_at, edited_at, '
      'profiles!replies_author_profile_fkey ( username )';

  /// Everything under an account is on the server; a phone is only ever a
  /// cache of it. Without this the app could push a rating up and never get it
  /// back, so a reader signing in on a second browser — or on the home-screen
  /// app, which iOS gives storage of its own — saw an empty profile and
  /// concluded the ratings were gone.
  static const _mineColumns =
      'id, appearance_id, supporter_club_id, genel_puan, attributes, body, '
      'created_at, edited_at';

  /// A supporter's fixture verdict, as the server stores it.
  static const _matchColumns =
      'id, user_id, match_id, supporter_club_id, score, body, '
      'created_at, edited_at, '
      'profiles!match_reviews_author_profile_fkey ( username )';

  static const _coachColumns =
      'id, user_id, assignment_id, match_id, coach_id, club_id, '
      'supporter_club_id, genel_puan, attributes, body, '
      'created_at, edited_at, '
      'profiles!coach_reviews_author_profile_fkey ( username )';

  static const _presidentColumns =
      'id, user_id, term_id, president_id, club_id, '
      'supporter_club_id, genel_puan, attributes, body, '
      'created_at, edited_at, '
      'profiles!president_reviews_author_profile_fkey ( username )';

  static MatchRating _ratingOf(
    Map<String, dynamic> row, {
    String? asUserId,
    String? currentUserId,
  }) => MatchRating(
    id: '${row['id']}',
    userId: asUserId ?? '${row['user_id']}',
    matchId: '${row['match_id']}',
    score: (row['score'] as num).toDouble(),
    note: row['body'] as String?,
    supporterClubId: '${row['supporter_club_id']}',
    createdAt: DateTime.parse(row['created_at'] as String),
    editedAt: row['edited_at'] == null
        ? null
        : DateTime.parse(row['edited_at'] as String),
    authorName: row['profiles'] is Map
        ? (row['profiles'] as Map)['username'] as String?
        : null,
    mine: currentUserId != null && '${row['user_id']}' == currentUserId,
  );

  Future<List<MatchReview>> fetchMine() async {
    final me = _me;
    if (me == null) return const [];
    final rows = await _allRows('reviews', _mineColumns, userId: me);
    final reviews = [
      for (final row in rows)
        MatchReview(
          id: '${row['id']}',
          // Local state means "mine" by definition, and two screens decide
          // whose review they are showing by comparing against this.
          userId: localUserId,
          appearanceId: '${row['appearance_id']}',
          genelPuan: (row['genel_puan'] as num).toDouble(),
          attributes: attributesOf(row['attributes']),
          juriNotu: row['body'] as String?,
          supporterClubId: '${row['supporter_club_id']}',
          createdAt: DateTime.parse(row['created_at'] as String),
          editedAt: row['edited_at'] == null
              ? null
              : DateTime.parse(row['edited_at'] as String),
        ),
    ];
    // These rows already live on the account, so the caption can clear as
    // soon as local state imports them — without waiting for the later
    // publish sweep or the community refresh.
    for (final review in reviews) {
      _remember('reviews', review.appearanceId, _reviewContent(review));
      final body = review.juriNotu?.trim();
      if (body != null && body.isNotEmpty) {
        _published.add(review.appearanceId);
        _failed.remove(review.appearanceId);
      }
    }
    notifyListeners();
    return reviews;
  }

  /// The reader's own fixture verdicts, restored from the account. Same
  /// reasoning as [fetchMine]: a phone is a cache of the server, never the
  /// other way round.
  Future<List<MatchRating>> fetchMyMatchRatings() async {
    final me = _me;
    if (me == null) return const [];
    final rows = await _allRows('match_reviews', _matchColumns, userId: me);
    final mine = [
      for (final row in rows) _ratingOf(row, asUserId: localUserId),
    ];
    for (final r in mine) {
      _remember('match_reviews', r.matchId, _content(r.score, r.note));
    }
    return mine;
  }

  /// A community row, with its real author id: the aggregator counts distinct
  /// supporters, and a unique (user_id, appearance_id) on the server means one
  /// verdict per person per performance.
  static MatchReview _reviewOf(Map<String, dynamic> row) => MatchReview(
    id: '${row['id']}',
    userId: '${row['user_id']}',
    appearanceId: '${row['appearance_id']}',
    genelPuan: (row['genel_puan'] as num).toDouble(),
    attributes: attributesOf(row['attributes']),
    juriNotu: row['body'] as String?,
    supporterClubId: '${row['supporter_club_id']}',
    createdAt: DateTime.parse(row['created_at'] as String),
    editedAt: row['edited_at'] == null
        ? null
        : DateTime.parse(row['edited_at'] as String),
  );

  /// Community rows as the server last sent them. Keeping them is what lets a
  /// save or a reply reload one row instead of downloading the league again.
  List<Map<String, dynamic>> _reviewRows = const [];
  List<Map<String, dynamic>> _matchRows = const [];
  List<Map<String, dynamic>> _coachRows = const [];
  List<Map<String, dynamic>> _presidentRows = const [];
  Future<void>? _refreshing;

  /// The complete community read. Runs at sign-in and on pull-to-refresh;
  /// callers that arrive while one is running share it.
  Future<void> refresh() =>
      _refreshing ??= _refreshAll().whenComplete(() => _refreshing = null);

  Future<void> _refreshAll() async {
    if (!isCurrent) return;
    _loading = true;
    notifyListeners();
    final me = _me;
    try {
      if (me != null) {
        final voteRows = await client
            .from('take_votes')
            .select('review_id, value')
            .eq('user_id', me);
        _votes = {
          for (final r in voteRows)
            '${r['review_id']}': (r['value'] as num).toInt(),
        };
      }
      _reviewRows = await _allRows('reviews', _columns);
      _adoptReviews();

      // Each in a try of its own, deliberately. These tables arrive in later
      // migrations than the takes do, and a deployment that has not run them
      // yet must lose that board only — not every take on the feed with it.
      try {
        _matchRows = await _allRows('match_reviews', _matchColumns);
        _adoptMatches();
      } catch (_) {}
      try {
        _coachRows = await _allRows('coach_reviews', _coachColumns);
        _adoptCoaches();
      } catch (_) {}
      try {
        _presidentRows = await _allRows('president_reviews', _presidentColumns);
        _adoptPresidents();
      } catch (_) {}
      if (!isCurrent) return;
      _failureKey = null;
      _everLoaded = true;
    } catch (e) {
      lastFailure = e;
      // A feed that cannot reach the server keeps the takes it already has
      // and says so, rather than emptying itself.
      if (isCurrent) _failureKey = 'feedOffline';
    }
    _loading = false;
    notifyListeners();
  }

  /// Every rating counts toward the community score, including the reader's
  /// own and including the ones nobody wrote a reason for.
  void _adoptReviews() {
    football.adoptCommunityReviews([
      for (final row in _reviewRows) _reviewOf(row),
    ]);
    _rebuildTakes();
    // Own rows are dropped from [_takes] so they are not shown twice, but
    // they still prove the push landed.
    final me = _me;
    if (me == null) return;
    for (final row in _reviewRows) {
      if ('${row['user_id']}' != me) continue;
      final id = '${row['appearance_id']}';
      final body = row['body'] as String?;
      body != null && body.trim().isNotEmpty
          ? _published.add(id)
          : _published.remove(id);
    }
  }

  /// Only rows with something written, and only other people's: the reader's
  /// own takes come from local state, which is always current.
  void _rebuildTakes() {
    final me = _me;
    _takes = [
      for (final row in _reviewRows)
        if (row['user_id'] != me && row['body'] != null)
          Take.fromRow(row, currentUserId: me, myVotes: _votes),
    ];
  }

  void _adoptMatches() {
    final ratings = [
      for (final row in _matchRows) _ratingOf(row, currentUserId: _me),
    ];
    football.adoptCommunityMatchRatings(ratings);
    matchTakes = ratings
        .where((r) => r.note?.trim().isNotEmpty == true)
        .toList();
  }

  void _adoptCoaches() => football.adoptCommunityCoachReviews([
    for (final row in _coachRows) _coachReviewOf(row),
  ]);

  void _adoptPresidents() => football.adoptCommunityPresidentReviews([
    for (final row in _presidentRows) _presidentReviewOf(row),
  ]);

  /// Re-reads the rows matching [where] and splices them into [held].
  /// Null when there is nothing to splice into yet, or the account moved on.
  Future<List<Map<String, dynamic>>?> _splice(
    String table,
    String columns,
    Map<String, Object> where,
    List<Map<String, dynamic>> Function() held,
  ) async {
    // A full read already in flight may predate this write; let it land first
    // so it cannot overwrite the newer row.
    await _refreshing;
    if (!_everLoaded) await refresh();
    final fresh = await client.from(table).select(columns).match(where);
    if (!isCurrent) return null;
    final ids = {for (final r in fresh) '${r['id']}'};
    return [
      for (final r in held())
        if (!ids.contains('${r['id']}')) r,
      ...fresh,
    ];
  }

  Future<void> _reloadReview(Map<String, Object> where) async {
    final rows = await _splice('reviews', _columns, where, () => _reviewRows);
    if (rows == null) return;
    _reviewRows = rows;
    _adoptReviews();
    notifyListeners();
  }

  /// Brings the reader's own just-saved rating back into the community scores.
  Future<void> reloadMyReview(String appearanceId) async {
    if (_me case final me?) {
      await _reloadReview({'user_id': me, 'appearance_id': appearanceId});
    }
  }

  Future<void> reloadMyMatchRating(String matchId) async {
    final me = _me;
    if (me == null) return;
    final rows = await _splice('match_reviews', _matchColumns, {
      'user_id': me,
      'match_id': matchId,
    }, () => _matchRows);
    if (rows == null) return;
    _matchRows = rows;
    _adoptMatches();
    notifyListeners();
  }

  Future<void> reloadMyCoachReview(String assignmentId) async {
    final me = _me;
    if (me == null) return;
    final rows = await _splice('coach_reviews', _coachColumns, {
      'user_id': me,
      'assignment_id': assignmentId,
    }, () => _coachRows);
    if (rows == null) return;
    _coachRows = rows;
    _adoptCoaches();
    notifyListeners();
  }

  Future<void> reloadMyPresidentReview(String termId) async {
    final me = _me;
    if (me == null) return;
    final rows = await _splice('president_reviews', _presidentColumns, {
      'user_id': me,
      'term_id': termId,
    }, () => _presidentRows);
    if (rows == null) return;
    _presidentRows = rows;
    _adoptPresidents();
    notifyListeners();
  }

  /// What the server is known to hold for each of the reader's own ratings,
  /// so the sign-in sweep sends only what actually differs. Re-sending an
  /// unchanged rating stamps it as edited and bumps it up everybody's feed.
  final Map<String, String> _onServer = {};

  static Map<String, Object?> _content(
    double score,
    String? body, [
    Map<String, double>? attributes,
  ]) {
    final text = body?.trim() ?? '';
    return {
      attributes == null ? 'score' : 'genel_puan': score,
      'attributes': ?attributes,
      'body': text.isEmpty ? null : text,
    };
  }

  static String _signature(Map<String, Object?> content) {
    final attributes = content['attributes'] as Map<String, double>?;
    return jsonEncode([
      content['genel_puan'] ?? content['score'],
      if (attributes != null)
        for (final key in attributes.keys.toList()..sort())
          [key, attributes[key]],
      content['body'],
    ]);
  }

  void _remember(String table, String id, Map<String, Object?> content) =>
      _onServer['$table/$id'] = _signature(content);

  bool _alreadyThere(String table, String id, Map<String, Object?> content) =>
      _onServer['$table/$id'] == _signature(content);

  /// Writes one of the reader's ratings: edit in place, insert if absent.
  ///
  /// The edit sends only the columns a rating may change. An upsert would run
  /// the insert policy too, which demands today's club badge — so a supporter
  /// who had changed clubs could never edit a rating given under the old one.
  Future<void> _write({
    required String table,
    required String key,
    required String id,
    required Map<String, Object?> content,
    required Map<String, Object?> identity,
  }) async {
    final me = _me;
    if (me == null) return;
    try {
      final edited = await client
          .from(table)
          .update(content)
          .eq('user_id', me)
          .eq(key, id)
          .select('id');
      if (edited.isEmpty) {
        await client.from(table).upsert({
          'user_id': me,
          key: id,
          ...identity,
          ...content,
        }, onConflict: 'user_id,$key');
      }
    } catch (_) {
      if (isCurrent) markPublishFailed(id);
      rethrow;
    }
    if (!isCurrent) return;
    _failed.remove(id);
    _remember(table, id, content);
    notifyListeners();
  }

  static Map<String, Object?> _reviewContent(MatchReview r) =>
      _content(r.genelPuan, r.juriNotu, r.attributes);

  /// Mirrors one locally saved review onto the server.
  Future<void> publish(MatchReview review) async {
    final appearance = football.appearance(review.appearanceId);
    if (_me == null || appearance == null) return;
    final content = _reviewContent(review);
    await _write(
      table: 'reviews',
      key: 'appearance_id',
      id: review.appearanceId,
      content: content,
      identity: {
        'match_id': appearance.matchId,
        'player_id': appearance.playerId,
        'club_id': appearance.clubId,
        'supporter_club_id': review.supporterClubId,
      },
    );
    if (!isCurrent) return;
    content['body'] == null
        ? _published.remove(review.appearanceId)
        : _published.add(review.appearanceId);
    notifyListeners();
  }

  /// Mirrors one locally saved fixture verdict onto the server.
  Future<void> publishMatchRating(MatchRating rating) async {
    if (football.match(rating.matchId) == null) return;
    await _write(
      table: 'match_reviews',
      key: 'match_id',
      id: rating.matchId,
      content: _content(rating.score, rating.note),
      identity: {'supporter_club_id': rating.supporterClubId},
    );
  }

  /// Sends whatever the server does not already hold. One refused rating must
  /// not strand the rest; it is marked failed and the reader can retry.
  Future<void> _sweep<T>(
    Iterable<T> items,
    String table,
    String Function(T) idOf,
    Map<String, Object?> Function(T) contentOf,
    Future<void> Function(T) send,
  ) async {
    for (final item in items) {
      if (!isCurrent) return;
      if (_alreadyThere(table, idOf(item), contentOf(item))) {
        _failed.remove(idOf(item));
        continue;
      }
      try {
        await send(item);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> publishAllMatchRatings(Iterable<MatchRating> ratings) => _sweep(
    ratings,
    'match_reviews',
    (r) => r.matchId,
    (r) => _content(r.score, r.note),
    publishMatchRating,
  );

  Future<void> withdrawMatchRating(String matchId) async {
    final me = _me;
    if (me == null) return;
    await client
        .from('match_reviews')
        .delete()
        .eq('user_id', me)
        .eq('match_id', matchId);
  }

  static CoachReview _coachReviewOf(
    Map<String, dynamic> row, {
    String? asUserId,
  }) => CoachReview(
    id: '${row['id']}',
    userId: asUserId ?? '${row['user_id']}',
    assignmentId: '${row['assignment_id']}',
    genelPuan: (row['genel_puan'] as num).toDouble(),
    attributes: attributesOf(row['attributes']),
    juriNotu: row['body'] as String?,
    supporterClubId: '${row['supporter_club_id']}',
    createdAt: DateTime.parse(row['created_at'] as String),
    editedAt: row['edited_at'] == null
        ? null
        : DateTime.parse(row['edited_at'] as String),
    authorName: row['profiles'] is Map
        ? (row['profiles'] as Map)['username'] as String?
        : null,
  );

  static PresidentReview _presidentReviewOf(
    Map<String, dynamic> row, {
    String? asUserId,
  }) => PresidentReview(
    id: '${row['id']}',
    userId: asUserId ?? '${row['user_id']}',
    termId: '${row['term_id']}',
    genelPuan: (row['genel_puan'] as num).toDouble(),
    attributes: attributesOf(row['attributes']),
    juriNotu: row['body'] as String?,
    supporterClubId: '${row['supporter_club_id']}',
    createdAt: DateTime.parse(row['created_at'] as String),
    editedAt: row['edited_at'] == null
        ? null
        : DateTime.parse(row['edited_at'] as String),
    authorName: row['profiles'] is Map
        ? (row['profiles'] as Map)['username'] as String?
        : null,
  );

  Future<void> publishCoachReview(CoachReview review) async {
    final assignment = football.coachAssignment(review.assignmentId);
    if (assignment == null) return;
    await _write(
      table: 'coach_reviews',
      key: 'assignment_id',
      id: review.assignmentId,
      content: _content(review.genelPuan, review.juriNotu, review.attributes),
      identity: {
        'match_id': assignment.matchId,
        'coach_id': assignment.coachId,
        'club_id': assignment.clubId,
        'supporter_club_id': review.supporterClubId,
      },
    );
  }

  Future<void> publishAllCoachReviews(Iterable<CoachReview> reviews) => _sweep(
    reviews,
    'coach_reviews',
    (r) => r.assignmentId,
    (r) => _content(r.genelPuan, r.juriNotu, r.attributes),
    publishCoachReview,
  );

  Future<List<CoachReview>> fetchMyCoachReviews() async {
    final me = _me;
    if (me == null) return const [];
    final rows = await _allRows('coach_reviews', _coachColumns, userId: me);
    final mine = [
      for (final row in rows) _coachReviewOf(row, asUserId: localUserId),
    ];
    for (final r in mine) {
      _remember(
        'coach_reviews',
        r.assignmentId,
        _content(r.genelPuan, r.juriNotu, r.attributes),
      );
    }
    return mine;
  }

  Future<void> publishPresidentReview(PresidentReview review) async {
    final terms = [
      for (final p in football.presidents) ...football.termsForPresident(p.id),
    ];
    final term = terms.where((t) => t.id == review.termId).firstOrNull;
    if (term == null) return;
    await _write(
      table: 'president_reviews',
      key: 'term_id',
      id: review.termId,
      content: _content(review.genelPuan, review.juriNotu, review.attributes),
      identity: {
        'president_id': term.presidentId,
        'club_id': term.clubId,
        'season': term.season,
        'supporter_club_id': review.supporterClubId,
      },
    );
  }

  Future<void> publishAllPresidentReviews(Iterable<PresidentReview> reviews) =>
      _sweep(
        reviews,
        'president_reviews',
        (r) => r.termId,
        (r) => _content(r.genelPuan, r.juriNotu, r.attributes),
        publishPresidentReview,
      );

  Future<List<PresidentReview>> fetchMyPresidentReviews() async {
    final me = _me;
    if (me == null) return const [];
    final rows = await _allRows(
      'president_reviews',
      _presidentColumns,
      userId: me,
    );
    final mine = [
      for (final row in rows) _presidentReviewOf(row, asUserId: localUserId),
    ];
    for (final r in mine) {
      _remember(
        'president_reviews',
        r.termId,
        _content(r.genelPuan, r.juriNotu, r.attributes),
      );
    }
    return mine;
  }

  Future<void> withdraw(String appearanceId) async {
    final me = _me;
    if (me == null) return;
    await client
        .from('reviews')
        .delete()
        .eq('user_id', me)
        .eq('appearance_id', appearanceId);
    _published.remove(appearanceId);
    notifyListeners();
  }

  /// Pushes every rating the server does not already hold.
  Future<void> publishAll(Iterable<MatchReview> reviews) => _sweep(
    reviews,
    'reviews',
    (r) => r.appearanceId,
    _reviewContent,
    publish,
  );

  Future<Take?> takeById(String id) async {
    final row = await client
        .from('reviews')
        .select(_columns)
        .eq('id', id)
        .maybeSingle();
    if (!isCurrent || row == null || row['body'] == null) return null;
    return Take.fromRow(row, currentUserId: _me, myVotes: _votes);
  }

  Future<MatchRating?> matchTakeById(String id) async {
    final row = await client
        .from('match_reviews')
        .select(_matchColumns)
        .eq('id', id)
        .maybeSingle();
    if (!isCurrent || row == null) return null;
    return _ratingOf(row, currentUserId: _me);
  }

  /// Casts, flips or withdraws a vote on a take.
  ///
  /// Tapping the direction you already chose clears it, which is what every
  /// up/down control does and what people expect from the second tap.
  Future<void> voteOnTake(Take take, int direction) async {
    final me = _me;
    if (me == null) return;
    final was = _votes[take.id] ?? 0;
    final now = was == direction ? 0 : direction;
    if (was == now) return;
    // Optimistic: the tap has to feel immediate, and the server is the
    // authority the next refresh restores.
    _applyLocalVote(take.id, was: was, now: now);
    try {
      if (now == 0) {
        await client
            .from('take_votes')
            .delete()
            .eq('review_id', take.id)
            .eq('user_id', me);
      } else {
        await client.from('take_votes').upsert({
          'review_id': take.id,
          'user_id': me,
          'value': now,
        }, onConflict: 'review_id,user_id');
      }
    } catch (_) {
      _applyLocalVote(take.id, was: now, now: was);
      rethrow;
    }
  }

  /// Kept so the older like-only call sites read the same.
  Future<void> toggleLike(Take take) => voteOnTake(take, 1);

  void _applyLocalVote(String id, {required int was, required int now}) {
    now == 0 ? _votes.remove(id) : _votes[id] = now;
    _reviewRows = [
      for (final row in _reviewRows)
        if ('${row['id']}' != id)
          row
        else
          _rowWithVote(row, was: was, now: now),
    ];
    _rebuildTakes();
    notifyListeners();
  }

  static Map<String, dynamic> _rowWithVote(
    Map<String, dynamic> row, {
    required int was,
    required int now,
  }) {
    final next = shiftVote(
      likes: (row['like_count'] as num?)?.toInt() ?? 0,
      dislikes: (row['dislike_count'] as num?)?.toInt() ?? 0,
      was: was,
      now: now,
    );
    return {...row, 'like_count': next.likes, 'dislike_count': next.dislikes};
  }

  /// The thread under one take, in display order, or null if it has not been
  /// fetched yet. A screen showing it calls [loadThread] first.
  List<Reply>? thread(String reviewId) => _threads[reviewId];

  Future<List<Reply>> loadThread(String reviewId) async {
    final me = _me;
    final rows = await client
        .from('replies')
        .select(_replyColumns)
        .eq('review_id', reviewId)
        .order('created_at');
    if (me != null) {
      final ids = [for (final r in rows) '${r['id']}'];
      if (ids.isNotEmpty) {
        final voteRows = await client
            .from('reply_votes')
            .select('reply_id, value')
            .eq('user_id', me)
            .inFilter('reply_id', ids);
        for (final r in voteRows) {
          _replyVotes['${r['reply_id']}'] = (r['value'] as num).toInt();
        }
      }
    }
    if (!isCurrent) return const [];
    final replies = threadOrder([
      for (final row in rows)
        Reply.fromRow(row, currentUserId: me, myVotes: _replyVotes),
    ]);
    _threads[reviewId] = replies;
    notifyListeners();
    return replies;
  }

  /// Answers a take, or another reply inside its thread.
  ///
  /// The server derives the thread and the depth from [parentId], so a client
  /// cannot file an answer under a conversation it is not part of.
  Future<void> postReply({
    required String reviewId,
    required String body,
    String? parentId,
  }) async {
    final me = _me;
    if (me == null) return;
    final text = body.trim();
    if (text.isEmpty) return;
    final profile = await client
        .from('profiles')
        .select('supported_club_id')
        .eq('id', me)
        .maybeSingle();
    if (!isCurrent) return;
    final club = profile?['supported_club_id'];
    if (club == null) return;
    await client.from('replies').insert({
      'review_id': reviewId,
      'parent_id': parentId,
      'user_id': me,
      'supporter_club_id': '$club',
      'body': text,
    });
    await loadThread(reviewId);
    // The card's reply count lives on the review row, which the trigger just
    // moved.
    await _reloadReview({'id': reviewId});
  }

  Future<void> deleteReply(Reply reply) async {
    final me = _me;
    if (me == null) return;
    await client.from('replies').delete().eq('id', reply.id).eq('user_id', me);
    await loadThread(reply.reviewId);
    await _reloadReview({'id': reply.reviewId});
  }

  Future<void> voteOnReply(Reply reply, int direction) async {
    final me = _me;
    if (me == null) return;
    final was = _replyVotes[reply.id] ?? 0;
    final now = was == direction ? 0 : direction;
    if (was == now) return;
    _applyLocalReplyVote(reply.reviewId, reply.id, was: was, now: now);
    try {
      if (now == 0) {
        await client
            .from('reply_votes')
            .delete()
            .eq('reply_id', reply.id)
            .eq('user_id', me);
      } else {
        await client.from('reply_votes').upsert({
          'reply_id': reply.id,
          'user_id': me,
          'value': now,
        }, onConflict: 'reply_id,user_id');
      }
    } catch (_) {
      _applyLocalReplyVote(reply.reviewId, reply.id, was: now, now: was);
      rethrow;
    }
  }

  void _applyLocalReplyVote(
    String reviewId,
    String id, {
    required int was,
    required int now,
  }) {
    now == 0 ? _replyVotes.remove(id) : _replyVotes[id] = now;
    final current = _threads[reviewId];
    if (current == null) return;
    _threads[reviewId] = [
      for (final r in current)
        if (r.id != id) r else _replyWithVote(r, was: was, now: now),
    ];
    notifyListeners();
  }

  Reply _replyWithVote(Reply r, {required int was, required int now}) {
    final next = shiftVote(
      likes: r.likeCount,
      dislikes: r.dislikeCount,
      was: was,
      now: now,
    );
    return r.withVote(vote: now, likes: next.likes, dislikes: next.dislikes);
  }

  Future<void> report(String takeId, String reason) async {
    final me = _me;
    if (me == null) return;
    await client.from('reports').insert({
      'review_id': takeId,
      'reporter_id': me,
      'reason': reason,
    });
  }

  Future<void> block(String userId) async {
    final me = _me;
    if (me == null) return;
    await client.from('blocks').insert({
      'user_id': me,
      'blocked_user_id': userId,
    });
    // The server hides a blocked supporter's rows from this reader from now
    // on, scores included; drop the held copies so the app agrees with it.
    List<Map<String, dynamic>> without(List<Map<String, dynamic>> rows) => [
      for (final row in rows)
        if ('${row['user_id']}' != userId) row,
    ];
    _reviewRows = without(_reviewRows);
    _matchRows = without(_matchRows);
    _coachRows = without(_coachRows);
    _presidentRows = without(_presidentRows);
    if (_everLoaded) {
      _adoptReviews();
      _adoptMatches();
      _adoptCoaches();
      _adoptPresidents();
    }
    _threads.clear();
    notifyListeners();
  }

  void clear() {
    _reviewRows = const [];
    _matchRows = const [];
    _coachRows = const [];
    _presidentRows = const [];
    _onServer.clear();
    matchTakes = const [];
    _takes = const [];
    _votes = <String, int>{};
    _replyVotes = <String, int>{};
    _threads.clear();
    _published.clear();
    _failed.clear();
    _everLoaded = false;
    _failureKey = null;
    notifyListeners();
  }
}
