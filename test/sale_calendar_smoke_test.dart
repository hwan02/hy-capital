import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/data/data_providers.dart';
import 'package:hy_capital/features/auction/sale_calendar_view.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  SaleItem it(String id, DateTime d, {String? tag, String caseNo = '2025타경102886'}) => SaleItem(
    id: id,
    zone: '신림5',
    caseNo: caseNo,
    source: '경매',
    kind: '다세대',
    appraisal: 348000000,
    minPrice: 348000000,
    fails: 1,
    saleDate: d,
    address: '서울 관악구',
    tag: tag,
  );

  Future<void> pump(WidgetTester t, List<SaleItem> items, double width,
      {ScrollController? scroll}) async {
    await t.binding.setSurfaceSize(Size(width, 1200));
    await t.pumpWidget(
      ProviderScope(
        overrides: [saleItemsProvider.overrideWith((ref) async => items)],
        child: MaterialApp(
          home: Scaffold(
            body: CustomScrollView(controller: scroll, slivers: const [SaleCalendarView()]),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('빈 달 · 넓은 화면', (t) async {
    await pump(t, [], 1200);
    expect(find.textContaining('물건이 없어요'), findsOneWidget);
  });

  // 들어오면 «보는 중»(관심·임장·입찰예정)만 — 「전체」를 눌러야 나머지가 보인다.
  Future<void> showAll(WidgetTester t) async {
    await t.tap(find.textContaining('전체 '));
    await t.pumpAndSettle();
  }

  testWidgets('들어오면 보는 중만 · 전체/미표시로 바꿔 본다', (t) async {
    final now = DateTime.now();
    final d = DateTime(now.year, now.month, 3);
    await pump(t, [
      it('a', d, tag: '관심'),
      it('b', d, tag: '임장'),
      it('c', d, tag: '입찰예정'),
      it('d', d, tag: '패스'),
      it('e', d),
    ], 1200);
    final cases = find.textContaining('2025타경102886', findRichText: true);
    expect(find.text('보는 중 3'), findsOneWidget);
    expect(cases, findsNWidgets(3));
    await showAll(t);
    expect(cases, findsNWidgets(5));
    await t.tap(find.text('미표시 1'));
    await t.pumpAndSettle();
    expect(cases, findsOneWidget);
  });

  testWidgets('보는 중이 없는 달 — 전체에서 표시하라고 알려 준다', (t) async {
    final now = DateTime.now();
    await pump(t, [it('a', DateTime(now.year, now.month, 3))], 1200);
    expect(find.textContaining('보는 중인 물건이 없어요'), findsOneWidget);
  });

  testWidgets('물건 있는 달 · 격자', (t) async {
    final now = DateTime.now();
    await pump(t, [
      it('a', DateTime(now.year, now.month, 3), tag: '관심'),
      it('b', DateTime(now.year, now.month, 3)),
    ], 1200);
    await showAll(t);
    expect(
      find.textContaining('2025타경102886', findRichText: true),
      findsNWidgets(2),
    );
    expect(find.text('관심'), findsWidgets);
  });

  testWidgets('좁은 화면 · 목록', (t) async {
    final now = DateTime.now();
    await pump(t, [it('a', DateTime(now.year, now.month, 3))], 400);
    await showAll(t);
    expect(
      find.textContaining('2025타경102886', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('칸을 누르면 상세·태그 창이 뜬다', (t) async {
    final now = DateTime.now();
    await pump(t, [it('a', DateTime(now.year, now.month, 3))], 1200);
    await showAll(t);
    await t.tap(find.textContaining('2025타경102886', findRichText: true).first);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    for (final tag in ['관심', '임장', '입찰예정', '패스']) {
      expect(find.descendant(of: dialog, matching: find.text(tag)), findsOneWidget);
    }
    expect(find.text('삭제'), findsOneWidget);
    expect(find.text('사건번호 복사'), findsOneWidget);
    expect(find.text('웹으로 열기'), findsOneWidget);
    expect(find.textContaining('오답노트 쓰기'), findsOneWidget);
    expect(find.text('저장'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('행크옥션 검색 주소 — 경매는 연도·번호로, 공매는 관리번호 그대로', () {
    expect(
      hankSearchUrl('2025타경9749'),
      'https://www.hauction.co.kr/search/auction?unique_year=2025&unique_number=9749&status=%EC%A0%84%EC%B2%B4%EB%B3%B4%EA%B8%B0',
    );
    expect(
      hankSearchUrl('2026-10740-004', source: '공매'),
      'https://www.hauction.co.kr/search/public-auction?unique_id=2026-10740-004&status=%EC%A0%84%EC%B2%B4%EB%B3%B4%EA%B8%B0',
    );
    // 적어 둔 링크가 있으면 그걸 쓴다.
    final it = SaleItem(
      id: 'x',
      zone: 'z',
      caseNo: '2025타경1',
      source: '경매',
      appraisal: 0,
      minPrice: 0,
      fails: 0,
      saleDate: DateTime(2026, 11, 3),
      url: 'https://www.hauction.co.kr/search/auction/1420766',
    );
    expect(hankUrlOf(it), 'https://www.hauction.co.kr/search/auction/1420766');
  });

  test('공매는 3일 입찰 — 월·화·수가 한 막대, 기간은 한 줄', () {
    final g = SaleItem(
      id: 'g',
      zone: '(가)독산4',
      caseNo: '2026-02835-001',
      source: '공매',
      appraisal: 217000000,
      minPrice: 173600000,
      fails: 0,
      saleDate: DateTime(2026, 12, 23),
    );
    expect(saleDaysOf(g), [DateTime(2026, 12, 21), DateTime(2026, 12, 22), DateTime(2026, 12, 23)]);
    expect(gongmaePeriodNote(g), '입찰 12/21 14시 ~ 12/23 17시');
    expect(saleDaysOf(it('a', DateTime(2026, 12, 23))), [DateTime(2026, 12, 23)]); // 경매는 하루
  });

  testWidgets('공매는 달력에 한 번만 — 넓은 화면 막대 · 좁은 화면 목록', (t) async {
    final now = DateTime.now();
    // 이 달 안에서 월요일까지 들어가는 수요일
    var wed = DateTime(now.year, now.month, 3);
    while (wed.weekday != DateTime.wednesday) {
      wed = wed.add(const Duration(days: 1));
    }
    final g = SaleItem(
      id: 'g',
      zone: '(가)독산4',
      caseNo: '2026-02835-001',
      source: '공매',
      appraisal: 217000000,
      minPrice: 173600000,
      fails: 2,
      saleDate: wed,
      tag: '입찰예정',
    );
    for (final width in [1200.0, 400.0]) {
      await pump(t, [g, it('a', wed, tag: '관심')], width);
      expect(find.textContaining('2026-02835-001', findRichText: true), findsOneWidget);
      expect(find.text(gongmaePeriodNote(g)!), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });

  // 밑으로 내리면 다음 달이 이어지고, 달마다 머리줄의 좌우로 달을 넘긴다(2026-12-18 사용자).
  String head(DateTime m) => '${m.year}년 ${m.month}월';

  testWidgets('밑으로 내리면 다음 달이 이어진다 — 넓은 화면·좁은 화면', (t) async {
    final now = DateTime.now();
    final m0 = DateTime(now.year, now.month);
    final m1 = DateTime(now.year, now.month + 1);
    for (final width in [1200.0, 400.0]) {
      await pump(t, [
        it('a', DateTime(m0.year, m0.month, 3), tag: '관심', caseNo: '2026타경1'),
        it('b', DateTime(m1.year, m1.month, 5), tag: '관심', caseNo: '2026타경2'),
      ], width);
      expect(find.text(head(m0)), findsOneWidget);
      expect(find.text(head(m1)), findsOneWidget);
      expect(find.text('보는 중 2'), findsOneWidget); // 이어지는 달까지 센다
      await t.scrollUntilVisible(find.textContaining('2026타경2', findRichText: true), 300);
      expect(find.textContaining('2026타경2', findRichText: true), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('좌우를 누르면 그 달이 맨 위로 — 내려간 데서 눌러도 달력 맨 위로 올라온다', (t) async {
    final now = DateTime.now();
    final m0 = DateTime(now.year, now.month);
    final m1 = DateTime(now.year, now.month + 1);
    final scroll = ScrollController();
    await pump(t, [
      for (var i = 0; i < 30; i++)
        it('a$i', DateTime(m0.year, m0.month, 3), tag: '관심', caseNo: '2026타경1$i'),
      it('b', DateTime(m1.year, m1.month, 5), tag: '관심', caseNo: '2026타경2'),
    ], 400, scroll: scroll);
    // 들어오면 오늘 뒤 첫 기일(다음 달 5일)로 내려가 있다 — 이 시험은 맨 위에서 시작한다.
    scroll.jumpTo(0);
    await t.pumpAndSettle();

    // 다음 달까지 내려도 이 달 머리줄은 화면 위에 붙어 있다.
    await t.scrollUntilVisible(find.textContaining('2026타경2', findRichText: true), 400);
    expect(scroll.offset, greaterThan(0));
    final right = find.byIcon(Icons.chevron_right_rounded).hitTestable();
    expect(right, findsNWidgets(2)); // 이 달(위에 붙은 것) + 다음 달
    expect(t.getTopLeft(right.first).dy, lessThan(60));
    await t.tap(right.first);
    await t.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(find.text(head(m0)), findsNothing);
    expect(find.text(head(DateTime(m1.year, m1.month + 1))), findsNothing); // 물건 없는 달은 더 안 붙인다
    expect(find.text(head(m1)), findsOneWidget);

    await t.tap(find.byIcon(Icons.chevron_left_rounded).hitTestable());
    await t.pumpAndSettle();
    expect(find.text(head(m0)), findsOneWidget);
    expect(find.text(head(m1), skipOffstage: false), findsOneWidget); // 밑으로 내리면 다시 이어진다
    expect(t.takeException(), isNull);
  });

  // 폰은 날짜별 목록이라 달 초부터 하나하나 내려야 오늘이 나왔다(2026-12-29 사용자).
  testWidgets('좁은 화면 — 들어오면 오늘 줄이 달 머리줄 바로 밑에 보인다', (t) async {
    final now = DateTime.now();
    final m0 = DateTime(now.year, now.month);
    final m1 = DateTime(now.year, now.month + 1);
    final last0 = DateTime(m0.year, m0.month + 1, 0).day;
    final last1 = DateTime(m1.year, m1.month + 1, 0).day;
    final scroll = ScrollController();
    await pump(t, [
      for (var d = 1; d <= last0; d++)
        for (var k = 0; k < 4; k++)
          it('a$d-$k', DateTime(m0.year, m0.month, d), tag: '관심', caseNo: '2026타경$d$k'),
      for (var d = 1; d <= last1; d++)
        it('b$d', DateTime(m1.year, m1.month, d), tag: '관심', caseNo: '2027타경$d'),
    ], 400, scroll: scroll);

    const names = ['월', '화', '수', '목', '금', '토', '일'];
    String row(DateTime d) => '${d.month}.${d.day} (${names[d.weekday - 1]})';
    final today = DateTime(now.year, now.month, now.day);
    final todayRow = find.text(row(today)).hitTestable();
    expect(todayRow, findsOneWidget); // 머리줄에 가리지 않고 보인다
    if (today.day == 1) {
      expect(scroll.offset, 0); // 첫 줄이 오늘이면 안 내린다
    } else {
      expect(scroll.offset, greaterThan(0));
      final headBottom = t.getBottomLeft(find.text(head(m0)).hitTestable()).dy;
      final y = t.getTopLeft(todayRow).dy;
      expect(y, greaterThanOrEqualTo(headBottom));
      expect(y, lessThan(headBottom + 80)); // 바로 밑
      expect(find.text(row(DateTime(m0.year, m0.month, 1))).hitTestable(), findsNothing);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('넓은 화면 격자는 그대로 — 내리지 않는다', (t) async {
    final now = DateTime.now();
    final scroll = ScrollController();
    final last0 = DateTime(now.year, now.month + 1, 0).day;
    await pump(t, [
      for (var d = 1; d <= last0; d++)
        it('a$d', DateTime(now.year, now.month, d), tag: '관심', caseNo: '2026타경$d'),
    ], 1200, scroll: scroll);
    expect(scroll.offset, 0);
  });
}
