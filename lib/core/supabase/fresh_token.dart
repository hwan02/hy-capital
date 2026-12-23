import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env.dart';

/// 우리 서버 함수(api/*)에 직접 실어 보낼 «살아 있는» 로그인 토큰.
///
/// supabase 표 조회는 클라이언트가 만료를 보고 알아서 갱신하지만, `currentSession.accessToken` 을 직접 꺼내면
/// 그 확인을 건너뛴다 — 폰을 오래 덮어뒀다 열고 바로 누르면 «JWT expired» 가 났다(2026-12-24).
/// 만료됐거나 [force](서버가 401 을 줬을 때)면 갱신하고, 갱신도 안 되면 자동 로그인으로 새 세션을 받는다.
Future<String> freshAccessToken(
  GoTrueClient auth, {
  bool force = false,
  String email = Env.autoEmail,
  String password = Env.autoPassword,
}) async {
  final s = auth.currentSession;
  if (s != null && !s.isExpired && !force) return s.accessToken;
  Object? error;
  if (s != null) {
    try {
      final r = (await auth.refreshSession()).session;
      if (r != null) return r.accessToken;
    } catch (e) {
      error = e;
    }
  }
  if (email.isNotEmpty && password.isNotEmpty) {
    final r = (await auth.signInWithPassword(email: email, password: password)).session;
    if (r != null) return r.accessToken;
  }
  throw error ?? '로그인이 필요해요';
}
