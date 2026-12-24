import 'helpers/navigation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:juri/app/app.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/features/matches.dart';
import 'package:juri/features/performance.dart';
import 'package:juri/features/games.dart';
import 'package:juri/l10n/strings.dart';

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
  testWidgets(
    'Onboard, rate a match appearance, search, play, and inspect profile',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final user = LocalUserState(await SharedPreferences.getInstance());
      final repo = LocalFootballRepository.fromJson(
        jsonDecode(File('data/app.json').readAsStringSync()),
        matchData: jsonDecode(File('data/matches.json').readAsStringSync()),
      );
      await tester.pumpWidget(JuriApp(repository: repo, user: user));
      await tester.pumpAndSettle();
      expect(find.text(Tr.t('welcomeTitle')), findsOneWidget);
      await tester.tap(find.text('Galatasaray').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('joinClub')));
      await tester.pumpAndSettle();
      expect(user.clubId, '3604');
      expect(find.text(Tr.t('leagueVoice')), findsOneWidget);
      final spotlight = latestFinishedForClub(repo, '3604');
      final appearance = repo
          .appearancesForMatch(spotlight.id)
          .firstWhere((a) => a.reviewPermitted && a.clubId == '3604');
      final player = repo.player(appearance.playerId)!;
      expect(find.textContaining(spotlight.result), findsWidgets);
      expect(tester.takeException(), isNull);
      await openSpotlightMatch(tester, spotlight);
      expect(find.byType(MatchScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(Key('appearance-${appearance.id}')),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(
        find.byKey(Key('appearance-${appearance.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('appearance-${appearance.id}')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PerformanceScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('rateAppearance')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.byKey(const Key('rateAppearance')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('genelPlus')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('saveReview')));
      await tester.pump();

      await tester.pumpAndSettle();
      expect(user.reviewFor(appearance.id), isNotNull);
      expect(user.ratings[player.id], isNull);
      await tester.ensureVisible(find.byKey(const Key('resultPerformance')));
      await tester.tap(find.byKey(const Key('resultPerformance')));
      await tester.pumpAndSettle();
      expect(find.byType(PerformanceScreen), findsOneWidget);
      expect(find.byKey(const Key('saveReview')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton).first);
      await tester.pumpAndSettle();
      await openTab(tester, Tr.t('rankings'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('playerSearch')),
        'abdulkerim',
      );
      await tester.pumpAndSettle();
      expect(find.text('Abdülkerim Bardakcı'), findsOneWidget);
      await openTab(tester, Tr.t('games'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('startGame')));
      await tester.tap(find.byKey(const Key('startGame')));
      await tester.pumpAndSettle();
      expect(find.byType(ValueGameScreen), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('higher')));
      await tester.tap(find.byKey(const Key('higher')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nextRound')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await openTab(tester, Tr.t('profile'));
      await tester.pumpAndSettle();
      expect(find.text(Tr.t('profileTitle')), findsOneWidget);
      // The rated player appears twice on a profile by design: once in the
      // showcase of who this supporter rates highest, once in the history of
      // what they have actually said.
      expect(find.text(player.name), findsNWidgets(2));
      expect(find.byKey(Key('top-player-${player.id}')), findsOneWidget);
      expect(
        find.byKey(Key('history-${appearance.id}')),
        findsOneWidget,
      );
      expect(find.text(Tr.t('topRatedPlayersMine')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
