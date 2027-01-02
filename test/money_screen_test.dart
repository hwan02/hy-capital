// 돈 관리 화면 — 탭·표·확인·폼 저장. 이름과 숫자는 모두 지어낸 것(공개 저장소).
//
// 저장은 메모리 안의 가짜 Supabase 까지 간다. 표마다 «있는 칸»을 알고 있어서
// 없는 칸을 보내면 진짜처럼 실패한다.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hy_capital/core/edit/builtin_crud.dart' show AddButton;
import 'package:hy_capital/core/supabase/supabase_providers.dart';
import 'package:hy_capital/core/widgets/common.dart' show GlassCard;
import 'package:hy_capital/features/money/money_look.dart';
import 'package:hy_capital/features/money/money_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Rec = Map<String, dynamic>;

class FakeDb {
  final tables = <String, List<Rec>>{};
  final writes = <(String, String, Object?)>[]; // (메서드, 표, 본문)
  bool failWrites = false;

  /// 읽기가 실패하는 표.
  final broken = <String>{};
  int _n = 0;

  static const _cols = {
    'budget_items': {'id', 'user_id', 'pool', 'name', 'category', 'amount',
      'percent', 'place', 'parent_id', 'pay_day', 'sort_order', 'active', 'memo',
      'start_month', 'months', 'total'},
    'salary_months': {'id', 'user_id', 'pool', 'month', 'net', 'gross', 'paid_on', 'memo'},
    'budget_spends': {'id', 'user_id', 'item_id', 'month', 'spent', 'memo'},
    'assets': {'id', 'user_id', 'name', 'category', 'amount', 'memo',
      'sort_order', 'updated_at', 'due_on', 'pay_monthly', 'rate'},
    'salary_lock': {'user_id', 'pin_hash', 'salt'},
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
    final cols = _cols[table] ?? const <String>{};
    final rows = tables.putIfAbsent(table, () => []);
    bool hit(Rec r) => q.url.queryParameters.entries.every((e) {
          final at = e.value.indexOf('.');
          final v = '${r[e.key]}', want = e.value.substring(at + 1);
          return switch (at < 0 ? '' : e.value.substring(0, at)) {
            'eq' || 'is' => v == want,
            'gte' => v.compareTo(want) >= 0,
            _ => true,
          };
        });

    if (q.method == 'GET') {
      return broken.contains(table)
          ? reply({'code': '500', 'message': '서버가 쉽니다'}, 500)
          : reply(rows.where(hit).toList());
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

/// 지어낸 시트 — 내 월급 319, 부부공동 200(그중 100은 내 월급에서), 사업은 목표 50에
/// 번 돈 45(에비 33, 숏폼 12).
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
  final edu = item('me', '교육', '강의', 42);
  // 옛 판이 다른 항목에 묶어 둔 할부(parent_id) — 그래도 저 혼자 한 줄이어야 한다.
  item('me', '고정비', '강의 할부', 6,
      {'parent_id': edu['id'], 'start_month': ymd(month(-2)), 'months': 12});
  item('me', '고정비', '폰 할부', 11, {'start_month': ymd(month(-5)), 'months': 24});
  item('me', '고정비', '옛 할부', 3, {'start_month': ymd(month(-9)), 'months': 3});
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
  db.add('airbnb_monthly', {'month': ymd(m0), 'net_profit': 330000});
  db.add('monthly_entries', {'month': ymd(m0), 'category': 'shorts', 'amount': 120000});
  db.add('monthly_entries', {'month': ymd(m0), 'category': 'dividend', 'amount': 990000});
  void asset(String name, String cat, double man, [Rec more = const {}]) => db.add('assets', {
        'name': name, 'category': cat, 'amount': man * 10000, 'sort_order': 0,
        'updated_at': now.toIso8601String(), ...more,
      });
  asset('가상 통장 (보증금·시설)', '현금·예금', 2000);
  asset('가상 대출', '부채', 1000,
      {'due_on': ymd(now.add(const Duration(days: 45))), 'pay_monthly': 200000, 'rate': 4.5});
  asset('기한 없는 빚', '부채', 300);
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
    retry: (_, _) => null,
    overrides: [supabaseProvider.overrideWithValue(sb)],
    child: MaterialApp(home: Scaffold(body: MoneyScreen(tab: tab))),
  ));
  await t.pumpAndSettle();
}

/// [name] 이 적힌 줄.
Finder rowOf(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
Finder inRow(String name, Finder what) => find.descendant(of: rowOf(name), matching: what);

/// 제목이 [title] 인 카드 안에서.
Finder inCard(String title, Finder what) => find.descendant(
    of: find.ancestor(of: find.text(title), matching: find.byType(GlassCard)).first,
    matching: what);

/// 글자 단추 — [name] 줄의 «다시 켜기»·«삭제».
Future<void> press(WidgetTester t, String name, String label) async {
  await t.tap(inRow(name, find.text(label)));
  await t.pumpAndSettle();
}

Future<void> tip(WidgetTester t, String tooltip) async {
  await t.tap(find.byTooltip(tooltip));
  await t.pumpAndSettle();
}

Rec itemNamed(FakeDb db, String name) =>
    db.tables['budget_items']!.firstWhere((r) => r['name'] == name);

/// 확인 기록 — {(항목 이름, 달): 보낸 돈}.
Map<(String, String), num> spends(FakeDb db) => {
      for (final s in db.tables['budget_spends'] ?? const <Rec>[])
        (
          db.tables['budget_items']!.firstWhere((i) => i['id'] == s['item_id'])['name'] as String,
          s['month'] as String,
        ): s['spent'] as num,
    };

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
/// 사용자에게 DB 일을 시키는 글도 쓰지 않는다(2027-01-02 «이걸 왜 넣었어 니가 실행해»).
void noDots() => expect(
    find.byWidgetPredicate((w) =>
        w is Text && RegExp('·|SQL|Supabase').hasMatch(w.data ?? '')),
    findsNothing);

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
    expect(find.text('464만원'), findsWidgets); // 319 + 200 + 번 돈 45 − 옮긴 100
    expect(find.text('부부공동으로'), findsOneWidget);
    expect(find.text('내 월급에서'), findsNothing); // 2027-01-02 «이 말도 없애줘»
    // 사업은 번 돈이 크게, 목표는 그 밑에.
    final total = '${m0.month}월에 들어온 돈';
    for (final s in ['45만원', '목표', '50만원']) {
      expect(inCard(total, find.text(s)), findsOneWidget, reason: s);
    }

    // 고정비 = 월세 70 + 강의 42 + 할부 17, 변동비 = 생활비 80 + 세금 4.5.
    final kinds = [for (final k in ['고정비', '변동비', '저축과 투자']) t.getTopLeft(find.text(k)).dy];
    expect([...kinds]..sort(), kinds);
    for (final (sum, pct, n) in [('129만', '27.8%', '0/4'), ('84.5만', '18.2%', '0/2'), ('251만', '54%', '0/7')]) {
      expect(inCard('어디로 가나', find.text(sum)), findsOneWidget, reason: sum);
      expect(inCard('어디로 가나', find.text(pct)), findsOneWidget, reason: pct);
      expect(inCard('어디로 가나', find.text('확인 $n')), findsOneWidget, reason: n);
    }

    // 수익 = 내 월급 60 + 부부공동 120. 펴면 어느 주머니의 무엇인지.
    expect(inRow('수익', find.text('180만')), findsOneWidget);
    expect(inRow('수익', find.text('38.8%')), findsOneWidget);
    expect(find.text('경매 자금'), findsNothing);
    await t.tap(find.text('수익'));
    await t.pumpAndSettle();
    expect(inRow('경매 자금', find.text('경매 통장')), findsOneWidget);

    // 비상금 39 / 464 = 8.4% — 10%까지 7.4만 모자란다.
    expect(find.text('8.4%'), findsWidgets);
    expect(find.text('7.4만원 모자람'), findsOneWidget);

    // 할부 — 먼저 끝나는 것부터.
    expect(t.getTopLeft(find.text('강의 할부')).dy, lessThan(t.getTopLeft(find.text('폰 할부')).dy));
    expect(inRow('강의 할부', find.text('3/12회')), findsOneWidget);
    expect(inRow('강의 할부', find.text('${monthLabel(month(9))}까지')), findsOneWidget);
    expect(inRow('강의 할부', find.text('60만원')), findsOneWidget); // 이 달 포함 10회 × 6만
    expect(find.text('옛 할부'), findsNothing);

    // 빚 — 기한, 한 달에 갚는 돈, 금리. 기한이 없으면 넣으라고.
    expect(find.text('D-45'), findsOneWidget);
    expect(find.text('금리 4.5%'), findsOneWidget);
    expect(find.text('기한 넣기'), findsOneWidget);
    expect(find.text('1,300만원'), findsNothing); // 억·만 줄임말로만
    expect(find.text('1300만원'), findsWidgets);
    expect(find.text('순자산'), findsOneWidget); // 대시보드에서 옮겨 온 자산 카드
    expect(find.text('700만원'), findsOneWidget);

    // 자산과 순자산은 따로, 거래 내역은 없다.
    expect(find.text('자산'), findsNWidgets(2)); // 제목과 합계
    expect(find.text('2000만원'), findsWidgets);
    expect(find.text('거래 내역'), findsNothing);

    // 주머니 칸을 누르면 그 탭으로.
    await t.tap(find.text('부부공동으로'));
    await t.pumpAndSettle();
    expect(find.text('지수펀드'), findsOneWidget);
    expect(find.text('순자산'), findsNothing);
  });

  testWidgets('종합에서도 확인한다 — 묶음을 편 줄과 할부 카드', (t) async {
    final db = sample();
    await open(t, db);
    await t.tap(find.text('수익'));
    await t.pumpAndSettle();
    await t.tap(inRow('경매 자금', find.byTooltip('확인')));
    await t.pumpAndSettle();
    expect(find.text('확인 1/7'), findsOneWidget); // 저축과 투자
    expect(inCard('${m0.month}월에 들어온 돈', find.text('확인 1/3')), findsOneWidget); // 부부공동

    // 할부는 저마다 체크 — 누르면 이 달 것을 낸 만큼 남은 돈이 준다.
    await t.tap(inRow('강의 할부', find.byTooltip('확인')));
    await t.pumpAndSettle();
    expect(inRow('강의 할부', find.text('54만원')), findsOneWidget);
    expect(inRow('강의 할부', find.byTooltip('확인 취소')), findsOneWidget);
    expect(inRow('폰 할부', find.byTooltip('확인')), findsOneWidget);
    expect(find.text('확인 1/4'), findsOneWidget); // 고정비
    expect(spends(db), {('경매 자금', ymd(m0)): 1200000, ('강의 할부', ymd(m0)): 60000});
  });

  testWidgets('주머니 탭 — 고정비와 변동비로 나눈 시트, 할부는 저마다 한 줄', (t) async {
    await open(t, sample(), tab: 'me');
    expect(find.text('319만원'), findsWidgets);
    expect(inRow('지수펀드', find.text('83.3%')), findsOneWidget);
    expect(inRow('지수펀드', find.text('가상증권')), findsOneWidget);
    expect(inRow('장보기', find.text('매달 25일')), findsOneWidget);
    expect(find.text('확인 0/8'), findsOneWidget);

    // 고정비 59(강의 42, 할부 6 + 11) → 변동비 80 → 저축과 투자 80 → 부부공동으로 100.
    double y(String s) => t.getTopLeft(find.text(s).last).dy;
    final order = ['고정비', '강의', '강의 할부', '폰 할부', '변동비', '장보기', '저축과 투자', '지수펀드', '부부공동으로', '공동 통장']
        .map(y).toList();
    expect([...order]..sort(), order);
    expect(find.text('59만'), findsOneWidget);
    expect(find.text('0/3'), findsNWidgets(2)); // 고정비, 저축과 투자
    expect(find.text('0/1'), findsNWidgets(2)); // 변동비, 부부공동으로
    expect(inRow('옛 할부', find.text('다시 넣기')), findsOneWidget);
    expect(find.text('쉬는 적금'), findsOneWidget);
  });

  testWidgets('사업 — 들어온 돈은 에비 순이익, 적는 것은 목표 금액', (t) async {
    final db = sample();
    await open(t, db, tab: 'biz');
    expect(inCard('들어온 돈', find.text('45만원')), findsWidgets);
    expect(inCard('들어온 돈', find.text('에비 순이익')), findsOneWidget);
    expect(inCard('들어온 돈', find.text('33만원')), findsOneWidget);
    expect(inCard('들어온 돈', find.text('12만원')), findsOneWidget); // 숏폼
    expect(inCard('들어온 돈', find.text('50만원')), findsOneWidget); // 목표
    expect(inCard('들어온 돈', find.text('90%')), findsOneWidget);
    expect(find.byTooltip('들어온 돈 적기'), findsNothing);
    expect(inRow('확장 자금', find.text('31.5만')), findsOneWidget); // 번 돈 45 × 70%
    expect(inRow('확장 자금', find.text('목표')), findsOneWidget);
    expect(inRow('확장 자금', find.text('35만')), findsOneWidget); // 목표 50 × 70%

    await tip(t, '목표 금액 적기');
    noDots();
    await t.enterText(field('목표 금액'), '900000');
    await save(t);
    expect(db.writes.single.$1, 'PATCH');
    expect(db.writes.single.$2, 'salary_months');
    expect(inCard('들어온 돈', find.text('90만원')), findsOneWidget);
    expect(inCard('들어온 돈', find.text('50%')), findsOneWidget);
    expect(inRow('확장 자금', find.text('31.5만')), findsOneWidget); // 나누기는 번 돈대로
    expect(inRow('확장 자금', find.text('63만')), findsOneWidget); // 목표만 90 × 70%

    // 다음 달 — 목표는 이어지고, 번 돈은 아직 없다.
    await tip(t, '다음 달');
    expect(inCard('들어온 돈', find.text('90만원')), findsOneWidget);
    expect(inCard('들어온 돈', find.text('0원')), findsWidgets);
    expect(find.text('예상'), findsNothing);
  });

  testWidgets('에비 순이익을 못 불러와도 나머지는 보이고, 못 불러왔다고 알린다', (t) async {
    await open(t, sample()..broken.add('airbnb_monthly'), tab: 'biz');
    expect(find.text('에비 순이익을 불러오지 못했습니다'), findsOneWidget);
    expect(inCard('들어온 돈', find.text('50만원')), findsOneWidget);
    await t.tap(find.text('내 월급').first);
    await t.pumpAndSettle();
    expect(find.text('319만원'), findsWidgets);
  });

  testWidgets('확인 — 누르면 바로 바뀌고 저장된다, 다시 누르면 지운다', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await t.tap(inRow('장보기', find.byTooltip('확인')));
    await t.pump(); // 저장을 기다리지 않는다
    expect(find.text('확인 1/8'), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('확인 1/8'), findsOneWidget);
    expect(db.writes.single.$3, {
      'user_id': 'u1', 'item_id': itemNamed(db, '장보기')['id'], 'month': ymd(m0), 'spent': 800000, 'memo': null,
    });

    await t.tap(inRow('장보기', find.byTooltip('확인 취소')));
    await t.pumpAndSettle();
    expect(find.text('확인 0/8'), findsOneWidget);
    expect(db.tables['budget_spends'], isEmpty);

    // 빠르게 두 번 — 마지막에 누른 대로 남는다.
    await t.tap(inRow('강의', find.byTooltip('확인')));
    await t.pump();
    await t.tap(inRow('강의', find.byTooltip('확인 취소')));
    await t.pumpAndSettle();
    expect(db.tables['budget_spends'], isEmpty);
    expect(find.text('확인 0/8'), findsOneWidget);
  });

  testWidgets('확인 — 저장이 안 되면 되돌아가고 알려 준다', (t) async {
    final db = sample()..failWrites = true;
    await open(t, db, tab: 'me');
    await t.tap(inRow('장보기', find.byTooltip('확인')));
    await t.pumpAndSettle();
    expect(find.text('확인 0/8'), findsOneWidget);
    expect(find.textContaining('저장 실패'), findsOneWidget);
  });

  testWidgets('보낸 돈 — 확인만 누른 줄은 금액을 고치면 따라가고, 직접 적은 것은 그대로', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await menu(t, '장보기', '보낸 돈 적기');
    await t.enterText(find.byType(TextField).first, '750000');
    await save(t);
    expect(spends(db), {('장보기', ymd(m0)): 750000});
    expect(inRow('장보기', find.text('보낸 돈 75만원')), findsOneWidget);
    expect(find.text('확인 1/8'), findsOneWidget);

    // 지난달 것도 확인해 둔 줄 — 고쳐도 지난달 기록은 그대로다.
    db.add('budget_spends', {'item_id': itemNamed(db, '금펀드')['id'], 'month': ymd(month(-1)), 'spent': 100000});
    await t.tap(inRow('금펀드', find.byTooltip('확인')));
    await t.pumpAndSettle();
    for (final (name, won) in [('금펀드', '150000'), ('장보기', '850000')]) {
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      await t.enterText(field('한 달 금액'), won);
      await save(t);
    }
    expect(spends(db), {
      ('장보기', ymd(m0)): 750000,
      ('금펀드', ymd(m0)): 150000,
      ('금펀드', ymd(month(-1))): 100000,
    });
    expect(find.text('확인 2/8'), findsOneWidget);
    expect(inRow('금펀드', find.textContaining('보낸 돈')), findsNothing);
    expect(inRow('장보기', find.text('보낸 돈 75만원')), findsOneWidget);
  });

  testWidgets('확인한 뒤 정한 돈이 바뀐 줄 — 노란 체크를 누르면 지금 금액으로 맞는다', (t) async {
    final db = sample();
    db.add('budget_spends', {'item_id': itemNamed(db, '확장 자금')['id'], 'month': ymd(m0), 'spent': 200000});
    await open(t, db, tab: 'biz');
    expect(find.text('확인 0/3'), findsOneWidget);
    expect(inRow('확장 자금', find.text('보낸 돈 20만원')), findsOneWidget);
    await tip(t, '지금 금액으로 확인');
    expect(spends(db), {('확장 자금', ymd(m0)): 315000});
    expect(find.text('확인 1/3'), findsOneWidget);
    expect(find.textContaining('보낸 돈 '), findsNothing);
  });

  testWidgets('쉬기 — 이 달에 확인했어도 보낸 돈에서 빠진다, 지난달 기록은 남는다', (t) async {
    final db = sample();
    for (final by in [-1, 0]) {
      db.add('budget_spends', {'item_id': itemNamed(db, '장보기')['id'], 'month': ymd(month(by)), 'spent': 800000});
    }
    await open(t, db, tab: 'me');
    expect(inCard('들어온 돈', find.text('80만원')), findsOneWidget); // 보낸 돈
    await menu(t, '장보기', '쉬기');
    expect(inCard('들어온 돈', find.text('0원')), findsOneWidget);
    expect(find.text('확인 0/7'), findsOneWidget);
    expect(inRow('장보기', find.text('다시 켜기')), findsOneWidget);
    expect(spends(db), {('장보기', ymd(month(-1))): 800000});

    await press(t, '장보기', '다시 켜기');
    expect(find.text('확인 0/8'), findsOneWidget);
    expect(inRow('장보기', find.byTooltip('확인')), findsOneWidget);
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
    expect(itemNamed(db, '여행 적금')['place'], isNull);
    expect(find.text('여행 통장'), findsNothing);

    await menu(t, '여행 적금', '쉬기');
    expect(find.text('더 나눈 돈'), findsNothing);
    await press(t, '여행 적금', '다시 켜기');
    expect(find.text('더 나눈 돈'), findsOneWidget);

    await menu(t, '여행 적금', '삭제');
    await t.tap(find.text('삭제').last);
    await t.pumpAndSettle();
    expect(find.text('여행 적금'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('고정비와 변동비 사이로 옮기기 — 메뉴에서 바로, 폼에서는 묶음으로', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await menu(t, '장보기', '고정비로 옮기기');
    expect(itemNamed(db, '장보기')['category'], '고정비');
    expect(find.text('변동비'), findsNothing); // 남은 게 없다
    expect(find.text('139만'), findsOneWidget); // 고정비 59 + 80
    await t.tap(find.text('장보기'));
    await t.pumpAndSettle();
    await choose(t, '기타 (고정비)', '생활비 (변동비)');
    await save(t);
    expect(itemNamed(db, '장보기')['category'], '생활비');
    expect(find.text('59만'), findsOneWidget);

    // 할부는 늘 고정비, 보내는 돈은 갈래가 없다.
    for (final name in ['폰 할부', '공동 통장']) {
      await t.tap(inRow(name, find.byIcon(Icons.more_horiz_rounded)));
      await t.pumpAndSettle();
      expect(find.textContaining('옮기기'), findsNothing);
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
    }
  });

  testWidgets('끝난 할부 — 바로 추가하고, 다시 넣고, 지운다', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await tip(t, '끝난 할부 추가');
    noDots();
    await t.enterText(field('무엇'), '가상 냉장고');
    await t.enterText(field('한 달에 내는 돈'), '50000');
    await t.enterText(field('몇 개월'), '2');
    await save(t);
    // 첫 달을 안 골랐으면 창이 그대로 있다 — 적은 것이 날아가지 않게.
    expect(find.text('필수 항목입니다'), findsOneWidget);
    expect(field('무엇'), findsOneWidget);
    expect(db.writes, isEmpty);
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();

    await press(t, '옛 할부', '다시 넣기');
    await save(t);
    final again = db.tables['budget_items']!.last;
    expect((again['name'], again['start_month'], again['months']), ('옛 할부', ymd(m0), 3));
    expect(find.text('1/3회'), findsOneWidget);
    expect(find.text('확인 0/9'), findsOneWidget);
  });

  testWidgets('쉬는 항목 — 바로 추가하고, 지울 때 같이 지워지는 기록을 알려 준다', (t) async {
    final db = sample();
    final rest = itemNamed(db, '쉬는 적금');
    for (final by in [-1, -2]) {
      db.add('budget_spends', {'item_id': rest['id'], 'month': ymd(month(by)), 'spent': 300000});
    }
    await open(t, db, tab: 'me');
    await tip(t, '쉬는 항목 추가');
    noDots();
    await t.enterText(field('항목'), '헬스장');
    await t.enterText(field('한 달 금액'), '70000');
    await save(t);
    expect(itemNamed(db, '헬스장')['active'], false);
    expect(inRow('헬스장', find.text('7만원')), findsOneWidget);
    expect(find.text('확인 0/8'), findsOneWidget); // 합계엔 없다

    await press(t, '쉬는 적금', '삭제');
    expect(find.textContaining('확인한 기록 2달치도 같이 지워집니다'), findsOneWidget);
    await t.tap(find.text('삭제').last);
    await t.pumpAndSettle();
    expect(find.text('쉬는 적금'), findsNothing);
    expect(find.text('헬스장'), findsOneWidget);
  });

  testWidgets('삭제가 안 되면 알려 주고 그대로 둔다', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    db.failWrites = true;
    await press(t, '쉬는 적금', '삭제');
    await t.tap(find.text('삭제').last);
    await t.pumpAndSettle();
    expect(find.textContaining('삭제 실패'), findsOneWidget);
    expect(find.text('쉬는 적금'), findsOneWidget);
  });

  testWidgets('다른 주머니로 보내기 — 묶음에서 고르면 받는 쪽에 잡힌다', (t) async {
    final db = sample();
    await open(t, db, tab: 'biz');
    await tapAdd(t, '항목');
    await t.enterText(field('항목'), '생활비 보태기');
    await t.enterText(field('한 달 금액'), '100000');
    await choose(t, '생활비 (변동비)', '부부공동으로 보내기');
    await save(t);
    expect(db.tables['budget_items']!.last['category'], '부부공동');
    await t.tap(find.text('부부공동').first);
    await t.pumpAndSettle();
    expect(find.text('200만원'), findsWidgets); // 온 돈은 이미 들어온 돈 안에
    expect(find.textContaining('에서'), findsNothing);
    expect(find.text('그 밖에'), findsNothing);
  });

  testWidgets('할부 추가 — 저 혼자 한 줄로 붙고 고정비에 더해진다', (t) async {
    final db = sample();
    await open(t, db, tab: 'me');
    await tapAdd(t, '할부');
    noDots();
    await t.enterText(field('무엇'), '가상 노트북');
    await t.enterText(field('한 달에 내는 돈'), '100000');
    await t.enterText(field('몇 개월'), '6');
    await save(t);
    final row = db.tables['budget_items']!.last;
    expect((row['pool'], row['start_month'], row['months']), ('me', ymd(m0), 6));
    expect(row.containsKey('parent_id'), isFalse);
    expect(inRow('가상 노트북', find.text('1/6회')), findsOneWidget);
    expect(inRow('가상 노트북', find.byTooltip('확인')), findsOneWidget);
    expect(find.text('69만'), findsOneWidget); // 고정비 59 + 10
    expect(find.text('더 나눈 돈'), findsOneWidget);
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
      db.add('budget_spends', {'item_id': phone['id'], 'month': ymd(month(-1)), 'spent': 110000});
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
    noDots();
    expect(find.text('464만원'), findsNothing);
    await t.enterText(find.byType(TextField), '0000');
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    expect(find.textContaining('비밀번호가 다릅니다'), findsOneWidget);
    await t.enterText(find.byType(TextField), '1234');
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    expect(find.text('464만원'), findsWidgets);
  });
}
