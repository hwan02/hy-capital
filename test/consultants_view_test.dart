import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/supabase/supabase_providers.dart';
import 'package:hy_capital/features/auction/consultants_store.dart';
import 'package:hy_capital/features/auction/consultants_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}

// 모두 지어낸 사람이다. 번호도 쓰이지 않는 000 국번이다.
Map<String, dynamic> _p(int n, String name, String status,
        {bool pick = false, String limit = '', String note = ''}) =>
    {
      'id': 'id$n',
      'name': name,
      'phone': '000-0000-000$n',
      'status': status,
      'recommended': pick,
      'limit': limit,
      'note': note,
      'last_reply': '2026-01-02',
    };

/// 서버의 비공개 폴더. 두 기기가 같은 것을 본다.
class FakeFiles implements ConsultantFiles {
  final files = <String, String>{};
  int writes = 0;
  bool readFails = false;
  Completer<void>? hold; // 있으면 쓰기가 이걸 기다린다
  FakeFiles(List<Map<String, dynamic>> rows) {
    files[ConsultantFiles.main] = jsonEncode(rows);
  }
  List<Map> get rows => (jsonDecode(files[ConsultantFiles.main]!) as List).cast<Map>();
  @override
  Future<String> read() async =>
      readFails ? throw Exception('오프라인') : files[ConsultantFiles.main]!;
  @override
  Future<void> write(String file, String body) async {
    await hold?.future;
    writes++;
    files[file] = body;
  }
}

Future<FakeFiles> _pump(WidgetTester t, List<Map<String, dynamic>> rows) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = const Size(360, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final files = FakeFiles(rows);
  final sb = SupabaseClient('https://db.test', 'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false));
  await t.pumpWidget(ProviderScope(
    overrides: [
      supabaseProvider.overrideWithValue(sb),
      consultantStoreProvider.overrideWithValue(ConsultantStore(files)),
    ],
    child: MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: Column(children: [
      Consumer(
          builder: (c, ref, _) => TextButton(
              onPressed: () => editConsultant(c, ref), child: const Text('더하기'))),
      const ConsultantsView(),
    ])))),
  ));
  await t.pumpAndSettle();
  return files;
}

Finder _field(String label) => find.ancestor(
    of: find.text(label), matching: find.byType(TextFormField));

Future<void> _save(WidgetTester t) async {
  await t.tap(find.text('저장'));
  await t.pumpAndSettle();
}

void main() {
  final rows = [
    _p(1, '가짜어려움', '어려움'),
    _p(2, '가짜통화', '통화 필요'),
    _p(3, '가짜조건', '조건부'),
    _p(4, '가짜가능', '가능', limit: '농협·수협 70%까지 되는데 감정가와 낙찰가 가운데 적은 금액으로 본다'),
    _p(5, '가짜추천', '조건부', pick: true),
  ];

  testWidgets('추천이 맨 위, 다음은 상태 순서', (t) async {
    await _pump(t, rows);
    final y = [
      for (final n in ['가짜추천', '가짜가능', '가짜조건', '가짜통화', '가짜어려움'])
        t.getTopLeft(find.text(n)).dy
    ];
    expect(y, [...y]..sort());
    expect(y.toSet().length, 5);
  });

  testWidgets('상태로 고르고, 빈 칸은 줄이 없고, 중간점이 없다', (t) async {
    await _pump(t, rows);
    expect(find.text('한도'), findsOneWidget);
    expect(find.text('금리'), findsNothing);
    expect(find.text('메모'), findsNothing);
    expect(
        find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('·')),
        findsNothing);
    await t.tap(find.text('조건부 2'));
    await t.pumpAndSettle();
    expect(find.text('가짜추천'), findsOneWidget);
    expect(find.text('가짜조건'), findsOneWidget);
    expect(find.text('가짜가능'), findsNothing);
  });

  testWidgets('번호는 전화, 문자 버튼은 문자 앱', (t) async {
    final l = _Launcher();
    UrlLauncherPlatform.instance = l;
    await _pump(t, [rows.first]);
    await t.tap(find.text('000-0000-0001'));
    await t.tap(find.byTooltip('문자'));
    expect(l.urls, ['tel:00000000001', 'sms:00000000001']);
  });

  Future<void> menu(WidgetTester t, String item) async {
    await t.tap(find.byType(PopupMenuButton<String>).first);
    await t.pumpAndSettle();
    await t.tap(find.text(item));
    await t.pumpAndSettle();
  }

  testWidgets('이름 없이 추가한다. 번호가 비면 저장하지 않는다', (t) async {
    final f = await _pump(t, rows);
    await t.tap(find.text('더하기'));
    await t.pumpAndSettle();
    await _save(t);
    expect(find.text('필수 항목입니다'), findsOneWidget);
    await t.enterText(_field('번호'), '000 0000 0009');
    await _save(t);
    expect(f.rows.length, 6);
    final b = f.rows.last;
    expect((b['phone'], b['name'], b['status'], b['recommended']),
        ('000 0000 0009', '', '가능', false));
    expect(find.text('이름 없음'), findsOneWidget);
    expect(find.text('전체 6'), findsOneWidget);
  });

  testWidgets('이미 있는 번호는 저장하지 않고 누구인지 알린다', (t) async {
    final f = await _pump(t, rows);
    await t.tap(find.text('더하기'));
    await t.pumpAndSettle();
    await t.enterText(_field('번호'), '00000000003');
    await _save(t);
    expect(find.textContaining('이미 있는 번호예요 (가짜조건)'), findsOneWidget);
    expect(f.writes, 0);
  });

  testWidgets('수정: 자기 번호는 그대로 되고, 비운 칸은 비고, 직전 판이 남는다', (t) async {
    final f = await _pump(t, [_p(1, '가짜', '가능', note: '지울 메모', limit: '농협·수협')]);
    final before = f.files[ConsultantFiles.main];
    await menu(t, '수정');
    await t.enterText(find.widgetWithText(TextFormField, '지울 메모'), '');
    await _save(t);
    final b = f.rows.single;
    expect((b['id'], b['note'], b['limit'], b['last_reply']),
        ('id1', '', '농협·수협', '2026-01-02'));
    expect(f.files[ConsultantFiles.previous], before);
    expect(find.text('메모'), findsNothing);
  });

  testWidgets('삭제는 한 번 묻고, 취소하면 지우지 않는다', (t) async {
    final f = await _pump(t, [rows.first, rows[1]]);
    await menu(t, '삭제');
    expect(find.text('삭제할까요?'), findsOneWidget);
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
    expect(f.writes, 0);
    await menu(t, '삭제');
    await t.tap(find.text('삭제'));
    await t.pumpAndSettle();
    expect(f.rows.single['name'], '가짜어려움'); // 통화 필요가 위에 있었다
  });

  testWidgets('최신 명단을 못 받으면 저장도 삭제도 하지 않고 알린다', (t) async {
    final f = await _pump(t, [rows.first]);
    final before = {...f.files};
    f.readFails = true;
    await menu(t, '수정');
    await t.enterText(_field('이름'), '바뀐 이름');
    await _save(t);
    expect(find.textContaining('최신 명단을 읽지 못해서 저장하지 않았어요'), findsOneWidget);
    expect(f.files, before);
    await expectLater(ConsultantStore(f).delete('id1'), throwsA(isA<String>()));
    expect(f.files, before);
  });

  testWidgets('저장하는 동안에는 다시 누를 수 없다', (t) async {
    final f = await _pump(t, [rows.first]);
    f.hold = Completer();
    await menu(t, '수정');
    await t.tap(find.text('저장'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('저장'), findsNothing);
    await t.tap(find.text('더하기'), warnIfMissed: false);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('상담사 추가'), findsNothing);
    f.hold!.complete();
    await t.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(f.writes, 2); // 직전 판과 새 판
  });

  test('두 기기가 다른 사람을 고치고 지우고 더해도 모두 남는다', () async {
    final f = FakeFiles(rows);
    final a = ConsultantStore(f), b = ConsultantStore(f);
    await a.load();
    await b.load(); // 둘 다 옛 목록을 띄워 둔 상태
    await a.save({'phone': '000-0000-0001', 'note': 'A가 고침'}, id: 'id1');
    await b.save({'phone': '000-0000-0002', 'note': 'B가 고침'}, id: 'id2');
    await a.delete('id3');
    await b.save({'phone': '000-0000-0008', 'name': '새 가짜'});
    final by = {for (final m in f.rows) m['phone']: m};
    expect(by.length, 5);
    expect(by['000-0000-0001']!['note'], 'A가 고침');
    expect(by['000-0000-0001']!['name'], '가짜어려움');
    expect(by['000-0000-0002']!['note'], 'B가 고침');
    expect(by.containsKey('000-0000-0003'), isFalse);
    expect(by.containsKey('000-0000-0008'), isTrue);
    // 지운 사람을 옛 화면에서 고쳐도 되살아나지 않는다
    await expectLater(b.save({'phone': '000-0000-0003'}, id: 'id3'), throwsA(isA<String>()));
    expect(f.rows.length, 5);
  });

  test('깨진 파일은 덮어쓰지 않는다', () async {
    for (final bad in ['', '{}', '<html>', '[{"name":"x"}]']) {
      final f = FakeFiles([])..files[ConsultantFiles.main] = bad;
      await expectLater(
          ConsultantStore(f).save({'phone': '000-0000-0001'}), throwsA(isA<String>()));
      expect(f.files, {ConsultantFiles.main: bad});
    }
  });
}
