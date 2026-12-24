import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../shared/widgets.dart';
import 'auth.dart';
import 'thread.dart';
import 'match_posts.dart';

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.of(context).community?.refresh();
    });
  }

  Future<void> open(Map<String, dynamic> item) async {
    final scope = AppScope.of(context);
    try {
      if (item['match_review_id'] != null) {
        final rating = await scope.remote?.matchTakeById(
          '${item['match_review_id']}',
        );
        if (!mounted) return;
        if (rating != null) {
          await scope.community?.markRead('${item['id']}');
          if (mounted) openPage(context, MatchThreadScreen(rating: rating));
          return;
        }
      } else {
        final take = await scope.remote?.takeById('${item['review_id']}');
        if (!mounted) return;
        if (take != null) {
          await scope.community?.markRead('${item['id']}');
          if (mounted) openThread(context, take);
          return;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bu söz artık görünür değil.')),
        );
      }
    } catch (_) {
      if (mounted) showSaveError(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final service = scope.community;
    return RefreshIndicator(
      onRefresh: () => service?.refresh() ?? Future.value(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const Headline('Bildirimler', size: 32),
          const SizedBox(height: 8),
          const Text(
            'Sözlerine gelen yanıtlar ve tepkiler.',
            style: TextStyle(color: JuriTheme.muted),
          ),
          const SizedBox(height: 20),
          if (scope.accounts?.signedIn != true)
            EmptyView(
              title: 'Sohbete geri dön',
              body: 'Yanıtlarını burada takip etmek için giriş yap.',
              action: scope.accounts == null
                  ? null
                  : FilledButton(
                      onPressed: () => ensureContributor(context),
                      child: const Text('Giriş yap'),
                    ),
            )
          else if (service?.loading == true && service!.activity.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: BusyLine(),
            )
          else if (service?.error != null)
            EmptyView(
              title: 'Bildirimler yüklenemedi',
              body: service!.error!,
              action: TextButton(
                onPressed: service.refresh,
                child: const Text('Yeniden dene'),
              ),
            )
          else if (service == null || service.activity.isEmpty)
            const EmptyView(
              title: 'Henüz bildirim yok',
              body:
                  'Birisi sözüne yanıt verdiğinde veya tepki bıraktığında burada göreceksin.',
            )
          else
            for (final item in service.activity)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: Icon(
                    item['kind'] == 'reaction'
                        ? Icons.thumb_up_alt_outlined
                        : Icons.chat_bubble_outline,
                    color: JuriTheme.gold,
                  ),
                  title: Text(
                    '@${(item['actor'] as Map?)?['username'] ?? 'taraftar'}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    item['kind'] == 'reaction'
                        ? 'Sözüne tepki verdi.'
                        : 'Sözüne yanıt verdi.',
                  ),
                  trailing: item['read_at'] == null
                      ? const Icon(Icons.circle, size: 8, color: JuriTheme.gold)
                      : null,
                  onTap: () => open(item),
                ),
              ),
        ],
      ),
    );
  }
}

class ModerationScreen extends StatefulWidget {
  const ModerationScreen({super.key});
  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen> {
  List<Map<String, dynamic>> rows = [];
  bool loading = true, busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final result = await AppScope.of(context).community!.queue();
      if (mounted) {
        setState(() {
          rows = result;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Raporlar yüklenemedi veya bu hesap yetkili değil.',
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> resolve(String id, String action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(action == 'hide' ? 'Bu içeriği gizle?' : 'Raporu kapat?'),
        content: Text(
          action == 'hide'
              ? 'İçerik topluluktan gizlenecek. İşlem moderasyon kaydına eklenecek.'
              : 'İçerik görünür kalacak. İşlem moderasyon kaydına eklenecek.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Onayla'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await AppScope.of(context).community!.resolve(id, action);
      if (mounted) await load();
    } catch (_) {
      if (mounted) showSaveError(context);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Moderasyon')),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Raporlanan içerikler',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (loading)
            const BusyLine()
          else if (error != null)
            EmptyView(
              title: 'Raporlar açılamadı',
              body: error!,
              action: TextButton(
                onPressed: load,
                child: const Text('Yeniden dene'),
              ),
            )
          else if (rows.isEmpty)
            const EmptyView(
              title: 'Bekleyen rapor yok',
              body: 'Yeni raporlar burada görünecek.',
            )
          else
            for (final r in rows)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '@${r['username'] ?? 'taraftar'}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text('${r['body'] ?? 'İçerik kaldırıldı'}'),
                      const Divider(height: 24),
                      Text('Rapor: ${r['reason']}'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        children: [
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => resolve('${r['id']}', 'dismiss'),
                            child: const Text('İhlal yok · kapat'),
                          ),
                          FilledButton(
                            onPressed: busy
                                ? null
                                : () => resolve('${r['id']}', 'hide'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 44),
                            ),
                            child: const Text('İçeriği gizle'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    ),
  );
}
