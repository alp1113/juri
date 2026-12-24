import 'helpers/navigation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:juri/app/app.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/match_models.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/data/thresholds.dart';
import 'package:juri/features/matches.dart';
import 'package:juri/l10n/strings.dart';

LocalFootballRepository realRepo() => LocalFootballRepository.fromJson(
  jsonDecode(File('data/app.json').readAsStringSync()),
  matchData: jsonDecode(File('data/matches.json').readAsStringSync()),
);

Future<LocalUserState> onboarded({String club = '3604'}) async {
  SharedPreferences.setMockInitialValues({'supported_club_id': club});
  return LocalUserState(await SharedPreferences.getInstance());
}

/// Ratings from [count] distinct supporters of [clubId] on one fixture.
List<MatchRating> crowd(
  String matchId, {
  required String clubId,
  required int count,
  required double score,
  String prefix = 'u',
}) => [
  for (var i = 0; i < count; i++)
    MatchRating(
      id: '$matchId-$prefix$i',
      userId: '$prefix$i',
      matchId: matchId,
      score: score,
      supporterClubId: clubId,
      createdAt: DateTime(2026, 1, 1),
    ),
];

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

  test(
    'A fixture verdict survives the device, snapped to half points',
    () async {
      final user = await onboarded();
      final saved = await user.saveMatchRating(
        matchId: 'mk-1',
        score: 7.3,
        note: '  Harika maç.  ',
      );
      expect(saved.score, 7.5);
      expect(saved.note, 'Harika maç.');
      expect(saved.supporterClubId, '3604');
      expect(user.matchRatingFor('mk-1')!.score, 7.5);

      // Editing replaces rather than stacking, and records that it moved.
      final edited = await user.saveMatchRating(matchId: 'mk-1', score: 4);
      expect(edited.edited, true);
      expect(user.matchRatings.length, 1);
      expect(user.matchRatingFor('mk-1')!.score, 4);
      expect(user.matchRatingFor('mk-1')!.note, isNull);

      // And the store is a real round trip, not just an in-memory map.
      final reloaded = LocalUserState(await SharedPreferences.getInstance());
      expect(reloaded.matchRatingFor('mk-1')!.score, 4);

      await user.deleteMatchRating('mk-1');
      expect(user.matchRatings, isEmpty);
    },
  );

  test('A match score stays withheld until the crowd clears the threshold', () {
    final repo = realRepo();
    final match = repo.matches.firstWhere(
      (m) => m.status == MatchStatus.finished,
    );
    repo.adoptCommunityMatchRatings([
      ...crowd(
        match.id,
        clubId: match.homeClubId,
        count: Thresholds.publish - 1,
        score: 9,
      ),
    ]);
    expect(repo.matchScores(match.id).genel.published, false);
    expect(repo.matchScores(match.id).genel.withheld, true);
    expect(repo.matchLeaderboard(), isEmpty);

    // One more rating, and the same fixture publishes.
    repo.adoptCommunityMatchRatings([
      ...crowd(
        match.id,
        clubId: match.homeClubId,
        count: Thresholds.publish,
        score: 9,
      ),
    ]);
    expect(repo.matchScores(match.id).genel.published, true);
    expect(repo.matchScores(match.id).genel.mean, 9);
    expect(repo.matchLeaderboard().first.$1.id, match.id);
  });

  test('The two stands are scored apart, and the gap is reported', () {
    final repo = realRepo();
    final match = repo.matches.firstWhere(
      (m) => m.status == MatchStatus.finished,
    );
    repo.adoptCommunityMatchRatings([
      ...crowd(
        match.id,
        clubId: match.homeClubId,
        count: Thresholds.publish,
        score: 9,
        prefix: 'h',
      ),
      ...crowd(
        match.id,
        clubId: match.awayClubId,
        count: Thresholds.publish,
        score: 3,
        prefix: 'a',
      ),
    ]);
    final scores = repo.matchScores(match.id);
    expect(scores.club(match.homeClubId).mean, 9);
    expect(scores.club(match.awayClubId).mean, 3);
    expect(scores.genel.mean, 6);
    expect(scores.gapBetween(match.homeClubId, match.awayClubId), 6);

    // A stand nobody in it has rated is an empty score, never a borrowed one.
    final bystander = repo.clubs
        .firstWhere((c) => c.id != match.homeClubId && c.id != match.awayClubId)
        .id;
    expect(scores.club(bystander).empty, true);
    expect(scores.gapBetween(match.homeClubId, bystander), isNull);

    // Ranking by one stand reads that stand's number, not the overall one.
    expect(
      repo
          .matchLeaderboard(supporterClubId: match.awayClubId)
          .first
          .$2
          .club(match.awayClubId)
          .mean,
      3,
    );
  });

  test('The match board ranks by score, then by how many watched', () {
    final repo = realRepo();
    final finished = repo.matches
        .where((m) => m.status == MatchStatus.finished)
        .take(3)
        .toList();
    expect(finished.length, 3);
    repo.adoptCommunityMatchRatings([
      ...crowd(
        finished[0].id,
        clubId: finished[0].homeClubId,
        count: Thresholds.publish,
        score: 8,
        prefix: 'a',
      ),
      // Same score as the first, but more people said it.
      ...crowd(
        finished[1].id,
        clubId: finished[1].homeClubId,
        count: Thresholds.publish + 3,
        score: 8,
        prefix: 'b',
      ),
      ...crowd(
        finished[2].id,
        clubId: finished[2].homeClubId,
        count: Thresholds.publish,
        score: 9.5,
        prefix: 'c',
      ),
    ]);
    expect(repo.matchLeaderboard().map((r) => r.$1.id).toList(), [
      finished[2].id,
      finished[1].id,
      finished[0].id,
    ]);
  });

  test('One reader own verdicts rank when no crowd exists', () async {
    final repo = realRepo();
    final user = await onboarded();
    final finished = repo.matches
        .where((m) => m.status == MatchStatus.finished)
        .take(2)
        .toList();
    await user.saveMatchRating(matchId: finished[0].id, score: 5);
    await user.saveMatchRating(matchId: finished[1].id, score: 8);
    final board = repo.personalMatchLeaderboard(user.matchRatings.values);
    expect(board.map((r) => r.$1.id).toList(), [
      finished[1].id,
      finished[0].id,
    ]);
    // A rating for a fixture this bundle does not carry is dropped rather than
    // ranked against nothing.
    await user.saveMatchRating(matchId: 'not-a-match', score: 10);
    expect(repo.personalMatchLeaderboard(user.matchRatings.values).length, 2);
  });

  testWidgets(
    'A supporter rates a match and it lands on the board and profile',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = realRepo();
      final user = await onboarded();
      final match = repo.matches.firstWhere(
        (m) => m.status == MatchStatus.finished,
      );
      await tester.pumpWidget(JuriApp(repository: repo, user: user));
      await tester.pumpAndSettle();
      await openTab(tester, Tr.t('rankings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('board-matches')));
      await tester.pumpAndSettle();
      // Nobody has rated a fixture yet, so the board says so rather than
      // pretending the season had no matches.
      expect(find.text(Tr.t('matchBoardEmpty')), findsOneWidget);

      await user.saveMatchRating(matchId: match.id, score: 9);
      await tester.pumpAndSettle();
      expect(find.byKey(Key('matchRank-${match.id}')), findsOneWidget);
      expect(find.text(Tr.t('matchPersonalTitle')), findsOneWidget);

      // Opening the row lands on the fixture, where the verdict is shown back.
      await revealIn(
        tester,
        find.byKey(Key('matchRank-${match.id}')),
        container: find.byKey(const PageStorageKey('matchBoard')),
      );
      await tester.tap(find.byKey(Key('matchRank-${match.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(MatchScreen), findsOneWidget);
      expect(find.byKey(const Key('rateMatch')), findsOneWidget);
      await tester.tap(find.byType(BackButton).first);
      await tester.pumpAndSettle();

      // And the profile showcases it among the best matches.
      await openTab(tester, Tr.t('profile'));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('top-match-${match.id}')), findsOneWidget);
      expect(find.text(Tr.t('topRatedMatchesMine')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('The reader own verdict counts once, and is printed once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = realRepo();
    final user = await onboarded();
    final match = repo.matches.firstWhere(
      (m) => m.status == MatchStatus.finished,
    );
    await user.saveMatchRating(
      matchId: match.id,
      score: 10,
      note: 'Sezonun maçı.',
    );
    // The server hands the same verdict back on the next refresh, flagged as
    // the reader's own — plus enough strangers to publish the score.
    repo.adoptCommunityMatchRatings([
      MatchRating(
        id: 'server-copy',
        userId: 'me-uuid',
        matchId: match.id,
        score: 10,
        note: 'Sezonun maçı.',
        supporterClubId: '3604',
        createdAt: DateTime(2026, 3, 1),
        authorName: 'ben',
        mine: true,
      ),
      ...crowd(
        match.id,
        clubId: match.homeClubId,
        count: Thresholds.publish - 1,
        score: 5,
      ),
    ]);
    // It counts toward the crowd: without it the score would be short a rating.
    expect(repo.matchScores(match.id).genel.count, Thresholds.publish);
    expect(repo.matchScores(match.id).genel.published, true);

    await tester.pumpWidget(JuriApp(repository: repo, user: user));
    await tester.pumpAndSettle();
    await openTab(tester, Tr.t('rankings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('board-matches')));
    await tester.pumpAndSettle();
    await revealIn(
      tester,
      find.byKey(Key('matchRank-${match.id}')),
      container: find.byKey(const PageStorageKey('matchBoard')),
    );
    await tester.tap(find.byKey(Key('matchRank-${match.id}')));
    await tester.pumpAndSettle();
    // But it is printed once, by local state, which is authoritative for it.
    await revealIn(
      tester,
      find.text('Sezonun maçı.'),
      container: find.byType(MatchScreen),
    );
    expect(find.text('Sezonun maçı.'), findsOneWidget);
    expect(find.byKey(const Key('matchNote-server-copy')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('The new surfaces survive the largest supported text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = realRepo();
    final user = await onboarded();
    final match = repo.matches.firstWhere(
      (m) => m.status == MatchStatus.finished,
    );
    // A published crowd, so the score card renders three real numbers rather
    // than three em dashes — the wide case is the one that overflows.
    repo.adoptCommunityMatchRatings([
      ...crowd(
        match.id,
        clubId: match.homeClubId,
        count: Thresholds.publish,
        score: 8.5,
        prefix: 'h',
      ),
      ...crowd(
        match.id,
        clubId: match.awayClubId,
        count: Thresholds.publish,
        score: 3.5,
        prefix: 'a',
      ),
    ]);
    await user.saveMatchRating(
      matchId: match.id,
      score: 7,
      note: 'Tempo hiç düşmedi.',
    );
    await tester.pumpWidget(
      MediaQuery(
        // Above the app's own clamp, so the clamp itself is under test.
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: JuriApp(repository: repo, user: user),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The match board.
    await openTab(tester, Tr.t('rankings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('board-matches')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The fixture itself, score card and all.
    await revealIn(
      tester,
      find.byKey(Key('matchRank-${match.id}')),
      container: find.byKey(const PageStorageKey('matchBoard')),
    );
    await tester.tap(find.byKey(Key('matchRank-${match.id}')));
    await tester.pumpAndSettle();
    expect(find.byType(MatchScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('rateMatch')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // And the rating form.
    await tester.tap(find.byKey(const Key('rateMatch')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();

    // The profile, which now carries two showcases and a four-column stat row.
    await openTab(tester, Tr.t('profile'));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('top-match-${match.id}')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('The match rating screen saves through the app scope', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = realRepo();
    final user = await onboarded();
    final match = repo.matches.firstWhere(
      (m) => m.status == MatchStatus.finished,
    );
    await tester.pumpWidget(JuriApp(repository: repo, user: user));
    await tester.pumpAndSettle();
    await openTab(tester, Tr.t('rankings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('board-matches')));
    await tester.pumpAndSettle();
    await user.saveMatchRating(matchId: match.id, score: 6);
    await tester.pumpAndSettle();
    await revealIn(
      tester,
      find.byKey(Key('matchRank-${match.id}')),
      container: find.byKey(const PageStorageKey('matchBoard')),
    );
    await tester.tap(find.byKey(Key('matchRank-${match.id}')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('rateMatch')));
    await tester.tap(find.byKey(const Key('rateMatch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('matchScorePlus')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('matchNote')),
      'Doksan dakika nefes aldırmadı.',
    );
    await tester.tap(find.byKey(const Key('saveMatchRating')));
    await tester.pump();

    await tester.pumpAndSettle();
    expect(user.matchRatingFor(match.id)!.score, 6.5);
    expect(
      user.matchRatingFor(match.id)!.note,
      'Doksan dakika nefes aldırmadı.',
    );
    expect(find.byKey(const Key('saveMatchRating')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
