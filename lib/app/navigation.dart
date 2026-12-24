import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../features/feed.dart';
import '../features/clubs.dart';
import '../features/discovery.dart';
import '../features/games.dart';
import '../features/posts.dart';
import '../features/profile.dart';
import '../features/activity.dart';
import '../features/statistics.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'scope.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});
  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int tab = 0;
  final visited = <int>{0};
  void select(int i) => setState(() {
    tab = i;
    visited.add(i);
  });
  @override
  Widget build(BuildContext context) {
    final unread = AppScope.of(context).community?.unread ?? 0;
    final labels = ['Akış', 'Sözler', 'Keşfet', 'Bildirimler', 'Profil'];
    final icons = [
      CupertinoIcons.bolt,
      CupertinoIcons.text_bubble,
      CupertinoIcons.compass,
      CupertinoIcons.bell,
      CupertinoIcons.person_crop_circle,
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: tab,
          children: [
            for (var i = 0; i < 5; i++)
              if (!visited.contains(i))
                const SizedBox.shrink()
              else
                TickerMode(
                  enabled: tab == i,
                  child: switch (i) {
                    0 => FeedScreen(
                      onRankings: () => select(2),
                      onClubs: () => openPage(
                        context,
                        const Scaffold(body: SafeArea(child: ClubsScreen())),
                      ),
                    ),
                    1 => const PostsScreen(),
                    2 => const ExploreScreen(),
                    3 => const ActivityScreen(),
                    _ => ProfileScreen(onExplore: () => select(2)),
                  },
                ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            color: JuriTheme.background,
            border: Border(top: BorderSide(color: JuriTheme.line)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [const UploadBanner(), _tabs(labels, icons, unread)],
          ),
        ),
      ),
    );
  }

  Widget _tabs(List<String> labels, List<IconData> icons, int unread) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < 5; i++)
        Expanded(
          child: Semantics(
            selected: tab == i,
            button: true,
            label: labels[i],
            child: InkWell(
              key: Key('nav-$i'),
              onTap: () => select(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 2,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Badge(
                      isLabelVisible: i == 3 && unread > 0,
                      label: Text('$unread'),
                      child: Icon(
                        icons[i],
                        size: 23,
                        color: tab == i ? JuriTheme.gold : JuriTheme.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tab == i ? JuriTheme.gold : JuriTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Says when ratings are on this phone and nowhere else, whatever kind they
/// are, and offers the one thing the reader can do about it.
class UploadBanner extends StatefulWidget {
  const UploadBanner({super.key});
  @override
  State<UploadBanner> createState() => _UploadBannerState();
}

class _UploadBannerState extends State<UploadBanner> {
  bool sending = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final waiting = scope.remote?.failedCount ?? 0;
    if (waiting == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              Tr.fill('uploadsWaiting', {'n': '$waiting'}),
              style: const TextStyle(fontSize: 12, color: JuriTheme.gold),
            ),
          ),
          TextButton(
            key: const Key('retryUploads'),
            onPressed: sending
                ? null
                : () async {
                    setState(() => sending = true);
                    await scope.retryUploads();
                    if (mounted) setState(() => sending = false);
                  },
            child: Text(Tr.t('uploadsRetry')),
          ),
        ],
      ),
    );
  }
}

/// Rankings stay immediately visible; clubs and games are one tap away.
class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.bar_chart_rounded, size: 18),
              label: Text(Tr.t('statistics')),
              onPressed: () => openStatistics(context),
            ),
            ActionChip(
              avatar: const Icon(Icons.shield_outlined, size: 18),
              label: const Text('Kulüpler'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Kulüpler')),
                    body: const ClubsScreen(),
                  ),
                ),
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.sports_esports_outlined, size: 18),
              label: const Text('Oyunlar'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Oyunlar')),
                    body: const GamesScreen(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      const Expanded(child: DiscoveryScreen()),
    ],
  );
}
