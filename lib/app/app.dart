import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/theme.dart';
import '../data/accounts.dart';
import '../data/community.dart';
import '../data/local_state.dart';
import '../data/profiles.dart';
import '../data/remote_takes.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import '../features/onboarding.dart';
import '../features/links.dart';
import 'navigation.dart';
import 'scope.dart';

class JuriApp extends StatefulWidget {
  final FootballRepository? repository;
  final LocalUserState? user;

  /// Null runs the app exactly as it ran before there was a server: local
  /// ratings, no accounts, no other supporters. Every widget test builds it
  /// this way, and so does a build with no Supabase configuration.
  final SupabaseClient? client;
  const JuriApp({super.key, this.repository, this.user, this.client});
  @override
  State<JuriApp> createState() => _JuriAppState();
}

class _JuriAppState extends State<JuriApp> with WidgetsBindingObserver {
  final navigatorKey = GlobalKey<NavigatorState>();
  String? pendingLink;
  bool openingLink = false;
  FootballRepository? repository;
  LocalUserState? user;
  SupabaseAccounts? accounts;
  RemoteTakes? remote;
  CommunityService? community;
  SupabaseProfiles? profiles;
  bool error = false;
  String? syncedProfileId;
  int syncGeneration = 0;
  SharedPreferences? preferences;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pendingLink =
        communityPath(Uri.base.toString()) ??
        communityPath(
          WidgetsBinding.instance.platformDispatcher.defaultRouteName,
        );
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    syncGeneration++;
    remote?.deactivate();
    community?.deactivate();
    accounts?.removeListener(_onAccountChanged);
    accounts?.dispose();
    super.dispose();
  }

  /// Coming back to the app is the likeliest moment for signal to have
  /// returned, so anything still waiting goes up without being asked.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && (remote?.failedCount ?? 0) > 0) {
      unawaited(sweepUploads(user!, remote));
    }
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation information) async {
    final path = communityPath(information.uri.toString());
    if (path == null) return false;
    pendingLink = path;
    _openLinkWhenReady();
    return true;
  }

  void _openLinkWhenReady() {
    if (pendingLink == null ||
        user?.clubId == null ||
        repository == null ||
        openingLink) {
      return;
    }
    openingLink = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      openingLink = false;
      if (!mounted ||
          pendingLink == null ||
          navigatorKey.currentState == null) {
        return;
      }
      final path = pendingLink!;
      pendingLink = null;
      navigatorKey.currentState!.push(
        MaterialPageRoute(builder: (_) => SharedDestination(path: path)),
      );
    });
  }

  Future<void> _load() async {
    setState(() => error = false);
    try {
      final repo = widget.repository ?? await LocalFootballRepository.load();
      preferences =
          widget.user?.preferences ?? await SharedPreferences.getInstance();
      final state =
          widget.user ??
          LocalUserState(
            preferences!,
            accountId: widget.client == null ? null : 'guest',
          );
      if (!mounted) return;
      final client = widget.client;
      setState(() {
        repository = repo;
        user = state;
        if (client != null) {
          accounts = SupabaseAccounts(client)..addListener(_onAccountChanged);
          profiles = SupabaseProfiles(client);
        }
      });
      _onAccountChanged();
    } catch (_) {
      if (mounted) setState(() => error = true);
    }
  }

  /// Each account gets a separate object and namespace. Old async work can
  /// finish only against its original account; it never obtains the next one.
  void _onAccountChanged() {
    final gateway = accounts;
    if (gateway == null || preferences == null || repository == null) return;
    if (gateway.restoring) return;
    final profile = gateway.profile;
    final identity = profile?.id ?? 'guest';
    if (syncedProfileId == identity) {
      if (profile?.clubId != null && profile!.clubId != user!.clubId) {
        unawaited(user!.changeClub(profile.clubId!));
      }
      return;
    }
    final generation = ++syncGeneration;
    remote?.deactivate();
    community?.deactivate();
    final state = LocalUserState(preferences!, accountId: identity);
    final server = RemoteTakes(client: widget.client!, football: repository!);
    setState(() {
      syncedProfileId = identity;
      user = state;
      remote = server;
      community = CommunityService(widget.client!);
    });
    unawaited(_sync(state, profile, server, generation));
    unawaited(community!.refresh());
  }

  Future<void> _sync(
    LocalUserState state,
    SupporterProfile? profile,
    RemoteTakes server,
    int generation,
  ) async {
    bool current() =>
        mounted && generation == syncGeneration && server.isCurrent;
    if (profile != null) {
      if (profile.clubId != null) await state.changeClub(profile.clubId!);
      // A kind that could not be read is not pushed either: without knowing
      // what the server holds, a stale phone would overwrite a newer edit
      // made somewhere else.
      Future<void> reconcile<T>(
        Future<List<T>> Function() fetch,
        Future<int> Function(Iterable<T>) import,
        Future<void> Function() push,
      ) async {
        if (!current()) return;
        try {
          final rows = await fetch();
          if (!current()) return;
          await import(rows);
          if (current() && profile.hasClub) await push();
        } catch (_) {}
      }

      await reconcile(
        server.fetchMine,
        state.importReviews,
        () => server.publishAll(state.matchReviews.values.toList()),
      );
      await reconcile(
        server.fetchMyMatchRatings,
        state.importMatchRatings,
        () => server.publishAllMatchRatings(state.matchRatings.values.toList()),
      );
      await reconcile(
        server.fetchMyCoachReviews,
        state.importCoachReviews,
        () => server.publishAllCoachReviews(state.coachReviews.values.toList()),
      );
      await reconcile(
        server.fetchMyPresidentReviews,
        state.importPresidentReviews,
        () => server.publishAllPresidentReviews(
          state.presidentReviews.values.toList(),
        ),
      );
    }
    if (current()) await server.refresh();
  }

  @override
  Widget build(BuildContext context) {
    // MaterialApp must stay at the same place in the tree for the whole
    // lifetime of this State. Wrapping it in AppScope only after load
    // remounts it; navigatorKey then reattaches the first-frame splash
    // route, and GitHub Pages sits on "TRİBÜN HAZIRLANIYOR" forever
    // even though the football data and the server have both arrived.
    return MaterialApp(
      title: 'Jüri',
      navigatorKey: navigatorKey,
      initialRoute: '/',
      debugShowCheckedModeBanner: false,
      theme: JuriTheme.theme,
      locale: const Locale('tr'),
      supportedLocales: const [Locale('tr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        final page = child ?? const SizedBox.shrink();
        if (repository == null || user == null) return page;
        return AppScope(
          repository: repository!,
          user: user!,
          accounts: accounts,
          remote: remote,
          community: community,
          profiles: profiles,
          child: page,
        );
      },
      home: _LaunchHost(
        loading: repository == null,
        error: error,
        onRetry: _load,
        child: repository == null
            ? null
            : ListenableBuilder(
                // remote belongs here too: a refresh that lands community
                // scores or other supporters' takes has to repaint the
                // screen showing them, and without this it waited for an
                // unrelated rebuild.
                listenable: Listenable.merge([user!, accounts, remote]),
                builder: (context, _) => _route(),
              ),
      ),
    );
  }

  Widget _route() {
    _openLinkWhenReady();
    final gateway = accounts;
    // No server attached: the app is the local MVP, and a club is the only
    // identity there is.
    if (gateway == null) {
      return user!.clubId == null
          ? const OnboardingScreen()
          : const MainNavigation();
    }
    // Hold the splash while a stored session is being restored, or a signed-in
    // reader would see the login screen flash past on every cold start.
    if (gateway.restoring) {
      return const Scaffold(body: Center(child: _Splash()));
    }
    if (!gateway.signedIn) {
      return user!.clubId == null
          ? const OnboardingScreen()
          : MainNavigation(key: ValueKey(syncedProfileId));
    }
    // An account without a club cannot post — the server's own insert policy
    // says so — so picking one is the first thing after signing up.
    if (!gateway.profile!.hasClub) return const OnboardingScreen();
    return MainNavigation(key: ValueKey(syncedProfileId));
  }
}

class _LaunchHost extends StatelessWidget {
  final bool loading;
  final bool error;
  final VoidCallback onRetry;
  final Widget? child;
  const _LaunchHost({
    required this.loading,
    required this.error,
    required this.onRetry,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Scaffold(
        body: Center(
          child: error
              ? EmptyView(
                  title: Tr.t('loadError'),
                  body: '',
                  action: FilledButton(
                    onPressed: onRetry,
                    child: Text(Tr.t('retry')),
                  ),
                )
              : const _Splash(),
        ),
      );
    }
    return child!;
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'jüri',
        style: TextStyle(
          fontSize: 72,
          fontWeight: FontWeight.w800,
          letterSpacing: -6,
        ),
      ),
      const SizedBox(height: 18),
      Eyebrow(Tr.t('loading')),
      const SizedBox(height: 24),
      const SizedBox(width: 100, child: BusyLine()),
    ],
  );
}
