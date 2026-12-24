import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:juri/app/scope.dart';
import 'package:juri/core/theme.dart';
import 'package:juri/data/aggregation.dart';
import 'package:juri/data/attributes.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/data/staff_models.dart';
import 'package:juri/data/thresholds.dart';
import 'package:juri/features/clubs.dart';
import 'package:juri/features/coaches.dart';
import 'package:juri/features/matches.dart';
import 'package:juri/features/presidents.dart';
import 'package:juri/l10n/strings.dart';
import 'package:juri/shared/widgets.dart';

Map<String, dynamic> appJson() =>
    jsonDecode(File('data/app.json').readAsStringSync());
Map<String, dynamic> matchJson() =>
    jsonDecode(File('data/matches.json').readAsStringSync());
Map<String, dynamic> staffJson() =>
    jsonDecode(File('data/staff.json').readAsStringSync());

LocalFootballRepository liveRepo([Map<String, dynamic>? staff]) =>
    LocalFootballRepository.fromJson(
      appJson(),
      matchData: matchJson(),
      staffData: staff ?? staffJson(),
    );

Future<LocalUserState> onboarded({String club = '3604'}) async {
  SharedPreferences.setMockInitialValues({'supported_club_id': club});
  return LocalUserState(await SharedPreferences.getInstance());
}

CoachReview coachCrowdMember(
  String assignmentId, {
  required String userId,
  required String clubId,
  required double score,
  Map<String, double> attributes = const {},
}) => CoachReview(
  id: '$assignmentId-$userId',
  userId: userId,
  assignmentId: assignmentId,
  genelPuan: score,
  attributes: attributes,
  supporterClubId: clubId,
  createdAt: DateTime(2026, 8, 20),
);

PresidentReview presidentCrowdMember(
  String termId, {
  required String userId,
  required String clubId,
  required double score,
  Map<String, double> attributes = const {},
}) => PresidentReview(
  id: '$termId-$userId',
  userId: userId,
  termId: termId,
  genelPuan: score,
  attributes: attributes,
  supporterClubId: clubId,
  createdAt: DateTime(2026, 8, 20),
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

  test(
    'Coach and president templates are ten attributes plus independent genel',
    () {
      expect(AttributeCatalog.coach.attributes, hasLength(10));
      expect(AttributeCatalog.president.attributes, hasLength(10));
      expect(
        AttributeCatalog.coach.attributes.map((a) => a.key),
        containsAll([
          'mac_plani',
          'oyuncu_degisiklikleri',
          'taktiksel_esneklik',
          'takimi_hazirlama',
        ]),
      );
      expect(
        AttributeCatalog.president.attributes.map((a) => a.key),
        containsAll([
          'mali_yonetim',
          'sportif_planlama',
          'uzun_vadeli_gelisim',
        ]),
      );
      expect(
        AttributeCatalog.byId(AttributeCatalog.coachId).id,
        AttributeCatalog.coachId,
      );
    },
  );

  test('Every finished fixture names a responsible coach for both clubs', () {
    final repo = liveRepo();
    expect(repo.presidents, hasLength(18));
    for (final match in repo.matches.where((m) => m.reviewsOpen)) {
      final assigned = repo.assignmentsForMatch(match.id);
      // Çorum FK played on 20 December between coaches, and no source says
      // who led them. An empty seat is honest; a guess is not.
      final vacant = match.kickoff.isAfter(DateTime.utc(2026, 12, 17))
          ? {'3199'}
          : <String>{};
      expect(
        assigned.map((a) => a.clubId).toSet().union(vacant),
        {match.homeClubId, match.awayClubId}.union(vacant),
        reason: match.id,
      );
    }
  });

  test('Trabzonspor assignments follow Tekke then the Çimşir interim', () {
    final repo = liveRepo();
    CoachAssignment of(String matchId) =>
        repo.assignmentForMatchClub(matchId, '3596')!;

    expect(repo.coach(of('mk-4498275').coachId)!.name, 'Fatih Tekke');
    expect(of('mk-4498275').interim, isFalse);
    expect(repo.coach(of('mk-4542666').coachId)!.name, 'Fatih Tekke');
    expect(repo.coach(of('mk-4542678').coachId)!.name, 'Fatih Tekke');

    final interim = of('mk-4542680');
    expect(repo.coach(interim.coachId)!.name, 'Hüseyin Çimşir');
    expect(interim.interim, isTrue);
    expect(repo.coach(of('mk-4542694').coachId)!.name, 'Hüseyin Çimşir');
    expect(of('mk-4542694').interim, isTrue);
  });

  test('Gaziantep assignments follow Rădoi then Orhan Ak', () {
    final repo = liveRepo();
    CoachAssignment of(String matchId) =>
        repo.assignmentForMatchClub(matchId, '3672')!;

    expect(repo.coach(of('mk-4498274').coachId)!.name, 'Mirel Rădoi');
    expect(repo.coach(of('mk-4542667').coachId)!.name, 'Mirel Rădoi');
    expect(repo.coach(of('mk-4542673').coachId)!.name, 'Mirel Rădoi');

    final ak = of('mk-4542684');
    expect(repo.coach(ak.coachId)!.name, 'Orhan Ak');
    expect(ak.interim, isFalse);
  });

  test('Coaches who moved clubs are credited where they were', () {
    final repo = liveRepo();
    String? coachOf(String clubId, String day) {
      final match = repo
          .matchesForClub(clubId)
          .firstWhere(
            (m) => m.kickoff.toUtc().toIso8601String().startsWith('2026-$day'),
          );
      final a = repo.assignmentForMatchClub(match.id, clubId);
      return a == null
          ? null
          : '${repo.coach(a.coachId)!.name}${a.interim ? ' (geçici)' : ''}';
    }

    expect(coachOf('3592', '10-26'), 'İsmail Kartal');
    expect(coachOf('3592', '10-31'), 'Dirk Kuyt (geçici)');
    expect(coachOf('39', '11-01'), 'Emre Belözoğlu');
    expect(coachOf('39', '11-06'), 'Alfred Schreuder');
    expect(repo.currentSpellForClub('3592')!.coachId, 'c-emre-belozoglu');
    expect(coachOf('3610', '09-20'), 'Özhan Pulat');
    expect(coachOf('3672', '11-06'), 'Orhan Ak');
    expect(coachOf('51', '11-08'), 'João Pereira');
    expect(repo.currentSpellForClub('51')!.coachId, 'c-ugur-ucar');
    expect(coachOf('3606', '12-06'), 'Bernd Storck');
    expect(coachOf('3596', '09-19'), 'Thomas Reis');
    expect(coachOf('3199', '12-20'), isNull);
  });

  test('A touchline absence keeps the responsible coach, not an assistant', () {
    final staff = staffJson();
    (staff['coach_assignment_overrides'] as List).add({
      'matchId': 'mk-4498280',
      'clubId': '3604',
      'coachId': 'c-okan-buruk',
      'onTouchline': false,
    });
    final repo = liveRepo(staff);
    final assignment = repo.assignmentForMatchClub('mk-4498280', '3604')!;
    expect(assignment.coachId, 'c-okan-buruk');
    expect(assignment.onTouchline, isFalse);
    expect(repo.coach(assignment.coachId)!.name, 'Okan Buruk');
  });

  test(
    'Coach reviews persist, edit in place, and omit blank attributes',
    () async {
      final user = await onboarded();
      final saved = await user.saveCoachReview(
        assignmentId: 'ca-1',
        genelPuan: 7.3,
        attributes: {'mac_plani': 8, 'mali_yonetim': 0},
        juriNotu: '  Plan doğruydu.  ',
      );
      expect(saved.genelPuan, 7.5);
      expect(saved.attributes.containsKey('mac_plani'), isTrue);
      expect(saved.attributes.containsKey('mali_yonetim'), isFalse);
      expect(saved.juriNotu, 'Plan doğruydu.');

      final edited = await user.saveCoachReview(
        assignmentId: 'ca-1',
        genelPuan: 6,
        attributes: {'mac_plani': 5},
      );
      expect(edited.edited, isTrue);
      expect(user.coachReviews, hasLength(1));
      expect(user.coachReviewFor('ca-1')!.genelPuan, 6);

      final reloaded = LocalUserState(await SharedPreferences.getInstance());
      expect(reloaded.coachReviewFor('ca-1')!.genelPuan, 6);
    },
  );

  test(
    'President reviews replace rather than stacking a second vote',
    () async {
      final user = await onboarded();
      await user.savePresidentReview(
        termId: 'pt-1',
        genelPuan: 5,
        attributes: {'mali_yonetim': 4},
      );
      final edited = await user.savePresidentReview(
        termId: 'pt-1',
        genelPuan: 8,
        attributes: const {},
      );
      expect(user.presidentReviews, hasLength(1));
      expect(edited.edited, isTrue);
      expect(edited.genelPuan, 8);
      expect(edited.attributes.containsKey('mali_yonetim'), isFalse);
    },
  );

  test('Mali Yönetim can be left unevaluated without dragging Genel Puan', () {
    final term = PresidentTerm(
      id: 'pt-test',
      presidentId: 'p-test',
      clubId: '3604',
      season: '2026–2027',
    );
    final reviews = [
      for (var i = 0; i < Thresholds.publish; i++)
        presidentCrowdMember(
          term.id,
          userId: 'u$i',
          clubId: '3592',
          score: 7,
          attributes: i == 0 ? {'mali_yonetim': 3} : const {},
        ),
    ];
    final scores = CommunityAggregator.presidentTerm(
      term: term,
      communityReviews: reviews,
    );
    expect(scores.genel.published, isTrue);
    expect(scores.genel.mean, 7);
    expect(scores.genelAttributes['mali_yonetim']!.count, 1);
    expect(scores.genelAttributes['mali_yonetim']!.published, isFalse);
  });

  test('President seasons stay separate and never blend into one headline', () {
    final first = PresidentTerm(
      id: 'pt-a',
      presidentId: 'p-one',
      clubId: '3604',
      season: '2026–2027',
    );
    final second = PresidentTerm(
      id: 'pt-b',
      presidentId: 'p-two',
      clubId: '3604',
      season: '2026–2027',
    );
    final crowdA = [
      for (var i = 0; i < Thresholds.publish; i++)
        presidentCrowdMember(first.id, userId: 'a$i', clubId: '3604', score: 9),
    ];
    final crowdB = [
      for (var i = 0; i < Thresholds.publish; i++)
        presidentCrowdMember(
          second.id,
          userId: 'b$i',
          clubId: '3592',
          score: 3,
        ),
    ];
    expect(
      CommunityAggregator.presidentTerm(
        term: first,
        communityReviews: [...crowdA, ...crowdB],
      ).genel.mean,
      9,
    );
    expect(
      CommunityAggregator.presidentTerm(
        term: second,
        communityReviews: [...crowdA, ...crowdB],
      ).genel.mean,
      3,
    );
  });

  test('A president score publishes on reviewer count, not a match floor', () {
    final term = PresidentTerm(
      id: 'pt-now',
      presidentId: 'p-now',
      clubId: '3604',
      season: '2026–2027',
    );
    final tooFew = [
      for (var i = 0; i < Thresholds.publish - 1; i++)
        presidentCrowdMember(term.id, userId: 'u$i', clubId: '3604', score: 6),
    ];
    expect(
      CommunityAggregator.presidentTerm(
        term: term,
        communityReviews: tooFew,
      ).genel.published,
      isFalse,
    );
    final enough = [
      ...tooFew,
      presidentCrowdMember(term.id, userId: 'last', clubId: '3604', score: 6),
    ];
    final scores = CommunityAggregator.presidentTerm(
      term: term,
      communityReviews: enough,
    );
    expect(scores.genel.published, isTrue);
    expect(scores.genel.count, Thresholds.publish);
  });

  test(
    'A coach season still needs the match floor, not a single afternoon',
    () {
      final repo = liveRepo();
      final coachId = 'c-okan-buruk';
      final assignments = repo
          .assignmentsForCoach(coachId)
          .where((a) => repo.match(a.matchId)?.reviewsOpen ?? false)
          .toList();
      expect(assignments.length, greaterThanOrEqualTo(3));

      List<CoachReview> crowdFor(int matchCount) => [
        for (final a in assignments.take(matchCount))
          for (var i = 0; i < Thresholds.publish; i++)
            coachCrowdMember(
              a.id,
              userId: '${a.id}-$i',
              clubId: '3592',
              score: 8,
            ),
      ];

      if (Thresholds.seasonMatches > 1) {
        final early = CommunityAggregator.coachSeason(
          assignments: assignments,
          communityReviews: crowdFor(Thresholds.seasonMatches - 1),
          matches: {for (final m in repo.matches) m.id: m},
        );
        expect(early.ready, isFalse);
      }

      final ready = CommunityAggregator.coachSeason(
        assignments: assignments,
        communityReviews: crowdFor(Thresholds.seasonMatches),
        matches: {for (final m in repo.matches) m.id: m},
      );
      expect(ready.ready, isTrue);
      expect(ready.genel.mean, 8);
    },
  );

  testWidgets('Match page shows both coaches and opens the rating form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final user = await onboarded();
    final repo = liveRepo();
    final match = repo.match('mk-4498280')!;
    final assignment = repo.assignmentForMatchClub(match.id, '3604')!;

    await tester.pumpWidget(
      AppScope(
        repository: repo,
        user: user,
        child: MaterialApp(
          theme: JuriTheme.theme,
          home: MatchScreen(match: match),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Okan Buruk'), findsWidgets);
    expect(find.textContaining('Uğur Uçar'), findsWidgets);

    await tester.tap(find.byKey(Key('match-rate-coach-${assignment.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('saveCoachReview')), findsOneWidget);

    await tester.tap(find.byKey(const Key('coachGenelPlus')));
    await tester.tap(find.byKey(const Key('saveCoachReview')));
    await tester.pumpAndSettle();
    expect(user.coachReviewFor(assignment.id), isNotNull);
  });

  testWidgets('Club page opens the president as Başkan ve Yönetim', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final user = await onboarded();
    final repo = liveRepo();
    final club = repo.club('3604');
    final term = repo.currentTermForClub('3604')!;

    await tester.pumpWidget(
      AppScope(
        repository: repo,
        user: user,
        child: MaterialApp(
          theme: JuriTheme.theme,
          home: ClubScreen(club: club),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Okan Buruk'), findsOneWidget);
    expect(find.text('Dursun Aydın Özbek'), findsOneWidget);
    expect(find.text(Tr.t('presidentAndBoard')), findsWidgets);

    final presidentRow = find.byKey(
      const Key('club-president-p-dursun-aydin-ozbek'),
    );
    final presidentPhoto = find.descendant(
      of: presidentRow,
      matching: find.byType(Image),
    );
    expect(presidentPhoto, findsOneWidget);
    final provider = tester.widget<Image>(presidentPhoto).image;
    final asset = provider is ResizeImage ? provider.imageProvider : provider;
    expect(
      (asset as AssetImage).assetName,
      'data/photos/p-dursun-aydin-ozbek.jpg',
    );
    expect(tester.getSize(presidentPhoto), const Size(52, 60));

    await tester.tap(
      find.byKey(const Key('club-president-p-dursun-aydin-ozbek')),
    );
    await tester.pumpAndSettle();
    expect(find.text(Tr.t('seasonOngoing')), findsWidgets);

    await tester.scrollUntilVisible(
      find.byKey(Key('rate-president-${term.id}')),
      400,
    );
    await tester.tap(find.byKey(Key('rate-president-${term.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('savePresidentReview')), findsOneWidget);
    expect(find.text(Tr.t('seasonOngoing')), findsWidgets);
  });

  testWidgets('Coach and president profiles show sourced portraits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final user = await onboarded();
    final repo = liveRepo();
    final coach = repo.coach('c-okan-buruk')!;
    final president = repo.president('p-dursun-aydin-ozbek')!;
    expect(coach.photo, isNotNull);
    expect(president.photo, isNotNull);

    await tester.pumpWidget(
      AppScope(
        repository: repo,
        user: user,
        child: MaterialApp(
          theme: JuriTheme.theme,
          home: CoachScreen(coach: coach),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ProfileHero), findsOneWidget);
    expect(find.byType(Image), findsWidgets);

    await tester.pumpWidget(
      AppScope(
        repository: repo,
        user: user,
        child: MaterialApp(
          theme: JuriTheme.theme,
          home: PresidentScreen(president: president),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ProfileHero), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
  });
}
