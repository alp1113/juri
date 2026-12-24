import 'auth.dart';
import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/attributes.dart';
import '../data/feed_models.dart';
import '../data/models.dart';
import '../data/staff_models.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'rating.dart';

void openCoachRating(BuildContext context, CoachAssignment assignment) =>
    openPage(context, CoachRatingScreen(assignment: assignment));

class CoachRatingScreen extends StatefulWidget {
  final CoachAssignment assignment;
  const CoachRatingScreen({super.key, required this.assignment});
  @override
  State<CoachRatingScreen> createState() => _CoachRatingScreenState();
}

class _CoachRatingScreenState extends State<CoachRatingScreen> {
  double? genel;
  late Map<String, double?> attrs;
  late TextEditingController note;
  bool analyze = false, saving = false, loaded = false;

  @override
  void initState() {
    super.initState();
    attrs = {
      for (final a in widget.assignment.template.attributes) a.key: null,
    };
    note = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaded) return;
    loaded = true;
    final review = AppScope.of(
      context,
    ).user.coachReviewFor(widget.assignment.id);
    if (review == null) return;
    genel = review.genelPuan;
    for (final e in review.attributes.entries) {
      attrs[e.key] = e.value;
    }
    analyze = review.attributes.isNotEmpty;
    note.text = review.juriNotu ?? '';
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!await ensureContributor(context) || !mounted) return;
    final scope = AppScope.of(context);
    if (genel == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(Tr.t('requiredOverall'))));
      return;
    }
    setState(() => saving = true);
    try {
      await scope.saveAndPublishCoachReview(
        assignmentId: widget.assignment.id,
        genelPuan: genel!,
        attributes: {
          for (final e in attrs.entries)
            if (e.value != null) e.key: e.value!,
        },
        juriNotu: note.text,
      );
      scope.tick();
      if (mounted) finishPublished(context);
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
    final assignment = widget.assignment;
    final coach = repo.coach(assignment.coachId);
    final match = repo.match(assignment.matchId);
    final club = repo.club(assignment.clubId);
    if (coach == null || match == null) {
      return const Scaffold(body: SizedBox.shrink());
    }
    if (!match.reviewsOpen) {
      return Scaffold(
        appBar: AppBar(
          title: Text(coach.name, style: const TextStyle(fontSize: 14)),
        ),
        body: EmptyView(
          title: Tr.t('ratingClosed'),
          body: Tr.t('coachRatingBody'),
          action: FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(Tr.t('back')),
          ),
        ),
      );
    }
    final own = scope.user.coachReviewFor(assignment.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(coach.name, style: const TextStyle(fontSize: 14)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Portrait.coach(
                    coach,
                    clubId: club.id,
                    width: 44,
                    height: 52,
                  ),
                ),
                const SizedBox(width: 10),
                ClubBadge(club, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${club.name} · ${formatMatchDate(match.kickoff)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: JuriTheme.muted,
                    ),
                  ),
                ),
              ],
            ),
            if (assignment.interim) ...[
              const SizedBox(height: 8),
              Eyebrow(Tr.t('interimCoach'), color: JuriTheme.gold),
            ],
            if (!assignment.onTouchline) ...[
              const SizedBox(height: 8),
              Text(
                Tr.t('notOnTouchline'),
                style: const TextStyle(fontSize: 12, color: JuriTheme.gold),
              ),
            ],
            const SizedBox(height: 16),
            Headline(Tr.t('coachRatingTitle'), size: 46),
            const SizedBox(height: 10),
            Text(
              Tr.t('coachRatingBody'),
              style: const TextStyle(
                color: JuriTheme.muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              AttributeCatalog.coachHint,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 22),
            Eyebrow(Tr.t('genelPuan'), color: JuriTheme.gold),
            const SizedBox(height: 12),
            Center(
              child: Headline(
                genel == null ? Tr.t('emptyScore') : formatScore(genel!),
                size: 88,
                color: JuriTheme.gold,
              ),
            ),
            ScoreStepper(
              value: genel,
              onChanged: (v) {
                scope.tick();
                setState(() => genel = v);
              },
              sliderKey: const Key('coachGenelSlider'),
              plusKey: const Key('coachGenelPlus'),
              minusKey: const Key('coachGenelMinus'),
            ),
            Text(
              Tr.t('halfStep'),
              style: const TextStyle(fontSize: 10, color: JuriTheme.muted),
            ),
            const SizedBox(height: 22),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(Tr.t('analyzeCoach')),
              value: analyze,
              onChanged: (v) => setState(() => analyze = v),
            ),
            if (analyze)
              for (final attr in assignment.template.attributes)
                AttributeField(
                  attr: attr,
                  value: attrs[attr.key],
                  onChanged: (v) => setState(() => attrs[attr.key] = v),
                  onClear: () => setState(() => attrs[attr.key] = null),
                  onTick: scope.tick,
                ),
            const SizedBox(height: 12),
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
              controller: note,
              maxLines: 4,
              maxLength: takeMaxLength,
              decoration: InputDecoration(hintText: Tr.t('takeHint')),
            ),
            const SizedBox(height: 22),
            FilledButton(
              key: const Key('saveCoachReview'),
              onPressed: saving ? null : _save,
              child: Text(Tr.t(own != null ? 'rateCoachAgain' : 'rateCoach')),
            ),
            const SizedBox(height: 10),
            Text(
              Tr.t('affiliationSnapshot'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10, color: JuriTheme.muted),
            ),
          ],
        ),
      ),
    );
  }
}
