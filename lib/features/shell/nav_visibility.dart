// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase_providers.dart';
import 'modules.dart';

const _kKey = 'nav_hidden_menus';

/// 처음 숨김값 — [ModuleDef.hidden] 이 켜진 메뉴들.
Set<String> get _defaults =>
    {for (final m in kModules.where((m) => m.hidden)) m.path};

/// 사이드바에서 숨긴 메뉴(경로).
///
/// 「보여줄 메뉴」에서 켠 건 «계속» 보여야 한다. 전에는 이 브라우저에만 두고
/// 「기본값으로」 버튼까지 있어서, 한 번 누르거나 다른 기기(폰)로 열면 다시
/// 숨김으로 돌아갔다. 이제 계정(profiles.hidden_menus, 0077)에 남기고,
/// 이 브라우저에는 화면을 바로 그리려고 사본만 둔다.
class HiddenMenus extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    _pull(); // 계정에 저장된 값이 있으면 뒤이어 덮어쓴다
    return _local() ?? _defaults;
  }

  Set<String>? _local() {
    try {
      final raw = html.window.localStorage[_kKey];
      if (raw == null) return null;
      return _parse(raw.split(','));
    } catch (_) {
      return null;
    }
  }

  /// 없어진 메뉴 경로는 버린다.
  Set<String> _parse(Iterable<String> paths) {
    final known = {for (final m in kModules) m.path};
    return paths.where(known.contains).toSet();
  }

  Future<void> _pull() async {
    try {
      final sb = ref.read(supabaseProvider);
      final uid = sb.auth.currentUser?.id;
      if (uid == null) return;
      final row = await sb
          .from('profiles')
          .select('hidden_menus')
          .eq('id', uid)
          .maybeSingle();
      final v = row?['hidden_menus'];
      if (v is List) {
        _apply(_parse(v.map((e) => e.toString())), push: false);
      } else {
        // 계정에 아직 없다(0077 직후) — 이 브라우저에서 «직접 고른» 값이 있을
        // 때만 올린다. 고른 적 없는 브라우저(기본값)가 먼저 열려 사용자의
        // 선택을 기본값으로 덮어쓰지 않게.
        final mine = _local();
        if (mine != null) _push(mine);
      }
    } catch (_) {/* 0077 실행 전이면 칸이 없다 — 브라우저 사본만 쓴다 */}
  }

  void _apply(Set<String> v, {bool push = true}) {
    state = v;
    try {
      html.window.localStorage[_kKey] = v.join(',');
    } catch (_) {/* 저장 못 해도 화면은 돈다 */}
    if (push) _push(v);
  }

  Future<void> _push(Set<String> v) async {
    try {
      final sb = ref.read(supabaseProvider);
      final uid = sb.auth.currentUser?.id;
      if (uid == null) return;
      await sb
          .from('profiles')
          .update({'hidden_menus': v.toList()}).eq('id', uid);
    } catch (_) {/* 0077 실행 전 — 브라우저에는 남았다 */}
  }

  void toggle(String path) => _apply(state.contains(path)
      ? ({...state}..remove(path))
      : {...state, path});
}

final hiddenMenusProvider =
    NotifierProvider<HiddenMenus, Set<String>>(HiddenMenus.new);
