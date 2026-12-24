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

  static AppearanceAggregate appearance({
    required PlayerAppearance appearance,
    required Iterable<MatchReview> communityReviews,
  }) {
    final all = eligible(
      communityReviews.where((r) => r.appearanceId == appearance.id),
    );
    final club = all
        .where((r) => r.supporterClubId == appearance.clubId)
        .toList();
    Map<String, PopulationScore> attrs(List<MatchReview> set) {
      final keys = {
        for (final r in set) ...r.attributes.keys,
        for (final a in appearance.template.attributes) a.key,
      };
      return {
        for (final key in keys)
          key: _score([
            for (final r in set)
              if (r.attributes[key] != null) r.attributes[key]!,
          ]),
      };
    }

    return AppearanceAggregate(
      genel: _score(all.map((r) => r.genelPuan)),
      club: _score(club.map((r) => r.genelPuan)),
      genelAttributes: attrs(all),
      clubAttributes: attrs(club),
    );
  }

  static SeasonAggregate season({
    required List<PlayerAppearance> appearances,
    required Iterable<MatchReview> communityReviews,
    required Map<String, Match> matches,
  }) {
    final finished = appearances
        .where(
          (a) =>
              a.verified &&
              (matches[a.matchId]?.reviewsOpen ?? false) &&
              a.played,
        )
        .toList();
    final eligibleApps = finished.where((a) => a.seasonEligible).toList();
    final byId = {for (final r in eligible(communityReviews)) r.id: r};
    final grouped = <String, List<MatchReview>>{};
    for (final r in byId.values) {
      (grouped[r.appearanceId] ??= []).add(r);
    }

    PopulationScore matchMean(
      PlayerAppearance app,
      bool Function(MatchReview) take,
    ) {
      final scores = [
        for (final r in grouped[app.id] ?? const <MatchReview>[])
          if (take(r)) r.genelPuan,
      ];
      if (scores.length < Thresholds.publish) {
        return PopulationScore(count: scores.length);
      }
      return _score(scores);
    }

    Map<String, PopulationScore> matchAttrs(
      PlayerAppearance app,
      bool Function(MatchReview) take,
    ) {
      final keys = {for (final a in app.template.attributes) a.key};
      final result = <String, PopulationScore>{};
      for (final key in keys) {
        final scores = [
          for (final r in grouped[app.id] ?? const <MatchReview>[])
            if (take(r) && r.attributes[key] != null) r.attributes[key]!,
        ];
        result[key] = scores.length < Thresholds.publish
            ? PopulationScore(count: scores.length)
            : _score(scores);
      }
      return result;
    }

    final qualifying = [
      for (final a in eligibleApps)
        if (matchMean(a, (_) => true).published) a,
    ];
    final genelMeans = [
      for (final a in qualifying) matchMean(a, (_) => true).mean!,
    ];

    final attrKeys = {
      for (final a in eligibleApps) ...a.template.attributes.map((x) => x.key),
    };
    final genelAttrs = <String, PopulationScore>{};
    for (final key in attrKeys) {
      final means = <double>[];
      for (final a in eligibleApps) {
        final score = matchAttrs(a, (_) => true)[key];
        if (score != null && score.published) means.add(score.mean!);
      }
      genelAttrs[key] = means.length < seasonScoreFloor
          ? PopulationScore(count: means.length)
          : _score(means);
    }

    final clubIds = {for (final a in eligibleApps) a.clubId};
    final spells = <ClubSpellSeason>[];
    for (final clubId in clubIds) {
      final spellApps = eligibleApps.where((a) => a.clubId == clubId).toList();
      final spellQualifying = [
        for (final a in spellApps)
          if (matchMean(a, (r) => r.supporterClubId == clubId).published) a,
      ];
      final means = [
        for (final a in spellQualifying)
          matchMean(a, (r) => r.supporterClubId == clubId).mean!,
      ];
      final attrs = <String, PopulationScore>{};
      for (final key in attrKeys) {
        final attrMeans = <double>[];
        for (final a in spellApps) {
          final score = matchAttrs(a, (r) => r.supporterClubId == clubId)[key];
          if (score != null && score.published) attrMeans.add(score.mean!);
        }
        attrs[key] = attrMeans.length < seasonScoreFloor
            ? PopulationScore(count: attrMeans.length)
            : _score(attrMeans);
      }
      spells.add(
        ClubSpellSeason(
          clubId: clubId,
          overall: means.length < seasonScoreFloor
              ? PopulationScore(count: means.length)
              : _score(means),
          attributes: attrs,
          eligibleAppearances: spellApps.length,
          qualifyingMatches: spellQualifying.length,
        ),
      );
    }

    return SeasonAggregate(
      genel: qualifying.length < seasonScoreFloor
          ? PopulationScore(count: qualifying.length)
          : _score(genelMeans),
      genelAttributes: genelAttrs,
      clubSpells: spells,
      eligibleAppearances: eligibleApps.length,
      qualifyingMatches: qualifying.length,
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

  /// One fixture, folded from every rating anybody gave it.
  ///
  /// [participants] are the two clubs that played: their stands always get a
  /// row, even an empty one, so a screen can say "no Fenerbahçe supporter has
  /// rated this yet" instead of silently omitting the question.
  static MatchAggregate match({
    required String matchId,
    required Iterable<MatchRating> ratings,
    Iterable<String> participants = const [],
  }) {
    final all = ratings.where((r) => r.valid && r.matchId == matchId).toList();
    final clubIds = {...participants, for (final r in all) r.supporterClubId};
    return MatchAggregate(
      genel: _score(all.map((r) => r.score)),
      byClub: {
        for (final clubId in clubIds)
          clubId: _score([
            for (final r in all)
              if (r.supporterClubId == clubId) r.score,
          ]),
      },
    );
  }

  /// The reader's own match ratings as a population of one. Used by the
  /// personal board that stands in until a crowd clears the thresholds.
  static PopulationScore personalMatches(Iterable<MatchRating> ratings) =>
      _score(ratings.map((r) => r.score));

  /// One coach in one fixture. Same two-number shape as a player appearance:
  /// the whole crowd, and the club's own supporters.
  static AppearanceAggregate coachAssignment({
    required CoachAssignment assignment,
    required Iterable<CoachReview> communityReviews,
  }) {
    final all = communityReviews
        .where((r) => r.valid && r.assignmentId == assignment.id)
        .toList();
    final club = all
        .where((r) => r.supporterClubId == assignment.clubId)
        .toList();
    Map<String, PopulationScore> attrs(List<CoachReview> set) {
      final keys = {
        for (final r in set) ...r.attributes.keys,
        for (final a in assignment.template.attributes) a.key,
      };
      return {
        for (final key in keys)
          key: _score([
            for (final r in set)
              if (r.attributes[key] != null) r.attributes[key]!,
          ]),
      };
    }

    return AppearanceAggregate(
      genel: _score(all.map((r) => r.genelPuan)),
      club: _score(club.map((r) => r.genelPuan)),
      genelAttributes: attrs(all),
      clubAttributes: attrs(club),
    );
  }

  /// A coach's season, folded from the fixtures they were responsible for.
  ///
  /// Every finished assignment is eligible: there are no minutes to verify
  /// and no cameo to exclude. The same publish and season floors as players
  /// still apply, so a one-match stint does not become a season score.
  static SeasonAggregate coachSeason({
    required List<CoachAssignment> assignments,
    required Iterable<CoachReview> communityReviews,
    required Map<String, Match> matches,
  }) {
    final eligibleApps = assignments
        .where((a) => matches[a.matchId]?.reviewsOpen ?? false)
        .toList();
    final grouped = <String, List<CoachReview>>{};
    for (final r in communityReviews.where((r) => r.valid)) {
      (grouped[r.assignmentId] ??= []).add(r);
    }

    PopulationScore matchMean(
      CoachAssignment app,
      bool Function(CoachReview) take,
    ) {
      final scores = [
        for (final r in grouped[app.id] ?? const <CoachReview>[])
          if (take(r)) r.genelPuan,
      ];
      if (scores.length < Thresholds.publish) {
        return PopulationScore(count: scores.length);
      }
      return _score(scores);
    }

    Map<String, PopulationScore> matchAttrs(
      CoachAssignment app,
      bool Function(CoachReview) take,
    ) {
      final keys = {for (final a in app.template.attributes) a.key};
      final result = <String, PopulationScore>{};
      for (final key in keys) {
        final scores = [
          for (final r in grouped[app.id] ?? const <CoachReview>[])
            if (take(r) && r.attributes[key] != null) r.attributes[key]!,
        ];
        result[key] = scores.length < Thresholds.publish
            ? PopulationScore(count: scores.length)
            : _score(scores);
      }
      return result;
    }

    final qualifying = [
      for (final a in eligibleApps)
        if (matchMean(a, (_) => true).published) a,
    ];
    final genelMeans = [
      for (final a in qualifying) matchMean(a, (_) => true).mean!,
    ];
    final attrKeys = {for (final a in AttributeCatalog.coach.attributes) a.key};
    final genelAttrs = <String, PopulationScore>{};
    for (final key in attrKeys) {
      final means = <double>[];
      for (final a in eligibleApps) {
        final score = matchAttrs(a, (_) => true)[key];
        if (score != null && score.published) means.add(score.mean!);
      }
      genelAttrs[key] = means.length < seasonScoreFloor
          ? PopulationScore(count: means.length)
          : _score(means);
    }

    final clubIds = {for (final a in eligibleApps) a.clubId};
    final spells = <ClubSpellSeason>[];
    for (final clubId in clubIds) {
      final spellApps = eligibleApps.where((a) => a.clubId == clubId).toList();
      final spellQualifying = [
        for (final a in spellApps)
          if (matchMean(a, (r) => r.supporterClubId == clubId).published) a,
      ];
      final means = [
        for (final a in spellQualifying)
          matchMean(a, (r) => r.supporterClubId == clubId).mean!,
      ];
      final attrs = <String, PopulationScore>{};
      for (final key in attrKeys) {
        final attrMeans = <double>[];
        for (final a in spellApps) {
          final score = matchAttrs(a, (r) => r.supporterClubId == clubId)[key];
          if (score != null && score.published) attrMeans.add(score.mean!);
        }
        attrs[key] = attrMeans.length < seasonScoreFloor
            ? PopulationScore(count: attrMeans.length)
            : _score(attrMeans);
      }
      spells.add(
        ClubSpellSeason(
          clubId: clubId,
          overall: means.length < seasonScoreFloor
              ? PopulationScore(count: means.length)
              : _score(means),
          attributes: attrs,
          eligibleAppearances: spellApps.length,
          qualifyingMatches: spellQualifying.length,
        ),
      );
    }

    return SeasonAggregate(
      genel: qualifying.length < seasonScoreFloor
          ? PopulationScore(count: qualifying.length)
          : _score(genelMeans),
      genelAttributes: genelAttrs,
      clubSpells: spells,
      eligibleAppearances: eligibleApps.length,
      qualifyingMatches: qualifying.length,
    );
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
    required Iterable<PresidentReview> communityReviews,
  }) {
    final all = communityReviews
        .where((r) => r.valid && r.termId == term.id)
        .toList();
    final club = all.where((r) => r.supporterClubId == term.clubId).toList();
    final keys = {
      for (final a in AttributeCatalog.president.attributes) a.key,
      for (final r in all) ...r.attributes.keys,
    };
    Map<String, PopulationScore> attrs(List<PresidentReview> set) => {
      for (final key in keys)
        key: _score([
          for (final r in set)
            if (r.attributes[key] != null) r.attributes[key]!,
        ]),
    };
    return AppearanceAggregate(
      genel: _score(all.map((r) => r.genelPuan)),
      club: _score(club.map((r) => r.genelPuan)),
      genelAttributes: attrs(all),
      clubAttributes: attrs(club),
    );
  }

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
