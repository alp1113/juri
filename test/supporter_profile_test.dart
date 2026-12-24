import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:juri/app/scope.dart';
import 'package:juri/core/theme.dart';
import 'package:juri/data/accounts.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/match_models.dart';
import 'package:juri/data/profiles.dart';
import 'package:juri/data/feed_models.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/features/feed.dart';
import 'package:juri/features/players.dart';
import 'package:juri/features/supporter.dart';
import 'package:juri/l10n/strings.dart';

LocalFootballRepository realRepo() => LocalFootballRepository.fromJson(
  jsonDecode(File('data/app.json').readAsStringSync()),
  matchData: jsonDecode(File('data/matches.json').readAsStringSync()),
);

/// A directory that answers from memory, so the public profile path can be
/// exercised without a server. The real one is a thin Supabase adapter over
/// exactly this shape.
class FakeDirectory implements ProfileDirectory {
  final SupporterActivity? activity;
  final List<SupporterProfile> people;
  final String? failure;
  FakeDirectory({this.activity, this.people = const [], this.failure});

  @override
  Future<SupporterActivity> activityFor(String userId) async {
    if (failure != null) throw AccountFailure(failure!);
    return activity!;
  }

  @override
  Future<List<SupporterProfile>> search(String query, {int limit = 30}) async {
    if (failure != null) throw AccountFailure(failure!);
    final term = query.trim().toLowerCase();
    return [
      for (final p in people)
        if (p.username.startsWith(term)) p,
    ];
  }
}

Widget host(
  LocalFootballRepository repo,
  LocalUserState user,
  ProfileDirectory? directory,
  Widget home,
) => AppScope(
  repository: repo,
  user: user,
  profiles: directory,
  child: MaterialApp(theme: JuriTheme.theme, home: home),
);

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

  /// Somebody else's season: three ratings of one player, one of another, and
  /// two fixture verdicts.
  SupporterActivity strangerActivity(LocalFootballRepository repo) {
    final osimhen = repo
        .appearancesForPlayer('2690888')
        .where((a) => a.reviewPermitted)
        .take(3)
        .toList();
    final other = repo.appearances.firstWhere(
      (a) => a.reviewPermitted && a.playerId != '2690888',
    );
    final finished = repo.matches
        .where((m) => m.status == MatchStatus.finished)
        .take(2)
        .toList();
    return SupporterActivity(
      profile: const SupporterProfile(
        id: 'u-1',
        username: 'tribun_reisi',
        clubId: '3592',
      ),
      joinedAt: DateTime(2026, 2, 14),
      reviews: [
        for (var i = 0; i < osimhen.length; i++)
          MatchReview(
            id: 'r$i',
            userId: 'u-1',
            appearanceId: osimhen[i].id,
            genelPuan: 9,
            juriNotu: i == 0 ? 'Tek başına taşıdı.' : null,
            supporterClubId: '3592',
            createdAt: DateTime(2026, 3, i + 1),
          ),
        MatchReview(
          id: 'r-other',
          userId: 'u-1',
          appearanceId: other.id,
          genelPuan: 4,
          supporterClubId: '3592',
          createdAt: DateTime(2026, 3, 9),
        ),
      ],
      matchRatings: [
        MatchRating(
          id: 'm-0',
          userId: 'u-1',
          matchId: finished[0].id,
          score: 5,
          supporterClubId: '3592',
          createdAt: DateTime(2026, 3, 1),
        ),
        MatchRating(
          id: 'm-1',
          userId: 'u-1',
          matchId: finished[1].id,
          score: 9.5,
          note: 'Sezonun maçı.',
          supporterClubId: '3592',
          createdAt: DateTime(2026, 3, 2),
        ),
      ],
    );
  }

  testWidgets(
    'Another supporter profile shows their record, not the reader own',
    (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = realRepo();
      final user = await onboarded();
      // The reader has rated somebody too. None of it may leak onto the page.
      await user.saveReview(
        appearanceId: repo.appearances
            .firstWhere((a) => a.reviewPermitted && a.playerId != '2690888')
            .id,
        genelPuan: 10,
      );
      final activity = strangerActivity(repo);
      await tester.pumpWidget(
        host(
          repo,
          user,
          FakeDirectory(activity: activity),
          const SupporterScreen(userId: 'u-1', username: 'tribun_reisi'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('tribun_reisi'), findsWidgets);
      // Their badge, not the reader's Galatasaray.
      expect(find.text('FENERBAHÇE'), findsOneWidget);
      // Four counters: ratings, match ratings, takes, average.
      expect(find.text(Tr.t('matchRatingsCount')), findsOneWidget);
      expect(find.text(Tr.t('averageGiven')), findsOneWidget);
      // Their three 9s beat their single 4, and the showcase says so.
      expect(find.text(Tr.t('topRatedPlayers')), findsOneWidget);
      expect(find.byKey(const Key('top-player-2690888')), findsOneWidget);
      // The best match they watched leads their match showcase.
      expect(find.text(Tr.t('topRatedMatches')), findsOneWidget);
      final best = repo.matches
          .where((m) => m.status == MatchStatus.finished)
          .toList()[1];
      expect(find.byKey(Key('top-match-${best.id}')), findsOneWidget);
      // A visitor gets no settings and no edit affordances.
      expect(find.byKey(const Key('signOut')), findsNothing);
      expect(find.byKey(const Key('changeClub')), findsNothing);
      expect(find.byKey(const Key('clearData')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'The showcase ranks on the average, and a tie goes to the count',
    (tester) async {
      final repo = realRepo();
      final user = await onboarded();
      final activity = strangerActivity(repo);
      late BuildContext captured;
      await tester.pumpWidget(
        host(
          repo,
          user,
          FakeDirectory(activity: activity),
          Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final players = topPlayers(captured, activity);
      expect(players.first.player.id, '2690888');
      expect(players.first.average, 9);
      expect(players.first.count, 3);
      expect(players.last.average, 4);

      final matches = topMatches(captured, activity);
      expect(matches.first.$2.score, 9.5);
      expect(matches.last.$2.score, 5);
    },
  );

  testWidgets('A profile that cannot be read says so and offers a retry', (
    tester,
  ) async {
    final repo = realRepo();
    final user = await onboarded();
    await tester.pumpWidget(
      host(
        repo,
        user,
        FakeDirectory(failure: 'authNetwork'),
        const SupporterScreen(userId: 'u-1', username: 'tribun_reisi'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(Tr.t('profileLoadError')), findsOneWidget);
    expect(find.text(Tr.t('authNetwork')), findsOneWidget);
    expect(find.text(Tr.t('retry')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Without a server the profile screen says only yours exists', (
    tester,
  ) async {
    final repo = realRepo();
    final user = await onboarded();
    await tester.pumpWidget(
      host(repo, user, null, const SupporterScreen(userId: 'u-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text(Tr.t('profileLocalOnly')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('The directory finds a supporter by the start of their name', (
    tester,
  ) async {
    final repo = realRepo();
    final user = await onboarded();
    final directory = FakeDirectory(
      people: const [
        SupporterProfile(id: 'u-1', username: 'tribun_reisi', clubId: '3592'),
        SupporterProfile(id: 'u-2', username: 'kale_arkasi', clubId: '3604'),
      ],
    );
    await tester.pumpWidget(
      host(repo, user, directory, const SupporterDirectoryScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('supporter-u-1')), findsOneWidget);
    expect(find.byKey(const Key('supporter-u-2')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('supporterSearch')), 'kale');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('supporter-u-1')), findsNothing);
    expect(find.byKey(const Key('supporter-u-2')), findsOneWidget);

    await tester.tap(find.byKey(const Key('supporter-u-2')));
    await tester.pumpAndSettle();
    expect(find.byType(SupporterScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'The byline on somebody else take is the way into their profile',
    (tester) async {
      final repo = realRepo();
      final user = await onboarded();
      final appearance = repo.appearances.firstWhere((a) => a.reviewPermitted);
      final take = Take(
        id: 't-1',
        authorId: 'u-1',
        authorClubId: '3592',
        appearanceId: appearance.id,
        playerId: appearance.playerId,
        matchId: appearance.matchId,
        clubId: appearance.clubId,
        body: 'Bu adam bugün başka oynadı.',
        score: 9,
        createdAt: DateTime(2026, 3, 1),
        authorName: 'tribun_reisi',
        published: true,
      );
      await tester.pumpWidget(
        host(
          repo,
          user,
          FakeDirectory(activity: strangerActivity(repo)),
          Scaffold(body: TakeCard(take: take)),
        ),
      );
      await tester.pumpAndSettle();
      // The card as a whole opens the thread, so the byline has to win the
      // gesture arena against it rather than merely being wrapped in a handler.
      await tester.tap(find.byKey(const Key('takeAuthor-t-1')));
      await tester.pumpAndSettle();
      expect(find.byType(SupporterScreen), findsOneWidget);
      expect(find.text(Tr.t('topRatedPlayers')), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('A player row on a profile opens that player', (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = realRepo();
    final user = await onboarded();
    await tester.pumpWidget(
      host(
        repo,
        user,
        FakeDirectory(activity: strangerActivity(repo)),
        const SupporterScreen(userId: 'u-1', username: 'tribun_reisi'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('top-player-2690888')));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
