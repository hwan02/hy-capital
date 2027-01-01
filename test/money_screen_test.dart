// 돈 관리 화면 — 탭·표·확인·폼 저장. 이름과 숫자는 모두 지어낸 것(공개 저장소).
//
// 저장은 메모리 안의 가짜 Supabase 까지 간다. 표마다 «있는 칸»을 알고 있어서
// 0107 을 돌리기 전에 새 칸을 보내면 진짜처럼 실패한다.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hy_capital/core/data/data_providers.dart';
import 'package:hy_capital/core/edit/builtin_crud.dart' show AddButton;
import 'package:hy_capital/core/supabase/supabase_providers.dart';
import 'package:hy_capital/features/money/money_look.dart';
import 'package:hy_capital/features/money/money_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Rec = Map<String, dynamic>;

class FakeDb {
  final bool migrated;
  FakeDb({this.migrated = true});

  final tables = <String, List<Rec>>{};
  final writes = <(String, String, Object?)>[]; // (메서드, 표, 본문)
  bool failWrites = false;
  int _n = 0;

  static const _old = {
    'budget_items': {'id', 'user_id', 'name', 'category', 'amount', 'pay_day',
      'sort_order', 'active', 'memo', 'start_month', 'months', 'total'},
    'salary_months': {'id', 'user_id', 'month', 'net', 'gross', 'paid_on', 'memo'},
    'budget_spends': {'id', 'user_id', 'item_id', 'month', 'spent', 'memo'},
    'assets': {'id', 'user_id', 'name', 'category', 'amount', 'memo',
      'sort_order', 'updated_at'},
    'salary_lock': {'user_id', 'pin_hash', 'salt'},
    'flow_entries': {'id', 'user_id', 'entry_date', 'direction', 'label',
      'amount', 'memo', 'paid', 'paid_at'},
  };
  static const _new = {
    'budget_items': {'pool', 'place', 'percent', 'parent_id'},
    'salary_months': {'pool'},
    'assets': {'due_on', 'pay_monthly', 'rate'},
  };

  Rec add(String table, Rec row) {
    final r = {'id': '$table${++_n}', 'user_id': 'u1', ...row};
    tables.putIfAbsent(table, () => []).add(r);
    return r;
  }

  Future<http.Response> handle(http.Request q) async {
    final table = q.url.pathSegments.last;
    http.Response reply(Object? v, [int code = 200]) => http.Response.bytes(
        v == null ? const [] : utf8.encode(jsonEncode(v)), code,
        headers: {'content-type': 'application/json; charset=utf-8'}, request: q);
    final cols = {...?_old[table], if (migrated) ...?_new[table]};
    final rows = tables.putIfAbsent(table, () => []);
    bool hit(Rec r) => q.url.queryParameters.entries.every((e) =>
        !e.value.startsWith('eq.') || '${r[e.key]}' == e.value.substring(3));

    if (q.method == 'GET') {
      if (q.url.queryParameters['select'] == 'pool' && !cols.contains('pool')) {
        return reply({'code': '42703', 'message': 'column $table.pool does not exist'}, 400);
      }
      return reply(rows.where(hit).toList());
    }
    final body = q.body.isEmpty ? null : jsonDecode(q.body);
    if (failWrites) return reply({'code': '500', 'message': '서버가 쉽니다'}, 500);
    writes.add((q.method, table, body));
    if (q.method == 'DELETE') {
      rows.removeWhere(hit);
      return reply(null, 204);
    }
    final sent = (body is List ? body.single : body) as Rec;
    for (final k in sent.keys) {
      if (!cols.contains(k)) {
        return reply({'code': 'PGRST204', 'message': "Could not find the '$k' column of '$table'"}, 400);
      }
    }
    if (q.method == 'PATCH') {
      for (final r in rows.where(hit)) {
        r.addAll(sent);
      }
      return reply(null, 204);
    }
    final on = q.url.queryParameters['on_conflict']?.split(',');
    final same = on == null
        ? null
        : rows.where((r) => on.every((c) => r[c] == sent[c])).firstOrNull;
    same == null ? add(table, sent) : same.addAll(sent);
    return reply(null, 201);
  }
}

String ymd(DateTime d) => d.toIso8601String().substring(0, 10);
final now = DateTime.now();
final m0 = DateTime(now.year, now.month);
DateTime month(int by) => DateTime(m0.year, m0.month + by);

/// 지어낸 시트 — 내 월급 319, 부부공동 200(그중 100은 내 월급에서), 사업 50.
FakeDb sample() {
  final db = FakeDb();
  var n = 0;
  Rec item(String pool, String group, String name, double man, [Rec more = const {}]) =>
      db.add('budget_items', {
        'pool': pool, 'category': group, 'name': name, 'amount': man * 10000,
        'sort_order': n += 10, 'active': true, 'start_month': ymd(month(-1)), ...more,
      });
  item('me', '부부공동', '공동 통장', 100);
  item('me', '수익', '지수펀드', 50, {'place': '가상증권'});
  item('me', '수익', '금펀드', 10);
  item('me', '비상금', '개인 비상금', 20, {'place': '파킹통장'});
  item('me', '생활비', '장보기', 80, {'pay_day': 25, 'memo': '큰 마트 · 주말'});
  final edu = item('me', '교육', '강의', 50);
  item('me', '고정비', '강의 할부', 4,
      {'parent_id': edu['id'], 'start_month': ymd(month(-2)), 'months': 12});
  item('me', '고정비', '폰 할부', 9, {'start_month': ymd(month(-5)), 'months': 24});
  item('me', '고정비', '끝난 할부', 3, {'start_month': ymd(month(-9)), 'months': 3});
  item('me', '수익', '쉬는 적금', 30, {'active': false});
  item('couple', '수익', '경매 자금', 120, {'place': '경매 통장'});
  item('couple', '비상금', '경조사비', 10);
  item('couple', '월세', '집세', 70);
  item('biz', '사업확장', '확장 자금', 0, {'percent': 70, 'place': '금고 통장'});
  item('biz', '세금', '세금 통장', 0, {'percent': 10});
  item('biz', '비상금', '사업 예비비', 0, {'percent': 20});
  for (final (p, man) in [('me', 319), ('couple', 200), ('biz', 50)]) {
    db.add('salary_months', {'pool': p, 'month': ymd(m0), 'net': man * 10000});
  }
  void asset(String name, String cat, double man, [Rec more = const {}]) => db.add('assets', {
        'name': name, 'category': cat, 'amount': man * 10000, 'sort_order': 0,
        'updated_at': now.toIso8601String(), ...more,
      });
  asset('가상 통장 (보증금·시설)', '현금·예금', 2000);
  asset('가상 대출', '부채', 1000,
      {'due_on': ymd(now.add(const Duration(days: 45))), 'pay_monthly': 200000, 'rate': 4.5});
  asset('기한 없는 빚', '부채', 300);
  db.add('flow_entries', {
    'entry_date': ymd(m0), 'direction': '나가는 돈', 'label': '가상 투자', 'amount': 700000, 'paid': false,
  });
  return db;
}

/// 0107 을 돌리기 전 — 월급 화면만 있던 때의 표.
FakeDb before0107() {
  final db = FakeDb(migrated: false);
  db.add('budget_items', {
    'category': '고정비', 'name': '옛 고정비', 'amount': 500000, 'sort_order': 10, 'active': true,
  });
  db.add('salary_months', {'month': ymd(m0), 'net': 3000000});
  return db;
}

Future<void> open(WidgetTester t, FakeDb db, {double width = 1280, String? tab}) async {
  await t.binding.setSurfaceSize(Size(width, 5200));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final sb = SupabaseClient('https://x.supabase.co', 'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(db.handle));
  await sb.auth.setInitialSession(jsonEncode({
    'access_token': 'a', 'token_type': 'bearer', 'refresh_token': 'r',
    'user': {
      'id': 'u1', 'aud': 'authenticated', 'created_at': '2027-01-01T00:00:00Z',
      'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{},
    },
  }));
  await t.pumpWidget(ProviderScope(
    overrides: [
      supabaseProvider.overrideWithValue(sb),
      moduleIncomeByMonthProvider.overrideWith((ref) async => {
            ymd(m0): {'에비': 330000.0, '배당': 0.0, '숏폼': 120000.0, '토지': 0.0},
          }),
      airbnbOutflowByMonthProvider.overrideWith((ref) async => <String, Map<String, double>>{}),
    ],
    child: MaterialApp(home: Scaffold(body: MoneyScreen(tab: tab))),
  ));
  await t.pumpAndSettle();
}

/// [name] 이 적힌 줄.
Finder rowOf(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
Finder inRow(String name, Finder what) => find.descendant(of: rowOf(name), matching: what);

Future<void> menu(WidgetTester t, String name, String pick) async {
  await t.tap(inRow(name, find.byIcon(Icons.more_horiz_rounded)));
  await t.pumpAndSettle();
  await t.tap(find.text(pick).last);
  await t.pumpAndSettle();
}

/// 표 위의 «항목»·«할부» 추가 버튼(표 머리글에도 같은 글자가 있다).
Future<void> tapAdd(WidgetTester t, String label) async {
  await t.tap(find.widgetWithText(AddButton, label));
  await t.pumpAndSettle();
}

/// 폼의 고르기 칸 — 지금 값을 눌러 펴고 다른 것을 고른다.
Future<void> choose(WidgetTester t, String from, String to) async {
  final box = find.descendant(of: find.byType(Form), matching: find.text(from)).last;
  await t.ensureVisible(box);
  await t.pumpAndSettle();
  await t.tap(box);
  await t.pumpAndSettle();
  await t.tap(find.text(to).last);
  await t.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextField, label);

Future<void> save(WidgetTester t) async {
  await t.tap(find.text('저장'));
  await t.pumpAndSettle();
}

/// 화면 글자에 가운뎃점을 쓰지 않는다(2026-12-17 «중간점? 그건 절대 쓰지마»).
void noDots() => expect(
    find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('·')), findsNothing);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final w in [1280.0, 820.0, 390.0, 340.0]) {
    testWidgets('탭 넷 — 넘치는 칸도 가운뎃점도 없다 · 폭 $w', (t) async {
      await open(t, sample(), width: w);
      for (final tab in ['종합', '내 월급', '부부공동', '사업']) {
        await t.tap(find.text(tab).first);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: tab);
        noDots(); // 저장된 이름·메모에 들어 있어도 화면엔 안 나온다
      }
      // 탭 넷은 폰에서도 한 줄(340 은 테스트 글꼴이 진짜보다 넓어 뺀다).
      if (w >= 390) {
        expect(t.getTopLeft(find.text('사업').first).dy,
            closeTo(t.getTopLeft(find.text('종합').first).dy, 1));
      }
    });
  }

  testWidgets('종합 — 합계, 주머니 셋, 어디로 가나, 할부와 빚의 기한', (t) async {
    await open(t, sample());
    expect(find.text('469만원'), findsWidgets); // 319 + 200 + 50 − 옮긴 100
    expect(find.text('부부공동으로'), findsOneWidget);
    expect(find.text('내 월급에서'), findsOneWidget);

    // 수익 = 내 월급 60 + 부부공동 120. 펴면 어느 주머니의 무엇인지.
    expect(inRow('수익', find.text('180만')), findsOneWidget);
    expect(inRow('수익', find.text('38.4%')), findsOneWidget);
    expect(find.text('경매 자금'), findsNothing);
    await t.tap(find.text('수익'));
    await t.pumpAndSettle();
    expect(inRow('경매 자금', find.text('경매 통장')), findsOneWidget);

    // 비상금 40 / 469 = 8.5% — 10%까지 6.9만 모자란다.
    expect(find.text('8.5%'), findsWidgets);
    expect(find.text('6.9만원 모자람'), findsOneWidget);

    // 할부 — 먼저 끝나는 것부터.
    expect(t.getTopLeft(find.text('강의 할부')).dy, lessThan(t.getTopLeft(find.text('폰 할부')).dy));
    expect(inRow('강의 할부', find.text('3/12회')), findsOneWidget);
    expect(inRow('강의 할부', find.text('${monthLabel(month(9))}까지')), findsOneWidget);
    expect(inRow('강의 할부', find.text('40만원')), findsOneWidget); // 이 달 포함 10회 × 4만
    expect(find.text('끝난 할부'), findsNothing);

    // 빚 — 기한, 한 달에 갚는 돈, 금리. 기한이 없으면 넣으라고.
    expect(find.text('D-45'), findsOneWidget);
    expect(find.text('금리 4.5%'), findsOneWidget);
    expect(find.text('기한 넣기'), findsOneWidget);
    expect(find.text('1,300만원'), findsNothing); // 억·만 줄임말로만
    expect(find.text('1300만원'), findsWidgets);
    expect(find.text('순자산'), findsOneWidget); // 대시보드에서 옮겨 온 자산 카드
    expect(find.text('700만원'), findsOneWidget);

    // 거래 내역은 접혀 있다가 펴진다.
    expect(find.text('미납 1건'), findsOneWidget);
    expect(find.text('가상 투자'), findsNothing);
    await t.tap(find.text('거래 내역'));
    await t.pumpAndSettle();
    expect(find.text('가상 투자'), findsWidgets);
    noDots();
    expect(t.takeException(), isNull);

    // 주머니 칸을 누르면 그 탭으로.
    await t.tap(find.text('내 월급에서'));
    await t.pumpAndSettle();
    expect(find.text('경매 통장'), findsOneWidget);
    expect(find.text('순자산'), findsNothing);
  });

  testWidgets('주머니 탭 — 시트처럼 묶음·비중·금액·어디로', (t) async {
    await open(t, sample(), tab: 'me');
    expect(find.text('319만원'), findsWidgets);
    expect(find.text('부부공동으로'), findsOneWidget);
    expect(inRow('지수펀드', find.text('83.3%')), findsOneWidget);
    expect(inRow('지수펀드', find.text('가상증권')), findsOneWidget);
    expect(inRow('장보기', find.text('매달 25일')), findsOneWidget);
    expect(find.text('확인 0/7'), findsOneWidget);
    // 강의 안에서 나가는 할부는 강의 바로 밑, 따로 나가는 할부는 맨 끝 묶음.
    final edu = t.getTopLeft(find.text('강의')).dy, inside = t.getTopLeft(find.text('강의 할부')).dy;
    expect(inside, greaterThan(edu));
    expect(t.getTopLeft(find.text('폰 할부')).dy, greaterThan(inside));
    expect(find.text('끝난 할부'), findsNWidgets(2)); // 제목과 이름
    expect(find.text('쉬는 적금'), findsOneWidget);

    await t.tap(find.text('사업').first);
    await t.pumpAndSettle();
    expect(inRow('확장 자금', find.text('35만')), findsOneWidget); // 50 × 70%
    expect(find.text('에비가 번 돈'), findsOneWidget);
    expect(find.text('33만원'), findsOneWidget);
  });

  testWidgets('확인 — 누르면 바로 바뀌고 저장된다, 다시 누르면 지운다', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await t.tap(inRow('장보기', find.byTooltip('확인')));
    await t.pump(); // 저장을 기다리지 않는다
    expect(find.text('확인 1/7'), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('확인 1/7'), findsOneWidget);
    final id = db.tables['budget_items']!.firstWhere((r) => r['name'] == '장보기')['id'];
    expect(db.writes.single.$3, {'user_id': 'u1', 'item_id': id, 'month': ymd(m0), 'spent': 800000});

    await t.tap(inRow('장보기', find.byTooltip('확인 취소')));
    await t.pumpAndSettle();
    expect(find.text('확인 0/7'), findsOneWidget);
    expect(db.tables['budget_spends'], isEmpty);

    // 빠르게 두 번 — 마지막에 누른 대로 남는다.
    await t.tap(inRow('강의', find.byTooltip('확인')));
    await t.pump();
    await t.tap(inRow('강의', find.byTooltip('확인 취소')));
    await t.pumpAndSettle();
    expect(db.tables['budget_spends'], isEmpty);
    expect(find.text('확인 0/7'), findsOneWidget);
  });

  testWidgets('확인 — 저장이 안 되면 되돌아가고 알려 준다', (t) async {
    final db = sample()..failWrites = true;
    await open(t, db, tab: 'me');
    await t.tap(inRow('장보기', find.byTooltip('확인')));
    await t.pumpAndSettle();
    expect(find.text('확인 0/7'), findsOneWidget);
    expect(find.textContaining('저장 실패'), findsOneWidget);
  });

  testWidgets('보낸 돈이 다르면 직접 적는다', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await menu(t, '장보기', '보낸 돈 적기');
    await t.enterText(find.byType(TextField).first, '750000');
    await save(t);
    expect(db.tables['budget_spends']!.single['spent'], 750000);
    expect(inRow('장보기', find.text('보낸 돈 75만원')), findsOneWidget);
    expect(find.text('확인 1/7'), findsOneWidget);
  });

  testWidgets('항목 추가·수정·쉬기·삭제', (t) async {
    final db = sample();
    await open(t, db, tab: 'couple');
    await tapAdd(t, '항목');
    noDots();
    await t.enterText(field('항목'), '여행 적금');
    await t.enterText(field('한 달 금액'), '60000');
    await t.enterText(field('어디로 (계좌)'), '여행 통장');
    await save(t);
    expect(db.writes.single.$2, 'budget_items');
    expect(db.writes.single.$3, {
      'user_id': 'u1', 'pool': 'couple', 'category': '생활비', 'name': '여행 적금',
      'amount': 60000, 'place': '여행 통장', 'start_month': ymd(m0), 'sort_order': 140,
    });
    expect(inRow('여행 적금', find.text('6만')), findsOneWidget);
    expect(find.text('더 나눈 돈'), findsOneWidget); // 200 넣고 206 나눴다

    // 고치면서 비운 칸은 지워진다.
    await t.tap(find.text('여행 적금'));
    await t.pumpAndSettle();
    await t.enterText(field('어디로 (계좌)'), '');
    await save(t);
    expect(db.tables['budget_items']!.last['place'], isNull);
    expect(find.text('여행 통장'), findsNothing);

    await menu(t, '여행 적금', '쉬기');
    expect(find.text('쉬는 항목'), findsOneWidget);
    expect(find.text('더 나눈 돈'), findsNothing);
    await t.tap(find.text('여행 적금'));
    await t.pumpAndSettle();
    await t.tap(find.text('다시 켜기'));
    await t.pumpAndSettle();
    expect(find.text('쉬는 항목'), findsNothing);

    await menu(t, '여행 적금', '삭제');
    await t.tap(find.text('삭제').last);
    await t.pumpAndSettle();
    expect(find.text('여행 적금'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('다른 주머니로 보내기 — 묶음에서 고르면 받는 쪽에 잡힌다', (t) async {
    final db = sample();
    await open(t, db, tab: 'biz');
    await tapAdd(t, '항목');
    await t.enterText(field('항목'), '생활비 보태기');
    await t.enterText(field('한 달 금액'), '100000');
    await choose(t, '생활비', '부부공동으로 보내기');
    await save(t);
    expect(db.tables['budget_items']!.last['category'], '부부공동');
    await t.tap(find.text('부부공동').first);
    await t.pumpAndSettle();
    expect(find.text('사업에서'), findsOneWidget);
    expect(find.text('그 밖에'), findsOneWidget); // 200 − 100 − 10
    expect(find.text('90만원'), findsOneWidget);
  });

  testWidgets('할부 추가 — 어느 항목에서 나가는지 고르면 그 밑에 붙고 합계는 그대로', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await tapAdd(t, '할부');
    noDots();
    await t.enterText(field('무엇'), '가상 노트북');
    await t.enterText(field('한 달에 내는 돈'), '100000');
    await t.enterText(field('몇 개월'), '6');
    await choose(t, '따로 나감', '장보기');
    await save(t);
    final row = db.tables['budget_items']!.last;
    final host = db.tables['budget_items']!.firstWhere((r) => r['name'] == '장보기');
    expect(row['parent_id'], host['id']);
    expect(row['start_month'], ymd(m0));
    expect(row['months'], 6);
    expect(row['pool'], 'me');
    expect(inRow('가상 노트북', find.text('1/6회')), findsOneWidget);
    expect(find.text('더 나눈 돈'), findsNothing);
  });

  testWidgets('들어온 돈 — 이 달 줄이 있으면 고치고, 없는 달엔 지난 값이 예상으로', (t) async {
    final db = sample();
    await open(t, db, tab: 'couple');
    await t.tap(find.byTooltip('다음 달'));
    await t.pumpAndSettle();
    expect(find.text('예상'), findsOneWidget);
    await t.tap(find.byTooltip('들어온 돈 적기'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '2100000');
    await save(t);
    expect(db.writes.single.$1, 'POST');
    expect(db.writes.single.$3, {
      'user_id': 'u1', 'pool': 'couple', 'month': ymd(month(1)), 'net': 2100000,
    });
    expect(find.text('예상'), findsNothing);
    expect(find.text('210만원'), findsWidgets);

    await t.tap(find.text('이번 달'));
    await t.pumpAndSettle();
    expect(find.text('200만원'), findsWidgets);
    await t.tap(find.byTooltip('들어온 돈 적기'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '2200000');
    await save(t);
    expect(db.writes.last.$1, 'PATCH');
    expect(db.tables['salary_months'], hasLength(4));
    expect(find.text('220만원'), findsWidgets);
  });

  testWidgets('지난달에 확인한 할부를 쉬게 하거나 첫 달을 미뤄도 그 달 종합은 멀쩡하다', (t) async {
    for (final (change, round) in [
      ({'active': false}, '5/24회'),
      ({'start_month': ymd(m0)}, null), // 그 달엔 아직 시작 전이 된다 — 회차가 없다
    ]) {
      final db = sample();
      final phone = db.tables['budget_items']!.firstWhere((r) => r['name'] == '폰 할부');
      db.add('budget_spends', {'item_id': phone['id'], 'month': ymd(month(-1)), 'spent': 90000});
      phone.addAll(change);
      await t.pumpWidget(const SizedBox());
      await open(t, db);
      await t.tap(find.byTooltip('지난달'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('폰 할부'), findsOneWidget);
      expect(find.textContaining('/24회'), round == null ? findsNothing : findsOneWidget);
      if (round != null) expect(find.text(round), findsOneWidget);
    }
  });

  testWidgets('금액 가리기 — 모든 탭에서 숫자가 사라진다', (t) async {
    await open(t, sample());
    await t.tap(find.byTooltip('금액 가리기'));
    await t.pumpAndSettle();
    final money = find.byWidgetPredicate(
        (w) => w is Text && RegExp(r'\d(만|억)').hasMatch(w.data ?? ''));
    for (final tab in ['종합', '내 월급', '부부공동', '사업']) {
      await t.tap(find.text(tab).first);
      await t.pumpAndSettle();
      expect(money, findsNothing, reason: tab);
      expect(find.textContaining(kMoneyMask), findsWidgets);
    }
  });

  testWidgets('잠금 — 비밀번호를 넣어야 열린다', (t) async {
    final db = sample();
    db.tables['salary_lock'] = [
      {'user_id': 'u1', 'salt': 's', 'pin_hash': sha256.convert(utf8.encode('s|1234')).toString()},
    ];
    await open(t, db);
    expect(find.text('잠긴 화면입니다'), findsOneWidget);
    expect(find.text('469만원'), findsNothing);
    await t.enterText(find.byType(TextField), '0000');
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    expect(find.textContaining('비밀번호가 다릅니다'), findsOneWidget);
    await t.enterText(find.byType(TextField), '1234');
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    expect(find.text('469만원'), findsWidgets);
  });

  testWidgets('SQL 을 돌리기 전 — 내 월급은 그대로 되고, 나머지는 안내가 나온다', (t) async {
    final db = before0107();
    await open(t, db);
    final notice = find.text('SQL을 한 번 실행해 주세요');
    expect(notice, findsOneWidget);
    expect(find.text('300만원'), findsWidgets);
    for (final tab in ['부부공동', '사업']) {
      await t.tap(find.text(tab).first);
      await t.pumpAndSettle();
      expect(notice, findsOneWidget);
      expect(find.text('나누기'), findsNothing);
    }
    await t.tap(find.text('내 월급').first);
    await t.pumpAndSettle();
    expect(notice, findsNothing);
    expect(find.text('어디로'), findsNothing); // 한 줄도 안 적었으면 빈 칸을 두지 않는다
    await tapAdd(t, '항목');
    expect(find.text('어디로 (계좌)'), findsNothing);
    await t.enterText(field('항목'), '통신비');
    await t.enterText(field('한 달 금액'), '50000');
    await save(t);
    expect(find.textContaining('저장 실패'), findsNothing);
    expect(find.text('통신비'), findsOneWidget);

    await t.tap(find.byTooltip('다음 달'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('들어온 돈 적기'));
    await t.pumpAndSettle();
    await save(t);
    expect(find.textContaining('저장 실패'), findsNothing);
    expect(db.tables['salary_months'], hasLength(2));
  });
}
