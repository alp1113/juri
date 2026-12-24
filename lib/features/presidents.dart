import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/aggregation.dart';
import '../data/attributes.dart';
import '../data/local_state.dart';
import '../data/models.dart';
import '../data/staff_models.dart';
import '../data/remote_takes.dart';
import '../l10n/strings.dart';
import '../shared/analysis.dart';
import '../shared/widgets.dart';
import 'president_rating.dart';

void openPresident(BuildContext context, President president) =>
    openPage(context, PresidentScreen(president: president));

class PresidentScreen extends StatelessWidget {
  final President president;
  const PresidentScreen({super.key, required this.president});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final terms = repo.termsForPresident(president.id);
    final headline =
        terms.where((t) => t.inOffice).firstOrNull ??
        (terms.isEmpty ? null : terms.first);

    final club = headline == null
        ? Club.unknown('')
        : repo.club(headline.clubId);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: JuriTheme.background.withValues(alpha: .65),
        actions: [
          if (headline != null)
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
              heroTag: 'president-${president.id}',
              portrait: Portrait.president(president, clubId: club.id),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Eyebrow(
                    Tr.t('presidentAndBoard').toUpperCase(),
                    color: JuriTheme.gold,
                  ),
                  const SizedBox(height: 12),
                  Headline(
                    president.name.replaceFirst(' ', '\n').toUpperCase(),
                    size: 52,
                  ),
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
                  Text(
                    Tr.t('presidentAndBoardBody'),
                    style: const TextStyle(
                      color: JuriTheme.muted,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                  if (terms.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Text(
                        Tr.t('unrated'),
                        style: const TextStyle(color: JuriTheme.muted),
                      ),
                    ),
                  for (final term in terms) _termCard(context, term, scope),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _termCard(BuildContext context, PresidentTerm term, AppScope scope) {
    final repo = scope.repository;
    final club = repo.club(term.clubId);
    final scores = repo.presidentTermScores(term);
    final own = scope.user.presidentReviewFor(term.id);
    final personal = CommunityAggregator.personalPresident(
      term: term,
      localReview: own,
    );
    final notes = [
      ...repo.reviewsForTerm(term.id),
      ?own,
    ].where((r) => (r.juriNotu ?? '').trim().isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading('${club.name} · ${term.season}'),
          Text(
            term.inOffice ? Tr.t('seasonOngoing') : Tr.t('leftOffice'),
            style: const TextStyle(fontSize: 12, color: JuriTheme.gold),
          ),
          if (term.inOffice) ...[
            const SizedBox(height: 8),
            Text(
              Tr.t('seasonOngoingBody'),
              style: const TextStyle(
                fontSize: 12,
                color: JuriTheme.muted,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 14),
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
                  genel: scores.genel,
                  club: scores.club,
                  clubName: club.name,
                  accent: JuriTheme.clubColor(club.id),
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
                const SizedBox(height: 16),
                FilledButton(
                  key: Key('rate-president-${term.id}'),
                  onPressed: () => openPresidentRating(context, term),
                  child: Text(
                    Tr.t(own != null ? 'ratePresidentAgain' : 'ratePresident'),
                  ),
                ),
              ],
            ),
          ),
          SectionHeading(Tr.t('analyzePresident')),
          AttributeAnalysisBoard(
            accent: JuriTheme.clubColor(club.id),
            insights: [
              for (final attr in AttributeCatalog.president.attributes)
                AttributeInsight(
                  attribute: attr,
                  community:
                      scores.genelAttributes[attr.key] ??
                      const PopulationScore(count: 0),
                  personal: (personal.attributes[attr.key]?.count ?? 0) > 0
                      ? personal.attributes[attr.key]!.mean
                      : null,
                ),
            ],
          ),
          SectionHeading(Tr.t('publicReviews')),
          LoadNotes(NotesOf.president, term.presidentId),
          if (notes.isEmpty)
            Text(
              Tr.t('unrated'),
              style: const TextStyle(color: JuriTheme.muted, fontSize: 12),
            ),
          for (final review in notes.take(12))
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (review.userId == localUserId)
                        Tr.t('yourReview')
                      else
                        review.authorName ?? review.userId,
                      formatScore(review.genelPuan),
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: 11,
                      color: JuriTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    review.juriNotu!.trim(),
                    style: const TextStyle(height: 1.45),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
