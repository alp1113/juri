import 'attributes.dart';
import 'feed_models.dart';
import 'match_models.dart';

/// Derives league moments from the fixture data alone.
///
/// Nothing here is invented: every moment is a restatement of something the
/// source published — a lineup, a minute, a goal, an assist, a card. That is
/// deliberate. A social feed with no users would otherwise have to be filled
/// with fabricated people, and this app does not caption invented content as
/// real anywhere else.
abstract final class MomentFinder {
  /// Galatasaray, Fenerbahçe, Beşiktaş, Trabzonspor. A fixture between two of
  /// them is a derby, which is the one match-level fact that changes how a
  /// round reads.
  static const bigFour = {'3604', '3592', '3590', '3596'};

  /// The loudest few moments a single fixture may contribute. Without a cap a
  /// seven-goal game would push everything else out of the round. Red cards
  /// are exempt: a match that sent off four players says so four times.
  static const perMatchLimit = 3;

  /// Every moment in the season, newest fixture first.
  ///
  /// [appearancesByMatch] supplies the team sheets; keeper and substitute
  /// moments need them, the event-driven ones do not.
  static List<LeagueMoment> season(
    List<Match> matches,
    Map<String, List<PlayerAppearance>> appearancesByMatch,
  ) {
    final finished =
        matches.where((m) => m.status == MatchStatus.finished).toList()
          ..sort((a, b) => a.kickoff.compareTo(b.kickoff));
    final scoredBefore = <String>{};
    final all = <LeagueMoment>[];
    for (final match in finished) {
      all.addAll(
        forMatch(
          match,
          appearancesByMatch[match.id] ?? const [],
          scoredBefore: scoredBefore,
        ),
      );
      for (final e in match.events) {
        if (e.isGoal) scoredBefore.add(e.playerId);
      }
    }
    all.sort((a, b) {
      final byDate = b.at.compareTo(a.at);
      return byDate != 0 ? byDate : b.weight.compareTo(a.weight);
    });
    return List.unmodifiable(all);
  }

  /// The moments one fixture produced, strongest first and capped.
  ///
  /// [scoredBefore] carries the players already on the scoresheet earlier in
  /// the season, which is the only way to know a goal was somebody's first.
  static List<LeagueMoment> forMatch(
    Match match,
    List<PlayerAppearance> appearances, {
    Set<String> scoredBefore = const {},
  }) {
    if (match.status != MatchStatus.finished) return const [];
    final out = <LeagueMoment>[];
    void add(MomentKind kind, String clubId, {String? playerId, int? value}) =>
        out.add(
          LeagueMoment(
            kind: kind,
            matchId: match.id,
            clubId: clubId,
            playerId: playerId,
            value: value,
            at: match.kickoff,
          ),
        );

    final goals = <String, int>{};
    final assists = <String, int>{};
    final clubOf = <String, String>{};
    for (final e in match.events) {
      clubOf[e.playerId] = e.clubId;
      if (e.isGoal) goals[e.playerId] = (goals[e.playerId] ?? 0) + 1;
      if (e.isAssist) assists[e.playerId] = (assists[e.playerId] ?? 0) + 1;
      if (e.isRed) {
        add(
          MomentKind.redCard,
          e.clubId,
          playerId: e.playerId,
          value: e.minute,
        );
      }
    }

    goals.forEach((playerId, count) {
      final club = clubOf[playerId]!;
      if (count >= 3) {
        add(MomentKind.hatTrick, club, playerId: playerId, value: count);
      } else if (count == 2) {
        add(MomentKind.brace, club, playerId: playerId, value: count);
      }
      if (!scoredBefore.contains(playerId)) {
        add(MomentKind.firstGoal, club, playerId: playerId, value: count);
      }
    });
    assists.forEach((playerId, count) {
      if (count >= 2) {
        add(
          MomentKind.assistDouble,
          clubOf[playerId]!,
          playerId: playerId,
          value: count,
        );
      }
    });

    for (final a in appearances) {
      // A clean sheet belongs to a keeper who was there for the whole ninety.
      // Splitting one would credit a shutout to somebody who watched half of
      // it from the bench — the same rule the season record uses.
      if (a.templateId == AttributeCatalog.goalkeeperId &&
          a.minutesKnown &&
          a.minutes! >= 90 &&
          match.concededBy(a.clubId) == 0) {
        add(MomentKind.cleanSheet, a.clubId, playerId: a.playerId);
      }
      if (a.role == AppearanceRole.substitute && (goals[a.playerId] ?? 0) > 0) {
        add(
          MomentKind.benchImpact,
          a.clubId,
          playerId: a.playerId,
          value: goals[a.playerId],
        );
      }
    }

    final home = match.homeGoals, away = match.awayGoals;
    if (home != null && away != null) {
      if ((home - away).abs() >= 3) {
        add(MomentKind.rout, home > away ? match.homeClubId : match.awayClubId);
      }
      if (bigFour.contains(match.homeClubId) &&
          bigFour.contains(match.awayClubId)) {
        add(MomentKind.derby, match.homeClubId);
      }
      out.addAll(_timeline(match));
    }

    out.sort((a, b) => b.weight.compareTo(a.weight));
    final loudest = _oneEach(out);
    return [
      for (var i = 0; i < loudest.length; i++)
        if (i < perMatchLimit || loudest[i].kind == MomentKind.redCard)
          loudest[i],
    ];
  }

  /// One moment per player per fixture, and one of each match-level kind.
  ///
  /// A brace that was also somebody's first goal of the season is one story,
  /// not two, and printing both back to back reads like the feed is stuck.
  /// The strongest claim wins; [out] is already sorted by weight. A red card
  /// always stands: a hat-trick and a sending-off are two stories.
  static List<LeagueMoment> _oneEach(List<LeagueMoment> out) {
    final seen = <String>{};
    return [
      for (final moment in out)
        if (moment.kind == MomentKind.redCard ||
            seen.add(moment.playerId ?? '${moment.kind.name}|${moment.clubId}'))
          moment,
    ];
  }

  /// Moments that need a running score: a comeback and a late winner.
  ///
  /// Four of the thirty-four scraped fixtures publish fewer goal events than
  /// their own scoreline, so replaying the events would invent a match that
  /// never happened. Where the events do not add up to the published result,
  /// this returns nothing rather than a guess.
  static List<LeagueMoment> _timeline(Match match) {
    final scoring = match.events.where((e) => e.isGoal || e.isOwnGoal).toList()
      ..sort((a, b) => a.minute.compareTo(b.minute));
    var home = 0, away = 0;
    // An own goal is published against the scorer's own club and counts for
    // the opponent, which is also how the source folds it into the scoreline.
    bool creditsHome(MatchEvent e) =>
        (e.clubId == match.homeClubId) != e.isOwnGoal;
    var homeTrailed = false, awayTrailed = false;
    int? levelBeforeLast;
    for (var i = 0; i < scoring.length; i++) {
      if (i == scoring.length - 1) levelBeforeLast = home - away;
      if (creditsHome(scoring[i])) {
        home++;
      } else {
        away++;
      }
      if (home < away) homeTrailed = true;
      if (away < home) awayTrailed = true;
    }
    if (home != match.homeGoals || away != match.awayGoals) return const [];
    if (home == away) return const [];

    final out = <LeagueMoment>[];
    final winnerHome = home > away;
    final winner = winnerHome ? match.homeClubId : match.awayClubId;
    if (winnerHome ? homeTrailed : awayTrailed) {
      out.add(
        LeagueMoment(
          kind: MomentKind.comeback,
          matchId: match.id,
          clubId: winner,
          at: match.kickoff,
        ),
      );
    }
    final last = scoring.last;
    if (levelBeforeLast == 0 &&
        (home - away).abs() == 1 &&
        last.minute >= 85 &&
        !last.isOwnGoal) {
      out.add(
        LeagueMoment(
          kind: MomentKind.lateWinner,
          matchId: match.id,
          clubId: last.clubId,
          playerId: last.playerId,
          value: last.minute,
          at: match.kickoff,
        ),
      );
    }
    return out;
  }
}
