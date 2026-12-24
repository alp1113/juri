import 'match_models.dart';
import 'staff_models.dart';
import 'attributes.dart';
import 'thresholds.dart';
import 'models.dart';

class PopulationScore {
  final int count;
  final double? mean;

  /// Ratings bucketed into five 2-point bands (1–2.9, 3–4.9, … 9–10).
  /// The mean of a divided crowd is the one number nobody agrees with, so
  /// every surface that shows an average can also show the shape behind it.
  final List<int> distribution;
  const PopulationScore({
    required this.count,
    this.mean,
    this.distribution = const [0, 0, 0, 0, 0],
  });
  bool get empty => count == 0;
  bool get withheld => count >= 1 && count < Thresholds.publish;
  bool get lowSample =>
      count >= Thresholds.publish && count < Thresholds.lowSampleCeiling;
  bool get published => count >= Thresholds.publish;
  String get displayAverage => mean == null ? '—' : formatScore(mean!);

  /// Share of ratings sitting in the two extreme bands. High values mean the
  /// crowd split rather than converged, which the average alone hides.
  double get polarization {
    if (count == 0) return 0;
    return (distribution.first + distribution.last) / count;
  }

  bool get divided => published && polarization >= .5;

  static int bandOf(double score) =>
      ((score - 1) / 2).floor().clamp(0, 4).toInt();
}

/// Everything a score needs to know about one population's ratings of one
/// thing. The server keeps these totals; a build without a server folds them
/// from the ratings it holds. Either way the arithmetic below is the same.
class Tally {
  final int count;
  final double sum;
  final List<int> distribution;

  /// How many people scored each attribute, and what it came to.
  final Map<String, (int, double)> attributes;
  const Tally({
    this.count = 0,
    this.sum = 0,
    this.distribution = const [0, 0, 0, 0, 0],
    this.attributes = const {},
  });

  factory Tally.fold(Iterable<(double, Map<String, double>)> ratings) {
    var count = 0;
    var sum = 0.0;
    final bands = List.filled(5, 0);
    final attributes = <String, (int, double)>{};
    for (final (score, attrs) in ratings) {
      count++;
      sum += score;
      bands[PopulationScore.bandOf(score)]++;
      attrs.forEach((key, value) {
        final held = attributes[key] ?? (0, 0.0);
        attributes[key] = (held.$1 + 1, held.$2 + value);
      });
    }
    return Tally(
      count: count,
      sum: sum,
      distribution: List.unmodifiable(bands),
      attributes: attributes,
    );
  }

  PopulationScore get score => count == 0
      ? const PopulationScore(count: 0)
      : PopulationScore(
          count: count,
          mean: sum / count,
          distribution: distribution,
        );

  PopulationScore attribute(String key) => switch (attributes[key]) {
    (final n, final total) when n > 0 => PopulationScore(
      count: n,
      mean: total / n,
    ),
    _ => const PopulationScore(count: 0),
  };
}

/// One subject's tallies by population. [everyone] is the whole crowd; any
/// other key is that club's supporters.
typedef SubjectScores = Map<String, Tally>;
const everyone = '';

/// One row of the server's score table.
typedef ScoreRow = ({
  String kind,
  String subject,
  String population,
  Tally tally,
});

SubjectScores _foldSubject(
  Iterable<(String supporterClub, double score, Map<String, double> attributes)>
  ratings,
) {
  final list = ratings.toList();
  return {
    everyone: Tally.fold(list.map((r) => (r.$2, r.$3))),
    for (final club in {for (final r in list) r.$1})
      club: Tally.fold([
        for (final r in list)
          if (r.$1 == club) (r.$2, r.$3),
      ]),
  };
}

class AppearanceAggregate {
  final PopulationScore genel;
  final PopulationScore club;
  final Map<String, PopulationScore> genelAttributes;
  final Map<String, PopulationScore> clubAttributes;
  const AppearanceAggregate({
    required this.genel,
    required this.club,
    required this.genelAttributes,
    required this.clubAttributes,
  });
}

/// Full-season floor for appearing in a ranking. Early in a campaign nobody
/// has played five games yet, so the repository lowers this to the rounds
/// actually played; the "rated in at least half your appearances" rule keeps
/// doing the real work either way.
int get seasonRankingFloor => Thresholds.rankingMatches;
int get seasonScoreFloor => Thresholds.seasonMatches;

class ClubSpellSeason {
  final String clubId;
  final PopulationScore overall;
  final Map<String, PopulationScore> attributes;
  final int eligibleAppearances, qualifyingMatches;
  const ClubSpellSeason({
    required this.clubId,
    required this.overall,
    required this.attributes,
    required this.eligibleAppearances,
    required this.qualifyingMatches,
  });
  bool get ready => qualifyingMatches >= seasonScoreFloor;
  bool leaderboardReadyAt(int minimumMatches) =>
      qualifyingMatches >= minimumMatches &&
      eligibleAppearances > 0 &&
      qualifyingMatches * 2 >= eligibleAppearances;
  bool get leaderboardReady => leaderboardReadyAt(seasonRankingFloor);
}

class SeasonAggregate {
  final PopulationScore genel;
  final Map<String, PopulationScore> genelAttributes;
  final List<ClubSpellSeason> clubSpells;
  final int eligibleAppearances, qualifyingMatches;
  const SeasonAggregate({
    required this.genel,
    required this.genelAttributes,
    required this.clubSpells,
    required this.eligibleAppearances,
    required this.qualifyingMatches,
  });
  bool get ready => qualifyingMatches >= seasonScoreFloor;
  bool leaderboardReadyAt(int minimumMatches) =>
      qualifyingMatches >= minimumMatches &&
      eligibleAppearances > 0 &&
      qualifyingMatches * 2 >= eligibleAppearances;
  bool get leaderboardReady => leaderboardReadyAt(seasonRankingFloor);
  ClubSpellSeason? spell(String clubId) =>
      clubSpells.where((s) => s.clubId == clubId).firstOrNull;
}

class PersonalSeason {
  final PopulationScore overall;
  final Map<String, PopulationScore> attributes;
  final int eligibleRated;
  const PersonalSeason({
    required this.overall,
    required this.attributes,
    required this.eligibleRated,
  });
  bool get ready => eligibleRated >= seasonScoreFloor;
}

class CommunityAggregator {
  static PopulationScore _score(Iterable<double> values) {
    final list = values.toList();
    if (list.isEmpty) return const PopulationScore(count: 0);
    final buckets = List.filled(5, 0);
    for (final value in list) {
      buckets[PopulationScore.bandOf(value)]++;
    }
    return PopulationScore(
      count: list.length,
      mean: list.reduce((a, b) => a + b) / list.length,
      distribution: List.unmodifiable(buckets),
    );
  }

  static List<MatchReview> eligible(Iterable<MatchReview> reviews) =>
      reviews.where((r) => r.valid).toList();

  static SubjectScores foldReviews(Iterable<MatchReview> reviews) =>
      _foldSubject(
        eligible(
          reviews,
        ).map((r) => (r.supporterClubId, r.genelPuan, r.attributes)),
      );

  static SubjectScores foldCoachReviews(Iterable<CoachReview> reviews) =>
      _foldSubject(
        reviews
            .where((r) => r.valid)
            .map((r) => (r.supporterClubId, r.genelPuan, r.attributes)),
      );

  static SubjectScores foldPresidentReviews(
    Iterable<PresidentReview> reviews,
  ) => _foldSubject(
    reviews
        .where((r) => r.valid)
        .map((r) => (r.supporterClubId, r.genelPuan, r.attributes)),
  );

  static SubjectScores foldMatchRatings(Iterable<MatchRating> ratings) =>
      _foldSubject(
        ratings
            .where((r) => r.valid)
            .map((r) => (r.supporterClubId, r.score, const {})),
      );

  /// Two numbers for one subject: the whole crowd, and the stand of the club
  /// it belongs to.
  static AppearanceAggregate subject(
    SubjectScores scores, {
    required String clubId,
    required Iterable<String> attributeKeys,
  }) {
    Map<String, PopulationScore> attrs(Tally tally) => {
      for (final key in {...attributeKeys, ...tally.attributes.keys})
        key: tally.attribute(key),
    };
    final all = scores[everyone] ?? const Tally();
    final club = scores[clubId] ?? const Tally();
    return AppearanceAggregate(
      genel: all.score,
      club: club.score,
      genelAttributes: attrs(all),
      clubAttributes: attrs(club),
    );
  }

  static SeasonAggregate season({
    required List<PlayerAppearance> appearances,
    required Map<String, Match> matches,
    Iterable<MatchReview> communityReviews = const [],
    SubjectScores Function(String appearanceId)? scoresOf,
  }) {
    final grouped = <String, Map<String, MatchReview>>{};
    for (final r in communityReviews) {
      (grouped[r.appearanceId] ??= {})[r.id] = r;
    }
    final eligibleApps = [
      for (final a in appearances)
        if (a.verified &&
            (matches[a.matchId]?.reviewsOpen ?? false) &&
            a.played &&
            a.seasonEligible)
          a,
    ];
    return _season(
      [
        for (final a in eligibleApps)
          (
            clubId: a.clubId,
            keys: {for (final x in a.template.attributes) x.key},
            scores:
                scoresOf?.call(a.id) ??
                foldReviews(grouped[a.id]?.values ?? const []),
          ),
      ],
      attributeKeys: {
        for (final a in eligibleApps)
          ...a.template.attributes.map((x) => x.key),
      },
    );
  }

  /// A season is a mean of match means, never of raw ratings: one derby with
  /// a thousand voters must not outweigh ten quiet afternoons. A match counts
  /// once it clears the publishing threshold on its own.
  static SeasonAggregate _season(
    List<({String clubId, Set<String> keys, SubjectScores scores})> played, {
    required Set<String> attributeKeys,
  }) {
    PopulationScore meanOf(List<double> means) =>
        means.length < seasonScoreFloor
        ? PopulationScore(count: means.length)
        : _score(means);

    ({PopulationScore overall, Map<String, PopulationScore> attrs, int matches})
    fold(
      Iterable<({String clubId, Set<String> keys, SubjectScores scores})> set,
      String population,
    ) {
      final overall = <double>[];
      final attrs = {for (final key in attributeKeys) key: <double>[]};
      for (final subject in set) {
        final tally = subject.scores[population];
        if (tally == null) continue;
        if (tally.score.published) overall.add(tally.score.mean!);
        for (final key in subject.keys) {
          final score = tally.attribute(key);
          if (score.published) attrs[key]?.add(score.mean!);
        }
      }
      return (
        overall: meanOf(overall),
        attrs: {for (final e in attrs.entries) e.key: meanOf(e.value)},
        matches: overall.length,
      );
    }

    final all = fold(played, everyone);
    final spells = <ClubSpellSeason>[];
    for (final clubId in {for (final p in played) p.clubId}) {
      final spell = played.where((p) => p.clubId == clubId).toList();
      final club = fold(spell, clubId);
      spells.add(
        ClubSpellSeason(
          clubId: clubId,
          overall: club.overall,
          attributes: club.attrs,
          eligibleAppearances: spell.length,
          qualifyingMatches: club.matches,
        ),
      );
    }
    return SeasonAggregate(
      genel: all.overall,
      genelAttributes: all.attrs,
      clubSpells: spells,
      eligibleAppearances: played.length,
      qualifyingMatches: all.matches,
    );
  }

  static PersonalSeason personal({
    required List<PlayerAppearance> appearances,
    required Iterable<MatchReview> localReviews,
  }) {
    final byAppearance = {for (final r in localReviews) r.appearanceId: r};
    // Personal totals count every appearance the reader was allowed to rate.
    // The twenty-minute rule exists to stop a cameo skewing a crowd average;
    // dropping a rating the reader deliberately wrote from their own tally
    // just loses their work.
    final eligible = appearances
        .where((a) => a.reviewPermitted && byAppearance.containsKey(a.id))
        .toList();
    final overall = _score(eligible.map((a) => byAppearance[a.id]!.genelPuan));
    final keys = {
      for (final a in eligible) ...a.template.attributes.map((x) => x.key),
    };
    final attrs = <String, PopulationScore>{};
    for (final key in keys) {
      attrs[key] = _score([
        for (final a in eligible)
          if (byAppearance[a.id]!.attributes[key] != null)
            byAppearance[a.id]!.attributes[key]!,
      ]);
    }
    return PersonalSeason(
      overall: overall,
      attributes: attrs,
      eligibleRated: eligible.length,
    );
  }

  /// One fixture, from every rating anybody gave it.
  ///
  /// [participants] are the two clubs that played: their stands always get a
  /// row, even an empty one, so a screen can say "no Fenerbahçe supporter has
  /// rated this yet" instead of silently omitting the question.
  static MatchAggregate match(
    SubjectScores scores, {
    Iterable<String> participants = const [],
  }) => MatchAggregate(
    genel: (scores[everyone] ?? const Tally()).score,
    byClub: {
      for (final clubId in {...participants, ...scores.keys})
        if (clubId != everyone) clubId: (scores[clubId] ?? const Tally()).score,
    },
  );

  /// The reader's own match ratings as a population of one. Used by the
  /// personal board that stands in until a crowd clears the thresholds.
  static PopulationScore personalMatches(Iterable<MatchRating> ratings) =>
      _score(ratings.map((r) => r.score));

  /// A coach's season, folded from the fixtures they were responsible for.
  ///
  /// Every finished assignment is eligible: there are no minutes to verify
  /// and no cameo to exclude. The same publish and season floors as players
  /// still apply, so a one-match stint does not become a season score.
  static SeasonAggregate coachSeason({
    required List<CoachAssignment> assignments,
    required Map<String, Match> matches,
    Iterable<CoachReview> communityReviews = const [],
    SubjectScores Function(String assignmentId)? scoresOf,
  }) {
    final grouped = <String, List<CoachReview>>{};
    for (final r in communityReviews) {
      (grouped[r.assignmentId] ??= []).add(r);
    }
    final keys = {for (final a in AttributeCatalog.coach.attributes) a.key};
    return _season([
      for (final a in assignments)
        if (matches[a.matchId]?.reviewsOpen ?? false)
          (
            clubId: a.clubId,
            keys: keys,
            scores:
                scoresOf?.call(a.id) ??
                foldCoachReviews(grouped[a.id] ?? const []),
          ),
    ], attributeKeys: keys);
  }

  static PersonalSeason personalCoach({
    required List<CoachAssignment> assignments,
    required Iterable<CoachReview> localReviews,
    required Map<String, Match> matches,
  }) {
    final byId = {for (final r in localReviews) r.assignmentId: r};
    final eligible = assignments
        .where(
          (a) =>
              (matches[a.matchId]?.reviewsOpen ?? false) &&
              byId.containsKey(a.id),
        )
        .toList();
    final overall = _score(eligible.map((a) => byId[a.id]!.genelPuan));
    final keys = {for (final a in AttributeCatalog.coach.attributes) a.key};
    final attrs = <String, PopulationScore>{};
    for (final key in keys) {
      attrs[key] = _score([
        for (final a in eligible)
          if (byId[a.id]!.attributes[key] != null) byId[a.id]!.attributes[key]!,
      ]);
    }
    return PersonalSeason(
      overall: overall,
      attributes: attrs,
      eligibleRated: eligible.length,
    );
  }

  /// A president's term, folded from each user's *current* review.
  ///
  /// This is not an average of matches and not an average of monthly votes.
  /// Editing a review replaces it, so the crowd's score is the mean of the
  /// latest contribution from each person. Publication depends on how many
  /// people have spoken, not on a three-match floor that does not apply here.
  static AppearanceAggregate presidentTerm({
    required PresidentTerm term,
    Iterable<PresidentReview> communityReviews = const [],
    SubjectScores? scores,
  }) => subject(
    scores ??
        foldPresidentReviews(
          communityReviews.where((r) => r.termId == term.id),
        ),
    clubId: term.clubId,
    attributeKeys: AttributeCatalog.president.attributes.map((a) => a.key),
  );

  static PersonalSeason personalPresident({
    required PresidentTerm term,
    required PresidentReview? localReview,
  }) {
    if (localReview == null) {
      return const PersonalSeason(
        overall: PopulationScore(count: 0),
        attributes: {},
        eligibleRated: 0,
      );
    }
    return PersonalSeason(
      overall: _score([localReview.genelPuan]),
      attributes: {
        for (final a in AttributeCatalog.president.attributes)
          a.key: _score([
            if (localReview.attributes[a.key] != null)
              localReview.attributes[a.key]!,
          ]),
      },
      eligibleRated: 1,
    );
  }

  static String coverage(int rated, int eligible) => '$rated / $eligible';
}

/// What the ground thought of one fixture.
///
/// The same two-number shape the app uses everywhere else: the whole crowd,
/// and each stand on its own. A 1–0 win reads very differently from the two
/// ends of the ground, and averaging that away would lose the only thing the
/// product is about.
class MatchAggregate {
  final PopulationScore genel;
  final Map<String, PopulationScore> byClub;
  const MatchAggregate({required this.genel, required this.byClub});
  PopulationScore club(String clubId) =>
      byClub[clubId] ?? const PopulationScore(count: 0);

  /// How far apart the two sets of supporters landed, or null while either
  /// side is still below the publishing threshold. This is the number that
  /// says "same match, different stands" out loud.
  double? gapBetween(String a, String b) {
    final left = club(a), right = club(b);
    if (!left.published || !right.published) return null;
    return (left.mean! - right.mean!).abs();
  }
}
