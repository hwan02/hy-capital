import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hy_capital/core/data/data_providers.dart';
import 'package:hy_capital/core/data/fx_provider.dart';
import 'package:hy_capital/core/format/formatters.dart';
import 'package:hy_capital/core/supabase/supabase_providers.dart';
import 'package:hy_capital/features/dividend/dividend_screen.dart';
import 'package:hy_capital/models/models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<Map<String, dynamic>> patches;

  Future<void> pump(WidgetTester t, List<DividendHolding> holdings,
      {List<MonthlyEntry> entries = const []}) async {
    patches = [];
    final sb = SupabaseClient(
      'https://x.supabase.co',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        if (req.method == 'PATCH') {
          patches.add(jsonDecode(req.body) as Map<String, dynamic>);
        }
        return http.Response('[]', 200,
            headers: {'content-type': 'application/json'}, request: req);
      }),
    );
    await t.binding.setSurfaceSize(const Size(900, 4000));
    await t.pumpWidget(ProviderScope(
      overrides: [
        supabaseProvider.overrideWithValue(sb),
        usdKrwProvider.overrideWith((ref) async => 1400),
        monthlyEntriesProvider('dividend').overrideWith((ref) async => entries),
        dividendProvider.overrideWith((ref) async => holdings),
      ],
      child: const MaterialApp(home: Scaffold(body: DividendScreen())),
    ));
    await t.pumpAndSettle();
  }

  DividendHolding holding({DateTime? createdAt}) => DividendHolding(
      id: 'a', ticker: '가상배당A', market: '국장',
      purchasePrice: 10000, price: 10000, shares: 10, annualYield: 6,
      owner: '남편', account: 'ISA', createdAt: createdAt);

  // ISA 칸은 와이프 · 남편 순 — 첫 번째가 와이프.
  Finder wifeIsa() => find.text('ISA').first;

  Future<void> dragTo(WidgetTester t, Finder target) async {
    final g = await t.startGesture(t.getCenter(find.byIcon(Icons.drag_indicator_rounded)));
    await g.moveBy(const Offset(0, 20));
    await t.pump();
    await g.moveTo(t.getCenter(target));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
  }

  testWidgets('배당 종목을 끌어 와이프 ISA 칸에 놓고 «옮기기» — 그 칸으로 옮겨 저장한다', (t) async {
    await pump(t, [holding()]);

    // 사람 이름은 맨 위 합산 카드에도 있어서 마지막 것(칸 제목), 종목 이름은 원형 범례에도 있어서 마지막 것(종목 줄).
    final isa = wifeIsa();
    final row = find.text('가상배당A').last;
    final wifeTop = t.getTopLeft(find.text('와이프').last).dy;
    final husbandTop = t.getTopLeft(find.text('남편').last).dy;
    expect(t.getTopLeft(row).dy, greaterThan(husbandTop)); // 처음엔 남편 ISA
    expect(wifeTop, lessThan(husbandTop));
    expect(find.text('공용'), findsNothing); // 공용 칸은 없다

    await dragTo(t, isa);
    expect(find.text('옮길까요, 복사할까요?'), findsOneWidget);
    expect(find.text('가상배당A → 와이프 ISA'), findsOneWidget);
    await t.tap(find.text('옮기기'));
    await t.pumpAndSettle();

    expect(patches, [
      {'owner': '와이프', 'account': 'ISA'}
    ]);
    final y = t.getTopLeft(row).dy;
    expect(y, greaterThan(t.getTopLeft(isa).dy)); // ISA 칸 안
    expect(y, lessThan(husbandTop));
  });

  testWidgets('«복사» — 옮기지 않고 그 칸으로 채운 추가 폼을 연다', (t) async {
    await pump(t, [holding()]);
    await dragTo(t, wifeIsa());
    await t.tap(find.text('복사'));
    await t.pumpAndSettle();
    expect(patches, isEmpty);
    expect(find.text('배당 종목 추가'), findsOneWidget);
  });

  testWidgets('«취소» — 아무것도 안 한다', (t) async {
    await pump(t, [holding()]);
    final row = find.text('가상배당A').last;
    final y0 = t.getTopLeft(row).dy;
    await dragTo(t, wifeIsa());
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
    expect(patches, isEmpty);
    expect(find.text('배당 종목 추가'), findsNothing);
    expect(t.getTopLeft(row).dy, y0);
  });

  testWidgets('배당 월별 추적 — 처음엔 지난 3달·이번 달·다음 3달, ‹ › 로 한 칸씩', (t) async {
    final now = DateTime.now();
    DateTime mo(int i) => DateTime(now.year, now.month + i);
    await pump(t, [holding(createdAt: mo(-10))]);

    expect(find.text(Dates.ym(mo(-3))), findsOneWidget);
    expect(find.text(Dates.ym(mo(-4))), findsNothing);
    expect(find.text(Dates.ym(mo(0))), findsOneWidget);
    expect(find.text('${Dates.ym(mo(3))} 예상'), findsOneWidget);
    expect(find.text('${Dates.ym(mo(4))} 예상'), findsNothing);

    await t.tap(find.byIcon(Icons.chevron_left_rounded));
    await t.pump();
    expect(find.text(Dates.ym(mo(-4))), findsOneWidget);
    expect(find.text('${Dates.ym(mo(3))} 예상'), findsNothing);

    await t.tap(find.byIcon(Icons.chevron_right_rounded));
    await t.pump();
    await t.tap(find.byIcon(Icons.chevron_right_rounded));
    await t.pump();
    expect(find.text(Dates.ym(mo(-3))), findsNothing);
    expect(find.text('${Dates.ym(mo(4))} 예상'), findsOneWidget);
  });

  testWidgets('배당 월별 추적 — 지난 3칸엔 다시 넣기 전 기록도(빈 달은 건너뜀)', (t) async {
    final now = DateTime.now();
    DateTime mo(int i) => DateTime(now.year, now.month + i);
    MonthlyEntry old(int i, String id) => MonthlyEntry(
        id: id, category: 'dividend', refId: 'gone', month: mo(i), amount: 1, krw: 300000);
    await pump(t, [holding(createdAt: mo(-1))],
        entries: [old(-10, 'w'), old(-9, 'x'), old(-8, 'y')]);

    // 지난 3칸 = 9달 전 · 8달 전 · 지난달(그 사이 빈 달은 건너뜀)
    expect(find.text(Dates.ym(mo(-10))), findsNothing);
    expect(find.text(Dates.ym(mo(-9))), findsOneWidget);
    expect(find.text(Dates.ym(mo(-8))), findsOneWidget);
    expect(find.text(Dates.ym(mo(-2))), findsNothing);
    expect(find.text(Dates.ym(mo(-1))), findsOneWidget);

    await t.tap(find.byIcon(Icons.chevron_left_rounded));
    await t.pump();
    expect(find.text(Dates.ym(mo(-10))), findsOneWidget);
    final left = t.widget<IconButton>(find.ancestor(
        of: find.byIcon(Icons.chevron_left_rounded), matching: find.byType(IconButton)));
    expect(left.onPressed, isNull); // 맨 앞
  });

  testWidgets('포트폴리오 구성 — 같은 종목은 계좌가 달라도 한 칸', (t) async {
    DividendHolding h(String id, String owner, String account, double shares) => DividendHolding(
        id: id, ticker: '가상배당A', market: '국장', symbol: '000001',
        purchasePrice: 10000, price: 10000, shares: shares, annualYield: 6,
        owner: owner, account: account);
    await pump(t, [h('a', '와이프', 'ISA', 10), h('b', '남편', '연금', 30)]);
    // 원형 범례 한 줄 + 사람 칸 «몇 주» 칩 두 개 + 종목 줄 두 개
    expect(find.text('가상배당A'), findsNWidgets(5));
    expect(find.text('100%'), findsOneWidget); // 범례 비율 — 한 칸이라 100%
    expect(find.text('40주'), findsOneWidget); // 범례엔 합친 주식 수
  });

  testWidgets('폰 폭(360)에서도 넘치지 않고, 화면 글에 중간점(·)이 없다', (t) async {
    await pump(t, [
      DividendHolding(
          id: 'a', ticker: 'TIME Korea플러스배당액티브(코플배)', market: '국장', symbol: '441800',
          purchasePrice: 20000, price: 21850, shares: 223, annualYield: 5.9,
          owner: '남편', account: '연금'),
      DividendHolding(
          id: 'b', ticker: 'AGNC Investment', market: '미장', symbol: 'AGNC',
          purchasePrice: 9, price: 7.63, shares: 56, annualYield: 18.9, owner: '남편', account: '일반'),
    ]);
    await t.binding.setSurfaceSize(const Size(360, 5000));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('코플배'), findsOneWidget); // 남편 칸 칩 — 괄호 속 별칭
    expect(find.text('AGNC'), findsOneWidget); // 미장은 티커
    // 칩은 칸 오른쪽 끝에 붙는다 — 오른쪽 «추가» 버튼과 거의 같은 x
    final chipRight = t.getTopRight(find.ancestor(of: find.text('AGNC'), matching: find.byType(Container)).first).dx;
    final addRight = t.getTopRight(find.text('추가').last).dx;
    expect((chipRight - addRight).abs(), lessThan(40));
    final dots = find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('·'));
    expect(dots, findsNothing);
  });

  group('저장할 때 티커로 현재가·배당률을 채운다', () {
    SupabaseClient client(http.Response Function(http.Request) f) => SupabaseClient(
          'https://x.supabase.co', 'anon',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async => f(req)),
        );

    http.Response quote(http.Request req) => http.Response(
        jsonEncode({'441800': {'name': 'TIME Korea플러스배당액티브', 'price': 10000, 'dividend': 50}}),
        200,
        headers: {'content-type': 'application/json'},
        request: req);

    test('받으면 market_value·annual_yield 를 넣는다', () async {
      final v = await withDividendQuote(client(quote), {'symbol': ' 441800 ', 'shares': 3});
      expect(v['market_value'], 10000);
      expect(v['annual_yield'], closeTo(6.0, 1e-9)); // 50 × 12 / 10000
      expect(v['shares'], 3);
    });

    test('종목 이름을 비우면 찾은 이름, 적었으면 그대로', () async {
      expect((await withDividendQuote(client(quote), {'symbol': '441800'}))['ticker'],
          'TIME Korea플러스배당액티브');
      expect((await withDividendQuote(client(quote), {'symbol': '441800', 'ticker': '코플배'}))['ticker'],
          '코플배');
    });

    test('못 받으면 그대로 — 수정이면 있던 값이 남고, 빈 이름은 티커로', () async {
      final sb = client((req) => http.Response('oops', 500, request: req));
      final v = await withDividendQuote(sb, {'symbol': 'AGNC'});
      expect(v.containsKey('market_value'), isFalse);
      expect(v['ticker'], 'AGNC');
    });
  });

  testWidgets('공용 칸은 없다 — 공용으로 남은 종목이 있으면 그 칸만 따로 붙는다', (t) async {
    await pump(t, [
      DividendHolding(
          id: 'z', ticker: '가상배당Z', market: '국장', symbol: '000009',
          purchasePrice: 1, price: 1, shares: 1, annualYield: 1, owner: '공용', account: 'ISA'),
    ]);
    expect(find.text('공용'), findsWidgets);
  });
}
