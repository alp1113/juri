import 'attributes.dart';

enum MatchStatus { finished, upcoming, postponed }

enum AppearanceRole { starter, substitute, unusedSubstitute }

class MatchEvent {
  final int minute;
  final String type, playerId, clubId;
  final String? assistPlayerId, detail;
  const MatchEvent({
    required this.minute,
    required this.type,
    required this.playerId,
    required this.clubId,
    this.assistPlayerId,
    this.detail,
  });
  factory MatchEvent.fromJson(Map<String, dynamic> j) => MatchEvent(
    minute: j['minute'] as int,
    type: j['type'] as String,
    playerId: '${j['playerId']}',
    clubId: '${j['clubId']}',
    assistPlayerId: j['assistPlayerId'] == null
        ? null
        : '${j['assistPlayerId']}',
    detail: j['detail'] as String?,
  );
  bool get isGoal => type == 'goal';
  bool get isAssist => type == 'assist';
  bool get isOwnGoal => type == 'own_goal';
  bool get isYellow => type == 'yellow';
  bool get isRed => type == 'red';
}

/// Everything the fixture feed can prove about a player's season.
///
/// The source publishes lineups, minutes and five event types: goals,
/// assists, own goals, yellows and reds. Passing, tackling, saves, shots and
/// distance covered are not in the feed, so no field here pretends to hold
/// them. Keeper numbers are derived from the match scoreline, not from a
/// saves count that was never published.
class PlayerSeasonStats {
  final int matches, starts, substituteMatches;
  final int minutes, timedMatches;
  final int goals, assists, ownGoals, yellows, reds;
  final int substituteGoals, substituteAssists;
  final int keeperMatches, keeperFullMatches, cleanSheets, conceded;
  const PlayerSeasonStats({
    this.matches = 0,
    this.starts = 0,
    this.substituteMatches = 0,
    this.minutes = 0,
    this.timedMatches = 0,
    this.goals = 0,
    this.assists = 0,
    this.ownGoals = 0,
    this.yellows = 0,
    this.reds = 0,
    this.substituteGoals = 0,
    this.substituteAssists = 0,
    this.keeperMatches = 0,
    this.keeperFullMatches = 0,
    this.cleanSheets = 0,
    this.conceded = 0,
  });

  bool get hasRecord => matches > 0 || goals > 0 || assists > 0;

  /// Goals plus assists. Own goals are deliberately excluded: they are a
  /// contribution to the wrong team.
  int get contributions => goals + assists;
  int get cards => yellows + reds;

  /// Goals and assists produced after coming off the bench.
  int get substituteContributions => substituteGoals + substituteAssists;
  bool get keptGoal => keeperMatches > 0;

  /// A rate per ninety minutes, or null when the source timed too little
  /// football for the rate to carry meaning. Callers pass the floor that
  /// makes sense for their board rather than inheriting a global one.
  double? per90(int count, {required int minimumMinutes}) =>
      minutes >= minimumMinutes && minutes > 0 ? count * 90 / minutes : null;

  PlayerSeasonStats plus({
    int matches = 0,
    int starts = 0,
    int substituteMatches = 0,
    int minutes = 0,
    int timedMatches = 0,
    int goals = 0,
    int assists = 0,
    int ownGoals = 0,
    int yellows = 0,
    int reds = 0,
    int substituteGoals = 0,
    int substituteAssists = 0,
    int keeperMatches = 0,
    int keeperFullMatches = 0,
    int cleanSheets = 0,
    int conceded = 0,
  }) => PlayerSeasonStats(
    matches: this.matches + matches,
    starts: this.starts + starts,
    substituteMatches: this.substituteMatches + substituteMatches,
    minutes: this.minutes + minutes,
    timedMatches: this.timedMatches + timedMatches,
    goals: this.goals + goals,
    assists: this.assists + assists,
    ownGoals: this.ownGoals + ownGoals,
    yellows: this.yellows + yellows,
    reds: this.reds + reds,
    substituteGoals: this.substituteGoals + substituteGoals,
    substituteAssists: this.substituteAssists + substituteAssists,
    keeperMatches: this.keeperMatches + keeperMatches,
    keeperFullMatches: this.keeperFullMatches + keeperFullMatches,
    cleanSheets: this.cleanSheets + cleanSheets,
    conceded: this.conceded + conceded,
  );
}

/// Where one starter lined up. Depth [x] runs from their own goal and [y]
/// from their own left touchline to their right, both out of 100.
class LineupSpot {
  final String clubId, name;

  /// Null when the source named a starter our player list does not hold.
  final String? playerId;
  final int? shirt;
  final int x, y;
  final bool subbedOff;
  const LineupSpot({
    required this.clubId,
    required this.name,
    required this.x,
    required this.y,
    this.playerId,
    this.shirt,
    this.subbedOff = false,
  });
  factory LineupSpot.fromJson(Map<String, dynamic> j) => LineupSpot(
    clubId: '${j['clubId']}',
    name: j['name'] as String,
    playerId: j['playerId'] == null ? null : '${j['playerId']}',
    shirt: j['shirt'] as int?,
    x: j['x'] as int,
    y: j['y'] as int,
    subbedOff: j['subbedOff'] == true,
  );

  /// "Barış Alper Yılmaz" as "B. Yılmaz"; a single name stays whole.
  String get shortName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.length < 2 ? name : '${parts.first[0]}. ${parts.last}';
  }
}

class Match {
  final String id, competition, season, homeClubId, awayClubId;
  final DateTime kickoff;
  final MatchStatus status;
  final int? homeGoals, awayGoals;
  final List<MatchEvent> events;

  /// Both starting elevens, or only the sides the source placed in full.
  final List<LineupSpot> lineup;
  final bool isDemo;
  const Match({
    required this.id,
    required this.competition,
    required this.season,
    required this.homeClubId,
    required this.awayClubId,
    required this.kickoff,
    required this.status,
    this.homeGoals,
    this.awayGoals,
    this.events = const [],
    this.lineup = const [],
    this.isDemo = true,
  });
  factory Match.fromJson(Map<String, dynamic> j) => Match(
    id: '${j['id']}',
    competition: j['competition'] ?? 'Süper Lig',
    season: j['season'] ?? '',
    homeClubId: '${j['homeClubId']}',
    awayClubId: '${j['awayClubId']}',
    kickoff: DateTime.parse(j['kickoff'] as String),
    status: MatchStatus.values.byName(j['status'] as String),
    homeGoals: j['homeGoals'] as int?,
    awayGoals: j['awayGoals'] as int?,
    events: [
      for (final e in j['events'] as List? ?? [])
        MatchEvent.fromJson(e as Map<String, dynamic>),
    ],
    lineup: [
      for (final s in j['lineup'] as List? ?? [])
        LineupSpot.fromJson(s as Map<String, dynamic>),
    ],
    isDemo: j['isDemo'] != false,
  );
  bool get reviewsOpen => status == MatchStatus.finished;
  String get result {
    if (status == MatchStatus.upcoming) return '—';
    if (status == MatchStatus.postponed) return 'Ertelendi';
    if (homeGoals == null || awayGoals == null) return '—';
    return '$homeGoals–$awayGoals';
  }

  String opponentOf(String clubId) =>
      clubId == homeClubId ? awayClubId : homeClubId;
  List<LineupSpot> lineupFor(String clubId) => [
    for (final spot in lineup)
      if (spot.clubId == clubId) spot,
  ];
  bool isHome(String clubId) => clubId == homeClubId;
  List<MatchEvent> eventsFor(String playerId) => [
    for (final event in events)
      if (event.playerId == playerId) event,
  ];
  int goalsFor(String playerId) =>
      eventsFor(playerId).where((e) => e.isGoal).length;
  int assistsFor(String playerId) =>
      eventsFor(playerId).where((e) => e.isAssist).length;
  bool hasEventFor(String playerId) =>
      events.any((e) => e.playerId == playerId || e.assistPlayerId == playerId);

  /// Goals conceded by [clubId] in this fixture, or null while the scoreline
  /// is unknown. Own goals are already folded into the published score.
  int? concededBy(String clubId) {
    if (homeGoals == null || awayGoals == null) return null;
    return clubId == homeClubId ? awayGoals : homeGoals;
  }
}

/// Whether the source data proves the player was actually on the pitch.
///
/// Some providers publish a full bench without saying who came on. Those
/// appearances stay [ParticipationEvidence.unknown] until an event (goal,
/// assist, card) proves otherwise; the app never guesses.
enum ParticipationEvidence { lineup, event, minutes, unknown }

class PlayerAppearance {
  final String id, matchId, playerId, clubId, templateId;
  final AppearanceRole role;
  final int? minutes;
  final bool minutesUnresolved, verified;
  final String? positionNote;
  final ParticipationEvidence evidence;
  const PlayerAppearance({
    required this.id,
    required this.matchId,
    required this.playerId,
    required this.clubId,
    required this.role,
    this.minutes,
    this.minutesUnresolved = false,
    required this.templateId,
    this.verified = true,
    this.positionNote,
    this.evidence = ParticipationEvidence.unknown,
  });

  PlayerAppearance copyWith({ParticipationEvidence? evidence}) =>
      PlayerAppearance(
        id: id,
        matchId: matchId,
        playerId: playerId,
        clubId: clubId,
        role: role,
        minutes: minutes,
        minutesUnresolved: minutesUnresolved,
        templateId: templateId,
        verified: verified,
        positionNote: positionNote,
        evidence: evidence ?? this.evidence,
      );
  factory PlayerAppearance.fromJson(Map<String, dynamic> j) => PlayerAppearance(
    id: '${j['id']}',
    matchId: '${j['matchId']}',
    playerId: '${j['playerId']}',
    clubId: '${j['clubId']}',
    role: AppearanceRole.values.byName(j['role'] as String),
    minutes: j['minutes'] as int?,
    minutesUnresolved: j['minutesUnresolved'] == true,
    templateId: '${j['template']}',
    verified: j['verified'] != false,
    positionNote: j['positionNote'] as String?,
  );

  AttributeTemplate get template => AttributeCatalog.byId(templateId);
  bool get unused => role == AppearanceRole.unusedSubstitute;

  /// True only when the source published a real minute count.
  bool get minutesKnown => !minutesUnresolved && minutes != null;

  /// What the record itself proves, before any external evidence is attached.
  /// A stored [evidence] value always wins, which is how the repository marks
  /// a substitute proven to have played by a goal, assist or card.
  ParticipationEvidence get participation {
    if (evidence != ParticipationEvidence.unknown) return evidence;
    if (unused) return ParticipationEvidence.unknown;
    if (minutesKnown && minutes! > 0) return ParticipationEvidence.minutes;
    if (role == AppearanceRole.starter) return ParticipationEvidence.lineup;
    return ParticipationEvidence.unknown;
  }

  /// A named substitute the source never confirmed as having entered the game.
  bool get participationUnknown =>
      !unused && participation == ParticipationEvidence.unknown;

  /// Confirmed on the pitch: named in the XI, credited with an event, or
  /// carrying a positive minute count.
  bool get played => !unused && !participationUnknown;

  bool get isShort => minutesKnown && minutes! < 20 && !unused;

  /// Starters count toward season aggregates even when the source omits
  /// minutes: a starter who is withdrawn before the 20th minute is rare
  /// enough that excluding every starter would be the larger distortion.
  /// Substitutes need a real minute count, because "came on" alone could
  /// mean ninety minutes or ninety seconds.
  bool get seasonEligible =>
      verified &&
      played &&
      (minutesKnown ? minutes! >= 20 : role == AppearanceRole.starter);

  bool get reviewPermitted => verified && played;
}

class DemoIdentity {
  final String id, displayName, clubId;
  const DemoIdentity({
    required this.id,
    required this.displayName,
    required this.clubId,
  });
  factory DemoIdentity.fromJson(Map<String, dynamic> j) => DemoIdentity(
    id: '${j['id']}',
    displayName: j['displayName'] as String,
    clubId: '${j['clubId']}',
  );
}

class MatchReview {
  final String id, userId, appearanceId, supporterClubId;
  final double genelPuan;
  final Map<String, double> attributes;
  final String? juriNotu;
  final DateTime createdAt;
  final DateTime? editedAt;
  final bool valid;
  const MatchReview({
    required this.id,
    required this.userId,
    required this.appearanceId,
    required this.genelPuan,
    this.attributes = const {},
    this.juriNotu,
    required this.supporterClubId,
    required this.createdAt,
    this.editedAt,
    this.valid = true,
  });
  factory MatchReview.fromJson(Map<String, dynamic> j) => MatchReview(
    id: '${j['id']}',
    userId: '${j['userId']}',
    appearanceId: '${j['appearanceId']}',
    genelPuan: (j['genelPuan'] as num).toDouble(),
    attributes: {
      for (final e in (j['attributes'] as Map? ?? {}).entries)
        '${e.key}': (e.value as num).toDouble(),
    },
    juriNotu: j['juriNotu'] as String?,
    supporterClubId: '${j['supporterClubId']}',
    createdAt: DateTime.parse(j['createdAt'] as String),
    editedAt: j['editedAt'] == null
        ? null
        : DateTime.parse(j['editedAt'] as String),
    valid: j['valid'] != false,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'appearanceId': appearanceId,
    'genelPuan': genelPuan,
    'attributes': attributes,
    'juriNotu': juriNotu,
    'supporterClubId': supporterClubId,
    'createdAt': createdAt.toIso8601String(),
    'editedAt': editedAt?.toIso8601String(),
    'valid': valid,
  };
  bool get edited => editedAt != null;
  MatchReview copyWith({
    double? genelPuan,
    Map<String, double>? attributes,
    String? juriNotu,
    DateTime? editedAt,
    bool clearNote = false,
  }) => MatchReview(
    id: id,
    userId: userId,
    appearanceId: appearanceId,
    genelPuan: genelPuan ?? this.genelPuan,
    attributes: attributes ?? this.attributes,
    juriNotu: clearNote ? null : (juriNotu ?? this.juriNotu),
    supporterClubId: supporterClubId,
    createdAt: createdAt,
    editedAt: editedAt ?? this.editedAt,
    valid: valid,
  );
}

class LegacyPlayerRating {
  final String playerId;
  final double score;
  const LegacyPlayerRating(this.playerId, this.score);
}

/// A supporter's verdict on a whole fixture.
///
/// Deliberately a separate record from [MatchReview] rather than a review of a
/// synthetic "match appearance": a match has no template, no minutes and no
/// participation to verify, and the two ratings answer different questions.
/// One asks how a player played; this one asks whether the ninety minutes were
/// worth watching.
class MatchRating {
  final String id, userId, matchId, supporterClubId;
  final double score;

  /// The written reason, if the supporter gave one. Same 280-character limit
  /// as a take: a verdict on a match is an opinion, not an essay.
  final String? note;
  final DateTime createdAt;
  final DateTime? editedAt;
  final bool valid;

  /// The author's username, when the row came from the server. Display only —
  /// it is never persisted, because the device's copy of its own ratings has
  /// no author to name.
  final String? authorName;

  /// True for the server's copy of the reader's own verdict. It still counts
  /// toward the community score, but a list of what other people said must
  /// not show it: local state already holds that verdict, and rendering both
  /// prints the same opinion twice.
  final bool mine;
  const MatchRating({
    required this.id,
    required this.userId,
    required this.matchId,
    required this.score,
    required this.supporterClubId,
    required this.createdAt,
    this.note,
    this.editedAt,
    this.valid = true,
    this.authorName,
    this.mine = false,
  });
  factory MatchRating.fromJson(Map<String, dynamic> j) => MatchRating(
    id: '${j['id']}',
    userId: '${j['userId']}',
    matchId: '${j['matchId']}',
    score: (j['score'] as num).toDouble(),
    note: j['note'] as String?,
    supporterClubId: '${j['supporterClubId']}',
    createdAt: DateTime.parse(j['createdAt'] as String),
    editedAt: j['editedAt'] == null
        ? null
        : DateTime.parse(j['editedAt'] as String),
    valid: j['valid'] != false,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'matchId': matchId,
    'score': score,
    'note': note,
    'supporterClubId': supporterClubId,
    'createdAt': createdAt.toIso8601String(),
    'editedAt': editedAt?.toIso8601String(),
    'valid': valid,
  };
  bool get edited => editedAt != null;
  MatchRating copyWith({
    double? score,
    String? note,
    DateTime? editedAt,
    bool clearNote = false,
  }) => MatchRating(
    id: id,
    userId: userId,
    matchId: matchId,
    score: score ?? this.score,
    note: clearNote ? null : (note ?? this.note),
    supporterClubId: supporterClubId,
    createdAt: createdAt,
    editedAt: editedAt ?? this.editedAt,
    valid: valid,
    authorName: authorName,
    mine: mine,
  );
}

/// Attribute scores out of a server row, keeping only values that can be real.
///
/// The column is free-form JSON written by other people's clients. One value
/// that is not a number must cost that value, never the whole community read.
Map<String, double> attributesOf(Object? raw) => {
  if (raw is Map)
    for (final e in raw.entries)
      if (e.value case final num v when v >= 1 && v <= 10)
        '${e.key}': v.toDouble(),
};
