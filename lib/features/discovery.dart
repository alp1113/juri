import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/aggregation.dart';
import '../data/match_models.dart';
import '../data/models.dart';
import '../data/thresholds.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'players.dart';
import 'clubs.dart';
import 'matches.dart';
import 'statistics.dart';

class DiscoveryScreen extends StatefulWidget {
  final bool searchMode;
  const DiscoveryScreen({super.key, this.searchMode = false});
  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

/// Which of the two things this league ranks the reader is looking at.
enum RankingBoard { players, matches }

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  RankingBoard board = RankingBoard.players;
  String query = '';
  String? position, clubId, supporterId;
  int? maxAge;
  double? maxValue;
  Future<void> _filters() async {
    final repo = AppScope.of(context).repository;
    String? selected = clubId;
    int? age = maxAge;
    double? value = maxValue;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Tr.t('filters'),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 24),
                  DropdownButtonFormField<String>(
                    initialValue: selected,
                    decoration: InputDecoration(labelText: Tr.t('clubs')),
                    items: [
                      DropdownMenuItem<String>(
                        value: null,
                        child: Text(Tr.t('all')),
                      ),
                      ...repo.clubs.map(
                        (c) =>
                            DropdownMenuItem(value: c.id, child: Text(c.name)),
                      ),
                    ],
                    onChanged: (v) => update(() => selected = v),
                  ),
                  const SizedBox(height: 20),
                  Text('${Tr.t('maxAge')} · ${age ?? Tr.t('unlimited')}'),
                  Slider(
                    value: (age ?? 45).toDouble(),
                    min: 16,
                    max: 45,
                    divisions: 29,
                    onChanged: (v) =>
                        update(() => age = v == 45 ? null : v.toInt()),
                  ),
                  Text(
                    '${Tr.t('maxValue')} · ${value == null ? Tr.t('unlimited') : formatValue(value)}',
                  ),
                  Slider(
                    value: (value ?? 80000000) / 1000000,
                    min: 1,
                    max: 80,
                    divisions: 79,
                    onChanged: (v) =>
                        update(() => value = v == 80 ? null : v * 1000000),
                  ),
                  Text(
                    Tr.t('unknownExcluded'),
                    style: const TextStyle(
                      fontSize: 10,
                      color: JuriTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () {
                      setState(() {
                        clubId = selected;
                        maxAge = age;
                        maxValue = value;
                      });
                      Navigator.pop(context);
                    },
                    child: Text(Tr.t('apply')),
                  ),
                  Center(
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          clubId = null;
                          maxAge = null;
                          maxValue = null;
                        });
                        Navigator.pop(context);
                      },
                      child: Text(Tr.t('reset')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The two things the league ranks. Hidden in search mode, which is a
  /// player lookup opened from the feed and has no board of its own.
  Widget _boardSwitch() => Wrap(
    runSpacing: 8,
    children: [
      for (final option in RankingBoard.values)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            key: Key('board-${option.name}'),
            label: Text(
              option == RankingBoard.players
                  ? Tr.t('boardPlayers')
                  : Tr.t('boardMatches'),
            ),
            selected: board == option,
            showCheckmark: false,
            onSelected: (_) {
              AppScope.of(context).tick();
              setState(() => board = option);
            },
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (board == RankingBoard.matches && !widget.searchMode) {
      return _MatchBoard(header: _boardSwitch());
    }
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final searching = query.trim().isNotEmpty;
    final now = DateTime.now();
    final filtered = repo
        .search(query)
        .where(
          (p) =>
              (position == null || p.positionGroup == position) &&
              (clubId == null || p.clubId == clubId) &&
              (maxAge == null ||
                  (p.ageAt(now) != null && p.ageAt(now)! <= maxAge!)) &&
              (maxValue == null ||
                  (p.marketValue != null && p.marketValue! <= maxValue!)),
        )
        .toList();
    final allowed = {for (final p in filtered) p.id};
    final ranked = searching
        ? const <(Player, SeasonAggregate)>[]
        : repo
              .leaderboard(clubId: supporterId)
              .where((row) => allowed.contains(row.$1.id))
              .toList();
    // Community ranking needs a crowd. Until the thresholds are met, rank the
    // reader's own reviews rather than showing an empty flagship screen.
    final personalBoard = searching || ranked.isNotEmpty
        ? const <(Player, PersonalSeason)>[]
        : repo
              .personalLeaderboard(scope.user.matchReviews.values)
              .where((row) => allowed.contains(row.$1.id))
              .toList();
    final personal = personalBoard.isNotEmpty;
    final players = searching
        ? filtered
        : personal
        ? [for (final row in personalBoard) row.$1]
        : [for (final row in ranked) row.$1];
    final clubs = query.trim().isEmpty
        ? <Club>[]
        : repo.clubs
              .where(
                (c) => normalizeSearch(c.name).contains(normalizeSearch(query)),
              )
              .toList();
    final body = CustomScrollView(
      key: const PageStorageKey('playerBoard'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Eyebrow(
                      widget.searchMode
                          ? Tr.t('search').toUpperCase()
                          : 'SÜPER LİG · ${Tr.t('season')}',
                      color: JuriTheme.gold,
                    ),
                    const Spacer(),
                    if (repo.hasDemoContent) const DemoLabel(),
                  ],
                ),
                const SizedBox(height: 14),
                if (!widget.searchMode) ...[
                  _boardSwitch(),
                  const SizedBox(height: 16),
                ],
                Headline(
                  personal ? Tr.t('personalTitle') : Tr.t('rankingTitle'),
                  size: 32,
                ),
                const SizedBox(height: 12),
                Text(
                  personal ? Tr.t('personalBoard') : Tr.t('rankingBody'),
                  style: const TextStyle(color: JuriTheme.muted, fontSize: 12),
                ),
                if (personal) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: JuriTheme.elevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      Tr.fill('communityEmptyBody', {
                        'n': '${Thresholds.publish}',
                      }),
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: JuriTheme.muted,
                      ),
                    ),
                  ),
                ],
                if (!widget.searchMode) ...[
                  const SizedBox(height: 22),
                  const _StatisticsEntry(),
                ],
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('playerSearch'),
                        onChanged: (v) => setState(() => query = v),
                        decoration: InputDecoration(
                          hintText: Tr.t('search'),
                          prefixIcon: const Icon(Icons.search),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: Tr.t('filter'),
                      onPressed: _filters,
                      icon: Icon(
                        Icons.tune,
                        color:
                            clubId != null || maxAge != null || maxValue != null
                            ? JuriTheme.gold
                            : JuriTheme.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 38 * MediaQuery.textScalerOf(context).scale(1),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [null, 'GK', 'DF', 'MF', 'FW']
                        .map(
                          (g) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                g == null ? Tr.t('all') : Tr.group(g),
                              ),
                              selected: position == g,
                              onSelected: (_) => setState(() => position = g),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
                const SizedBox(height: 15),
                // The supporter filter reads a community board. In personal
                // mode there is no crowd to slice, so it is hidden rather than
                // left on screen doing nothing.
                if (!personal)
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: supporterId,
                      isExpanded: true,
                      hint: Text(
                        Tr.t('allSupporters'),
                        style: const TextStyle(fontSize: 12),
                      ),
                      style: const TextStyle(
                        fontFamily: 'Manrope',
                        fontSize: 12,
                        color: JuriTheme.ink,
                      ),
                      items: [
                        DropdownMenuItem<String>(
                          value: null,
                          child: Text(Tr.t('allSupporters')),
                        ),
                        ...repo.clubs.map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Row(
                              children: [
                                ClubBadge(c, size: 22, linked: false),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => supporterId = v),
                    ),
                  ),
                if (clubs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ...clubs.map(
                    (c) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: ClubBadge(c),
                      title: Text(c.name),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openPage(context, ClubScreen(club: c)),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        if (players.isEmpty)
          SliverToBoxAdapter(
            child: EmptyView(
              title: searching ? Tr.t('noResults') : Tr.t('communityEmpty'),
              body: searching
                  ? Tr.t('noResultsBody')
                  : Tr.t('personalEmptyBody'),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          sliver: SliverList.builder(
            itemCount: players.length,
            itemBuilder: (context, i) {
              final p = players[i];
              if (personal) {
                final row = personalBoard[i].$2;
                return PlayerRow(
                  key: Key('rank-${p.id}'),
                  player: p,
                  club: repo.club(p.clubId),
                  hero: true,
                  rank: i + 1,
                  score: row.overall.mean,
                  subtitle:
                      '${row.overall.count} ${Tr.t('ratedCount')} · ${Tr.t('yourAverage')}',
                  onTap: () => openPlayer(context, p),
                );
              }
              final season = searching ? null : repo.seasonScores(p.id);
              final score = season == null
                  ? null
                  : supporterId == null
                  ? season.genel.mean
                  : season.spell(supporterId!)?.overall.mean;
              return PlayerRow(
                key: Key('rank-${p.id}'),
                player: p,
                club: repo.club(p.clubId),
                hero: true,
                rank: searching ? null : i + 1,
                score: score,
                subtitle: season == null
                    ? null
                    : '${CommunityAggregator.coverage(season.qualifyingMatches, season.eligibleAppearances)} ${Tr.t('coverage')}',
                onTap: () => openPlayer(context, p),
              );
            },
          ),
        ),
      ],
    );
    // The board is only as fresh as the last community pull, and rating a
    // player is exactly when a reader wants to see the table move. Pull-to-
    // refresh belongs on the screen showing the table, not only on the feed.
    final remote = scope.remote;
    final refreshable = remote == null
        ? body
        : RefreshIndicator(
            color: JuriTheme.gold,
            backgroundColor: JuriTheme.surface,
            onRefresh: () => remote.refresh(),
            child: body,
          );
    return widget.searchMode
        ? Scaffold(
            appBar: AppBar(
              title: Text(Tr.t('search'), style: const TextStyle(fontSize: 14)),
            ),
            body: refreshable,
          )
        : refreshable;
  }
}

/// The way into the season statistics.
///
/// This was a line of text at the bottom of the feed, below the league table,
/// which is the last place anybody looks. Twenty-five boards deserve a door
/// people can actually see, and the rankings tab is where a reader already is
/// when they want them.
class _StatisticsEntry extends StatelessWidget {
  const _StatisticsEntry();

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => openStatistics(context),
    child: Container(
      key: const Key('openStatistics'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: JuriTheme.elevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: JuriTheme.gold.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: JuriTheme.gold.withValues(alpha: .16),
            ),
            child: const Icon(
              Icons.bar_chart_rounded,
              size: 21,
              color: JuriTheme.gold,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Tr.t('statisticsEntry'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  Tr.t('statisticsEntryBody'),
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: JuriTheme.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          const Icon(Icons.arrow_forward, size: 18, color: JuriTheme.gold),
        ],
      ),
    ),
  );
}

/// The season's fixtures, ranked by what the ground made of them.
///
/// A league table ranks results; this ranks the ninety minutes. They are not
/// the same list, which is the point: a goalless draw between two title
/// contenders can be the worst match of the season and still be a fine result.
///
/// Falls back to the reader's own scores while no fixture has cleared the
/// publishing threshold, exactly as the player board does — an empty flagship
/// screen teaches nobody how the app works.
class _MatchBoard extends StatefulWidget {
  final Widget header;
  const _MatchBoard({required this.header});
  @override
  State<_MatchBoard> createState() => _MatchBoardState();
}

class _MatchBoardState extends State<_MatchBoard> {
  String query = '';
  String? supporterId;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final term = normalizeSearch(query.trim());
    bool matches(Match m) {
      if (term.isEmpty) return true;
      final home = repo.club(m.homeClubId).name;
      final away = repo.club(m.awayClubId).name;
      return normalizeSearch('$home $away').contains(term);
    }

    final community = repo
        .matchLeaderboard(supporterClubId: supporterId)
        .where((row) => matches(row.$1))
        .toList();
    final personalRows = community.isNotEmpty
        ? const <(Match, MatchRating)>[]
        : repo
              .personalMatchLeaderboard(scope.user.matchRatings.values)
              .where((row) => matches(row.$1))
              .toList();
    final personal = personalRows.isNotEmpty;
    final body = CustomScrollView(
      key: const PageStorageKey('matchBoard'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Eyebrow(
                      'SÜPER LİG · ${Tr.t('season')}',
                      color: JuriTheme.gold,
                    ),
                    const Spacer(),
                    if (repo.hasDemoContent) const DemoLabel(),
                  ],
                ),
                const SizedBox(height: 14),
                widget.header,
                const SizedBox(height: 16),
                Headline(
                  personal
                      ? Tr.t('matchPersonalTitle')
                      : Tr.t('matchRankingTitle'),
                  size: 32,
                ),
                const SizedBox(height: 12),
                Text(
                  personal
                      ? Tr.t('matchPersonalBody')
                      : Tr.t('matchRankingBody'),
                  style: const TextStyle(color: JuriTheme.muted, fontSize: 12),
                ),
                if (personal) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: JuriTheme.elevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      Tr.fill('communityEmptyBody', {
                        'n': '${Thresholds.publish}',
                      }),
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: JuriTheme.muted,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                TextField(
                  key: const Key('matchSearch'),
                  onChanged: (v) => setState(() => query = v),
                  decoration: InputDecoration(
                    hintText: Tr.t('matchSearchHint'),
                    prefixIcon: const Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 14),
                // Which stand's verdict is being ranked. In personal mode
                // there is no crowd to slice, so it is hidden rather than left
                // on screen doing nothing — same rule as the player board.
                if (!personal)
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      key: const Key('matchSupporterFilter'),
                      value: supporterId,
                      isExpanded: true,
                      hint: Text(
                        Tr.t('allSupporters'),
                        style: const TextStyle(fontSize: 12),
                      ),
                      style: const TextStyle(
                        fontFamily: 'Manrope',
                        fontSize: 12,
                        color: JuriTheme.ink,
                      ),
                      items: [
                        DropdownMenuItem<String>(
                          value: null,
                          child: Text(Tr.t('allSupporters')),
                        ),
                        ...repo.clubs.map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Row(
                              children: [
                                ClubBadge(c, size: 22, linked: false),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => supporterId = v),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        if (community.isEmpty && personalRows.isEmpty)
          SliverToBoxAdapter(
            child: EmptyView(
              title: Tr.t('matchBoardEmpty'),
              body: Tr.t('matchBoardEmptyBody'),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          sliver: SliverList.builder(
            itemCount: personal ? personalRows.length : community.length,
            itemBuilder: (context, i) {
              if (personal) {
                final (match, rating) = personalRows[i];
                return RankedMatchRow(
                  key: Key('matchRank-${match.id}'),
                  match: match,
                  rank: i + 1,
                  score: rating.score,
                  caption:
                      '${formatMatchDate(match.kickoff)} · '
                      '${Tr.t('yourMatchScore')}',
                );
              }
              final (match, scores) = community[i];
              final score = supporterId == null
                  ? scores.genel
                  : scores.club(supporterId!);
              return RankedMatchRow(
                key: Key('matchRank-${match.id}'),
                match: match,
                rank: i + 1,
                score: score.mean,
                caption:
                    '${formatMatchDate(match.kickoff)} · '
                    '${evaluationCount(score.count)}',
              );
            },
          ),
        ),
      ],
    );
    final remote = scope.remote;
    if (remote == null) return body;
    return RefreshIndicator(
      color: JuriTheme.gold,
      backgroundColor: JuriTheme.surface,
      onRefresh: () => remote.refresh(),
      child: body,
    );
  }
}
