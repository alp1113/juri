import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/aggregation.dart';
import '../data/attributes.dart';
import '../data/local_state.dart';
import '../data/match_models.dart';
import '../data/models.dart';
import '../data/staff_models.dart';
import '../data/remote_takes.dart';
import '../l10n/strings.dart';
import '../shared/analysis.dart';
import '../shared/widgets.dart';
import 'coach_rating.dart';
import 'presidents.dart';

void openCoach(BuildContext context, Coach coach) =>
    openPage(context, CoachScreen(coach: coach));

class CoachScreen extends StatelessWidget {
  final Coach coach;
  const CoachScreen({super.key, required this.coach});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final assignments = repo.assignmentsForCoach(coach.id);
    final matches = <String, Match>{
      for (final a in assignments)
        if (repo.match(a.matchId) != null) a.matchId: repo.match(a.matchId)!,
    };
    final season = repo.coachSeasonScores(coach.id);
    final personal = CommunityAggregator.personalCoach(
      assignments: assignments,
      localReviews: scope.user.coachReviews.values,
      matches: matches,
    );
    final club = assignments.isEmpty
        ? Club.unknown('')
        : repo.club(assignments.first.clubId);
    final currentSpell = season.spell(club.id);
    final notes = [
      for (final a in assignments) ...[
        ...repo.reviewsForAssignment(a.id),
        if (scope.user.coachReviewFor(a.id) != null)
          scope.user.coachReviewFor(a.id)!,
      ],
    ].where((r) => (r.juriNotu ?? '').trim().isNotEmpty).toList();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: JuriTheme.background.withValues(alpha: .65),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 24),
            child: ClubBadge(club, size: 32),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: ProfileHero(
              clubId: club.id,
              heroTag: 'coach-${coach.id}',
              portrait: Portrait.coach(coach, clubId: club.id),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Eyebrow(
                    '${club.isUnknown ? Tr.t('coach') : club.name} · ${Tr.t('coach')}'
                        .toUpperCase(),
                    color: JuriTheme.gold,
                  ),
                  const SizedBox(height: 12),
                  Headline(
                    coach.name.replaceFirst(' ', '\n').toUpperCase(),
                    size: 52,
                  ),
                  if (coach.nationality != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      coach.nationality!,
                      style: const TextStyle(color: JuriTheme.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: JuriTheme.surface,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DualScoreCard(
                          genel: season.ready
                              ? season.genel
                              : const PopulationScore(count: 0),
                          club: currentSpell?.ready == true
                              ? currentSpell!.overall
                              : const PopulationScore(count: 0),
                          clubName: club.name,
                          accent: JuriTheme.clubColor(club.id),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          season.ready
                              ? '${CommunityAggregator.coverage(season.qualifyingMatches, season.eligibleAppearances)} ${Tr.t('coverage')}'
                              : Tr.t('seasonForming'),
                          style: const TextStyle(
                            fontSize: 11,
                            color: JuriTheme.muted,
                          ),
                        ),
                        if (personal.overall.count > 0) ...[
                          const SizedBox(height: 18),
                          const Divider(),
                          const SizedBox(height: 14),
                          Text(
                            Tr.t('personalSeason'),
                            style: const TextStyle(
                              fontSize: 11,
                              color: JuriTheme.muted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Headline(
                            personal.overall.displayAverage,
                            size: 42,
                            color: JuriTheme.gold,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (assignments.isNotEmpty) ...[
                    SectionHeading(Tr.t('analyzeCoach')),
                    AttributeAnalysisBoard(
                      accent: JuriTheme.clubColor(club.id),
                      insights: [
                        for (final attr in AttributeCatalog.coach.attributes)
                          AttributeInsight(
                            attribute: attr,
                            community:
                                season.genelAttributes[attr.key] ??
                                const PopulationScore(count: 0),
                            personal:
                                (personal.attributes[attr.key]?.count ?? 0) > 0
                                ? personal.attributes[attr.key]!.mean
                                : null,
                          ),
                      ],
                    ),
                    SectionHeading(Tr.t('coachMatches')),
                    for (final a in assignments)
                      _matchRow(context, a, repo.match(a.matchId), scope),
                    SectionHeading(Tr.t('publicReviews')),
                    LoadNotes(NotesOf.coach, coach.id),
                    if (notes.isEmpty)
                      Text(
                        Tr.t('unrated'),
                        style: const TextStyle(
                          color: JuriTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                    for (final review in notes.take(12))
                      _note(context, review, repo),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Text(
                        Tr.t('noCoachMatches'),
                        style: const TextStyle(color: JuriTheme.muted),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _matchRow(
    BuildContext context,
    CoachAssignment assignment,
    Match? match,
    AppScope scope,
  ) {
    if (match == null) return const SizedBox.shrink();
    final repo = scope.repository;
    final opponent = repo.club(match.opponentOf(assignment.clubId));
    final own = scope.user.coachReviewFor(assignment.id);
    final scores = repo.coachAssignmentScores(assignment);
    final open = match.reviewsOpen;
    return ListTile(
      key: Key('coach-match-${assignment.id}'),
      contentPadding: EdgeInsets.zero,
      leading: ClubBadge(opponent, size: 32),
      title: Text('${opponent.name} · ${match.result}'),
      subtitle: Text(
        [
          formatMatchDate(match.kickoff),
          if (assignment.interim) Tr.t('interimCoach'),
          if (!assignment.onTouchline) Tr.t('notOnTouchline'),
          if (own != null)
            '${Tr.t('yourRating')} ${formatScore(own.genelPuan)}',
          if (scores.genel.published)
            '${Tr.t('genelSkor')} ${scores.genel.displayAverage}',
        ].join(' · '),
      ),
      trailing: open
          ? IconButton(
              key: Key('rate-coach-${assignment.id}'),
              onPressed: () => openCoachRating(context, assignment),
              icon: const Icon(Icons.tune, size: 18),
            )
          : null,
      onTap: open ? () => openCoachRating(context, assignment) : null,
    );
  }

  Widget _note(BuildContext context, CoachReview review, repo) {
    final assignment = repo.coachAssignment(review.assignmentId);
    final match = assignment == null ? null : repo.match(assignment.matchId);
    final local = review.userId == localUserId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (local)
                Tr.t('yourReview')
              else
                review.authorName ?? review.userId,
              formatScore(review.genelPuan),
              if (match != null) formatMatchDate(match.kickoff),
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: JuriTheme.muted),
          ),
          const SizedBox(height: 4),
          Text(review.juriNotu!.trim(), style: const TextStyle(height: 1.45)),
        ],
      ),
    );
  }
}

/// Both clubs' coaches on a match page.
class MatchCoachStrip extends StatelessWidget {
  final Match match;
  const MatchCoachStrip({super.key, required this.match});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final assignments = repo.assignmentsForMatch(match.id);
    if (assignments.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(Tr.t('coaches')),
        for (final a in assignments)
          CoachMatchCard(assignment: a, match: match),
      ],
    );
  }
}

class CoachMatchCard extends StatelessWidget {
  final CoachAssignment assignment;
  final Match match;
  const CoachMatchCard({
    super.key,
    required this.assignment,
    required this.match,
  });

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final coach = repo.coach(assignment.coachId);
    if (coach == null) return const SizedBox.shrink();
    final club = repo.club(assignment.clubId);
    final own = scope.user.coachReviewFor(assignment.id);
    final scores = repo.coachAssignmentScores(assignment);
    final open = match.reviewsOpen;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: () => openCoach(context, coach),
        child: Container(
          key: Key('match-coach-${assignment.id}'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: JuriTheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Hero(
                      tag: 'coach-${coach.id}',
                      child: Portrait.coach(
                        coach,
                        clubId: club.id,
                        width: 44,
                        height: 52,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ClubBadge(club, size: 28, linked: false),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          coach.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            club.name,
                            if (assignment.interim) Tr.t('interimCoach'),
                          ].join(' · '),
                          style: const TextStyle(
                            fontSize: 11,
                            color: JuriTheme.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (scores.genel.published)
                    Headline(scores.genel.displayAverage, size: 28)
                  else if (own != null)
                    Headline(
                      formatScore(own.genelPuan),
                      size: 28,
                      color: JuriTheme.gold,
                    ),
                ],
              ),
              if (!assignment.onTouchline) ...[
                const SizedBox(height: 8),
                Text(
                  Tr.t('notOnTouchline'),
                  style: const TextStyle(fontSize: 11, color: JuriTheme.gold),
                ),
              ],
              if (open) ...[
                const SizedBox(height: 12),
                FilledButton(
                  key: Key('match-rate-coach-${assignment.id}'),
                  onPressed: () => openCoachRating(context, assignment),
                  child: Text(
                    Tr.t(own != null ? 'rateCoachAgain' : 'rateCoach'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ClubStaffRow extends StatelessWidget {
  final String clubId;
  const ClubStaffRow({super.key, required this.clubId});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final spell = repo.currentSpellForClub(clubId);
    final term = repo.currentTermForClub(clubId);
    final coach = spell == null ? null : repo.coach(spell.coachId);
    final president = term == null ? null : repo.president(term.presidentId);
    if (coach == null && president == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (coach != null)
          StaffPersonRow(
            key: Key('club-coach-${coach.id}'),
            heroTag: 'coach-${coach.id}',
            portrait: Portrait.coach(
              coach,
              clubId: clubId,
              width: 52,
              height: 60,
            ),
            name: coach.name,
            subtitle: [
              Tr.t('coach'),
              if (spell!.interim) Tr.t('interimCoach'),
            ].join(' · '),
            onTap: () => openCoach(context, coach),
          ),
        if (president != null && term != null)
          StaffPersonRow(
            key: Key('club-president-${president.id}'),
            heroTag: 'president-${president.id}',
            portrait: Portrait.president(
              president,
              clubId: clubId,
              width: 52,
              height: 60,
            ),
            name: president.name,
            subtitle: Tr.t('presidentAndBoard'),
            onTap: () => openPresident(context, president),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
