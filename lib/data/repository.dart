import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'models.dart';
import 'match_models.dart';
import 'staff_models.dart';
import 'aggregation.dart';
import 'attributes.dart';
import 'stat_boards.dart';

abstract class FootballRepository {
  LeagueMeta get meta;
  MatchSourceMeta get matchMeta;
  List<Club> get clubs;
  List<Player> get players;
  List<Standing> get standings;
  List<Match> get matches;
  List<DemoIdentity> get demoUsers;
  List<MatchReview> get communityReviews;

  /// Replaces the ratings this device has seen from other supporters.
  ///
  /// Community scores were folded from a bundled file back when that file was
  /// the only source there was. It has always been empty in production, so
  /// every score said "henüz puanlanmadı" no matter how many people rated.
  /// The server holds the real ones; this is where they arrive.
  void adoptCommunityReviews(Iterable<MatchReview> reviews);

  /// Takes in score totals from the server: all of them the first time, then
  /// only the ones that moved. From the first call on, community scores come
  /// from here and the reviews this device holds are only for reading.
  void adoptCommunityScores(Iterable<ScoreRow> rows);

  /// Replaces the fixture verdicts this device has seen from other supporters.
  /// Same contract as [adoptCommunityReviews], for the other kind of rating.
  void adoptCommunityMatchRatings(Iterable<MatchRating> ratings);

  /// True when any bundled fixture is synthetic. Drives the demo labelling so
  /// real league data is never captioned as a mock-up, and vice versa.
  bool get hasDemoContent;
  Club club(String id);
  Player? player(String id);
  List<Player> squad(String clubId);
  Stadium? stadium(String clubId);
  Standing? standing(String clubId);
  List<CareerEntry> career(String playerId);
  List<Player> search(String query);
  List<Player> get valuedPlayers;
  Match? match(String id);
  List<Match> matchesForClub(String clubId);
  PlayerAppearance? appearance(String id);
  DemoIdentity? demoUser(String id);
  List<PlayerAppearance> appearancesForMatch(String matchId);
  List<PlayerAppearance> appearancesForPlayer(String playerId);
  List<MatchReview> reviewsForAppearance(String appearanceId);
  List<MatchRating> ratingsForMatch(String matchId);

  /// What the crowd made of one fixture, split by stand.
  MatchAggregate matchScores(String matchId);

  /// Finished fixtures ranked by the community verdict, best first. Only
  /// matches whose score has cleared the publishing threshold appear.
  List<(Match, MatchAggregate)> matchLeaderboard({String? supporterClubId});

  /// The same ranking built from one reader's own match ratings. Stands in
  /// while no crowd has cleared the thresholds, exactly as the player board
  /// falls back to [personalLeaderboard].
  List<(Match, MatchRating)> personalMatchLeaderboard(
    Iterable<MatchRating> localRatings,
  );
  AppearanceAggregate appearanceScores(PlayerAppearance appearance);
  SeasonAggregate seasonScores(String playerId);
  PlayerSeasonStats seasonStats(String playerId);
  List<(Player, SeasonAggregate)> leaderboard({String? clubId});

  /// How many rated matches a player needs before they can be ranked, given
  /// how far into the season the fixture data actually runs.
  int get rankingMinimumMatches;

  /// Season scorers, best first. Drives editorial surfaces that would
  /// otherwise need a hand-picked player id baked into the widget tree.
  List<(Player, PlayerSeasonStats)> topScorers({int limit = 5});

  /// One statistics board, ranked. [clubId] narrows it to a single squad.
  StatBoard statBoard(StatBoardDef def, {String? clubId, int? limit});

  /// A board for one rating attribute. Reads the community score where it has
  /// cleared its thresholds and falls back to [localReviews] otherwise, so
  /// the surface is never empty just because there is no crowd yet. The
  /// returned board states which of the two it is.
  OpinionBoard opinionBoard(
    OpinionBoardDef def, {
    Iterable<MatchReview> localReviews = const [],
    String? clubId,
    int? limit,
  });

  /// Ranking built from the reader's own saved reviews. The community board
  /// needs a crowd; this one only needs the person holding the phone.
  List<(Player, PersonalSeason)> personalLeaderboard(
    Iterable<MatchReview> localReviews,
  );

  List<Coach> get coaches;
  List<President> get presidents;
  Coach? coach(String id);
  President? president(String id);
  List<Coach> searchCoaches(String query);
  List<President> searchPresidents(String query);
  CoachAssignment? coachAssignment(String id);
  CoachAssignment? assignmentForMatchClub(String matchId, String clubId);
  List<CoachAssignment> assignmentsForMatch(String matchId);
  List<CoachAssignment> assignmentsForCoach(String coachId);
  CoachSpell? currentSpellForClub(String clubId);
  List<PresidentTerm> termsForPresident(String presidentId);
  List<PresidentTerm> termsForClub(String clubId);
  PresidentTerm? currentTermForClub(String clubId);
  List<CoachReview> reviewsForAssignment(String assignmentId);
  List<PresidentReview> reviewsForTerm(String termId);
  void adoptCommunityCoachReviews(Iterable<CoachReview> reviews);
  void adoptCommunityPresidentReviews(Iterable<PresidentReview> reviews);
  AppearanceAggregate coachAssignmentScores(CoachAssignment assignment);
  SeasonAggregate coachSeasonScores(String coachId);
  AppearanceAggregate presidentTermScores(PresidentTerm term);
}

/// Decoded off the UI isolate: [rawApp] and [rawPortraits] are the bundled
/// JSON strings. Parsing 2.4 MB on the platform thread cost a visible chunk
/// of every cold start.
Map<String, dynamic> _decodeAppData(List<String> payload) {
  final data = jsonDecode(payload[0]) as Map<String, dynamic>;
  final portraits = jsonDecode(payload[1]) as Map<String, dynamic>;
  for (final player in data['players'] as List) {
    final portrait = portraits['${(player as Map)['id']}'];
    if (portrait != null) player['photo_asset'] = portrait['asset'];
  }
  return data;
}

Map<String, dynamic> _decodeJson(String raw) =>
    jsonDecode(raw) as Map<String, dynamic>;

/// The league table, preferring the fixture file's own.
///
/// Standings move every matchday while squads and stadiums barely move at
/// all, so the table travels with the fixtures rather than with the slow
/// reference data. An older bundle that carries no table of its own still
/// falls back to the one in [app] rather than rendering an empty league.
List<Standing> _standings(
  Map<String, dynamic> app,
  Map<String, dynamic>? live,
) {
  final fresh = live?['standings'] as List?;
  final source = fresh != null && fresh.isNotEmpty
      ? fresh
      : app['standings'] as List;
  return List.unmodifiable(
    source.map((e) => Standing.fromJson(e)).toList()
      ..sort((a, b) => a.rank.compareTo(b.rank)),
  );
}

class LocalJsonDataSource {
  final AssetBundle bundle;
  LocalJsonDataSource({AssetBundle? bundle}) : bundle = bundle ?? rootBundle;

  Future<Map<String, dynamic>> load() async {
    final raw = await bundle.loadString('data/app.json');
    final portraits = await bundle.loadString('assets/portraits/manifest.json');
    return compute(_decodeAppData, [raw, portraits]);
  }

  Future<Map<String, dynamic>> loadMatches() async =>
      compute(_decodeJson, await bundle.loadString('data/matches.json'));

  Future<Map<String, dynamic>> loadStaff() async =>
      compute(_decodeJson, await bundle.loadString('data/staff.json'));
}

class LocalFootballRepository implements FootballRepository {
  @override
  final LeagueMeta meta;
  @override
  final MatchSourceMeta matchMeta;
  @override
  final List<Club> clubs;
  @override
  final List<Player> players;
  @override
  final List<Standing> standings;
  @override
  final List<Match> matches;
  @override
  final List<DemoIdentity> demoUsers;
  @override
  final List<MatchReview> communityReviews;
  @override
  final List<Coach> coaches;
  @override
  final List<President> presidents;

  /// Ratings fetched from the server. Kept apart from [communityReviews],
  /// which means *bundled* content and drives the demo labelling — folding
  /// real supporter ratings into it would caption them as a mock-up, which is
  /// the exact mistake this app has avoided everywhere else.
  List<MatchReview> _serverReviews = const [];

  /// Fixture verdicts fetched from the server, kept apart from bundled
  /// content for the same reason [_serverReviews] is.
  List<MatchRating> _serverMatchRatings = const [];

  /// Score totals by kind and subject. Null until a server has spoken, which
  /// is how a local build and its tests keep folding their own ratings.
  Map<String, Map<String, SubjectScores>>? _serverScores;

  SubjectScores _scores(
    String kind,
    String subject,
    SubjectScores Function() fold,
  ) => switch (_serverScores) {
    null => fold(),
    final held => held[kind]?[subject] ?? const {},
  };

  SubjectScores _appearanceTallies(String id) => _scores(
    'appearance',
    id,
    () => CommunityAggregator.foldReviews(_reviewsByAppearance[id] ?? const []),
  );
  SubjectScores _coachTallies(String id) => _scores(
    'coach',
    id,
    () => CommunityAggregator.foldCoachReviews(
      _reviewsByAssignment[id] ?? const [],
    ),
  );
  List<PlayerAppearance> get appearances =>
      List.unmodifiable(_appearances.values);
  final Map<String, Club> _clubs;
  final Map<String, Player> _players;
  final Map<String, Stadium> _stadiums;
  final Map<String, List<Player>> _squads = {};
  final Map<String, List<CareerEntry>> _careers = {};
  final Map<String, String> _searchIndex = {};
  final Map<String, Match> _matches;
  final Map<String, PlayerAppearance> _appearances;
  final Map<String, DemoIdentity> _users;
  final Map<String, List<PlayerAppearance>> _appearancesByMatch = {};
  final Map<String, List<PlayerAppearance>> _appearancesByPlayer = {};
  final Map<String, List<MatchReview>> _reviewsByAppearance = {};
  final Map<String, List<MatchRating>> _ratingsByMatch = {};
  final Map<String, List<Match>> _matchesByClub = {};
  final Map<String, PlayerSeasonStats> _record = {};
  final Map<String, PlayerAppearance> _appearanceByMatchPlayer = {};
  final Map<String, Club> _placeholderClubs = {};

  // These caches are cleared by adoptCommunityReviews and at no other time:
  // community ratings change only when a fetch brings new ones in. Personal
  // reviews are aggregated separately and deliberately stay out of them.
  // Stat boards are folded from fixtures, not opinions, so they survive.
  final Map<String, AppearanceAggregate> _appearanceCache = {};
  final Map<String, SeasonAggregate> _seasonCache = {};
  final Map<String, List<(Player, SeasonAggregate)>> _leaderboardCache = {};
  final Map<String, StatBoard> _statBoardCache = {};
  final Map<String, MatchAggregate> _matchScoreCache = {};
  final Map<String, List<(Match, MatchAggregate)>> _matchBoardCache = {};
  final Map<String, AppearanceAggregate> _coachAssignmentCache = {};
  final Map<String, SeasonAggregate> _coachSeasonCache = {};
  final Map<String, AppearanceAggregate> _presidentTermCache = {};

  final Map<String, Coach> _coaches = {};
  final Map<String, President> _presidents = {};
  final Map<String, CoachSpell> _spells = {};
  final Map<String, PresidentTerm> _terms = {};
  final Map<String, CoachAssignment> _assignments = {};
  final Map<String, List<CoachAssignment>> _assignmentsByMatch = {};
  final Map<String, List<CoachAssignment>> _assignmentsByCoach = {};
  final Map<String, List<PresidentTerm>> _termsByPresident = {};
  final Map<String, List<PresidentTerm>> _termsByClub = {};
  final Map<String, List<CoachReview>> _reviewsByAssignment = {};
  final Map<String, List<PresidentReview>> _reviewsByTerm = {};
  List<CoachReview> _serverCoachReviews = const [];
  List<PresidentReview> _serverPresidentReviews = const [];
  final Map<String, String> _coachSearch = {};
  final Map<String, String> _presidentSearch = {};

  LocalFootballRepository.fromJson(
    Map<String, dynamic> j, {
    Map<String, dynamic>? demo,
    Map<String, dynamic>? matchData,
    Map<String, dynamic>? staffData,
  }) : meta = LeagueMeta.fromJson(j['meta']),
       matchMeta = MatchSourceMeta.fromJson(
         (matchData ?? demo)?['meta'] as Map<String, dynamic>?,
       ),
       clubs = List.unmodifiable(
         (j['clubs'] as List).map((e) => Club.fromJson(e)),
       ),
       players = List.unmodifiable(
         (j['players'] as List).map((e) => Player.fromJson(e)),
       ),
       standings = _standings(j, matchData ?? demo),
       matches = List.unmodifiable([
         for (final e in (matchData ?? demo)?['matches'] as List? ?? [])
           Match.fromJson(e as Map<String, dynamic>),
       ]),
       demoUsers = List.unmodifiable([
         for (final e in (matchData ?? demo)?['users'] as List? ?? [])
           DemoIdentity.fromJson(e as Map<String, dynamic>),
       ]),
       communityReviews = List.unmodifiable([
         for (final e in (matchData ?? demo)?['reviews'] as List? ?? [])
           MatchReview.fromJson(e as Map<String, dynamic>),
       ]),
       coaches = List.unmodifiable([
         for (final e in staffData?['coaches'] as List? ?? [])
           Coach.fromJson(e as Map<String, dynamic>),
       ]),
       presidents = List.unmodifiable([
         for (final e in staffData?['presidents'] as List? ?? [])
           President.fromJson(e as Map<String, dynamic>),
       ]),
       _clubs = {},
       _players = {},
       _stadiums = {},
       _matches = {},
       _appearances = {},
       _users = {} {
    for (final c in clubs) {
      _clubs[c.id] = c;
    }
    for (final p in players) {
      _players[p.id] = p;
      (_squads[p.clubId] ??= []).add(p);
      _searchIndex[p.id] = normalizeSearch('${p.name} ${club(p.clubId).name}');
    }
    for (final raw in j['stadiums']) {
      final s = Stadium.fromJson(raw);
      _stadiums[s.clubId] = s;
    }
    for (final raw in j['career']) {
      final c = CareerEntry.fromJson(raw);
      if (c.team.isNotEmpty) {
        (_careers[c.playerId] ??= []).add(c);
      }
    }
    for (final m in matches) {
      _matches[m.id] = m;
      (_matchesByClub[m.homeClubId] ??= []).add(m);
      (_matchesByClub[m.awayClubId] ??= []).add(m);
    }

    // A bench list without substitution data cannot tell us who actually came
    // on. Where an event proves a named substitute played, upgrade the
    // evidence; everyone else stays explicitly unconfirmed rather than being
    // silently counted or silently dropped.
    for (final raw in (matchData ?? demo)?['appearances'] as List? ?? []) {
      final parsed = PlayerAppearance.fromJson(raw as Map<String, dynamic>);
      final a =
          parsed.participationUnknown &&
              (_matches[parsed.matchId]?.hasEventFor(parsed.playerId) ?? false)
          ? parsed.copyWith(evidence: ParticipationEvidence.event)
          : parsed;
      _appearances[a.id] = a;
      (_appearancesByMatch[a.matchId] ??= []).add(a);
      (_appearancesByPlayer[a.playerId] ??= []).add(a);
      _appearanceByMatchPlayer['${a.matchId}|${a.playerId}'] = a;
    }
    _buildSeasonRecord();
    for (final u in demoUsers) {
      _users[u.id] = u;
    }
    _indexCommunityReviews();
    for (final list in _appearancesByMatch.values) {
      list.sort((a, b) {
        int rank(PlayerAppearance x) => switch (x.role) {
          AppearanceRole.starter => 0,
          AppearanceRole.substitute => x.played ? 1 : 2,
          AppearanceRole.unusedSubstitute => 3,
        };
        final byRank = rank(a).compareTo(rank(b));
        if (byRank != 0) return byRank;
        return (player(a.playerId)?.name ?? '').compareTo(
          player(b.playerId)?.name ?? '',
        );
      });
    }
    for (final list in _appearancesByPlayer.values) {
      list.sort(
        (a, b) => (_matches[b.matchId]?.kickoff ?? DateTime(1900)).compareTo(
          _matches[a.matchId]?.kickoff ?? DateTime(1900),
        ),
      );
    }
    for (final list in _matchesByClub.values) {
      list.sort((a, b) => b.kickoff.compareTo(a.kickoff));
    }
    _indexStaff(staffData);
  }

  static Future<LocalFootballRepository> load() async {
    final source = LocalJsonDataSource();
    final data = await source.load();
    final matchData = await source.loadMatches();
    final staffData = await source.loadStaff();
    return LocalFootballRepository.fromJson(
      data,
      matchData: matchData,
      staffData: staffData,
    );
  }

  @override
  void adoptCommunityReviews(Iterable<MatchReview> reviews) {
    _serverReviews = List.unmodifiable(reviews);
    _indexCommunityReviews();
    _appearanceCache.clear();
    _seasonCache.clear();
    _leaderboardCache.clear();
  }

  @override
  void adoptCommunityScores(Iterable<ScoreRow> rows) {
    final held = _serverScores ??= {};
    for (final row in rows) {
      ((held[row.kind] ??= {})[row.subject] ??= {})[row.population] = row.tally;
    }
    _appearanceCache.clear();
    _seasonCache.clear();
    _leaderboardCache.clear();
    _matchScoreCache.clear();
    _matchBoardCache.clear();
    _coachAssignmentCache.clear();
    _coachSeasonCache.clear();
    _presidentTermCache.clear();
  }

  @override
  void adoptCommunityMatchRatings(Iterable<MatchRating> ratings) {
    _serverMatchRatings = List.unmodifiable(ratings);
    _indexMatchRatings();
    _matchScoreCache.clear();
    _matchBoardCache.clear();
  }

  @override
  void adoptCommunityCoachReviews(Iterable<CoachReview> reviews) {
    _serverCoachReviews = List.unmodifiable(reviews);
    _indexCoachReviews();
    _coachAssignmentCache.clear();
    _coachSeasonCache.clear();
  }

  @override
  void adoptCommunityPresidentReviews(Iterable<PresidentReview> reviews) {
    _serverPresidentReviews = List.unmodifiable(reviews);
    _indexPresidentReviews();
    _presidentTermCache.clear();
  }

  void _indexMatchRatings() {
    _ratingsByMatch.clear();
    for (final r in _serverMatchRatings) {
      (_ratingsByMatch[r.matchId] ??= []).add(r);
    }
  }

  void _indexCommunityReviews() {
    _reviewsByAppearance.clear();
    for (final r in [...communityReviews, ..._serverReviews]) {
      (_reviewsByAppearance[r.appearanceId] ??= []).add(r);
    }
  }

  @override
  bool get hasDemoContent =>
      matches.any((m) => m.isDemo) || communityReviews.isNotEmpty;

  /// Never throws on unmapped identifiers. A single stale club reference in a
  /// scraped file used to take down app start-up with a null-check error.
  @override
  Club club(String id) =>
      _clubs[id] ?? (_placeholderClubs[id] ??= Club.unknown(id));

  @override
  Player? player(String id) => _players[id];
  @override
  List<Player> squad(String clubId) => List.unmodifiable(_squads[clubId] ?? []);
  @override
  Stadium? stadium(String clubId) => _stadiums[clubId];
  @override
  Standing? standing(String clubId) =>
      standings.where((s) => s.clubId == clubId).firstOrNull;
  @override
  List<CareerEntry> career(String playerId) {
    final entries = List<CareerEntry>.of(_careers[playerId] ?? [])
      ..sort(
        (a, b) =>
            (a.date ?? DateTime(1900)).compareTo(b.date ?? DateTime(1900)),
      );
    final result = <CareerEntry>[];
    for (final entry in entries) {
      if (result.isEmpty || result.last.team != entry.team) result.add(entry);
    }
    return List.unmodifiable(result);
  }

  @override
  List<Player> search(String query) {
    final q = normalizeSearch(query.trim());
    if (q.isEmpty) return players;
    return players.where((p) => _searchIndex[p.id]!.contains(q)).toList();
  }

  @override
  List<Player> get valuedPlayers => players
      .where((p) => p.marketValue != null && p.marketValue! > 0)
      .toList();

  @override
  Match? match(String id) => _matches[id];
  @override
  List<Match> matchesForClub(String clubId) =>
      List.unmodifiable(_matchesByClub[clubId] ?? const []);
  @override
  PlayerAppearance? appearance(String id) => _appearances[id];
  @override
  DemoIdentity? demoUser(String id) => _users[id];
  @override
  List<PlayerAppearance> appearancesForMatch(String matchId) =>
      List.unmodifiable(_appearancesByMatch[matchId] ?? const []);
  @override
  List<PlayerAppearance> appearancesForPlayer(String playerId) =>
      List.unmodifiable(_appearancesByPlayer[playerId] ?? const []);
  @override
  List<MatchReview> reviewsForAppearance(String appearanceId) =>
      List.unmodifiable(_reviewsByAppearance[appearanceId] ?? const []);

  @override
  List<MatchRating> ratingsForMatch(String matchId) =>
      List.unmodifiable(_ratingsByMatch[matchId] ?? const []);

  @override
  MatchAggregate matchScores(String matchId) =>
      _matchScoreCache[matchId] ??= CommunityAggregator.match(
        _scores(
          'match',
          matchId,
          () => CommunityAggregator.foldMatchRatings(
            _ratingsByMatch[matchId] ?? const [],
          ),
        ),
        participants: [
          ?_matches[matchId]?.homeClubId,
          ?_matches[matchId]?.awayClubId,
        ],
      );

  @override
  List<(Match, MatchAggregate)> matchLeaderboard({String? supporterClubId}) =>
      _matchBoardCache[supporterClubId ?? ''] ??= _buildMatchBoard(
        supporterClubId,
      );

  List<(Match, MatchAggregate)> _buildMatchBoard(String? supporterClubId) {
    final rows = <(Match, MatchAggregate)>[];
    for (final match in matches) {
      if (match.status != MatchStatus.finished) continue;
      final scores = matchScores(match.id);
      final score = supporterClubId == null
          ? scores.genel
          : scores.club(supporterClubId);
      if (!score.published) continue;
      rows.add((match, scores));
    }
    double mean((Match, MatchAggregate) row) => supporterClubId == null
        ? row.$2.genel.mean!
        : row.$2.club(supporterClubId).mean!;
    rows.sort((a, b) {
      final byScore = mean(b).compareTo(mean(a));
      // A tie goes to the fixture more people watched, then to the newer one:
      // two 8,0s are not equally well established.
      if (byScore != 0) return byScore;
      final left = supporterClubId == null
          ? a.$2.genel.count
          : a.$2.club(supporterClubId).count;
      final right = supporterClubId == null
          ? b.$2.genel.count
          : b.$2.club(supporterClubId).count;
      final byCount = right.compareTo(left);
      return byCount != 0 ? byCount : b.$1.kickoff.compareTo(a.$1.kickoff);
    });
    return List.unmodifiable(rows);
  }

  @override
  List<(Match, MatchRating)> personalMatchLeaderboard(
    Iterable<MatchRating> localRatings,
  ) {
    final rows = <(Match, MatchRating)>[];
    for (final rating in localRatings) {
      final match = _matches[rating.matchId];
      if (match == null) continue;
      rows.add((match, rating));
    }
    rows.sort((a, b) {
      final byScore = b.$2.score.compareTo(a.$2.score);
      return byScore != 0 ? byScore : b.$1.kickoff.compareTo(a.$1.kickoff);
    });
    return List.unmodifiable(rows);
  }

  @override
  AppearanceAggregate appearanceScores(PlayerAppearance appearance) =>
      _appearanceCache[appearance.id] ??= CommunityAggregator.subject(
        _appearanceTallies(appearance.id),
        clubId: appearance.clubId,
        attributeKeys: appearance.template.attributes.map((a) => a.key),
      );

  /// Folds the fixture feed into one stat line per player.
  ///
  /// Appearances carry the workload and the keeper numbers; the match events
  /// carry the goals, assists and cards. Both passes read finished matches
  /// only, and only appearances the feed proves were played, so a named
  /// substitute nobody confirmed entering never lands in a season total.
  void _buildSeasonRecord() {
    for (final entry in _appearancesByPlayer.entries) {
      var stats = const PlayerSeasonStats();
      for (final a in entry.value) {
        final match = _matches[a.matchId];
        if (match == null ||
            match.status != MatchStatus.finished ||
            !a.played) {
          continue;
        }
        final keeper = a.templateId == AttributeCatalog.goalkeeperId;
        // A clean sheet belongs to a keeper who was there for the whole game.
        // Splitting one between two keepers would credit a shutout to someone
        // who watched half of it from the bench.
        final fullMatch = a.minutesKnown && a.minutes! >= 90;
        final conceded = match.concededBy(a.clubId);
        stats = stats.plus(
          matches: 1,
          starts: a.role == AppearanceRole.starter ? 1 : 0,
          substituteMatches: a.role == AppearanceRole.substitute ? 1 : 0,
          minutes: a.minutesKnown ? a.minutes! : 0,
          timedMatches: a.minutesKnown ? 1 : 0,
          keeperMatches: keeper ? 1 : 0,
          keeperFullMatches: keeper && fullMatch ? 1 : 0,
          cleanSheets: keeper && fullMatch && conceded == 0 ? 1 : 0,
          conceded: keeper && conceded != null ? conceded : 0,
        );
      }
      _record[entry.key] = stats;
    }
    for (final match in _matches.values) {
      if (match.status != MatchStatus.finished) continue;
      for (final e in match.events) {
        final current = _record[e.playerId] ?? const PlayerSeasonStats();
        // Goals carry the assisting player as a field and the feed also emits
        // a standalone assist event for the same pass. Only the event is
        // counted, or every assist would be recorded twice.
        final fromBench =
            _appearanceByMatchPlayer['${match.id}|${e.playerId}']?.role ==
            AppearanceRole.substitute;
        _record[e.playerId] = current.plus(
          goals: e.isGoal ? 1 : 0,
          assists: e.isAssist ? 1 : 0,
          ownGoals: e.isOwnGoal ? 1 : 0,
          yellows: e.isYellow ? 1 : 0,
          reds: e.isRed ? 1 : 0,
          substituteGoals: fromBench && e.isGoal ? 1 : 0,
          substituteAssists: fromBench && e.isAssist ? 1 : 0,
        );
      }
    }
  }

  @override
  PlayerSeasonStats seasonStats(String playerId) =>
      _record[playerId] ?? const PlayerSeasonStats();

  /// Every player the fixture feed knows, paired with their season line.
  Iterable<(Player, PlayerSeasonStats)> _statEntries(String? clubId) sync* {
    for (final entry in _record.entries) {
      final player = this.player(entry.key);
      if (player == null) continue;
      if (clubId != null && player.clubId != clubId) continue;
      yield (player, entry.value);
    }
  }

  @override
  StatBoard statBoard(StatBoardDef def, {String? clubId, int? limit}) =>
      _statBoardCache['${def.id}|${clubId ?? ''}|${limit ?? ''}'] ??=
          StatBoard.build(def, _statEntries(clubId), limit: limit);

  /// Whether this player was ever rated under [templateId]. Both templates
  /// carry a `pas` attribute, so without this filter a keeper's distribution
  /// score would land in the outfield passing board and outrank a midfielder
  /// on a question nobody was asked.
  bool _ratedUnder(String playerId, String templateId) =>
      _appearancesByPlayer[playerId]?.any((a) => a.templateId == templateId) ??
      false;

  @override
  OpinionBoard opinionBoard(
    OpinionBoardDef def, {
    Iterable<MatchReview> localReviews = const [],
    String? clubId,
    int? limit,
  }) {
    final community = <(Player, PopulationScore)>[];
    for (final playerId in _appearancesByPlayer.keys) {
      final player = this.player(playerId);
      if (player == null) continue;
      if (clubId != null && player.clubId != clubId) continue;
      if (!_ratedUnder(playerId, def.templateId)) continue;
      final season = seasonScores(playerId);
      if (!season.leaderboardReadyAt(rankingMinimumMatches)) continue;
      final score = season.genelAttributes[def.attributeKey];
      if (score == null || !score.published) continue;
      community.add((player, score));
    }
    if (community.isNotEmpty) {
      return OpinionBoard.build(def, community, personal: false, limit: limit);
    }
    // No crowd has cleared the thresholds yet. Rank the reader's own ratings
    // rather than showing an empty board, and say which one this is.
    final byPlayer = <String, List<MatchReview>>{};
    for (final review in localReviews) {
      final appearance = _appearances[review.appearanceId];
      if (appearance == null) continue;
      if (appearance.templateId != def.templateId) continue;
      (byPlayer[appearance.playerId] ??= []).add(review);
    }
    final personal = <(Player, PopulationScore)>[];
    byPlayer.forEach((playerId, reviews) {
      final player = this.player(playerId);
      if (player == null) return;
      if (clubId != null && player.clubId != clubId) return;
      final season = CommunityAggregator.personal(
        appearances: _appearancesByPlayer[playerId] ?? const [],
        localReviews: reviews,
      );
      final score = season.attributes[def.attributeKey];
      if (score == null || score.mean == null) return;
      personal.add((player, score));
    });
    return OpinionBoard.build(def, personal, personal: true, limit: limit);
  }

  @override
  List<(Player, PlayerSeasonStats)> topScorers({int limit = 5}) {
    final rows = <(Player, PlayerSeasonStats)>[];
    _record.forEach((playerId, record) {
      final player = this.player(playerId);
      if (player == null || record.goals == 0) return;
      rows.add((player, seasonStats(playerId)));
    });
    rows.sort((a, b) {
      final byGoals = b.$2.goals.compareTo(a.$2.goals);
      if (byGoals != 0) return byGoals;
      final byAssists = b.$2.assists.compareTo(a.$2.assists);
      return byAssists != 0 ? byAssists : a.$1.name.compareTo(b.$1.name);
    });
    return List.unmodifiable(rows.take(limit));
  }

  @override
  SeasonAggregate seasonScores(String playerId) =>
      _seasonCache[playerId] ??= CommunityAggregator.season(
        appearances: _appearancesByPlayer[playerId] ?? const [],
        scoresOf: _appearanceTallies,
        matches: _matches,
      );

  @override
  int get rankingMinimumMatches {
    final played = <String, int>{};
    for (final m in matches) {
      if (m.status != MatchStatus.finished) continue;
      played[m.homeClubId] = (played[m.homeClubId] ?? 0) + 1;
      played[m.awayClubId] = (played[m.awayClubId] ?? 0) + 1;
    }
    final rounds = played.values.fold<int>(0, (a, b) => a > b ? a : b);
    // Never below the season-score floor, never above the full-season rule.
    return rounds - 1 < seasonScoreFloor
        ? seasonScoreFloor
        : (rounds - 1 > seasonRankingFloor ? seasonRankingFloor : rounds - 1);
  }

  @override
  List<(Player, SeasonAggregate)> leaderboard({String? clubId}) =>
      _leaderboardCache[clubId ?? ''] ??= _buildLeaderboard(clubId);

  List<(Player, SeasonAggregate)> _buildLeaderboard(String? clubId) {
    final rows = <(Player, SeasonAggregate)>[];
    for (final playerId in _appearancesByPlayer.keys) {
      final player = this.player(playerId);
      if (player == null) continue;
      final season = seasonScores(playerId);
      final minimum = rankingMinimumMatches;
      if (clubId == null) {
        if (!season.leaderboardReadyAt(minimum) || !season.genel.published) {
          continue;
        }
        rows.add((player, season));
      } else {
        final spell = season.spell(clubId);
        if (spell == null ||
            !spell.leaderboardReadyAt(minimum) ||
            !spell.overall.published) {
          continue;
        }
        rows.add((player, season));
      }
    }
    rows.sort((a, b) {
      final left = clubId == null
          ? a.$2.genel.mean!
          : a.$2.spell(clubId)!.overall.mean!;
      final right = clubId == null
          ? b.$2.genel.mean!
          : b.$2.spell(clubId)!.overall.mean!;
      return right.compareTo(left);
    });
    return List.unmodifiable(rows);
  }

  @override
  List<(Player, PersonalSeason)> personalLeaderboard(
    Iterable<MatchReview> localReviews,
  ) {
    final byPlayer = <String, List<MatchReview>>{};
    for (final review in localReviews) {
      final appearance = _appearances[review.appearanceId];
      if (appearance == null) continue;
      (byPlayer[appearance.playerId] ??= []).add(review);
    }
    final rows = <(Player, PersonalSeason)>[];
    byPlayer.forEach((playerId, reviews) {
      final player = this.player(playerId);
      if (player == null) return;
      final season = CommunityAggregator.personal(
        appearances: _appearancesByPlayer[playerId] ?? const [],
        localReviews: reviews,
      );
      if (season.overall.mean == null) return;
      rows.add((player, season));
    });
    rows.sort((a, b) {
      final byScore = b.$2.overall.mean!.compareTo(a.$2.overall.mean!);
      return byScore != 0
          ? byScore
          : b.$2.overall.count.compareTo(a.$2.overall.count);
    });
    return rows;
  }

  void _indexStaff(Map<String, dynamic>? staffData) {
    for (final c in coaches) {
      _coaches[c.id] = c;
      _coachSearch[c.id] = normalizeSearch(c.name);
    }
    for (final p in presidents) {
      _presidents[p.id] = p;
      _presidentSearch[p.id] = normalizeSearch(p.name);
    }
    for (final raw in staffData?['coach_spells'] as List? ?? []) {
      final spell = CoachSpell.fromJson(raw as Map<String, dynamic>);
      _spells[spell.id] = spell;
    }
    for (final raw in staffData?['president_terms'] as List? ?? []) {
      final term = PresidentTerm.fromJson(raw as Map<String, dynamic>);
      _terms[term.id] = term;
      (_termsByPresident[term.presidentId] ??= []).add(term);
      (_termsByClub[term.clubId] ??= []).add(term);
    }
    for (final list in _termsByPresident.values) {
      list.sort(
        (a, b) =>
            (b.start ?? DateTime(1900)).compareTo(a.start ?? DateTime(1900)),
      );
    }
    for (final list in _termsByClub.values) {
      list.sort(
        (a, b) =>
            (b.start ?? DateTime(1900)).compareTo(a.start ?? DateTime(1900)),
      );
    }
    final overrides = <String, CoachAssignmentOverride>{
      for (final raw in staffData?['coach_assignment_overrides'] as List? ?? [])
        '${(raw as Map)['matchId']}|${raw['clubId']}':
            CoachAssignmentOverride.fromJson(raw as Map<String, dynamic>),
    };
    for (final match in matches) {
      for (final clubId in [match.homeClubId, match.awayClubId]) {
        final key = '${match.id}|$clubId';
        final override = overrides[key];
        final spell = _spellCovering(clubId, match.kickoff);
        final coachId = override?.coachId ?? spell?.coachId;
        if (coachId == null || !_coaches.containsKey(coachId)) continue;
        final assignment = CoachAssignment(
          id: CoachAssignment.idFor(match.id, clubId),
          matchId: match.id,
          clubId: clubId,
          coachId: coachId,
          spellId: spell?.id ?? 'override-$key',
          interim: override?.interim ?? spell?.interim ?? false,
          onTouchline: override?.onTouchline ?? true,
        );
        _assignments[assignment.id] = assignment;
        (_assignmentsByMatch[match.id] ??= []).add(assignment);
        (_assignmentsByCoach[coachId] ??= []).add(assignment);
      }
    }
    for (final list in _assignmentsByCoach.values) {
      list.sort(
        (a, b) => (_matches[b.matchId]?.kickoff ?? DateTime(1900)).compareTo(
          _matches[a.matchId]?.kickoff ?? DateTime(1900),
        ),
      );
    }
  }

  DateTime get _datasetNow {
    DateTime? latest;
    for (final m in matches) {
      if (latest == null || m.kickoff.isAfter(latest)) latest = m.kickoff;
    }
    return latest ?? DateTime.now();
  }

  CoachSpell? _spellCovering(String clubId, DateTime kickoff) {
    final hits = [
      for (final spell in _spells.values)
        if (spell.clubId == clubId && spell.covers(kickoff)) spell,
    ];
    if (hits.isEmpty) return null;
    hits.sort(
      (a, b) =>
          (b.start ?? DateTime(1900)).compareTo(a.start ?? DateTime(1900)),
    );
    return hits.first;
  }

  void _indexCoachReviews() {
    _reviewsByAssignment.clear();
    for (final r in _serverCoachReviews) {
      (_reviewsByAssignment[r.assignmentId] ??= []).add(r);
    }
  }

  void _indexPresidentReviews() {
    _reviewsByTerm.clear();
    for (final r in _serverPresidentReviews) {
      (_reviewsByTerm[r.termId] ??= []).add(r);
    }
  }

  @override
  Coach? coach(String id) => _coaches[id];
  @override
  President? president(String id) => _presidents[id];

  @override
  List<Coach> searchCoaches(String query) {
    final q = normalizeSearch(query.trim());
    if (q.isEmpty) return coaches;
    return [
      for (final c in coaches)
        if (_coachSearch[c.id]!.contains(q) ||
            normalizeSearch(club(_clubOfCoach(c.id)).name).contains(q))
          c,
    ];
  }

  String _clubOfCoach(String coachId) {
    final current = [
      for (final a in _assignmentsByCoach[coachId] ?? const <CoachAssignment>[])
        a.clubId,
    ];
    return current.isEmpty ? '' : current.first;
  }

  @override
  List<President> searchPresidents(String query) {
    final q = normalizeSearch(query.trim());
    if (q.isEmpty) return presidents;
    return [
      for (final p in presidents)
        if (_presidentSearch[p.id]!.contains(q) ||
            _termsByPresident[p.id]?.any(
                  (t) => normalizeSearch(club(t.clubId).name).contains(q),
                ) ==
                true)
          p,
    ];
  }

  @override
  CoachAssignment? coachAssignment(String id) => _assignments[id];
  @override
  CoachAssignment? assignmentForMatchClub(String matchId, String clubId) =>
      _assignments[CoachAssignment.idFor(matchId, clubId)];
  @override
  List<CoachAssignment> assignmentsForMatch(String matchId) =>
      List.unmodifiable(_assignmentsByMatch[matchId] ?? const []);
  @override
  List<CoachAssignment> assignmentsForCoach(String coachId) =>
      List.unmodifiable(_assignmentsByCoach[coachId] ?? const []);

  @override
  CoachSpell? currentSpellForClub(String clubId) {
    final asOf = _datasetNow;
    final live = [
      for (final spell in _spells.values)
        if (spell.clubId == clubId && spell.covers(asOf)) spell,
    ];
    if (live.isNotEmpty) return live.first;
    final latest = [
      for (final spell in _spells.values)
        if (spell.clubId == clubId) spell,
    ];
    if (latest.isEmpty) return null;
    latest.sort(
      (a, b) =>
          (b.start ?? DateTime(1900)).compareTo(a.start ?? DateTime(1900)),
    );
    return latest.first;
  }

  @override
  List<PresidentTerm> termsForPresident(String presidentId) =>
      List.unmodifiable(_termsByPresident[presidentId] ?? const []);
  @override
  List<PresidentTerm> termsForClub(String clubId) =>
      List.unmodifiable(_termsByClub[clubId] ?? const []);
  @override
  PresidentTerm? currentTermForClub(String clubId) {
    final terms = _termsByClub[clubId];
    if (terms == null || terms.isEmpty) return null;
    return terms.firstWhere((t) => t.inOffice, orElse: () => terms.first);
  }

  @override
  List<CoachReview> reviewsForAssignment(String assignmentId) =>
      List.unmodifiable(_reviewsByAssignment[assignmentId] ?? const []);
  @override
  List<PresidentReview> reviewsForTerm(String termId) =>
      List.unmodifiable(_reviewsByTerm[termId] ?? const []);

  @override
  AppearanceAggregate coachAssignmentScores(CoachAssignment assignment) =>
      _coachAssignmentCache[assignment.id] ??= CommunityAggregator.subject(
        _coachTallies(assignment.id),
        clubId: assignment.clubId,
        attributeKeys: assignment.template.attributes.map((a) => a.key),
      );

  @override
  SeasonAggregate coachSeasonScores(String coachId) =>
      _coachSeasonCache[coachId] ??= CommunityAggregator.coachSeason(
        assignments: _assignmentsByCoach[coachId] ?? const [],
        scoresOf: _coachTallies,
        matches: _matches,
      );

  @override
  AppearanceAggregate presidentTermScores(PresidentTerm term) =>
      _presidentTermCache[term.id] ??= CommunityAggregator.presidentTerm(
        term: term,
        scores: _scores(
          'president',
          term.id,
          () => CommunityAggregator.foldPresidentReviews(
            _reviewsByTerm[term.id] ?? const [],
          ),
        ),
      );
}
