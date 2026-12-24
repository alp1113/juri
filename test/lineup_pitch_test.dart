import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juri/app/scope.dart';
import 'package:juri/core/theme.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/match_models.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/features/lineup_pitch.dart';
import 'package:juri/features/matches.dart';
import 'package:juri/features/take.dart';
import 'package:juri/l10n/strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Galatasaray 2–2 Çorum FK: Çorum started two players our list lacks.
const matchId = 'mk-4498280';

LocalFootballRepository repo({bool positions = true}) {
  final data = jsonDecode(File('data/matches.json').readAsStringSync());
  if (!positions) {
    for (final m in data['matches']) {
      m.remove('lineup');
    }
  }
  return LocalFootballRepository.fromJson(
    jsonDecode(File('data/app.json').readAsStringSync()),
    matchData: data,
  );
}

Future<void> show(
  WidgetTester tester,
  LocalFootballRepository football,
  Widget screen, {
  Size size = const Size(390, 2600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final user = LocalUserState(await SharedPreferences.getInstance());
  await tester.pumpWidget(
    AppScope(
      repository: football,
      user: user,
      child: MaterialApp(theme: JuriTheme.theme, home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('every placed side is a full eleven with one keeper', () {
    final matches = repo().matches.where((m) => m.lineup.isNotEmpty);
    expect(matches, isNotEmpty);
    for (final m in matches) {
      for (final club in [m.homeClubId, m.awayClubId]) {
        final side = m.lineupFor(club);
        if (side.isEmpty) continue;
        expect(side.length, 11, reason: m.id);
        expect(side.where((s) => s.x == 12).length, 1, reason: m.id);
      }
    }
  });

  test('right backs stand on the right for both sides', () {
    final m = repo().match(matchId)!;
    int y(String name) => m.lineup.firstWhere((s) => s.name == name).y;
    expect(y('Roland Sallai'), greaterThan(50));
    expect(y('Gökhan Sazdağı'), greaterThan(50));
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('no two players overlap at $width wide', (tester) async {
      final football = repo();
      final seen = <String>{};
      for (final m in football.matches) {
        for (final club in [m.homeClubId, m.awayClubId]) {
          final side = m.lineupFor(club);
          // One render per distinct formation is enough.
          final shape = (side.map((s) => '${s.x}:${s.y}').toList()..sort())
              .join(' ');
          if (side.isEmpty || !seen.add(shape)) continue;
          await show(
            tester,
            football,
            Scaffold(
              body: LineupPitch(
                match: m,
                clubId: club,
                keyPrefix: 'p',
                onTap: (_) {},
              ),
            ),
            size: Size(width - 48, 700),
          );
          expect(tester.takeException(), isNull);
          final rects = [
            for (final e in find.byType(Positioned).evaluate())
              if ((e.widget as Positioned).width != null)
                tester.getRect(find.byWidget(e.widget)),
          ];
          expect(rects.length, 11);
          final pitch = tester.getRect(find.byType(LineupPitch));
          for (final r in rects) {
            expect(r.top >= pitch.top && r.bottom <= pitch.bottom, isTrue);
          }
          for (var i = 0; i < 11; i++) {
            for (var j = i + 1; j < 11; j++) {
              final hit = rects[i].intersect(rects[j]);
              expect(
                hit.width > 4 && hit.height > 1,
                isFalse,
                reason: '${m.id} $club $shape',
              );
            }
          }
        }
      }
    });
  }

  testWidgets('an unmatched starter is shown but cannot be opened', (
    tester,
  ) async {
    final football = repo();
    final m = football.match(matchId)!;
    await show(tester, football, TakePlayerPicker(match: m));
    await tester.tap(find.text(football.club(m.awayClubId).shortName).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('S. Gürler'));
    await tester.pumpAndSettle();
    expect(find.byType(TakeComposerScreen), findsNothing);
    await tester.tap(find.text('G. Sazdağı'));
    await tester.pumpAndSettle();
    expect(find.byType(TakeComposerScreen), findsOneWidget);
  });

  testWidgets('searching the picker swaps the pitch for names', (tester) async {
    final football = repo();
    await show(
      tester,
      football,
      TakePlayerPicker(match: football.match(matchId)!),
    );
    expect(find.byType(LineupPitch), findsOneWidget);
    await tester.enterText(find.byKey(const Key('takePlayerSearch')), 'sazda');
    await tester.pumpAndSettle();
    expect(find.byType(LineupPitch), findsNothing);
    expect(find.textContaining('Sazdağı'), findsOneWidget);
  });

  testWidgets('without positions both screens keep the list', (tester) async {
    final football = repo(positions: false);
    final m = football.match(matchId)!;
    final starter = football
        .appearancesForMatch(m.id)
        .firstWhere(
          (a) => a.clubId == m.homeClubId && a.role == AppearanceRole.starter,
        );
    await show(tester, football, MatchScreen(match: m));
    expect(find.byType(LineupPitch), findsNothing);
    expect(find.text(Tr.t('startingXI')), findsOneWidget);
    await show(tester, football, TakePlayerPicker(match: m));
    expect(find.byType(LineupPitch), findsNothing);
    expect(find.byKey(Key('takeFor-${starter.id}')), findsOneWidget);
  });
}
