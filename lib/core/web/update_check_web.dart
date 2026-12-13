import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

const _version = String.fromEnvironment('APP_VERSION');
bool _reloading = false;

Future<void> _check() async {
  if (_version.isEmpty || _reloading) return;
  try {
    final r = await http.get(Uri.parse(
        '${web.window.location.origin}/version.json?t=${DateTime.now().millisecondsSinceEpoch}'));
    if (r.statusCode != 200) return;
    final v = (jsonDecode(r.body) as Map)['v'] as String?;
    if (v != null && v.isNotEmpty && v != _version) {
      _reloading = true;
      web.window.location.reload();
    }
  } catch (_) {}
}

void startUpdateCheck() {
  if (_version.isEmpty) return; // 로컬 개발(flutter run)에선 안 돈다
  _check();
  Timer.periodic(const Duration(minutes: 5), (_) => _check());
  web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'visible') _check();
      }).toJS);
}
