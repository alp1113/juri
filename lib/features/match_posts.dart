import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/match_models.dart';
import '../data/models.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'auth.dart';
import 'community_actions.dart';
import 'match_rating.dart';
import 'matches.dart';
import 'sharing.dart';
import 'supporter.dart';

List<MatchRating> visibleMatchTakes(BuildContext context) {
  final scope = AppScope.of(context);
  final remote = scope.remote?.matchTakes ?? const <MatchRating>[];
  final remoteMatches = {
    for (final r in remote.where((r) => r.mine)) r.matchId,
  };
  return [
    ...remote,
    for (final r in scope.user.matchRatingHistory)
      if (!remoteMatches.contains(r.matchId) &&
          r.note?.trim().isNotEmpty == true)
        r,
  ]..sort(
    (a, b) => (b.editedAt ?? b.createdAt).compareTo(a.editedAt ?? a.createdAt),
  );
}

class MatchTakeCard extends StatelessWidget {
  final MatchRating rating;
  final bool threadLink;
  const MatchTakeCard({
    super.key,
    required this.rating,
    this.threadLink = true,
  });
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final match = repo.match(rating.matchId);
    if (match == null) return const SizedBox.shrink();
    final home = repo.club(match.homeClubId),
        away = repo.club(match.awayClubId);
    final own = rating.mine || rating.userId == 'local-user';
    final published = !rating.id.startsWith('local-');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: JuriTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: JuriTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClubBadge(repo.club(rating.supporterClubId), size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: TextButton(
                  onPressed: own
                      ? null
                      : () => openSupporter(context, userId: rating.userId),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      own ? 'Sen' : '@${rating.authorName ?? 'taraftar'}',
                      style: const TextStyle(
                        color: JuriTheme.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              ScoreChip(rating.score),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            rating.note ?? '',
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => openMatch(context, match),
            child: Text(
              '${home.shortName} ${match.result} ${away.shortName} · ${formatMatchDate(match.kickoff)}',
            ),
          ),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (threadLink && published)
                TextButton.icon(
                  onPressed: () =>
                      openPage(context, MatchThreadScreen(rating: rating)),
                  icon: const Icon(Icons.chat_bubble_outline, size: 18),
                  label: const Text('Yanıtlar'),
                ),
              IconButton(
                tooltip: 'Paylaş',
                onPressed: () => showVerdictShare(
                  context,
                  title: '${home.shortName} – ${away.shortName}',
                  subtitle: formatMatchDateLong(match.kickoff),
                  path: '/match/${match.id}',
                  verdict:
                      '${formatScore(rating.score)} / 10 · Taraftarın puanı',
                  body: rating.note,
                  supporter:
                      '${repo.club(rating.supporterClubId).name} tribünü',
                ),
                icon: const Icon(Icons.ios_share, size: 19),
              ),
              if (own)
                TextButton(
                  onPressed: () => openMatchRating(context, match),
                  child: const Text('Düzenle'),
                )
              else if (scope.community != null)
                PopupMenuButton<String>(
                  tooltip: 'Diğer işlemler',
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'report', child: Text('Bildir')),
                    PopupMenuItem(
                      value: 'block',
                      child: Text('Taraftarı engelle'),
                    ),
                  ],
                  onSelected: (v) async {
                    if (v == 'report') {
                      await reportContent(context, rating.id, 'match');
                      return;
                    }
                    if (!await ensureContributor(context) || !context.mounted) {
                      return;
                    }
                    try {
                      await AppScope.of(context).remote?.block(rating.userId);
                    } catch (_) {
                      if (context.mounted) showSaveError(context);
                    }
                  },
                ),
            ],
          ),
          if (!published)
            const Text(
              'Cihazına kaydedildi · henüz paylaşılmadı',
              style: TextStyle(color: JuriTheme.muted, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class MatchThreadScreen extends StatefulWidget {
  final MatchRating rating;
  const MatchThreadScreen({super.key, required this.rating});
  @override
  State<MatchThreadScreen> createState() => _MatchThreadScreenState();
}

class _MatchThreadScreenState extends State<MatchThreadScreen> {
  final body = TextEditingController();
  List<Map<String, dynamic>> replies = [];
  bool loading = true, sending = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final result =
          await AppScope.of(
            context,
          ).community?.matchReplies(widget.rating.id) ??
          [];
      if (mounted) {
        setState(() {
          replies = result;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Yanıtlar yüklenemedi.');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> send() async {
    if (body.text.trim().isEmpty || sending) return;
    if (!await ensureContributor(context) || !mounted) return;
    final scope = AppScope.of(context);
    setState(() => sending = true);
    try {
      await scope.community!.replyToMatch(
        widget.rating.id,
        body.text,
        scope.user.clubId!,
      );
      body.clear();
      if (mounted) await load();
    } catch (_) {
      if (mounted) showSaveError(context);
    }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Maçın sözleri')),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  MatchTakeCard(rating: widget.rating, threadLink: false),
                  const SizedBox(height: 20),
                  if (loading)
                    const BusyLine()
                  else if (error != null)
                    TextButton(
                      onPressed: load,
                      child: Text('$error Yeniden dene'),
                    )
                  else if (replies.isEmpty)
                    const EmptyView(
                      title: 'İlk yanıtı sen yaz',
                      body: 'Fikre cevap ver, kişiye değil.',
                    ),
                  for (final r in replies)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ClubBadge(
                                  scope.repository.club(
                                    '${r['supporter_club_id']}',
                                  ),
                                  size: 22,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextButton(
                                    onPressed: () => openSupporter(
                                      context,
                                      userId: '${r['user_id']}',
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        '@${(r['profiles'] as Map?)?['username'] ?? 'taraftar'}',
                                      ),
                                    ),
                                  ),
                                ),
                                if (r['user_id'] != scope.accounts?.profile?.id)
                                  IconButton(
                                    tooltip: 'Bildir',
                                    onPressed: () => reportContent(
                                      context,
                                      '${r['id']}',
                                      'match_reply',
                                    ),
                                    icon: const Icon(
                                      Icons.flag_outlined,
                                      size: 18,
                                    ),
                                  ),
                              ],
                            ),
                            Text(
                              '${r['body']}',
                              style: const TextStyle(height: 1.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (replies.length == 200)
                    const Text(
                      'İlk 200 yanıt gösteriliyor.',
                      style: TextStyle(color: JuriTheme.muted),
                    ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: body,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        hintText: 'Yanıtını yaz',
                        counterText: '',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Yanıtı gönder',
                    onPressed: sending ? null : send,
                    icon: const Icon(Icons.send, color: JuriTheme.gold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
