import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:juri/app/navigation.dart';
import 'package:juri/app/scope.dart';
import 'package:juri/data/accounts.dart';
import 'package:juri/data/local_state.dart';
import 'package:juri/data/match_models.dart';
import 'package:juri/data/remote_takes.dart';
import 'package:juri/data/repository.dart';
import 'package:juri/features/legal.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const me = '00000000-0000-0000-0000-000000000001';

LocalFootballRepository repository() => LocalFootballRepository.fromJson(
  jsonDecode(File('data/app.json').readAsStringSync()),
  matchData: jsonDecode(File('data/matches.json').readAsStringSync()),
);

/// A tiny PostgREST: enough of one to see what the app sends.
class FakeServer {
  final Map<String, List<Map<String, dynamic>>> tables;
  final log = <http.Request>[];
  bool refuseWrites = false;
  FakeServer([this.tables = const {}]);

  Iterable<http.Request> on(String method, String table) => log.where(
    (r) => r.method == method && r.url.path.endsWith('/rest/v1/$table'),
  );
  Iterable<http.Request> get writes =>
      log.where((r) => r.method == 'PATCH' || r.method == 'POST');

  late final client = SupabaseClient(
    'https://example.test',
    'test-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      http.Response reply(Object? body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );
      if (request.url.path.contains('/auth/')) {
        return reply({
          'id': me,
          'aud': 'authenticated',
          'created_at': '2026-09-01T00:00:00Z',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
        });
      }
      log.add(request);
      if (request.method != 'GET' && refuseWrites) {
        return reply({'message': 'no', 'code': '42501'}, 403);
      }
      final rows = tables[request.url.pathSegments.last] ?? [];
      final matching = [
        for (final row in rows)
          if (request.url.queryParameters.entries.every(
            (f) =>
                !f.value.startsWith('eq.') ||
                '${row[f.key]}' == f.value.substring(3),
          ))
            row,
      ];
      if (request.method == 'PATCH') {
        for (final row in matching) {
          row.addAll(jsonDecode(request.body) as Map<String, dynamic>);
        }
      }
      return reply(matching, request.method == 'POST' ? 201 : 200);
    }),
  );

  Future<void> signIn() async {
    String part(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    final token =
        '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': me, 'exp': exp})}.c2ln';
    await client.auth.recoverSession(
      jsonEncode({
        'access_token': token,
        'refresh_token': 'r',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': exp,
        'user': {
          'id': me,
          'aud': 'authenticated',
          'created_at': '2026-09-01T00:00:00Z',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
        },
      }),
    );
  }
}

Map<String, dynamic> row(
  PlayerAppearance a, {
  String id = 'r1',
  String user = me,
  Object? attributes,
  String? body = 'Söz',
}) => {
  'id': id,
  'user_id': user,
  'appearance_id': a.id,
  'match_id': a.matchId,
  'player_id': a.playerId,
  'club_id': a.clubId,
  'supporter_club_id': '3604',
  'genel_puan': 8,
  'attributes': attributes ?? <String, dynamic>{},
  'body': body,
  'like_count': 0,
  'dislike_count': 0,
  'reply_count': 0,
  'created_at': '2026-09-08T12:00:00Z',
  'edited_at': null,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repo = repository();
  final appearance = repo.appearances.firstWhere((a) => a.reviewPermitted);

  Future<LocalUserState> user() async {
    SharedPreferences.setMockInitialValues({});
    final state = LocalUserState(
      await SharedPreferences.getInstance(),
      accountId: me,
    );
    await state.chooseClub('3604');
    return state;
  }

  test('one malformed attribute never takes the community down', () async {
    final server = FakeServer({
      'reviews': [
        row(
          appearance,
          user: 'someone',
          attributes: {'pas': 'boom', 'big': 99999, 'nil': null, 'ok': 7},
        ),
      ],
    });
    final remote = RemoteTakes(client: server.client, football: repo);
    await remote.refresh();
    expect(remote.failureKey, isNull, reason: '${remote.lastFailure}');
    expect(remote.takes, hasLength(1));
    expect(repo.reviewsForAppearance(appearance.id).single.attributes, {
      'ok': 7.0,
    });
  });

  test('the sign-in sweep sends only what the server lacks', () async {
    final server = FakeServer({
      'reviews': [row(appearance)],
    });
    await server.signIn();
    final remote = RemoteTakes(client: server.client, football: repo);
    final state = await user();
    await state.importReviews(await remote.fetchMine());
    await remote.publishAll(state.matchReviews.values);
    expect(
      server.writes,
      isEmpty,
      reason: 'an unchanged rating is not an edit',
    );
    await state.saveReview(appearanceId: appearance.id, genelPuan: 4);
    await remote.publishAll(state.matchReviews.values);
    expect(server.on('PATCH', 'reviews'), hasLength(1));
  });

  test('editing sends no badge, so a club change cannot block it', () async {
    final server = FakeServer({
      'reviews': [row(appearance)],
    });
    await server.signIn();
    final remote = RemoteTakes(client: server.client, football: repo);
    final state = await user();
    await state.importReviews(await remote.fetchMine());
    await state.changeClub('3592');
    await remote.publish(
      await state.saveReview(appearanceId: appearance.id, genelPuan: 3),
    );
    final sent = jsonDecode(server.writes.single.body) as Map;
    expect(server.writes.single.method, 'PATCH');
    expect(sent.keys, unorderedEquals(['genel_puan', 'attributes', 'body']));
    expect(remote.failedCount, 0);
  });

  test('a save reloads one row, not the league', () async {
    final server = FakeServer({
      'reviews': [row(appearance), row(appearance, id: 'r2', user: 'someone')],
    });
    await server.signIn();
    final remote = RemoteTakes(client: server.client, football: repo);
    await remote.refresh();
    final state = await user();
    server.log.clear();
    await remote.publish(
      await state.saveReview(appearanceId: appearance.id, genelPuan: 4),
    );
    await remote.reloadMyReview(appearance.id);
    final read = server.on('GET', 'reviews').single;
    expect(read.url.queryParameters['appearance_id'], 'eq.${appearance.id}');
    final scores = repo.reviewsForAppearance(appearance.id);
    expect(scores.map((r) => r.genelPuan), unorderedEquals([4.0, 8.0]));

    // A vote must survive the next splice rather than snap back.
    await remote.voteOnTake(remote.takes.single, 1);
    expect(remote.takes.single.likeCount, 1);
    expect(remote.takes.single.likedByMe, isTrue);
    await remote.block('someone');
    expect(remote.takes, isEmpty);
    expect(repo.reviewsForAppearance(appearance.id), hasLength(1));
  });

  testWidgets('any refused rating raises the banner; retry clears it', (
    tester,
  ) async {
    late FakeServer server;
    late RemoteTakes remote;
    late LocalUserState state;
    final match = repo.matches.firstWhere((m) => m.reviewsOpen);
    await tester.runAsync(() async {
      server = FakeServer()..refuseWrites = true;
      await server.signIn();
      remote = RemoteTakes(client: server.client, football: repo);
      state = await user();
      final rating = await state.saveMatchRating(matchId: match.id, score: 8);
      await expectLater(
        remote.publishMatchRating(rating),
        throwsA(isA<PostgrestException>()),
      );
    });
    expect(remote.failedCount, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          repository: repo,
          user: state,
          remote: remote,
          child: const Scaffold(body: UploadBanner()),
        ),
      ),
    );
    expect(find.byKey(const Key('retryUploads')), findsOneWidget);
    server.refuseWrites = false;
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('retryUploads')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(remote.failedCount, 0);
    expect(find.byKey(const Key('retryUploads')), findsNothing);
  });

  test('deleting an account calls the server and signs out', () async {
    final server = FakeServer({
      'profiles': [
        {'id': me, 'username': 'one', 'supported_club_id': '3604'},
      ],
    });
    await server.signIn();
    final accounts = SupabaseAccounts(server.client);
    server.refuseWrites = true;
    await expectLater(
      accounts.deleteAccount(),
      throwsA(
        isA<AccountFailure>().having(
          (e) => e.messageKey,
          'messageKey',
          'authNotDeleted',
        ),
      ),
    );
    expect(server.client.auth.currentUser, isNotNull);
    server.refuseWrites = false;
    await accounts.deleteAccount();
    expect(server.log.last.url.path, endsWith('/rpc/delete_account'));
    expect(accounts.signedIn, isFalse);
    expect(server.client.auth.currentUser, isNull);
    accounts.dispose();
  });

  testWidgets('terms and the KVKK notice render at large text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: LegalScreen(),
        ),
      ),
    );
    expect(find.text('Kullanım koşulları'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
