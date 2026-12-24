import 'helpers/navigation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:juri/app/app.dart';
import 'package:juri/app/scope.dart';
import 'package:juri/core/theme.dart';
import 'package:juri/data/accounts.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/profiles.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/features/posts.dart';
import 'package:juri/features/search.dart';
import 'package:juri/l10n/strings.dart';

LocalFootballRepository realRepo() => LocalFootballRepository.fromJson(
  jsonDecode(File('data/app.json').readAsStringSync()),
  matchData: jsonDecode(File('data/matches.json').readAsStringSync()),
  staffData: jsonDecode(File('data/staff.json').readAsStringSync()),
);

class FakeDirectory implements ProfileDirectory {
  final List<SupporterProfile> people;
  FakeDirectory(this.people);

  @override
  Future<SupporterActivity> activityFor(String userId) async {
    final profile = people.firstWhere((p) => p.id == userId);
    return SupporterActivity(
      profile: profile,
      reviews: const [],
      matchRatings: const [],
    );
  }

  @override
  Future<List<SupporterProfile>> search(String query, {int limit = 30}) async {
    final term = query.trim().toLowerCase();
    return [
      for (final p in people)
        if (p.username.startsWith(term)) p,
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final font in {
      'Manrope': 'assets/fonts/Manrope.ttf',
      'BarlowCondensed': 'assets/fonts/BarlowCondensed-Bold.ttf',
    }.entries) {
      await (FontLoader(font.key)..addFont(rootBundle.load(font.value))).load();
    }
  });

  Future<LocalUserState> onboarded() async {
    SharedPreferences.setMockInitialValues({'supported_club_id': '3604'});
    return LocalUserState(await SharedPreferences.getInstance());
  }

  test(
    'Turkish-normalized player search still finds a name with a cedilla',
    () {
      final repo = realRepo();
      final hits = searchPlayers(repo, 'abdulkerim');
      expect(hits.map((p) => p.id), contains('1048397'));
    },
  );

  test('match search is by club name, newest first', () {
    final repo = realRepo();
    final hits = searchMatches(repo, 'galatasaray');
    expect(hits, isNotEmpty);
    expect(
      hits.every((m) => m.homeClubId == '3604' || m.awayClubId == '3604'),
      isTrue,
    );
    for (var i = 0; i < hits.length - 1; i++) {
      expect(hits[i].kickoff.isBefore(hits[i + 1].kickoff), isFalse);
    }
  });

  test('empty query finds nobody, so the idle posts stay the page', () {
    final repo = realRepo();
    expect(searchPlayers(repo, ''), isEmpty);
    expect(searchClubs(repo, '  '), isEmpty);
    expect(searchMatches(repo, ''), isEmpty);
    expect(searchCoaches(repo, ''), isEmpty);
    expect(searchPresidents(repo, ''), isEmpty);
  });

  test('staff search finds a coach and a president by name', () {
    final repo = realRepo();
    expect(
      searchCoaches(repo, 'buruk').map((c) => c.id),
      contains('c-okan-buruk'),
    );
    expect(
      searchPresidents(repo, 'ozbek').map((p) => p.id),
      contains('p-dursun-aydin-ozbek'),
    );
  });

  testWidgets(
    'Sözler opens search on the same bar, with Instagram-style tabs',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        JuriApp(repository: realRepo(), user: await onboarded()),
      );
      await tester.pumpAndSettle();
      await openTab(tester, Tr.t('posts'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('postsSearch')), findsOneWidget);
      expect(find.text(Tr.t('writeTake')), findsOneWidget);

      await tester.tap(find.byKey(const Key('postsSearch')));
      await tester.pump();
      expect(find.byKey(const Key('searchKind-profiles')), findsOneWidget);
      expect(find.byKey(const Key('searchKind-players')), findsOneWidget);
      expect(find.byKey(const Key('searchKind-staff')), findsOneWidget);
      expect(find.byKey(const Key('searchKind-matches')), findsOneWidget);
      expect(find.byKey(const Key('searchKind-clubs')), findsOneWidget);
      expect(find.text(Tr.t('searchEmpty')), findsOneWidget);
    },
  );

  testWidgets('a player typed into Sözler search opens their page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = realRepo();
    final player = repo.player('2690888')!;
    await tester.pumpWidget(JuriApp(repository: repo, user: await onboarded()));
    await tester.pumpAndSettle();
    await openTab(tester, Tr.t('posts'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('postsSearch')), 'osimhen');
    await tester.pump();
    await tester.tap(find.byKey(const Key('searchKind-players')));
    await tester.pump();
    expect(find.byKey(Key('search-player-${player.id}')), findsOneWidget);

    await tester.tap(find.byKey(Key('search-player-${player.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('seasonRecord')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a coach typed into Sözler search opens their page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      JuriApp(repository: realRepo(), user: await onboarded()),
    );
    await tester.pumpAndSettle();
    await openTab(tester, Tr.t('posts'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('postsSearch')), 'buruk');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('searchKind-staff')));
    await tester.tap(find.byKey(const Key('searchKind-staff')));
    await tester.pump();
    expect(find.byKey(const Key('search-coach-c-okan-buruk')), findsOneWidget);

    await tester.tap(find.byKey(const Key('search-coach-c-okan-buruk')));
    await tester.pumpAndSettle();
    expect(find.text('OKAN\nBURUK'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a club name in the same bar finds its fixtures', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = realRepo();
    final match = searchMatches(repo, 'fenerbahce').first;
    await tester.pumpWidget(JuriApp(repository: repo, user: await onboarded()));
    await tester.pumpAndSettle();
    await openTab(tester, Tr.t('posts'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('postsSearch')), 'fenerbahce');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('searchKind-matches')));
    await tester.tap(find.byKey(const Key('searchKind-matches')));
    await tester.pump();
    expect(find.byKey(Key('search-match-${match.id}')), findsOneWidget);
  });

  testWidgets('the profiles tab finds a username through the directory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = realRepo();
    final user = await onboarded();
    await tester.pumpWidget(
      AppScope(
        repository: repo,
        user: user,
        profiles: FakeDirectory([
          const SupporterProfile(
            id: 'u-deniz',
            username: 'deniz_1903',
            clubId: '3592',
          ),
        ]),
        child: MaterialApp(
          theme: JuriTheme.theme,
          home: const Scaffold(body: PostsScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byKey(const Key('postsSearch')), 'deniz');
    await tester.pump();
    await tester.tap(find.byKey(const Key('searchKind-profiles')));
    await tester.pump();
    await tester.pump(searchDebounce);
    expect(find.byKey(const Key('search-profile-u-deniz')), findsOneWidget);
    expect(find.text('deniz_1903'), findsOneWidget);
  });

  testWidgets('İptal puts the posts back', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      JuriApp(repository: realRepo(), user: await onboarded()),
    );
    await tester.pumpAndSettle();
    await openTab(tester, Tr.t('posts'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('postsSearch')), 'gs');
    await tester.pump();
    expect(find.byKey(const Key('searchCancel')), findsOneWidget);
    await tester.tap(find.byKey(const Key('searchCancel')));
    await tester.pump();
    expect(find.byKey(const Key('searchKind-players')), findsNothing);
    expect(find.text(Tr.t('writeTake')), findsOneWidget);
  });

  testWidgets('search mode survives the text-scaling ceiling', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: JuriApp(repository: realRepo(), user: await onboarded()),
      ),
    );
    await tester.pumpAndSettle();
    await openTab(tester, Tr.t('posts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('postsSearch')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('postsSearch')), 'galatasaray');
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
