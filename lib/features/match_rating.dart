import 'verdict_result.dart';
import 'sharing.dart';
import 'match_posts.dart';
import 'auth.dart';
import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/aggregation.dart';
import '../data/feed_models.dart';
import '../data/match_models.dart';
import '../data/models.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'supporter.dart';

void openMatchRating(BuildContext context, Match match) =>
    openPage(context, MatchRatingScreen(match: match));

/// A verdict on the fixture itself.
///
/// Deliberately thinner than the player screen: a match has no attribute
/// template, no minutes and nothing to verify, so there is one number and one
/// optional sentence. Everything else about the shape — half steps, the
/// affiliation snapshot, save-then-publish — matches how a player is rated,
/// because a supporter should not have to learn two rating flows.
class MatchRatingScreen extends StatefulWidget {
  final Match match;
  const MatchRatingScreen({super.key, required this.match});
  @override
  State<MatchRatingScreen> createState() => _MatchRatingScreenState();
}

class _MatchRatingScreenState extends State<MatchRatingScreen> {
  double? score;
  late TextEditingController note;
  bool saving = false, loaded = false;

  @override
  void initState() {
    super.initState();
    note = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaded) return;
    loaded = true;
    final rating = AppScope.of(context).user.matchRatingFor(widget.match.id);
    if (rating == null) return;
    score = rating.score;
    note.text = rating.note ?? '';
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!await ensureContributor(context) || !mounted) return;
    final scope = AppScope.of(context);
    if (score == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(Tr.t('requiredOverall'))));
      return;
    }
    setState(() => saving = true);
    try {
      await scope.saveAndPublishMatchRating(
        matchId: widget.match.id,
        score: score!,
        note: note.text,
      );
      scope.tick();
      if (mounted) showVerdictResult(context, matchId: widget.match.id);
    } catch (_) {
      if (mounted) {
        showSaveError(context);
        setState(() => saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final match = widget.match;
    final home = repo.club(match.homeClubId);
    final away = repo.club(match.awayClubId);
    if (!match.reviewsOpen) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            '${home.shortName} – ${away.shortName}',
            style: const TextStyle(fontSize: 14),
          ),
        ),
        body: EmptyView(
          title: Tr.t('matchRatingClosed'),
          body: Tr.t('matchRatingBody'),
          action: FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(Tr.t('back')),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${home.shortName} – ${away.shortName}',
          style: const TextStyle(fontSize: 14),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        children: [
          MatchScoreline(match: match, home: home, away: away),
          const SizedBox(height: 10),
          Text(
            '${match.competition} · ${formatMatchDateLong(match.kickoff)}',
            style: const TextStyle(fontSize: 12, color: JuriTheme.muted),
          ),
          const SizedBox(height: 18),
          Headline(Tr.t('matchRatingTitle'), size: 44),
          const SizedBox(height: 12),
          Text(
            Tr.t('matchRatingBody'),
            style: const TextStyle(
              color: JuriTheme.muted,
              fontSize: 13,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 22),
          Eyebrow(Tr.t('matchScoreLabel'), color: JuriTheme.gold),
          const SizedBox(height: 12),
          Center(
            child: Headline(
              score == null ? Tr.t('emptyScore') : formatScore(score!),
              size: 88,
              color: JuriTheme.gold,
            ),
          ),
          Slider(
            key: const Key('matchScoreSlider'),
            min: 1,
            max: 10,
            divisions: 18,
            value: score ?? 5.5,
            label: formatScore(score ?? 5.5),
            onChanged: (v) {
              scope.tick();
              setState(() => score = snapHalf(v));
            },
          ),
          Row(
            children: [
              IconButton(
                key: const Key('matchScoreMinus'),
                onPressed: () => setState(
                  () => score = snapHalf((score ?? 6) - 0.5).clamp(1, 10),
                ),
                icon: const Icon(Icons.remove),
                tooltip: Tr.t('lower'),
              ),
              const Spacer(),
              IconButton(
                key: const Key('matchScorePlus'),
                onPressed: () => setState(
                  () => score = snapHalf((score ?? 5) + 0.5).clamp(1, 10),
                ),
                icon: const Icon(Icons.add),
                tooltip: Tr.t('higher'),
              ),
            ],
          ),
          Text(
            Tr.t('halfStep'),
            style: const TextStyle(fontSize: 10, color: JuriTheme.muted),
          ),
          const SizedBox(height: 24),
          Text(
            Tr.t('juriNotu'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            Tr.t('optionalNote'),
            style: const TextStyle(fontSize: 11, color: JuriTheme.muted),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('matchNote'),
            controller: note,
            maxLines: 4,
            maxLength: takeMaxLength,
            decoration: InputDecoration(hintText: Tr.t('matchNoteHint')),
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const Key('saveMatchRating'),
            onPressed: saving ? null : _save,
            child: Text(
              Tr.t(
                scope.user.matchRatingFor(match.id) != null
                    ? 'rateMatchAgain'
                    : 'rateMatch',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            Tr.t('affiliationSnapshot'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, color: JuriTheme.muted),
          ),
        ],
      ),
    );
  }
}

/// The crowd's verdict on a fixture, with both stands beside it.
///
/// Same argument as [DualScoreCard] makes for a player: the average of two
/// ends of a ground that disagreed is the one number nobody in the stadium
/// would recognise, so the split is shown rather than flattened.
class MatchScoreCard extends StatelessWidget {
  final Match match;
  const MatchScoreCard({super.key, required this.match});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final scores = repo.matchScores(match.id);
    final own = scope.user.matchRatingFor(match.id);
    final home = repo.club(match.homeClubId);
    final away = repo.club(match.awayClubId);
    final gap = scores.gapBetween(match.homeClubId, match.awayClubId);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: JuriTheme.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Eyebrow(
                  Tr.t('matchScoreHeading').toUpperCase(),
                  color: JuriTheme.gold,
                ),
              ),
              if (own != null) ScoreChip(own.score),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _block(Tr.t('matchScoreLabel'), scores.genel)),
              const SizedBox(width: 16),
              Expanded(
                child: _block(
                  home.shortName.isEmpty ? home.name : home.shortName,
                  scores.club(match.homeClubId),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _block(
                  away.shortName.isEmpty ? away.name : away.shortName,
                  scores.club(match.awayClubId),
                ),
              ),
            ],
          ),
          if (scores.genel.published) ...[
            const SizedBox(height: 18),
            RatingDistribution(score: scores.genel),
          ],
          if (gap != null && gap >= 1) ...[
            const SizedBox(height: 10),
            Text(
              Tr.fill('standGap', {'n': formatScore(gap)}),
              style: const TextStyle(fontSize: 11, color: JuriTheme.gold),
            ),
          ],
          if (own != null) ...[
            const SizedBox(height: 12),
            Text(
              '${Tr.t('yourMatchScore')}: ${formatScore(own.score)}',
              style: const TextStyle(fontSize: 11, color: JuriTheme.muted),
            ),
          ],
          if (scores.genel.published)
            TextButton.icon(
              icon: const Icon(Icons.ios_share, size: 18),
              label: const Text('Tribünleri paylaş'),
              onPressed: () => showVerdictShare(
                context,
                title: '${home.shortName} – ${away.shortName}',
                subtitle:
                    '${match.result} · ${formatMatchDateLong(match.kickoff)}',
                path: '/match/${match.id}',
                verdict:
                    '${scores.genel.displayAverage} / 10 · ${scores.genel.count} değerlendirme',
                body:
                    '${home.shortName}: ${scores.club(home.id).published ? scores.club(home.id).displayAverage : "Henüz yeterli puan yok"} (${scores.club(home.id).count} oy)\n${away.shortName}: ${scores.club(away.id).published ? scores.club(away.id).displayAverage : "Henüz yeterli puan yok"} (${scores.club(away.id).count} oy)',
              ),
            ),
          const SizedBox(height: 14),
          if (match.reviewsOpen)
            FilledButton(
              key: const Key('rateMatch'),
              onPressed: () => openMatchRating(context, match),
              child: Text(Tr.t(own == null ? 'rateMatch' : 'rateMatchAgain')),
            )
          else
            Text(
              Tr.t('matchRatingClosed'),
              style: const TextStyle(fontSize: 11, color: JuriTheme.muted),
            ),
        ],
      ),
    );
  }

  Widget _block(String title, PopulationScore score) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11, color: JuriTheme.muted),
      ),
      const SizedBox(height: 6),
      Headline(
        score.published ? score.displayAverage : Tr.t('emptyScore'),
        size: 34,
      ),
      const SizedBox(height: 4),
      Text(
        populationCaption(score),
        style: const TextStyle(
          fontSize: 10,
          color: JuriTheme.muted,
          height: 1.4,
        ),
      ),
    ],
  );
}

/// Everything supporters wrote about one fixture. The match equivalent of the
/// public notes under a performance.
class MatchNotes extends StatelessWidget {
  final Match match;
  const MatchNotes({super.key, required this.match});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final own = scope.user.matchRatingFor(match.id);
    final notes = [
      ...repo
          .ratingsForMatch(match.id)
          .where(
            (r) =>
                !r.mine &&
                (r.note ?? '').trim().isNotEmpty &&
                !scope.user.blockedUsers.contains(r.userId),
          ),
      if (own != null && (own.note ?? '').trim().isNotEmpty) own,
    ].toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (notes.isEmpty) {
      return Text(
        Tr.t('matchNotesEmpty'),
        style: const TextStyle(color: JuriTheme.muted, fontSize: 12),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final rating in notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MatchTakeCard(
              rating: rating,
              key: Key('matchNote-${rating.id}'),
            ),
          ),
      ],
    );
  }
}

class MatchNoteCard extends StatelessWidget {
  final MatchRating rating;
  const MatchNoteCard({super.key, required this.rating});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final club = scope.repository.club(rating.supporterClubId);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
              ClubBadge(club, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: rating.authorName == null
                    ? Text(
                        '${club.name} ${Tr.t('takeBy')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    : SupporterLink(
                        userId: rating.userId,
                        name:
                            '${rating.authorName} · '
                            '${club.name} ${Tr.t('takeBy')}',
                        clubId: rating.supporterClubId,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: JuriTheme.gold,
                        ),
                      ),
              ),
              Text(
                formatScore(rating.score),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(rating.note!, style: const TextStyle(fontSize: 13, height: 1.5)),
          const SizedBox(height: 6),
          Text(
            [
              formatMatchDateLong(rating.createdAt),
              if (rating.edited) Tr.t('edited'),
            ].join(' · '),
            style: const TextStyle(fontSize: 10, color: JuriTheme.muted),
          ),
        ],
      ),
    );
  }
}
