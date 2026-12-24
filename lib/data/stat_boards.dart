import 'aggregation.dart';
import 'attributes.dart';
import 'match_models.dart';
import 'models.dart';

/// Boards are grouped by the quality they describe, not by where the number
/// came from. Each group pairs what the fixture feed can count with what only
/// the crowd can judge: goals and assists next to how supporters rated the
/// attacking, cards next to how they rated the composure behind them.
enum StatBoardGroup { attack, defence, discipline, workload, goalkeeping }

/// A board derived from the fixture feed.
///
/// Every board here is computed from data the source actually publishes:
/// lineups, minutes, and the goal/assist/own-goal/yellow/red events. There is
/// deliberately no passing, tackling, saves, shots or distance board — the
/// feed carries none of it, no free source has it, and a board built on a
/// guess would be worse than no board at all. These counts are the app's
/// factual ground; the opinion board sitting beside each one is where the
/// qualities a counter cannot reach get ranked.
class StatBoardDef {
  final String id;
  final StatBoardGroup group;

  /// Lowest value wins. Used by the goals-conceded rate, where the best
  /// keeper is the one at the bottom of the number line.
  final bool ascending;

  /// Minutes a player must have been timed for before a rate-based board will
  /// read them. Zero for counting boards, where one appearance is enough.
  final int minimumMinutes;

  /// The player's reading, or null when they do not belong on this board at
  /// all — no goals, no keeper appearances, not enough timed football.
  final double? Function(PlayerSeasonStats) reading;

  /// How a tie on the headline number is broken. For a scoring board the
  /// better return is the one that took fewer minutes; for a board whose
  /// number *is* the workload, more football is the stronger claim, not the
  /// weaker one.
  final bool preferFewerMinutes;

  const StatBoardDef({
    required this.id,
    required this.group,
    required this.reading,
    this.ascending = false,
    this.minimumMinutes = 0,
    this.preferFewerMinutes = true,
  });
}

/// Minutes floor for the two rate boards. Three full matches is the point at
/// which a per-ninety number stops being an accident of one afternoon.
const rateBoardMinimumMinutes = 270;

abstract final class StatBoards {
  static double? _positive(int value) => value > 0 ? value.toDouble() : null;

  static const goals = StatBoardDef(
    id: 'goals',
    group: StatBoardGroup.attack,
    reading: _goals,
  );
  static const assists = StatBoardDef(
    id: 'assists',
    group: StatBoardGroup.attack,
    reading: _assists,
  );
  static const contributions = StatBoardDef(
    id: 'contributions',
    group: StatBoardGroup.attack,
    reading: _contributions,
  );
  static const substituteImpact = StatBoardDef(
    id: 'substituteImpact',
    group: StatBoardGroup.attack,
    reading: _substituteImpact,
  );
  static const yellows = StatBoardDef(
    id: 'yellows',
    group: StatBoardGroup.discipline,
    reading: _yellows,
  );
  static const reds = StatBoardDef(
    id: 'reds',
    group: StatBoardGroup.discipline,
    reading: _reds,
  );
  static const cardRate = StatBoardDef(
    id: 'cardRate',
    group: StatBoardGroup.discipline,
    minimumMinutes: rateBoardMinimumMinutes,
    reading: _cardRate,
  );
  static const minutes = StatBoardDef(
    id: 'minutes',
    group: StatBoardGroup.workload,
    reading: _minutes,
    preferFewerMinutes: false,
  );
  static const starts = StatBoardDef(
    id: 'starts',
    group: StatBoardGroup.workload,
    reading: _starts,
    preferFewerMinutes: false,
  );
  static const cleanSheets = StatBoardDef(
    id: 'cleanSheets',
    group: StatBoardGroup.goalkeeping,
    reading: _cleanSheets,
  );
  static const concededRate = StatBoardDef(
    id: 'concededRate',
    group: StatBoardGroup.goalkeeping,
    ascending: true,
    minimumMinutes: rateBoardMinimumMinutes,
    reading: _concededRate,
  );

  static double? _goals(PlayerSeasonStats s) => _positive(s.goals);
  static double? _assists(PlayerSeasonStats s) => _positive(s.assists);
  static double? _contributions(PlayerSeasonStats s) =>
      _positive(s.contributions);
  static double? _substituteImpact(PlayerSeasonStats s) =>
      _positive(s.substituteContributions);
  static double? _yellows(PlayerSeasonStats s) => _positive(s.yellows);
  static double? _reds(PlayerSeasonStats s) => _positive(s.reds);
  static double? _minutes(PlayerSeasonStats s) => _positive(s.minutes);
  static double? _starts(PlayerSeasonStats s) => _positive(s.starts);
  static double? _cleanSheets(PlayerSeasonStats s) =>
      s.keptGoal ? _positive(s.cleanSheets) : null;
  static double? _cardRate(PlayerSeasonStats s) => s.cards == 0
      ? null
      : s.per90(s.cards, minimumMinutes: rateBoardMinimumMinutes);

  /// Keepers only, and only once they have kept goal often enough that a rate
  /// is not one heavy defeat wearing a disguise.
  static double? _concededRate(PlayerSeasonStats s) => s.keeperMatches < 3
      ? null
      : s.per90(s.conceded, minimumMinutes: rateBoardMinimumMinutes);

  /// Every fixture-derived board, in the order the statistics screen shows
  /// them. Opinion boards live in [opinionAttributes] because they read
  /// ratings rather than the feed.
  static const all = <StatBoardDef>[
    goals,
    assists,
    contributions,
    substituteImpact,
    yellows,
    reds,
    cardRate,
    minutes,
    starts,
    cleanSheets,
    concededRate,
  ];

  static StatBoardDef? byId(String id) =>
      all.where((b) => b.id == id).firstOrNull;
}

/// A board ranked from supporter ratings rather than from the feed.
///
/// [templateId] matters as much as the key. Both rating templates carry a
/// `pas` attribute, but a keeper's distribution and a midfielder's passing are
/// rated against different prompts, so they are different boards and must
/// never be merged into one ranking.
class OpinionBoardDef {
  final String attributeKey, templateId;
  final StatBoardGroup group;
  const OpinionBoardDef({
    required this.attributeKey,
    required this.templateId,
    required this.group,
  });

  /// Stable across the two templates, which share several attribute keys.
  String get id => '$templateId:$attributeKey';

  AttributeDef? get definition =>
      AttributeCatalog.byId(templateId).byKey(attributeKey);
  String get label => definition?.label ?? attributeKey;
}

abstract final class OpinionBoards {
  static const _outfield = AttributeCatalog.outfieldId;
  static const _keeper = AttributeCatalog.goalkeeperId;

  /// Every attribute the outfield template rates, filed under the quality it
  /// describes, plus the four the goalkeeper template rates that have no
  /// outfield equivalent. The keeper's shared keys — technique, passing,
  /// decisions — are deliberately left off: a separate board for each would
  /// double the page to rank twenty-three keepers.
  static const all = <OpinionBoardDef>[
    OpinionBoardDef(
      attributeKey: 'hucum_katkisi',
      templateId: _outfield,
      group: StatBoardGroup.attack,
    ),
    OpinionBoardDef(
      attributeKey: 'pas',
      templateId: _outfield,
      group: StatBoardGroup.attack,
    ),
    OpinionBoardDef(
      attributeKey: 'teknik',
      templateId: _outfield,
      group: StatBoardGroup.attack,
    ),
    OpinionBoardDef(
      attributeKey: 'savunma_katkisi',
      templateId: _outfield,
      group: StatBoardGroup.defence,
    ),
    OpinionBoardDef(
      attributeKey: 'ikili_mucadele',
      templateId: _outfield,
      group: StatBoardGroup.defence,
    ),
    OpinionBoardDef(
      attributeKey: 'topsuz_oyun',
      templateId: _outfield,
      group: StatBoardGroup.defence,
    ),
    OpinionBoardDef(
      attributeKey: 'sogukkanlilik',
      templateId: _outfield,
      group: StatBoardGroup.discipline,
    ),
    OpinionBoardDef(
      attributeKey: 'karar_verme',
      templateId: _outfield,
      group: StatBoardGroup.discipline,
    ),
    OpinionBoardDef(
      attributeKey: 'efor',
      templateId: _outfield,
      group: StatBoardGroup.workload,
    ),
    OpinionBoardDef(
      attributeKey: 'takim_oyunu',
      templateId: _outfield,
      group: StatBoardGroup.workload,
    ),
    OpinionBoardDef(
      attributeKey: 'sut_kurtarma',
      templateId: _keeper,
      group: StatBoardGroup.goalkeeping,
    ),
    OpinionBoardDef(
      attributeKey: 'bire_bir',
      templateId: _keeper,
      group: StatBoardGroup.goalkeeping,
    ),
    OpinionBoardDef(
      attributeKey: 'hava_toplari',
      templateId: _keeper,
      group: StatBoardGroup.goalkeeping,
    ),
    OpinionBoardDef(
      attributeKey: 'alan_kontrolu',
      templateId: _keeper,
      group: StatBoardGroup.goalkeeping,
    ),
  ];

  static List<OpinionBoardDef> inGroup(StatBoardGroup group) => [
    for (final d in all)
      if (d.group == group) d,
  ];

  static OpinionBoardDef? byId(String id) =>
      all.where((d) => d.id == id).firstOrNull;
}

class StatBoardRow {
  final Player player;
  final PlayerSeasonStats stats;

  /// Competition ranking: equal readings share a rank and the next distinct
  /// reading skips ahead. Four players tied on one red card are all first,
  /// which is the truth; numbering them 01–04 would not be.
  final int rank;
  final double value;
  const StatBoardRow({
    required this.player,
    required this.stats,
    required this.rank,
    required this.value,
  });
}

class StatBoard {
  final StatBoardDef def;
  final List<StatBoardRow> rows;

  /// True when every qualifying player — not merely everyone shown — holds
  /// the same reading. Four rounds into a season most discipline boards look
  /// like this, and a list that separates nobody should say so rather than
  /// imply an order. Computed before the row limit, or a preview of the
  /// leading tie would libel a board that separates perfectly well further
  /// down.
  final bool undifferentiated;
  const StatBoard({
    required this.def,
    required this.rows,
    this.undifferentiated = false,
  });

  bool get isEmpty => rows.isEmpty;

  static StatBoard build(
    StatBoardDef def,
    Iterable<(Player, PlayerSeasonStats)> entries, {
    int? limit,
  }) {
    final scored = <(Player, PlayerSeasonStats, double)>[];
    for (final (player, stats) in entries) {
      if (stats.minutes < def.minimumMinutes) continue;
      final value = def.reading(stats);
      if (value == null) continue;
      scored.add((player, stats, value));
    }
    scored.sort((a, b) {
      final byValue = def.ascending
          ? a.$3.compareTo(b.$3)
          : b.$3.compareTo(a.$3);
      if (byValue != 0) return byValue;
      // A tie on the headline number is broken by the football behind it.
      final byMinutes = def.preferFewerMinutes
          ? a.$2.minutes.compareTo(b.$2.minutes)
          : b.$2.minutes.compareTo(a.$2.minutes);
      if (byMinutes != 0) return byMinutes;
      return a.$1.name.compareTo(b.$1.name);
    });
    final level =
        scored.length > 1 && scored.every((r) => r.$3 == scored.first.$3);
    final capped = limit == null || limit >= scored.length
        ? scored
        : scored.take(limit).toList();
    final rows = <StatBoardRow>[];
    for (var i = 0; i < capped.length; i++) {
      final rank = i > 0 && capped[i].$3 == capped[i - 1].$3
          ? rows.last.rank
          : i + 1;
      rows.add(
        StatBoardRow(
          player: capped[i].$1,
          stats: capped[i].$2,
          rank: rank,
          value: capped[i].$3,
        ),
      );
    }
    return StatBoard(
      def: def,
      rows: List.unmodifiable(rows),
      undifferentiated: level,
    );
  }
}

class OpinionBoardRow {
  final Player player;
  final PopulationScore score;
  final int rank;
  const OpinionBoardRow({
    required this.player,
    required this.score,
    required this.rank,
  });
}

/// A board built from ratings rather than from the feed.
class OpinionBoard {
  final OpinionBoardDef def;

  /// True when the board fell back to the reader's own ratings because no
  /// community score has cleared its thresholds yet. The screen says so; a
  /// personal average must never be dressed up as the crowd's verdict.
  final bool personal;
  final List<OpinionBoardRow> rows;
  const OpinionBoard({
    required this.def,
    required this.personal,
    required this.rows,
  });

  bool get isEmpty => rows.isEmpty;

  static OpinionBoard build(
    OpinionBoardDef def,
    Iterable<(Player, PopulationScore)> entries, {
    required bool personal,
    int? limit,
  }) {
    final scored = [
      for (final (player, score) in entries)
        if (score.mean != null) (player, score),
    ];
    scored.sort((a, b) {
      final byMean = b.$2.mean!.compareTo(a.$2.mean!);
      if (byMean != 0) return byMean;
      // More voices behind the same average is the stronger claim.
      final byCount = b.$2.count.compareTo(a.$2.count);
      return byCount != 0 ? byCount : a.$1.name.compareTo(b.$1.name);
    });
    final capped = limit == null || limit >= scored.length
        ? scored
        : scored.take(limit).toList();
    final rows = <OpinionBoardRow>[];
    for (var i = 0; i < capped.length; i++) {
      final rank = i > 0 && capped[i].$2.mean == capped[i - 1].$2.mean
          ? rows.last.rank
          : i + 1;
      rows.add(
        OpinionBoardRow(player: capped[i].$1, score: capped[i].$2, rank: rank),
      );
    }
    return OpinionBoard(
      def: def,
      personal: personal,
      rows: List.unmodifiable(rows),
    );
  }
}
