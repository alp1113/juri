import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:juri/app/app.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/features/auth.dart';
import 'package:juri/features/take.dart';
import 'package:juri/features/sharing.dart';
import 'package:juri/app/scope.dart';
import 'package:juri/core/theme.dart';
import 'package:juri/l10n/strings.dart';
import 'helpers/navigation.dart';

LocalFootballRepository repo() => LocalFootballRepository.fromJson(
  jsonDecode(File('data/app.json').readAsStringSync()),
  matchData: jsonDecode(File('data/matches.json').readAsStringSync()),
);

Future<void> pumpFrames(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 16));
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

  Future<LocalUserState> user() async {
    SharedPreferences.setMockInitialValues({'supported_club_id': '3604'});
    return LocalUserState(await SharedPreferences.getInstance());
  }

  testWidgets('five destinations preserve discussion filter state', (
    tester,
  ) async {
    await tester.pumpWidget(JuriApp(repository: repo(), user: await user()));
    await tester.pumpAndSettle();
    await openTab(tester, 'Sözler');
    await tester.tap(find.byKey(const Key('postScope-mine')));
    await tester.pumpAndSettle();
    await openTab(tester, 'Akış');
    await openTab(tester, 'Sözler');
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('postScope-mine')))
          .selected,
      isTrue,
    );
    expect(find.byKey(const Key('nav-5')), findsNothing);
  });

  testWidgets('all main destinations honor 200 percent system text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(JuriApp(repository: repo(), user: await user()));
    await tester.pumpAndSettle();
    for (final tab in [
      'Akış',
      'Sözler',
      'Keşfet',
      'Bildirimler',
      'Profil',
      Tr.t('statistics'),
      'Kulüpler',
      'Oyunlar',
    ]) {
      await openTab(tester, tab);
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('connected guests browse before seeing authentication', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'account:guest:supported_club_id': '3604',
    });
    final state = LocalUserState(
      await SharedPreferences.getInstance(),
      accountId: 'guest',
    );
    final client = SupabaseClient(
      'https://example.test',
      'test-key',
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      ),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      try {
        await client.dispose().timeout(const Duration(milliseconds: 200));
      } catch (_) {}
    });
    await tester.pumpWidget(
      JuriApp(repository: repo(), user: state, client: client),
    );
    // A live client keeps auth timers; wait for the guest shell instead of
    // asking the binding to become idle.
    await pumpFrames(tester, 24);
    expect(find.byType(AuthScreen), findsNothing);
    expect(find.byKey(const Key('nav-0')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-4')));
    await pumpFrames(tester);
    await tester.tap(find.text('Giriş yap veya hesap oluştur'));
    await pumpFrames(tester);
    expect(find.byType(AuthScreen), findsOneWidget);
  });

  testWidgets(
    'player picker places the supporter club first and filters names',
    (tester) async {
      final football = repo();
      final state = await user();
      final match = football
          .matchesForClub('3604')
          .firstWhere((m) => m.reviewsOpen && m.awayClubId == '3604');
      await tester.pumpWidget(
        AppScope(
          repository: football,
          user: state,
          child: MaterialApp(
            theme: JuriTheme.theme,
            home: TakePlayerPicker(match: match),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = football
          .appearancesForMatch(match.id)
          .firstWhere((a) => a.clubId == '3604' && a.reviewPermitted);
      expect(find.byKey(Key('takeFor-${first.id}')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('takePlayerSearch')),
        'xyznonexistent',
      );
      await tester.pumpAndSettle();
      expect(find.text('Oyuncu bulunamadı'), findsOneWidget);
    },
  );

  testWidgets('verdict share preview is readable with long text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: JuriTheme.theme,
        home: const VerdictShareScreen(
          title: 'Gabriel Sara',
          subtitle: 'Başakşehir – Galatasaray · 4 Eylül 2026',
          path: '/match/test',
          verdict: '8,5 / 10 · Benim puanım',
          supporter: 'Galatasaray tribünü',
          body: 'Oyunun temposunu değiştirdi.',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gabriel Sara'), findsOneWidget);
    expect(find.text('Kartı paylaş'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
