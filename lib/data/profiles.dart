import 'package:supabase_flutter/supabase_flutter.dart';
import 'accounts.dart';
import 'match_models.dart';
import 'staff_models.dart';

/// Everything one supporter has said, as another supporter may see it.
///
/// A profile in this app is not a bio. It is a record of verdicts: which
/// performances someone rated, which fixtures they thought were worth
/// watching, and which of those they were willing to explain. That is the only
/// thing here worth showing a stranger, so it is the only thing this carries.
class SupporterActivity {
  final SupporterProfile profile;
  final DateTime? joinedAt;

  /// Player ratings and fixture verdicts, newest first.
  final List<MatchReview> reviews;
  final List<MatchRating> matchRatings;
  final List<CoachReview> coachReviews;
  final List<PresidentReview> presidentReviews;

  /// True for the reader's own profile, which gets edit affordances the public
  /// one must not.
  final bool mine;

  const SupporterActivity({
    required this.profile,
    this.joinedAt,
    this.reviews = const [],
    this.matchRatings = const [],
    this.coachReviews = const [],
    this.presidentReviews = const [],
    this.mine = false,
  });

  bool get silent =>
      reviews.isEmpty &&
      matchRatings.isEmpty &&
      coachReviews.isEmpty &&
      presidentReviews.isEmpty;

  /// Ratings that came with a reason. The number that separates somebody who
  /// scores in silence from somebody who argues.
  int get takeCount =>
      reviews.where((r) => (r.juriNotu ?? '').trim().isNotEmpty).length +
      matchRatings.where((r) => (r.note ?? '').trim().isNotEmpty).length +
      coachReviews.where((r) => (r.juriNotu ?? '').trim().isNotEmpty).length +
      presidentReviews
          .where((r) => (r.juriNotu ?? '').trim().isNotEmpty)
          .length;

  double? get averageScore {
    final all = [
      for (final r in reviews) r.genelPuan,
      for (final r in matchRatings) r.score,
      for (final r in coachReviews) r.genelPuan,
      for (final r in presidentReviews) r.genelPuan,
    ];
    if (all.isEmpty) return null;
    return all.reduce((a, b) => a + b) / all.length;
  }

  /// The clubs this supporter has actually spent their ratings on, most-rated
  /// first. Says more about who somebody watches than their badge does.
  List<String> ratedClubIds(String? Function(String appearanceId) clubOf) {
    final counts = <String, int>{};
    for (final r in reviews) {
      final club = clubOf(r.appearanceId);
      if (club != null) counts[club] = (counts[club] ?? 0) + 1;
    }
    final ids = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return ids;
  }
}

/// The boundary for reading other people's profiles.
///
/// Separate from [AccountGateway] on purpose: that one is about *being*
/// somebody, this one is about looking somebody up. A build with no server has
/// neither, and the profile screen falls back to the reader's own local state.
abstract class ProfileDirectory {
  /// One supporter and everything they have said. Throws [AccountFailure] when
  /// the server cannot be reached, so a screen can say so in Turkish.
  Future<SupporterActivity> activityFor(String userId);

  /// Supporters whose username starts with [query]. The directory is how a
  /// profile is found by anyone who has not already read one of its takes.
  Future<List<SupporterProfile>> search(String query, {int limit});
}

class SupabaseProfiles implements ProfileDirectory {
  final SupabaseClient client;
  SupabaseProfiles(this.client);

  static const _profileColumns = 'id, username, supported_club_id, created_at';

  @override
  Future<SupporterActivity> activityFor(String userId) async {
    try {
      final row = await client
          .from('profiles')
          .select(_profileColumns)
          .eq('id', userId)
          .maybeSingle();
      if (row == null) throw const AccountFailure('profileMissing');
      // Both lists are capped: a profile is a portrait of somebody's season,
      // not an archive, and an unbounded fetch on a busy account is a page
      // that never finishes loading on a phone.
      final reviews = await client
          .from('reviews')
          .select(
            'id, user_id, appearance_id, supporter_club_id, genel_puan, '
            'attributes, body, created_at, edited_at',
          )
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(200);
      final ratings = await client
          .from('match_reviews')
          .select(
            'id, user_id, match_id, supporter_club_id, score, body, '
            'created_at, edited_at',
          )
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(200);
      return SupporterActivity(
        profile: SupporterProfile.fromRow(row),
        joinedAt: DateTime.tryParse('${row['created_at']}'),
        mine: client.auth.currentUser?.id == userId,
        reviews: [
          for (final r in reviews)
            MatchReview(
              id: '${r['id']}',
              userId: '${r['user_id']}',
              appearanceId: '${r['appearance_id']}',
              genelPuan: (r['genel_puan'] as num).toDouble(),
              attributes: attributesOf(r['attributes']),
              juriNotu: r['body'] as String?,
              supporterClubId: '${r['supporter_club_id']}',
              createdAt: DateTime.parse(r['created_at'] as String),
              editedAt: r['edited_at'] == null
                  ? null
                  : DateTime.parse(r['edited_at'] as String),
            ),
        ],
        matchRatings: [
          for (final r in ratings)
            MatchRating(
              id: '${r['id']}',
              userId: '${r['user_id']}',
              matchId: '${r['match_id']}',
              score: (r['score'] as num).toDouble(),
              note: r['body'] as String?,
              supporterClubId: '${r['supporter_club_id']}',
              createdAt: DateTime.parse(r['created_at'] as String),
              editedAt: r['edited_at'] == null
                  ? null
                  : DateTime.parse(r['edited_at'] as String),
            ),
        ],
        coachReviews: await _staffCoachReviews(userId),
        presidentReviews: await _staffPresidentReviews(userId),
      );
    } on AccountFailure {
      rethrow;
    } catch (_) {
      throw const AccountFailure('authNetwork');
    }
  }

  Future<List<CoachReview>> _staffCoachReviews(String userId) async {
    try {
      final rows = await client
          .from('coach_reviews')
          .select(
            'id, user_id, assignment_id, supporter_club_id, genel_puan, '
            'attributes, body, created_at, edited_at',
          )
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(200);
      return [
        for (final r in rows)
          CoachReview(
            id: '${r['id']}',
            userId: '${r['user_id']}',
            assignmentId: '${r['assignment_id']}',
            genelPuan: (r['genel_puan'] as num).toDouble(),
            attributes: attributesOf(r['attributes']),
            juriNotu: r['body'] as String?,
            supporterClubId: '${r['supporter_club_id']}',
            createdAt: DateTime.parse(r['created_at'] as String),
            editedAt: r['edited_at'] == null
                ? null
                : DateTime.parse(r['edited_at'] as String),
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<List<PresidentReview>> _staffPresidentReviews(String userId) async {
    try {
      final rows = await client
          .from('president_reviews')
          .select(
            'id, user_id, term_id, supporter_club_id, genel_puan, '
            'attributes, body, created_at, edited_at',
          )
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(200);
      return [
        for (final r in rows)
          PresidentReview(
            id: '${r['id']}',
            userId: '${r['user_id']}',
            termId: '${r['term_id']}',
            genelPuan: (r['genel_puan'] as num).toDouble(),
            attributes: attributesOf(r['attributes']),
            juriNotu: r['body'] as String?,
            supporterClubId: '${r['supporter_club_id']}',
            createdAt: DateTime.parse(r['created_at'] as String),
            editedAt: r['edited_at'] == null
                ? null
                : DateTime.parse(r['edited_at'] as String),
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<SupporterProfile>> search(String query, {int limit = 30}) async {
    final term = query.trim().toLowerCase();
    try {
      final rows = await client
          .from('profiles')
          .select(_profileColumns)
          // Usernames are ASCII lower-case by constraint, so a prefix match
          // needs no locale handling and can use the unique index.
          .like('username', term.isEmpty ? '%' : '$term%')
          .order('username')
          .limit(limit);
      return [for (final row in rows) SupporterProfile.fromRow(row)];
    } catch (_) {
      throw const AccountFailure('authNetwork');
    }
  }
}
