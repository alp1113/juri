import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/remote_takes.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/features/links.dart';

LocalFootballRepository repository() => LocalFootballRepository.fromJson(
  jsonDecode(File('data/app.json').readAsStringSync()),
  matchData: jsonDecode(File('data/matches.json').readAsStringSync()),
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'device records are isolated for every account and for guests',
    () async {
      SharedPreferences.setMockInitialValues({'supported_club_id': '3604'});
      final prefs = await SharedPreferences.getInstance();
      final a = LocalUserState(prefs, accountId: 'alice');
      await a.chooseClub('3604');
      await a.saveReview(appearanceId: 'test', genelPuan: 9, juriNotu: 'Alice');
      await a.saveMatchRating(matchId: 'match', score: 8, note: 'Alice match');
      await a.saveCoachReview(assignmentId: 'coach', genelPuan: 7);
      await a.savePresidentReview(termId: 'term', genelPuan: 6);
      await a.vote('match', 'player');
      await a.blockUser('blocked');
      final b = LocalUserState(prefs, accountId: 'bob');
      expect(b.clubId, isNull);
      expect(b.matchReviews, isEmpty);
      expect(b.matchRatings, isEmpty);
      expect(b.coachReviews, isEmpty);
      expect(b.presidentReviews, isEmpty);
      expect(b.pollVotes, isEmpty);
      expect(b.blockedUsers, isEmpty);
      await b.chooseClub('3604');
      await b.saveReview(appearanceId: 'test', genelPuan: 2, juriNotu: 'Bob');
      expect(
        LocalUserState(prefs, accountId: 'alice').reviewFor('test')!.juriNotu,
        'Alice',
      );
      expect(LocalUserState(prefs, accountId: 'guest').matchReviews, isEmpty);
      await b.clearAll();
      expect(LocalUserState(prefs, accountId: 'alice').matchReviews.length, 1);
      expect(
        LocalUserState(prefs).clubId,
        '3604',
        reason: 'legacy data is preserved, never assigned to another account',
      );
    },
  );
  test('complete pagination keeps ratings beyond the first thousand', () async {
    final repo = repository();
    final appearance = repo.appearances.firstWhere((a) => a.reviewPermitted);
    final all = List.generate(
      1201,
      (i) => {
        'id': i.toString().padLeft(8, '0'),
        'user_id': 'supporter-$i',
        'appearance_id': appearance.id,
        'match_id': appearance.matchId,
        'player_id': appearance.playerId,
        'club_id': appearance.clubId,
        'supporter_club_id': '3604',
        'genel_puan': 8,
        'attributes': <String, dynamic>{},
        'body': null,
        'created_at': '2026-09-08T12:00:00Z',
      },
    );
    var pages = 0;
    final client = SupabaseClient(
      'https://example.test',
      'test-key',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/reviews')) {
          pages++;
          final after = request.url.queryParameters['id']?.replaceFirst(
            'gt.',
            '',
          );
          return http.Response(
            jsonEncode(
              all
                  .where(
                    (r) =>
                        after == null ||
                        (r['id'] as String).compareTo(after) > 0,
                  )
                  .take(500)
                  .toList(),
            ),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final remote = RemoteTakes(client: client, football: repo);
    await remote.refresh();
    expect(
      remote.failureKey,
      isNull,
      reason: '${remote.lastFailure}; pages=$pages',
    );
    expect(repo.reviewsForAppearance(appearance.id).length, 1201);
    expect(pages, 3);
    expect(repo.appearanceScores(appearance).genel.count, 1201);
    remote.deactivate();
    await client.dispose();
  });
  test(
    'a failed later page never replaces the last complete community',
    () async {
      final repo = repository();
      final before = repo
          .reviewsForAppearance(repo.appearances.first.id)
          .length;
      var calls = 0;
      final client = SupabaseClient(
        'https://example.test',
        'test-key',
        httpClient: MockClient((request) async {
          calls++;
          if (calls > 1) return http.Response('{"message":"offline"}', 503);
          return http.Response(
            jsonEncode([
              {'id': '1'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final remote = RemoteTakes(client: client, football: repo);
      await remote.refresh();
      expect(remote.failureKey, 'feedOffline');
      expect(
        repo.reviewsForAppearance(repo.appearances.first.id).length,
        before,
      );
      remote.deactivate();
      await client.dispose();
    },
  );
  test(
    'an old account cannot adopt an in-flight response after deactivation',
    () async {
      final repo = repository();
      final response = Completer<http.Response>();
      final client = SupabaseClient(
        'https://example.test',
        'test-key',
        httpClient: MockClient((_) => response.future),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final remote = RemoteTakes(client: client, football: repo);
      final pending = remote.refresh();
      remote.deactivate();
      response.complete(
        http.Response('[]', 200, headers: {'content-type': 'application/json'}),
      );
      await pending;
      expect(remote.everLoaded, isFalse);
      expect(remote.takes, isEmpty);
      await client.dispose();
    },
  );
  test('shared links resolve to known content types only', () {
    expect(
      communityPath('https://example.test/juri/#/match/mk-1'),
      '/match/mk-1',
    );
    expect(communityPath('juri://appearance/a-1'), '/appearance/a-1');
    expect(communityPath('/match/mk-1'), '/match/mk-1');
    expect(communityPath('juri://admin/anything'), isNull);
    expect(communityPath('not a link'), isNull);
  });
}
