import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'match_models.dart';
import 'staff_models.dart';
import 'models.dart';

const localUserId = 'local-user';

class LocalUserState extends ChangeNotifier {
  final SharedPreferences preferences;

  /// Null is the legacy offline store. Connected builds always name a scope.
  final String? accountId;
  String _key(String key) =>
      accountId == null ? key : 'account:$accountId:$key';
  String? clubId;
  Map<String, double> _ratings = {};
  final Map<String, MatchReview> _reviews = {};
  final Map<String, MatchRating> _matchRatings = {};
  final Map<String, CoachReview> _coachReviews = {};
  final Map<String, PresidentReview> _presidentReviews = {};
  final Set<String> blockedUsers = {};
  final Set<String> reportedReviews = {};
  final Set<String> likedTakes = {};
  final Set<String> dismissedPrompts = {};
  Map<String, String> _pollVotes = {};
  int highScore = 0;
  bool haptics = true;
  LocalUserState(this.preferences, {this.accountId}) {
    clubId = preferences.getString(_key('supported_club_id'));
    highScore = preferences.getInt(_key('game_high_score')) ?? 0;
    haptics = preferences.getBool(_key('haptics')) ?? true;
    try {
      final raw =
          jsonDecode(
                preferences.getString(_key('local_player_ratings')) ?? '{}',
              )
              as Map<String, dynamic>;
      _ratings = raw.map(
        (key, value) => MapEntry(key, (value as num).toDouble().clamp(1, 10)),
      );
    } catch (_) {
      _ratings = {};
    }
    try {
      final raw =
          jsonDecode(preferences.getString(_key('local_match_reviews')) ?? '{}')
              as Map<String, dynamic>;
      for (final e in raw.entries) {
        _reviews[e.key] = MatchReview.fromJson(e.value as Map<String, dynamic>);
      }
    } catch (_) {
      _reviews.clear();
    }
    try {
      final raw =
          jsonDecode(preferences.getString(_key('local_match_ratings')) ?? '{}')
              as Map<String, dynamic>;
      for (final e in raw.entries) {
        _matchRatings[e.key] = MatchRating.fromJson(
          e.value as Map<String, dynamic>,
        );
      }
    } catch (_) {
      _matchRatings.clear();
    }
    try {
      final raw =
          jsonDecode(preferences.getString(_key('local_coach_reviews')) ?? '{}')
              as Map<String, dynamic>;
      for (final e in raw.entries) {
        _coachReviews[e.key] = CoachReview.fromJson(
          e.value as Map<String, dynamic>,
        );
      }
    } catch (_) {
      _coachReviews.clear();
    }
    try {
      final raw =
          jsonDecode(
                preferences.getString(_key('local_president_reviews')) ?? '{}',
              )
              as Map<String, dynamic>;
      for (final e in raw.entries) {
        _presidentReviews[e.key] = PresidentReview.fromJson(
          e.value as Map<String, dynamic>,
        );
      }
    } catch (_) {
      _presidentReviews.clear();
    }
    blockedUsers.addAll(
      preferences.getStringList(_key('blocked_demo_users')) ?? [],
    );
    reportedReviews.addAll(
      preferences.getStringList(_key('reported_demo_reviews')) ?? [],
    );
    likedTakes.addAll(preferences.getStringList(_key('liked_takes')) ?? []);
    dismissedPrompts.addAll(
      preferences.getStringList(_key('dismissed_prompts')) ?? [],
    );
    try {
      final raw =
          jsonDecode(preferences.getString(_key('poll_votes')) ?? '{}')
              as Map<String, dynamic>;
      _pollVotes = raw.map((key, value) => MapEntry(key, '$value'));
    } catch (_) {
      _pollVotes = {};
    }
  }

  /// Man-of-the-match votes, by match. Local only: there is no server to send
  /// them to, and the poll card says so rather than implying a tally.
  Map<String, String> get pollVotes => Map.unmodifiable(_pollVotes);
  String? voteFor(String matchId) => _pollVotes[matchId];
  Map<String, double> get ratings => Map.unmodifiable(_ratings);
  List<LegacyPlayerRating> get legacyRatings => [
    for (final e in _ratings.entries) LegacyPlayerRating(e.key, e.value),
  ];
  Map<String, MatchReview> get matchReviews => Map.unmodifiable(_reviews);
  MatchReview? reviewFor(String appearanceId) => _reviews[appearanceId];
  List<MatchReview> get reviewHistory =>
      _reviews.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Map<String, MatchRating> get matchRatings => Map.unmodifiable(_matchRatings);
  MatchRating? matchRatingFor(String matchId) => _matchRatings[matchId];
  List<MatchRating> get matchRatingHistory =>
      _matchRatings.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Map<String, CoachReview> get coachReviews => Map.unmodifiable(_coachReviews);
  CoachReview? coachReviewFor(String assignmentId) =>
      _coachReviews[assignmentId];
  List<CoachReview> get coachReviewHistory =>
      _coachReviews.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Map<String, PresidentReview> get presidentReviews =>
      Map.unmodifiable(_presidentReviews);
  PresidentReview? presidentReviewFor(String termId) =>
      _presidentReviews[termId];
  List<PresidentReview> get presidentReviewHistory =>
      _presidentReviews.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Future<void> chooseClub(String id) async {
    if (clubId != null) return;
    await _writeClub(id);
  }

  /// Deliberate, confirmed identity change. Onboarding still locks the first
  /// choice so the pick is not casual, but a mis-tap must not be permanent:
  /// reviews already saved keep the affiliation they were written under.
  Future<void> changeClub(String id) async {
    if (clubId == id) return;
    await _writeClub(id);
  }

  Future<void> _writeClub(String id) async {
    if (!await preferences.setString(_key('supported_club_id'), id)) {
      throw StateError('Club not saved');
    }
    clubId = id;
    notifyListeners();
  }

  /// Removes every trace of this reader from the device.
  Future<void> clearAll() async {
    for (final key in const [
      'supported_club_id',
      'local_player_ratings',
      'local_match_reviews',
      'local_match_ratings',
      'local_coach_reviews',
      'local_president_reviews',
      'blocked_demo_users',
      'reported_demo_reviews',
      'liked_takes',
      'dismissed_prompts',
      'poll_votes',
      'game_high_score',
      'haptics',
    ]) {
      if (!await preferences.remove(_key(key))) {
        throw StateError('Local data not cleared');
      }
    }
    clubId = null;
    _ratings = {};
    _reviews.clear();
    _matchRatings.clear();
    _coachReviews.clear();
    _presidentReviews.clear();
    blockedUsers.clear();
    reportedReviews.clear();
    likedTakes.clear();
    dismissedPrompts.clear();
    _pollVotes = {};
    highScore = 0;
    haptics = true;
    notifyListeners();
  }

  Future<void> rate(String playerId, double score) async {
    if (!score.isFinite || score < 1 || score > 10) {
      throw ArgumentError.value(score);
    }
    final next = {..._ratings, playerId: (score * 10).round() / 10};
    if (!await preferences.setString(
      _key('local_player_ratings'),
      jsonEncode(next),
    )) {
      throw StateError('Rating not saved');
    }
    _ratings = next;
    notifyListeners();
  }

  Future<MatchReview> saveReview({
    required String appearanceId,
    required double genelPuan,
    Map<String, double> attributes = const {},
    String? juriNotu,
  }) async {
    if (clubId == null) throw StateError('No supporter identity');
    if (!genelPuan.isFinite || genelPuan < 1 || genelPuan > 10) {
      throw ArgumentError.value(genelPuan);
    }
    final snapped = snapHalf(genelPuan);
    final cleanAttrs = {
      for (final e in attributes.entries)
        if (e.value >= 1 && e.value <= 10) e.key: snapHalf(e.value),
    };
    final note = juriNotu?.trim();
    final existing = _reviews[appearanceId];
    final now = DateTime.now().toUtc();
    final review = existing == null
        ? MatchReview(
            id: 'local-$appearanceId',
            userId: localUserId,
            appearanceId: appearanceId,
            genelPuan: snapped,
            attributes: cleanAttrs,
            juriNotu: (note == null || note.isEmpty) ? null : note,
            supporterClubId: clubId!,
            createdAt: now,
          )
        : existing.copyWith(
            genelPuan: snapped,
            attributes: cleanAttrs,
            juriNotu: note,
            clearNote: note == null || note.isEmpty,
            editedAt: now,
          );
    await _persistReviews({..._reviews, appearanceId: review});
    return review;
  }

  /// Merges ratings restored from the server into this device's store.
  ///
  /// Newest wins, and a tie goes to the device: someone holding the phone has
  /// the more recent intent even when two clocks disagree. Returns how many
  /// rows actually moved, so a caller can skip a pointless write.
  Future<int> importReviews(Iterable<MatchReview> incoming) async {
    final next = {..._reviews};
    var changed = 0;
    for (final review in incoming) {
      final held = next[review.appearanceId];
      if (held != null && !_newer(review, held)) continue;
      next[review.appearanceId] = review;
      changed++;
    }
    if (changed == 0) return 0;
    await _persistReviews(next);
    return changed;
  }

  static bool _newer(MatchReview a, MatchReview b) =>
      (a.editedAt ?? a.createdAt).isAfter(b.editedAt ?? b.createdAt);

  /// Saves this reader's verdict on a whole fixture.
  ///
  /// Mirrors [saveReview] deliberately: same half-point snapping, same
  /// affiliation snapshot, same edit-in-place rule. One verdict per match per
  /// person, changeable, which is what the server's unique key says too.
  Future<MatchRating> saveMatchRating({
    required String matchId,
    required double score,
    String? note,
  }) async {
    if (clubId == null) throw StateError('No supporter identity');
    if (!score.isFinite || score < 1 || score > 10) {
      throw ArgumentError.value(score);
    }
    final snapped = snapHalf(score);
    final text = note?.trim();
    final existing = _matchRatings[matchId];
    final now = DateTime.now().toUtc();
    final rating = existing == null
        ? MatchRating(
            id: 'local-match-$matchId',
            userId: localUserId,
            matchId: matchId,
            score: snapped,
            note: (text == null || text.isEmpty) ? null : text,
            supporterClubId: clubId!,
            createdAt: now,
          )
        : existing.copyWith(
            score: snapped,
            note: text,
            clearNote: text == null || text.isEmpty,
            editedAt: now,
          );
    await _persistMatchRatings({..._matchRatings, matchId: rating});
    return rating;
  }

  /// Merges match ratings restored from the server, on the same newest-wins
  /// rule [importReviews] uses.
  Future<int> importMatchRatings(Iterable<MatchRating> incoming) async {
    final next = {..._matchRatings};
    var changed = 0;
    for (final rating in incoming) {
      final held = next[rating.matchId];
      if (held != null &&
          !(rating.editedAt ?? rating.createdAt).isAfter(
            held.editedAt ?? held.createdAt,
          )) {
        continue;
      }
      next[rating.matchId] = rating;
      changed++;
    }
    if (changed == 0) return 0;
    await _persistMatchRatings(next);
    return changed;
  }

  Future<void> deleteMatchRating(String matchId) async {
    final next = {..._matchRatings}..remove(matchId);
    await _persistMatchRatings(next);
  }

  Future<void> _persistMatchRatings(Map<String, MatchRating> next) async {
    if (!await preferences.setString(
      _key('local_match_ratings'),
      jsonEncode(next.map((k, v) => MapEntry(k, v.toJson()))),
    )) {
      throw StateError('Match rating not saved');
    }
    _matchRatings
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  /// One verdict per coach assignment, edited in place. Mirrors [saveReview].
  Future<CoachReview> saveCoachReview({
    required String assignmentId,
    required double genelPuan,
    Map<String, double> attributes = const {},
    String? juriNotu,
  }) async {
    if (clubId == null) throw StateError('No supporter identity');
    if (!genelPuan.isFinite || genelPuan < 1 || genelPuan > 10) {
      throw ArgumentError.value(genelPuan);
    }
    final snapped = snapHalf(genelPuan);
    final cleanAttrs = {
      for (final e in attributes.entries)
        if (e.value >= 1 && e.value <= 10) e.key: snapHalf(e.value),
    };
    final note = juriNotu?.trim();
    final existing = _coachReviews[assignmentId];
    final now = DateTime.now().toUtc();
    final review = existing == null
        ? CoachReview(
            id: 'local-coach-$assignmentId',
            userId: localUserId,
            assignmentId: assignmentId,
            genelPuan: snapped,
            attributes: cleanAttrs,
            juriNotu: (note == null || note.isEmpty) ? null : note,
            supporterClubId: clubId!,
            createdAt: now,
          )
        : existing.copyWith(
            genelPuan: snapped,
            attributes: cleanAttrs,
            juriNotu: note,
            clearNote: note == null || note.isEmpty,
            editedAt: now,
          );
    await _persistCoachReviews({..._coachReviews, assignmentId: review});
    return review;
  }

  Future<int> importCoachReviews(Iterable<CoachReview> incoming) async {
    final next = {..._coachReviews};
    var changed = 0;
    for (final review in incoming) {
      final held = next[review.assignmentId];
      if (held != null && !_coachNewer(review, held)) continue;
      next[review.assignmentId] = review;
      changed++;
    }
    if (changed == 0) return 0;
    await _persistCoachReviews(next);
    return changed;
  }

  static bool _coachNewer(CoachReview a, CoachReview b) =>
      (a.editedAt ?? a.createdAt).isAfter(b.editedAt ?? b.createdAt);

  Future<void> deleteCoachReview(String assignmentId) async {
    final next = {..._coachReviews}..remove(assignmentId);
    await _persistCoachReviews(next);
  }

  Future<void> _persistCoachReviews(Map<String, CoachReview> next) async {
    if (!await preferences.setString(
      _key('local_coach_reviews'),
      jsonEncode(next.map((k, v) => MapEntry(k, v.toJson()))),
    )) {
      throw StateError('Coach review not saved');
    }
    _coachReviews
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  /// One review per president term. Saving again replaces the previous
  /// contribution — that is the product rule, and the unique key the server
  /// will enforce too.
  Future<PresidentReview> savePresidentReview({
    required String termId,
    required double genelPuan,
    Map<String, double> attributes = const {},
    String? juriNotu,
  }) async {
    if (clubId == null) throw StateError('No supporter identity');
    if (!genelPuan.isFinite || genelPuan < 1 || genelPuan > 10) {
      throw ArgumentError.value(genelPuan);
    }
    final snapped = snapHalf(genelPuan);
    final cleanAttrs = {
      for (final e in attributes.entries)
        if (e.value >= 1 && e.value <= 10) e.key: snapHalf(e.value),
    };
    final note = juriNotu?.trim();
    final existing = _presidentReviews[termId];
    final now = DateTime.now().toUtc();
    final review = existing == null
        ? PresidentReview(
            id: 'local-president-$termId',
            userId: localUserId,
            termId: termId,
            genelPuan: snapped,
            attributes: cleanAttrs,
            juriNotu: (note == null || note.isEmpty) ? null : note,
            supporterClubId: clubId!,
            createdAt: now,
          )
        : existing.copyWith(
            genelPuan: snapped,
            attributes: cleanAttrs,
            juriNotu: note,
            clearNote: note == null || note.isEmpty,
            editedAt: now,
          );
    await _persistPresidentReviews({..._presidentReviews, termId: review});
    return review;
  }

  Future<int> importPresidentReviews(Iterable<PresidentReview> incoming) async {
    final next = {..._presidentReviews};
    var changed = 0;
    for (final review in incoming) {
      final held = next[review.termId];
      if (held != null && !_presidentNewer(review, held)) continue;
      next[review.termId] = review;
      changed++;
    }
    if (changed == 0) return 0;
    await _persistPresidentReviews(next);
    return changed;
  }

  static bool _presidentNewer(PresidentReview a, PresidentReview b) =>
      (a.editedAt ?? a.createdAt).isAfter(b.editedAt ?? b.createdAt);

  Future<void> deletePresidentReview(String termId) async {
    final next = {..._presidentReviews}..remove(termId);
    await _persistPresidentReviews(next);
  }

  Future<void> _persistPresidentReviews(
    Map<String, PresidentReview> next,
  ) async {
    if (!await preferences.setString(
      _key('local_president_reviews'),
      jsonEncode(next.map((k, v) => MapEntry(k, v.toJson()))),
    )) {
      throw StateError('President review not saved');
    }
    _presidentReviews
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  Future<void> deleteReview(String appearanceId) async {
    final next = {..._reviews}..remove(appearanceId);
    await _persistReviews(next);
  }

  Future<void> _persistReviews(Map<String, MatchReview> next) async {
    if (!await preferences.setString(
      _key('local_match_reviews'),
      jsonEncode(next.map((k, v) => MapEntry(k, v.toJson()))),
    )) {
      throw StateError('Review not saved');
    }
    _reviews
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  Future<void> blockUser(String id) async {
    blockedUsers.add(id);
    if (!await preferences.setStringList(
      _key('blocked_demo_users'),
      blockedUsers.toList(),
    )) {
      throw StateError('Block not saved');
    }
    notifyListeners();
  }

  Future<void> reportReview(String id) async {
    reportedReviews.add(id);
    if (!await preferences.setStringList(
      _key('reported_demo_reviews'),
      reportedReviews.toList(),
    )) {
      throw StateError('Report not saved');
    }
    notifyListeners();
  }

  /// Likes are stored here so the affordance is real the day a server exists.
  /// Until then nothing can be liked: the feed only ever holds this reader's
  /// own takes, and a take carries no like button for its own author.
  Future<void> toggleLike(String takeId) async {
    final next = {...likedTakes};
    next.contains(takeId) ? next.remove(takeId) : next.add(takeId);
    if (!await preferences.setStringList(_key('liked_takes'), next.toList())) {
      throw StateError('Like not saved');
    }
    likedTakes
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  Future<void> vote(String matchId, String playerId) async {
    final next = {..._pollVotes, matchId: playerId};
    if (!await preferences.setString(_key('poll_votes'), jsonEncode(next))) {
      throw StateError('Vote not saved');
    }
    _pollVotes = next;
    notifyListeners();
  }

  Future<void> dismissPrompt(String id) async {
    final next = {...dismissedPrompts, id};
    if (!await preferences.setStringList(
      _key('dismissed_prompts'),
      next.toList(),
    )) {
      throw StateError('Dismissal not saved');
    }
    dismissedPrompts
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  Future<void> recordScore(int score) async {
    if (score <= highScore) return;
    if (!await preferences.setInt(_key('game_high_score'), score)) {
      throw StateError('Score not saved');
    }
    highScore = score;
    notifyListeners();
  }

  Future<void> setHaptics(bool enabled) async {
    if (!await preferences.setBool(_key('haptics'), enabled)) {
      throw StateError('Preference not saved');
    }
    haptics = enabled;
    notifyListeners();
  }
}
