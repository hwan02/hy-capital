import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/supabase_providers.dart';

/// 대출 문의에 답장을 준 상담사 한 명.
class Consultant {
  final String id, name, org, phone, status, limit, rate, note, replied, lastReply;
  final bool recommended;

  Consultant.fromMap(Map<String, dynamic> m)
      : id = '${m['id']}',
        name = m['name'] ?? '',
        org = m['org'] ?? '',
        phone = m['phone'] ?? '',
        status = m['status'] ?? '',
        limit = m['limit'] ?? '',
        rate = m['rate'] ?? '',
        note = m['note'] ?? '',
        // 처음 넣은 명단은 배열이고, 앱에서 고치면 한 줄 글이 된다.
        replied = m['replied'] is List
            ? (m['replied'] as List).join(', ')
            : m['replied'] ?? '',
        lastReply = m['last_reply'] ?? '',
        recommended = m['recommended'] == true;
}

/// 비공개 버킷의 내 폴더(0021 정책)에 있는 파일. 이름과 번호가 남의 개인정보라 공개 저장소에는 넣지 않는다.
class ConsultantFiles {
  final SupabaseClient _sb;
  ConsultantFiles(this._sb);

  static const main = 'loan_consultants.json';

  /// 마지막으로 저장하기 직전 판. 잘못됐을 때 되돌린다.
  static const previous = 'loan_consultants.prev.json';

  String _path(String file) {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) throw '로그인이 필요해요';
    return '$uid/settings/$file';
  }

  /// 파일이 없어도 던진다. 로그인이 풀렸을 때도 서버는 «없다»고 답해서 빈 명단으로 알면 안 된다.
  Future<String> read() async => utf8.decode(await _sb.storage
      .from('knowledge')
      .download(_path(main), queryParams: {'t': '${DateTime.now().microsecondsSinceEpoch}'}));

  Future<void> write(String file, String body) =>
      _sb.storage.from('knowledge').uploadBinary(_path(file), utf8.encode(body),
          fileOptions: const FileOptions(
              upsert: true, contentType: 'application/json', cacheControl: '0'));
}

/// 상담사 추가, 수정, 삭제.
///
/// 저장할 때마다 최신 파일을 새로 받아 그 한 사람만 바꾼다. 화면에 떠 있던 목록을 쓰면
/// 다른 기기에서 고친 내용이 사라진다. 최신 파일을 못 읽으면 아무것도 쓰지 않는다.
class ConsultantStore {
  final ConsultantFiles _files;
  ConsultantStore(this._files);

  static const _wait = Duration(seconds: 20);
  Future<void> _last = Future.value();

  static List<Map<String, dynamic>> _parse(String body) {
    final rows = [
      for (final m in jsonDecode(body) as List) Map<String, dynamic>.from(m as Map)
    ];
    if (rows.any((m) => m['id'] == null || m['phone'] is! String)) {
      throw const FormatException('id 나 번호가 없는 줄');
    }
    return rows;
  }

  static String digits(String v) => v.replaceAll(RegExp(r'[^0-9]'), '');

  Future<List<Consultant>> load() async =>
      [for (final m in _parse(await _files.read().timeout(_wait))) Consultant.fromMap(m)];

  /// [id]가 없으면 추가한다.
  Future<void> save(Map<String, dynamic> values, {String? id}) => _change((rows) {
        final d = digits('${values['phone'] ?? ''}');
        if (d.length < 8) throw '번호를 다시 확인해 주세요';
        for (final m in rows) {
          if ('${m['id']}' != id && digits(m['phone'] as String) == d) {
            final name = '${m['name'] ?? ''}';
            throw '이미 있는 번호예요 (${name.isEmpty ? '이름 없음' : name})';
          }
        }
        final v = {
          ...values,
          if (RegExp(r'^01\d{9}$').hasMatch(d))
            'phone': '${d.substring(0, 3)}-${d.substring(3, 7)}-${d.substring(7)}',
        };
        if (id == null) {
          final n = Random().nextInt(0x7fffffff).toRadixString(36);
          return [...rows, {...v, 'id': '${DateTime.now().millisecondsSinceEpoch}-$n'}];
        }
        final i = rows.indexWhere((m) => '${m['id']}' == id);
        if (i < 0) throw '다른 기기에서 지운 상담사예요';
        return [...rows]..[i] = {...rows[i], ...v, 'id': rows[i]['id']};
      });

  Future<void> delete(String id) =>
      _change((rows) => rows.where((m) => '${m['id']}' != id).toList());

  /// 한 번에 하나씩 한다. 앞의 저장이 끝나야 다음 것이 최신 파일을 받는다.
  Future<void> _change(
      List<Map<String, dynamic>> Function(List<Map<String, dynamic>>) edit) {
    final run = _last.then((_) => _apply(edit));
    _last = run.catchError((_) {});
    return run;
  }

  Future<void> _apply(
      List<Map<String, dynamic>> Function(List<Map<String, dynamic>>) edit) async {
    final String before;
    final List<Map<String, dynamic>> rows;
    try {
      before = await _files.read().timeout(_wait);
      rows = _parse(before);
    } catch (_) {
      throw '최신 명단을 읽지 못해서 저장하지 않았어요';
    }
    final after = edit(rows);
    try {
      await _files.write(ConsultantFiles.previous, before).timeout(_wait);
    } catch (_) {
      throw '되돌릴 판을 남기지 못해서 저장하지 않았어요';
    }
    try {
      await _files.write(ConsultantFiles.main, jsonEncode(after)).timeout(_wait);
    } catch (_) {
      throw '저장됐는지 확인하지 못했어요. 새로고침해서 봐 주세요';
    }
  }
}

final consultantStoreProvider = Provider<ConsultantStore>(
    (ref) => ConsultantStore(ConsultantFiles(ref.watch(supabaseProvider))));

final consultantsProvider = FutureProvider.autoDispose<List<Consultant>>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id)); // 로그인이 늦게 되면 다시 읽는다
  return ref.watch(consultantStoreProvider).load();
});
