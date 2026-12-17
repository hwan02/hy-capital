import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

/// 경매 찾기 조건 하나 — 이름 붙인 즐겨찾기.
class FinderPreset {
  final String name;
  final Map<String, dynamic> f;
  const FinderPreset(this.name, this.f);

  Map<String, dynamic> toJson() => {'name': name, 'f': f};
  static FinderPreset fromJson(Map<String, dynamic> m) =>
      FinderPreset('${m['name'] ?? ''}', Map<String, dynamic>.from(m['f'] as Map? ?? const {}));
}

/// 경매 찾기 즐겨찾기 + 최근 조건.
///
/// 폰(임장)과 PC에서 같이 보이게 앱 파일 저장소 knowledge/<사용자 id>/settings/auction_finder.json 에 둔다.
/// 표를 새로 만들면 SQL 을 돌려야 해서, 이미 있는 비공개 버킷(0021 정책, 내 폴더만 읽고 쓰기)을 쓴다.
class FinderPresets {
  final List<FinderPreset> saved;
  final List<Map<String, dynamic>> recent;
  const FinderPresets(this.saved, this.recent);

  static const empty = FinderPresets([], []);
  static const maxRecent = 6;
  static const _bucket = 'knowledge';

  /// 같은 조건인지 비교할 열쇠. 조건 맵은 늘 같은 순서로 만든다.
  static String key(Map<String, dynamic> f) => jsonEncode(f);

  static String? _path(SupabaseClient sb) {
    final uid = sb.auth.currentUser?.id;
    return uid == null ? null : '$uid/settings/auction_finder.json';
  }

  static Future<FinderPresets> load(SupabaseClient sb) async {
    final path = _path(sb);
    if (path == null) return empty;
    try {
      // 저장소 CDN 이 파일을 한 시간 캐시해서, 지운 즐겨찾기가 새로고침하면 되살아났다 — 매번 새 주소로 받는다.
      final bytes = await sb.storage
          .from(_bucket)
          .download(path, queryParams: {'t': '${DateTime.now().millisecondsSinceEpoch}'});
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      return FinderPresets(
        [for (final p in (m['saved'] as List? ?? const [])) FinderPreset.fromJson(Map<String, dynamic>.from(p as Map))],
        [for (final r in (m['recent'] as List? ?? const [])) Map<String, dynamic>.from(r as Map)],
      );
    } catch (_) {
      return empty; // 처음이면 파일이 없다
    }
  }

  Future<void> save(SupabaseClient sb) async {
    final path = _path(sb);
    if (path == null) return;
    final body = jsonEncode({'saved': [for (final p in saved) p.toJson()], 'recent': recent});
    await sb.storage.from(_bucket).uploadBinary(path, utf8.encode(body),
        fileOptions: const FileOptions(upsert: true, contentType: 'application/json', cacheControl: '0'));
  }

  /// [f]를 맨 앞에 넣는다(같은 조건은 앞으로 옮김).
  FinderPresets pushRecent(Map<String, dynamic> f) {
    final k = key(f);
    return FinderPresets(saved, [f, ...recent.where((r) => key(r) != k)].take(maxRecent).toList());
  }

  /// 같은 이름이 있으면 바꾼다.
  FinderPresets addSaved(FinderPreset p) =>
      FinderPresets([...saved.where((s) => s.name != p.name), p], recent);

  FinderPresets removeSaved(FinderPreset p) => FinderPresets(saved.where((s) => s != p).toList(), recent);
}
