import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:juri/data/match_models.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/l10n/strings.dart';

Match latestFinishedForClub(LocalFootballRepository repo, String clubId) => repo
    .matchesForClub(clubId)
    .firstWhere((m) => m.status == MatchStatus.finished);

Future<void> openSpotlightMatch(WidgetTester tester, Match match) async {
  final key = find.byKey(Key('homeMatch-${match.id}'));
  await tester.scrollUntilVisible(
    key,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(key);
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String label) async {
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .popUntil((route) => route.isFirst);
  await tester.pumpAndSettle();
  final index = label == Tr.t('home')
      ? 0
      : label == Tr.t('posts')
      ? 1
      : label == Tr.t('profile')
      ? 4
      : label == 'Bildirimler'
      ? 3
      : 2;
  await tester.tap(find.byKey(Key('nav-$index')));
  await tester.pumpAndSettle();
  if (label == Tr.t('clubs') ||
      label == Tr.t('games') ||
      label == Tr.t('statistics')) {
    await tester.tap(find.widgetWithText(ActionChip, label));
    await tester.pumpAndSettle();
  }
}

Future<void> revealIn(
  WidgetTester tester,
  Finder item, {
  required Finder container,
}) async {
  final scrollable = find
      .descendant(of: container, matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(item, 300, scrollable: scrollable);
}
