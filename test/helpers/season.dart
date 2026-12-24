import 'dart:convert';
import 'dart:io';

/// The season as it stood after five rounds, cut from the live data file.
///
/// Weekly refreshes change who leads what. A test that needs a tied board or
/// a young season reads this instead, because those rounds never change.
Map<String, dynamic> openingRounds() {
  final data =
      jsonDecode(File('data/matches.json').readAsStringSync())
          as Map<String, dynamic>;
  final matches = [
    for (final m in data['matches'] as List)
      if ((m['kickoff'] as String).compareTo('2026-09-15') < 0) m,
  ];
  final ids = {for (final m in matches) m['id']};
  return {
    ...data,
    'matches': matches,
    'appearances': [
      for (final a in data['appearances'] as List)
        if (ids.contains(a['matchId'])) a,
    ],
  };
}
