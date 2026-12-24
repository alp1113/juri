import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/community.dart';
import '../data/feed_models.dart';
import '../shared/widgets.dart';
import 'auth.dart';

class CommunityPoll extends StatefulWidget {
  final PollItem poll;
  const CommunityPoll({super.key, required this.poll});
  @override
  State<CommunityPoll> createState() => _CommunityPollState();
}

class _CommunityPollState extends State<CommunityPoll> {
  CommunityService? service;
  Map<String, int> counts = {};
  String? mine, error;
  bool loading = false, sending = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AppScope.of(context).community;
    if (next != service) {
      service = next;
      counts = {};
      mine = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) load();
      });
    }
  }

  Future<void> load() async {
    final owner = service;
    if (owner == null) return;
    setState(() => loading = true);
    try {
      final result = await owner.poll(widget.poll.matchId);
      if (mounted && service == owner) {
        setState(() {
          counts = result.counts;
          mine = result.mine;
          error = null;
        });
      }
    } catch (_) {
      if (mounted && service == owner) {
        setState(() => error = 'Oylar yüklenemedi. Yeniden dene.');
      }
    }
    if (mounted && service == owner) setState(() => loading = false);
  }

  Future<void> vote(String id) async {
    if (sending) return;
    if (!await ensureContributor(context) || !mounted) return;
    final scope = AppScope.of(context);
    setState(() => sending = true);
    try {
      if (scope.community != null) {
        await scope.community!.vote(widget.poll.matchId, id);
        await load();
      } else {
        await scope.user.vote(widget.poll.matchId, id);
        setState(() => mine = id);
      }
      scope.tick();
    } catch (_) {
      if (mounted) showSaveError(context);
    }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final match = repo.match(widget.poll.matchId);
    if (match == null) return const SizedBox.shrink();
    final chosen = service == null ? scope.user.voteFor(match.id) : mine;
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: JuriTheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Eyebrow('MAÇIN ADAMI', color: JuriTheme.gold),
          const SizedBox(height: 8),
          Text(
            '${repo.club(match.homeClubId).shortName} ${match.result} ${repo.club(match.awayClubId).shortName}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            service == null
                ? 'Seçimin bu cihazda saklanır.'
                : '${total == 0 ? 'İlk oyu sen ver' : '$total taraftar oy verdi'}. Oyunu değiştirebilirsin.',
            style: const TextStyle(color: JuriTheme.muted, fontSize: 13),
          ),
          if (loading)
            const Padding(padding: EdgeInsets.only(top: 8), child: BusyLine()),
          if (error != null) TextButton(onPressed: load, child: Text(error!)),
          const SizedBox(height: 12),
          for (final id in widget.poll.candidateIds)
            if (repo.player(id) != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  key: Key('vote-${match.id}-$id'),
                  onPressed: sending || loading ? null : () => vote(id),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: chosen == id
                        ? JuriTheme.gold
                        : JuriTheme.elevated,
                    foregroundColor: chosen == id
                        ? JuriTheme.background
                        : JuriTheme.ink,
                    padding: const EdgeInsets.all(12),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(repo.player(id)!.name)),
                      if (service != null && error == null)
                        Text(
                          total == 0
                              ? '0'
                              : '${((counts[id] ?? 0) * 100 / total).round()}% · ${counts[id] ?? 0}',
                        ),
                      if (chosen == id)
                        const Padding(
                          padding: EdgeInsets.only(left: 8),
                          child: Icon(Icons.check, size: 16),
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
