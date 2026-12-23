import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hy_capital/core/supabase/fresh_token.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _jwt(String tag, Duration left) {
  String b(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(left).millisecondsSinceEpoch ~/ 1000;
  return '${b({'alg': 'HS256', 'typ': 'JWT'})}.${b({'sub': 'u1', 'exp': exp, 'tag': tag})}.${b('sig')}';
}

Map<String, dynamic> _session(String token) => {
      'access_token': token,
      'refresh_token': 'r-$token',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': 'u1',
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
      },
    };

void main() {
  final live = _jwt('live', const Duration(hours: 1));
  final dead = _jwt('dead', const Duration(hours: -1));
  final renewed = _jwt('renewed', const Duration(hours: 1));
  final relogin = _jwt('relogin', const Duration(hours: 1));

  // 첫 비밀번호 로그인은 [first] 토큰을, 그다음 로그인은 relogin 을 준다.
  Future<(GoTrueClient, List<String>)> client(String first, {bool refreshOk = true}) async {
    final calls = <String>[];
    var logins = 0;
    final auth = GoTrueClient(
      url: 'http://auth.test',
      autoRefreshToken: false,
      flowType: AuthFlowType.implicit,
      httpClient: MockClient((q) async {
        final grant = q.url.queryParameters['grant_type']!;
        calls.add(grant);
        http.Response ok(String t) =>
            http.Response(jsonEncode(_session(t)), 200, headers: {'content-type': 'application/json'});
        if (grant == 'password') return ok(logins++ == 0 ? first : relogin);
        return refreshOk
            ? ok(renewed)
            : http.Response(jsonEncode({'code': 'refresh_token_not_found', 'message': 'gone'}), 400,
                headers: {'content-type': 'application/json'});
      }),
    );
    await auth.signInWithPassword(email: 'a', password: 'b');
    calls.clear();
    return (auth, calls);
  }

  test('살아 있으면 그대로 쓴다', () async {
    final (auth, calls) = await client(live);
    expect(await freshAccessToken(auth), live);
    expect(calls, isEmpty);
  });

  test('만료됐으면 갱신한 토큰을 준다', () async {
    final (auth, calls) = await client(dead);
    expect(await freshAccessToken(auth), renewed);
    expect(calls, ['refresh_token']);
  });

  test('서버가 401 을 주면(force) 살아 있어 보여도 갱신한다', () async {
    final (auth, _) = await client(live);
    expect(await freshAccessToken(auth, force: true), renewed);
  });

  test('갱신이 안 되면 자동 로그인으로 새로 받는다', () async {
    final (auth, _) = await client(dead, refreshOk: false);
    expect(await freshAccessToken(auth, email: 'a', password: 'b'), relogin);
  });
}
