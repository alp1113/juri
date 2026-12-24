import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'aggregation.dart';
import 'feed_models.dart';
import 'local_state.dart';
import 'match_models.dart';
import 'staff_models.dart';
import 'repository.dart';

/// The things a screen can ask to read written ratings about.
enum NotesOf { player, appearance, match, coach, president }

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
    DateTime? changedSince,
  }) async {
    final result = <Map<String, dynamic>>[];
    String? after;
    while (true) {
      if (!isCurrent) throw StateError('Account changed');
      var query = client.from(table).select(columns);
      if (userId != null) query = query.eq('user_id', userId);
      if (changedSince != null) {
        query = query.gte('updated_at', changedSince.toIso8601String());
      }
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

  /// Written ratings this device has asked for: the newest ones for the feed,
  /// plus whatever the open screens needed. Scores never come from these.
  List<Map<String, dynamic>> _reviewRows = const [];
  List<Map<String, dynamic>> _matchRows = const [];
  List<Map<String, dynamic>> _coachRows = const [];
  List<Map<String, dynamic>> _presidentRows = const [];

  /// How many written ratings the feed opens with, and one screen shows.
  static const feedPage = 200, notesPage = 50;
  Future<void>? _refreshing;

  /// The community read. Runs at sign-in and on pull-to-refresh;
  /// callers that arrive while one is running share it.
  Future<void> refresh() =>
      _refreshing ??= _refreshAll().whenComplete(() => _refreshing = null);

  Future<void> _refreshAll() async {
    if (!isCurrent) return;
    _loading = true;
    notifyListeners();
    final me = _me;
    try {
      // From here on scores are the server's totals. Say so before any rows
      // arrive, or a page of takes would briefly be scored as if it were
      // everybody.
      football.adoptCommunityScores(const []);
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
      final (reviews, matches) = await (
        _newestNotes('reviews', _columns),
        _newestNotes('match_reviews', _matchColumns),
      ).wait;
      if (!isCurrent) return;
      _reviewRows = reviews;
      _matchRows = matches;
      _coachRows = const [];
      _presidentRows = const [];
      _notesAsked.clear();
      _adoptReviews();
      _adoptMatches();
      _adoptCoaches();
      _adoptPresidents();
      await refreshScores();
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

  Future<List<Map<String, dynamic>>> _newestNotes(
    String table,
    String columns, {
    String? where,
    String? equals,
    int limit = feedPage,
  }) async {
    var query = client.from(table).select(columns).not('body', 'is', null);
    if (where != null) query = query.eq(where, equals!);
    return query.order('created_at', ascending: false).limit(limit);
  }

  static const _scoreColumns =
      'id, kind, subject_id, population, review_count, score_sum, '
      'distribution, attributes, updated_at';
  DateTime? _scoresSeen;

  /// Reads the score totals: all of them once, then only what has changed.
  Future<void> refreshScores() async {
    if (!isCurrent) return;
    final rows = await _allRows(
      'community_scores',
      _scoreColumns,
      // A slow write can land with a slightly older stamp than one already
      // read, so look back a little. Re-reading a total is harmless.
      changedSince: _scoresSeen?.subtract(const Duration(minutes: 1)),
    );
    for (final row in rows) {
      final at = DateTime.parse('${row['updated_at']}');
      if (_scoresSeen == null || at.isAfter(_scoresSeen!)) _scoresSeen = at;
    }
    football.adoptCommunityScores([for (final row in rows) _scoreOf(row)]);
    notifyListeners();
  }

  static ScoreRow _scoreOf(Map<String, dynamic> row) => (
    kind: '${row['kind']}',
    subject: '${row['subject_id']}',
    population: '${row['population']}',
    tally: Tally(
      count: (row['review_count'] as num).toInt(),
      sum: (row['score_sum'] as num).toDouble(),
      distribution: [
        for (final n in row['distribution'] as List) (n as num).toInt(),
      ],
      attributes: {
        for (final e in (row['attributes'] as Map).entries)
          '${e.key}': (
            ((e.value as List)[0] as num).toInt(),
            ((e.value as List)[1] as num).toDouble(),
          ),
      },
    ),
  );

  final Set<String> _notesAsked = {};

  /// Fetches the newest written ratings of one thing, for the screen showing
  /// it. Asked once until the next refresh; a failure leaves what is there.
  Future<void> loadNotes(NotesOf kind, String id) async {
    if (!isCurrent || !_notesAsked.add('${kind.name}/$id')) return;
    try {
      final (table, columns, column) = switch (kind) {
        NotesOf.player => ('reviews', _columns, 'player_id'),
        NotesOf.appearance => ('reviews', _columns, 'appearance_id'),
        NotesOf.match => ('match_reviews', _matchColumns, 'match_id'),
        NotesOf.coach => ('coach_reviews', _coachColumns, 'coach_id'),
        NotesOf.president => (
          'president_reviews',
          _presidentColumns,
          'president_id',
        ),
      };
      // A refresh in flight replaces the held rows; add to what it leaves.
      await _refreshing;
      final rows = await _newestNotes(
        table,
        columns,
        where: column,
        equals: id,
        limit: notesPage,
      );
      if (!isCurrent || rows.isEmpty) return;
      switch (kind) {
        case NotesOf.player || NotesOf.appearance:
          _reviewRows = _merge(_reviewRows, rows);
          _adoptReviews();
        case NotesOf.match:
          _matchRows = _merge(_matchRows, rows);
          _adoptMatches();
        case NotesOf.coach:
          _coachRows = _merge(_coachRows, rows);
          _adoptCoaches();
        case NotesOf.president:
          _presidentRows = _merge(_presidentRows, rows);
          _adoptPresidents();
      }
      notifyListeners();
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _merge(
    List<Map<String, dynamic>> held,
    List<Map<String, dynamic>> fresh,
  ) {
    final ids = {for (final row in fresh) '${row['id']}'};
    return [
      for (final row in held)
        if (!ids.contains('${row['id']}')) row,
      ...fresh,
    ];
  }

  /// The reader's own rows stay out of these lists: every screen adds the
  /// phone's copy, which is newer and would otherwise appear twice.
  bool _others(Map<String, dynamic> row) => '${row['user_id']}' != _me;

  void _adoptReviews() {
    football.adoptCommunityReviews([
      for (final row in _reviewRows)
        if (_others(row)) _reviewOf(row),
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
    for (final row in _coachRows)
      if (_others(row)) _coachReviewOf(row),
  ]);

  void _adoptPresidents() => football.adoptCommunityPresidentReviews([
    for (final row in _presidentRows)
      if (_others(row)) _presidentReviewOf(row),
  ]);

  /// Re-reads one review after something moved a count on it.
  Future<void> _reloadReview(String id) async {
    // A read already in flight may predate this write; let it land first so
    // it cannot overwrite the newer row.
    await _refreshing;
    final rows = await client.from('reviews').select(_columns).eq('id', id);
    if (!isCurrent) return;
    _reviewRows = _merge(_reviewRows, rows);
    _adoptReviews();
    notifyListeners();
  }

  /// Fetches the reader's own verdict back, so its card carries the id that
  /// replies to it hang from.
  Future<void> reloadMyMatchRating(String matchId) async {
    final me = _me;
    if (me == null) return;
    await _refreshing;
    final rows = await client.from('match_reviews').select(_matchColumns).match(
      {'user_id': me, 'match_id': matchId},
    );
    if (!isCurrent) return;
    _matchRows = _merge(_matchRows, rows);
    _adoptMatches();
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
    await _reloadReview(reviewId);
  }

  Future<void> deleteReply(Reply reply) async {
    final me = _me;
    if (me == null) return;
    await client.from('replies').delete().eq('id', reply.id).eq('user_id', me);
    await loadThread(reply.reviewId);
    await _reloadReview(reply.reviewId);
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
    // The server hides what a blocked supporter writes from this reader from
    // now on; drop the held copies too. Scores are the whole crowd's and do
    // not change with who is reading.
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
    _notesAsked.clear();
    _scoresSeen = null;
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
