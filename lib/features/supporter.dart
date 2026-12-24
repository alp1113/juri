import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/accounts.dart';
import '../data/local_state.dart';
import '../data/match_models.dart';
import '../data/models.dart';
import '../data/profiles.dart';
import '../data/staff_models.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'coaches.dart';
import 'matches.dart';
import 'performance.dart';
import 'players.dart';
import 'presidents.dart';

/// Opens somebody else's profile.
///
/// Every place a username appears is a way in: a take in the feed, a reply in
/// a thread, a note under a match. A supporter's badge is already public — the
/// whole product turns on knowing which stand somebody is speaking from — so
/// the record of what they have said is public with it.
void openSupporter(
  BuildContext context, {
  required String userId,
  String? username,
  String? clubId,
}) => openPage(
  context,
  SupporterScreen(userId: userId, username: username, clubId: clubId),
);

/// A username, rendered as the link it is.
class SupporterLink extends StatelessWidget {
  final String userId, name;
  final String? clubId;
  final TextStyle? style;
  const SupporterLink({
    super.key,
    required this.userId,
    required this.name,
    this.clubId,
    this.style,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$name · ${Tr.t('seeProfile')}',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => openSupporter(
        context,
        userId: userId,
        username: name,
        clubId: clubId,
      ),
      // A byline is one line of 10pt text: about eleven logical pixels of
      // target, which is a miss on a phone more often than it is a hit. The
      // padding is what makes this tappable rather than merely tap-handling.
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            // Nothing else in this app underlines a link, so the affordance is
            // a chevron: enough to say "there is a page behind this name"
            // without turning every byline into a hyperlink.
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: Icon(
                Icons.chevron_right,
                size: 13,
                color: style?.color ?? JuriTheme.gold,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SupporterScreen extends StatefulWidget {
  final String userId;
  final String? username, clubId;
  const SupporterScreen({
    super.key,
    required this.userId,
    this.username,
    this.clubId,
  });
  @override
  State<SupporterScreen> createState() => _SupporterScreenState();
}

class _SupporterScreenState extends State<SupporterScreen> {
  SupporterActivity? activity;
  String? errorKey;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final directory = AppScope.of(context).profiles;
    if (directory == null) {
      setState(() {
        loading = false;
        errorKey = 'profileLocalOnly';
      });
      return;
    }
    setState(() {
      loading = true;
      errorKey = null;
    });
    try {
      final result = await directory.activityFor(widget.userId);
      if (mounted) setState(() => activity = result);
    } on AccountFailure catch (e) {
      if (mounted) setState(() => errorKey = e.messageKey);
    } catch (_) {
      if (mounted) setState(() => errorKey = 'profileLoadError');
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final loaded = activity;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.username ?? Tr.t('supporterProfile'),
          style: const TextStyle(fontSize: 14),
        ),
      ),
      body: loading
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: JuriTheme.gold,
                ),
              ),
            )
          : loaded == null
          ? EmptyView(
              title: Tr.t('profileLoadError'),
              body: Tr.t(errorKey ?? 'authNetwork'),
              action: FilledButton(
                onPressed: _load,
                child: Text(Tr.t('retry')),
              ),
            )
          : RefreshIndicator(
              color: JuriTheme.gold,
              backgroundColor: JuriTheme.surface,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
                children: [SupporterProfileBody(activity: loaded)],
              ),
            ),
    );
  }
}

/// One supporter's record, rendered the same whether it came off this device
/// or off the server.
///
/// Both profiles show the same four things in the same order, because a reader
/// comparing themselves with somebody else should not have to translate
/// between two layouts.
class SupporterProfileBody extends StatelessWidget {
  final SupporterActivity activity;

  /// Extra rows the owner gets and a visitor does not — settings, sign-out.
  final Widget? footer;
  const SupporterProfileBody({super.key, required this.activity, this.footer});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final mine = activity.mine;
    final club = repo.club(activity.profile.clubId ?? '');
    final players = topPlayers(context, activity);
    final matches = topMatches(context, activity);
    final average = activity.averageScore;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                JuriTheme.clubColor(club.id).withValues(alpha: .19),
                JuriTheme.surface,
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Eyebrow(Tr.t('supporter')),
                  const Spacer(),
                  const Text(
                    'jüri',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -2,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              ClubBadge(club, size: 65),
              const SizedBox(height: 22),
              Headline(club.name.toUpperCase(), size: 38),
              if (activity.profile.username.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  activity.profile.username,
                  key: const Key('profileUsername'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: JuriTheme.gold,
                  ),
                ),
              ],
              if (activity.joinedAt != null) ...[
                const SizedBox(height: 6),
                Text(
                  '${Tr.t('supporterSince')} · '
                  '${formatMatchDateLong(activity.joinedAt!)}',
                  style: const TextStyle(fontSize: 11, color: JuriTheme.muted),
                ),
              ],
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 20),
              Row(
                children: [
                  _stat('${activity.reviews.length}', Tr.t('ratings')),
                  _stat(
                    '${activity.matchRatings.length}',
                    Tr.t('matchRatingsCount'),
                  ),
                  _stat('${activity.takeCount}', Tr.t('takesHeading')),
                  _stat(
                    average == null ? Tr.t('emptyScore') : formatScore(average),
                    Tr.t(mine ? 'averageGivenMine' : 'averageGiven'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (activity.silent)
          EmptyView(
            title: Tr.t(mine ? 'noRatings' : 'profileSilent'),
            body: Tr.t(mine ? 'noRatingsBody' : 'profileSilentBody'),
          ),
        if (players.isNotEmpty) ...[
          SectionHeading(
            Tr.t(mine ? 'topRatedPlayersMine' : 'topRatedPlayers'),
          ),
          for (final row in players)
            PlayerRow(
              key: Key('top-player-${row.player.id}'),
              player: row.player,
              club: repo.club(row.player.clubId),
              score: row.average,
              subtitle:
                  '${row.count} ${Tr.t('ratedTimes')} · '
                  '${repo.club(row.player.clubId).name}',
              onTap: () => openPlayer(context, row.player),
            ),
        ],
        if (matches.isNotEmpty) ...[
          SectionHeading(
            Tr.t(mine ? 'topRatedMatchesMine' : 'topRatedMatches'),
          ),
          for (final row in matches)
            RankedMatchRow(
              key: Key('top-match-${row.$1.id}'),
              match: row.$1,
              score: row.$2.score,
              caption: (row.$2.note ?? '').trim().isEmpty
                  ? formatMatchDate(row.$1.kickoff)
                  : row.$2.note!,
            ),
        ],
        if (activity.reviews.isNotEmpty) ...[
          SectionHeading(Tr.t(mine ? 'recentActivityMine' : 'recentActivity')),
          for (final review in activity.reviews.take(mine ? 200 : 40))
            _historyRow(context, review),
        ],
        if (activity.coachReviews.isNotEmpty) ...[
          SectionHeading(Tr.t(mine ? 'recentCoachesMine' : 'recentCoaches')),
          for (final review in activity.coachReviews.take(mine ? 200 : 40))
            _coachHistory(context, review),
        ],
        if (activity.presidentReviews.isNotEmpty) ...[
          SectionHeading(
            Tr.t(mine ? 'recentPresidentsMine' : 'recentPresidents'),
          ),
          for (final review in activity.presidentReviews.take(mine ? 200 : 40))
            _presidentHistory(context, review),
        ],
        ?footer,
      ],
    );
  }

  Widget _stat(String value, String label) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Headline(value, size: 34),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 2,
          style: const TextStyle(fontSize: 9, color: JuriTheme.muted),
        ),
      ],
    ),
  );

  Widget _historyRow(BuildContext context, MatchReview review) {
    final repo = AppScope.of(context).repository;
    final appearance = repo.appearance(review.appearanceId);
    final player = appearance == null ? null : repo.player(appearance.playerId);
    final match = appearance == null ? null : repo.match(appearance.matchId);
    if (player == null || appearance == null || match == null) {
      return const SizedBox.shrink();
    }
    final opponent = repo.club(match.opponentOf(appearance.clubId));
    return PlayerRow(
      key: Key('history-${review.appearanceId}'),
      player: player,
      club: repo.club(player.clubId),
      score: review.genelPuan,
      subtitle: [
        opponent.name,
        formatMatchDate(match.kickoff),
        if ((review.juriNotu ?? '').trim().isNotEmpty) review.juriNotu!.trim(),
      ].join(' · '),
      onTap: () => openPerformance(context, appearance),
    );
  }

  Widget _coachHistory(BuildContext context, CoachReview review) {
    final repo = AppScope.of(context).repository;
    final assignment = repo.coachAssignment(review.assignmentId);
    final coach = assignment == null ? null : repo.coach(assignment.coachId);
    final match = assignment == null ? null : repo.match(assignment.matchId);
    if (coach == null || assignment == null || match == null) {
      return const SizedBox.shrink();
    }
    final opponent = repo.club(match.opponentOf(assignment.clubId));
    return ListTile(
      key: Key('history-coach-${review.assignmentId}'),
      contentPadding: EdgeInsets.zero,
      title: Text(
        coach.name,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(
        [
          opponent.name,
          formatMatchDate(match.kickoff),
          if ((review.juriNotu ?? '').trim().isNotEmpty)
            review.juriNotu!.trim(),
        ].join(' · '),
      ),
      trailing: Text(formatScore(review.genelPuan)),
      onTap: () => openCoach(context, coach),
    );
  }

  Widget _presidentHistory(BuildContext context, PresidentReview review) {
    final repo = AppScope.of(context).repository;
    final terms = [
      for (final p in repo.presidents) ...repo.termsForPresident(p.id),
    ];
    final term = terms.where((t) => t.id == review.termId).firstOrNull;
    final president = term == null ? null : repo.president(term.presidentId);
    if (president == null || term == null) return const SizedBox.shrink();
    return ListTile(
      key: Key('history-president-${review.termId}'),
      contentPadding: EdgeInsets.zero,
      title: Text(
        president.name,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(
        [
          repo.club(term.clubId).name,
          term.season,
          if ((review.juriNotu ?? '').trim().isNotEmpty)
            review.juriNotu!.trim(),
        ].join(' · '),
      ),
      trailing: Text(formatScore(review.genelPuan)),
      onTap: () => openPresident(context, president),
    );
  }
}

/// One player, as one supporter has judged them across the season.
class RatedPlayer {
  final Player player;
  final double average;
  final int count;
  const RatedPlayer(this.player, this.average, this.count);
}

/// The players this supporter rates most highly, best first.
///
/// Ranked on the mean rather than a single high score, and a tie goes to the
/// player they have watched more often: one 10 given on a whim should not
/// outrank four 9s.
List<RatedPlayer> topPlayers(
  BuildContext context,
  SupporterActivity activity, {
  int limit = 5,
}) {
  final repo = AppScope.of(context).repository;
  final scores = <String, List<double>>{};
  for (final review in activity.reviews) {
    final appearance = repo.appearance(review.appearanceId);
    if (appearance == null) continue;
    (scores[appearance.playerId] ??= []).add(review.genelPuan);
  }
  final rows = <RatedPlayer>[];
  scores.forEach((playerId, values) {
    final player = repo.player(playerId);
    if (player == null) return;
    rows.add(
      RatedPlayer(
        player,
        values.reduce((a, b) => a + b) / values.length,
        values.length,
      ),
    );
  });
  rows.sort((a, b) {
    final byScore = b.average.compareTo(a.average);
    if (byScore != 0) return byScore;
    final byCount = b.count.compareTo(a.count);
    return byCount != 0 ? byCount : a.player.name.compareTo(b.player.name);
  });
  return rows.take(limit).toList();
}

/// The fixtures this supporter thought were worth watching, best first.
List<(Match, MatchRating)> topMatches(
  BuildContext context,
  SupporterActivity activity, {
  int limit = 5,
}) {
  final repo = AppScope.of(context).repository;
  final rows = <(Match, MatchRating)>[];
  for (final rating in activity.matchRatings) {
    final match = repo.match(rating.matchId);
    if (match == null) continue;
    rows.add((match, rating));
  }
  rows.sort((a, b) {
    final byScore = b.$2.score.compareTo(a.$2.score);
    return byScore != 0 ? byScore : b.$1.kickoff.compareTo(a.$1.kickoff);
  });
  return rows.take(limit).toList();
}

/// This device's own record, in the shape a public profile has.
///
/// The local build has no account, so the username is empty and the body falls
/// back to the club badge for identity — which is exactly what the app looked
/// like before there was a server.
SupporterActivity localActivity(BuildContext context) {
  final scope = AppScope.of(context);
  final profile = scope.accounts?.profile;
  return SupporterActivity(
    profile:
        profile ??
        SupporterProfile(
          id: localUserId,
          username: '',
          clubId: scope.user.clubId,
        ),
    reviews: scope.user.reviewHistory,
    matchRatings: scope.user.matchRatingHistory,
    coachReviews: scope.user.coachReviewHistory,
    presidentReviews: scope.user.presidentReviewHistory,
    mine: true,
  );
}

/// Finding a supporter who has not turned up in your feed yet.
class SupporterDirectoryScreen extends StatefulWidget {
  const SupporterDirectoryScreen({super.key});
  @override
  State<SupporterDirectoryScreen> createState() =>
      _SupporterDirectoryScreenState();
}

class _SupporterDirectoryScreenState extends State<SupporterDirectoryScreen> {
  List<SupporterProfile> results = const [];
  String query = '';
  bool loading = false;
  String? errorKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
  }

  Future<void> _search() async {
    final directory = AppScope.of(context).profiles;
    if (directory == null) {
      setState(() => errorKey = 'profileLocalOnly');
      return;
    }
    setState(() {
      loading = true;
      errorKey = null;
    });
    try {
      final found = await directory.search(query);
      if (mounted) setState(() => results = found);
    } on AccountFailure catch (e) {
      if (mounted) setState(() => errorKey = e.messageKey);
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          Tr.t('supporterDirectory'),
          style: const TextStyle(fontSize: 14),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 36),
        children: [
          TextField(
            key: const Key('supporterSearch'),
            onChanged: (v) => setState(() => query = v),
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: Tr.t('supporterSearchHint'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                onPressed: _search,
                icon: const Icon(Icons.arrow_forward),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (errorKey != null)
            Text(
              Tr.t(errorKey!),
              style: const TextStyle(fontSize: 11, color: JuriTheme.gold),
            ),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: JuriTheme.gold,
                  ),
                ),
              ),
            )
          else if (results.isEmpty && errorKey == null)
            EmptyView(
              title: Tr.t('noSupporters'),
              body: Tr.t('noSupportersBody'),
            ),
          for (final profile in results)
            ListTile(
              key: Key('supporter-${profile.id}'),
              contentPadding: EdgeInsets.zero,
              leading: ClubBadge(
                repo.club(profile.clubId ?? ''),
                size: 30,
                linked: false,
              ),
              title: Text(profile.username),
              subtitle: Text(repo.club(profile.clubId ?? '').name),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openSupporter(
                context,
                userId: profile.id,
                username: profile.username,
                clubId: profile.clubId,
              ),
            ),
        ],
      ),
    );
  }
}
