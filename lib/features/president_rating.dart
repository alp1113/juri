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

void openPresidentRating(BuildContext context, PresidentTerm term) =>
    openPage(context, PresidentRatingScreen(term: term));

class PresidentRatingScreen extends StatefulWidget {
  final PresidentTerm term;
  const PresidentRatingScreen({super.key, required this.term});
  @override
  State<PresidentRatingScreen> createState() => _PresidentRatingScreenState();
}

class _PresidentRatingScreenState extends State<PresidentRatingScreen> {
  double? genel;
  late Map<String, double?> attrs;
  late TextEditingController note;
  bool analyze = false, saving = false, loaded = false;

  @override
  void initState() {
    super.initState();
    attrs = {
      for (final a in AttributeCatalog.president.attributes) a.key: null,
    };
    note = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loaded) return;
    loaded = true;
    final review = AppScope.of(context).user.presidentReviewFor(widget.term.id);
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
      await scope.saveAndPublishPresidentReview(
        termId: widget.term.id,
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
    final term = widget.term;
    final president = repo.president(term.presidentId);
    final club = repo.club(term.clubId);
    if (president == null) {
      return const Scaffold(body: SizedBox.shrink());
    }
    final own = scope.user.presidentReviewFor(term.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(president.name, style: const TextStyle(fontSize: 14)),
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
                  child: Portrait.president(
                    president,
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
                    '${club.name} · ${term.season}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: JuriTheme.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Eyebrow(Tr.t('presidentAndBoard'), color: JuriTheme.gold),
            const SizedBox(height: 10),
            Headline(Tr.t('presidentRatingTitle'), size: 46),
            const SizedBox(height: 10),
            Text(
              Tr.t('presidentRatingBody'),
              style: const TextStyle(
                color: JuriTheme.muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              Tr.t('presidentAndBoardBody'),
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
            if (term.inOffice) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: JuriTheme.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: JuriTheme.gold.withValues(alpha: .4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Tr.t('seasonOngoing'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      Tr.t('seasonOngoingBody'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: JuriTheme.muted,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
              sliderKey: const Key('presidentGenelSlider'),
              plusKey: const Key('presidentGenelPlus'),
              minusKey: const Key('presidentGenelMinus'),
            ),
            Text(
              Tr.t('halfStep'),
              style: const TextStyle(fontSize: 10, color: JuriTheme.muted),
            ),
            const SizedBox(height: 22),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(Tr.t('analyzePresident')),
              value: analyze,
              onChanged: (v) => setState(() => analyze = v),
            ),
            if (analyze)
              for (final attr in AttributeCatalog.president.attributes)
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
              key: const Key('savePresidentReview'),
              onPressed: saving ? null : _save,
              child: Text(
                Tr.t(own != null ? 'ratePresidentAgain' : 'ratePresident'),
              ),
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
