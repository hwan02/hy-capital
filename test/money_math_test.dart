// 돈 관리 셈 — 숫자는 모두 지어낸 것(공개 저장소).
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/money/money_math.dart';
import 'package:hy_capital/models/models.dart';

const me = MoneyPool.me, couple = MoneyPool.couple, biz = MoneyPool.biz;
final m = DateTime(2027, 3);
var _n = 0;

BudgetItem it(MoneyPool pool, String group, String name, double man,
        {double? percent, DateTime? start, int? months, bool active = true}) =>
    BudgetItem(
        id: name,
        pool: pool,
        category: group,
        name: name,
        amount: man * 10000,
        percent: percent,
        startMonth: start,
        months: months,
        active: active,
        sortOrder: _n++);

SalaryMonth inc(MoneyPool pool, DateTime month, double man) =>
    SalaryMonth(id: '$pool$month', pool: pool, month: month, net: man * 10000);

BudgetSpend sp(String item, double man, {DateTime? month, bool byHand = false}) =>
    BudgetSpend(id: item, itemId: item, month: month ?? m, spent: man * 10000,
        memo: byHand ? BudgetSpend.byHandMemo : null);

MoneyMonth calc(List<BudgetItem> items, List<SalaryMonth> salaries,
        {List<BudgetSpend> spends = const [], Map<String, double>? earned = const {}}) =>
    MoneyMonth.of(month: m, salaries: salaries, items: items, spends: spends,
        earned: earned, today: DateTime(2027, 3, 5));

/// 만원 단위로 — «묶음: 금액».
Map<String, double> man(MoneyMonth x) => {for (final g in x.groups) g.name: g.total / 10000};

void main() {
  final sheet = [
    it(me, '부부공동', '부부투자', 100),
    it(me, '수익', '주식', 50),
    it(me, '비상금', '비상금', 20),
    it(me, '생활비', '생활비', 80),
    it(me, '교육', '교육', 50),
    it(couple, '수익', '경매', 120),
    it(couple, '비상금', '경조사', 10),
    it(couple, '월세', '월세', 70),
    it(biz, '사업확장', '확장', 0, percent: 70),
    it(biz, '세금', '부가세', 0, percent: 10),
    it(biz, '비상금', '사업 비상금', 0, percent: 20),
  ];
  // 사업은 적은 130 이 목표, 번 돈은 50.
  final incomes = [inc(me, m, 300), inc(couple, m, 200), inc(biz, m, 130)];
  const earned = {'에비': 350000.0, '숏폼': 150000.0, '배당': 90000.0};

  test('세 주머니를 모으면 — 주고받은 돈은 한 번만, 묶음은 큰 것부터', () {
    final x = calc(sheet, incomes, earned: earned);
    expect(x.income, 4500000); // 300 + 200 + 50 − 부부투자 100
    expect(man(x), {
      '수익': 170, '생활비': 80, '월세': 70, '교육': 50, '비상금': 40, '사업확장': 35, '세금': 5,
    });
    expect(x.groups.first.name, '수익');
    expect(x.groups.first.by, {me: 500000.0, couple: 1200000.0});
    expect(x.groups.fold(0.0, (s, g) => s + g.total), x.income); // 빠진 돈이 없다
    expect(x.emergency, 400000);
    expect(x[couple].received, {me: 1000000.0});
    expect(x[couple].income, 2000000); // 온 돈은 이미 들어온 돈 안에
  });

  test('사업 — 적은 값은 목표, 들어온 돈은 실제로 번 돈. % 항목도 번 돈을 따라간다', () {
    final x = calc(sheet, incomes, earned: {'에비': 700000, '숏폼': 100000, '배당': 999999})[biz];
    expect(x.goal, 1300000);
    expect(x.income, 800000); // 배당은 사업이 아니다
    expect(x.lines.map((l) => l.planned), [560000, 80000, 160000]);
    expect(x.lines.map((l) => l.goal), [910000, 130000, 260000]); // 130 을 다 벌면
    expect(x.left, 0);
    expect(x.guessed, isFalse);

    // 아직 못 벌었거나 밑졌으면 0, 못 불러왔으면 null 로 알린다.
    expect(calc(sheet, incomes)[biz].income, 0);
    expect(calc(sheet, incomes, earned: {'에비': -300000})[biz].income, 0);
    final failed = calc(sheet, incomes, earned: null);
    expect((failed[biz].income, failed[biz].earned), (0, null));
    expect(failed.income, 4000000); // 다른 주머니는 멀쩡하다
  });

  test('사업 목표 — 이 달에 안 적었으면 지난 목표 그대로, 다른 주머니엔 목표가 없다', () {
    final x = calc(sheet, [inc(biz, DateTime(2027, 2), 120), inc(biz, DateTime(2027, 4), 999)], earned: earned);
    expect(x[biz].goal, 1200000);
    expect(x[biz].row, isNull);
    expect(x[biz].income, 500000);
    expect(x[biz].lines.first.goal, 840000); // 120 × 70%
    expect(x[me].goal, isNull);
  });

  test('줄마다 목표 — 사업의 % 항목만. 금액이 정해진 할부와 다른 주머니, 목표를 안 적은 달엔 없다', () {
    final items = [
      ...sheet,
      it(couple, '수익', '적립', 0, percent: 5),
      it(biz, '고정비', '강의 할부', 6, start: DateTime(2027, 1), months: 12),
    ];
    final x = calc(items, incomes, earned: earned);
    expect({for (final l in x[biz].lines) l.item.name: l.goal},
        {'확장': 910000, '부가세': 130000, '사업 비상금': 260000, '강의 할부': null});
    for (final p in [me, couple]) {
      expect(x[p].lines.map((l) => l.goal).nonNulls, isEmpty);
    }
    final none = calc(items, [inc(me, m, 300)], earned: earned)[biz];
    expect(none.lines.map((l) => l.goal).nonNulls, isEmpty);
    expect(none.lines.first.planned, 350000); // 번 돈은 그대로 나눈다
  });

  test('다른 주머니에서 사업으로 보낸 돈은 번 돈에 더해진다', () {
    final x = calc([it(me, '사업', '밑천', 10)], incomes, earned: earned);
    expect(x[biz].income, 600000);
    expect(x[biz].received, {me: 100000.0});
    expect(x.income, 5500000); // 300 + 200 + 50 — 밑천은 한 번만
  });

  test('할부는 저마다 한 줄 — 합계에도 확인에도 따로 들어간다', () {
    final start = DateTime(2026, 10);
    final x = calc([
      ...sheet,
      it(me, '교육', '폰 할부', 11, start: start, months: 24),
      it(me, '고정비', '강의 할부', 6, start: start, months: 12),
    ], incomes, spends: [sp('폰 할부', 11)]);
    final g = x[me].groups.last;
    expect(g.name, '할부');
    expect(g.lines.map((l) => (l.item.name, l.done)), [('폰 할부', true), ('강의 할부', false)]);
    expect((x[me].doneCount, x[me].lineCount), (1, 7));
    expect(x[me].planned, 3170000); // 300 + 11 + 6
    expect(x[me].left, -170000); // 더 나눴다
    expect(x.installments.map((l) => l.item.name), ['강의 할부', '폰 할부']); // 먼저 끝나는 것부터
    expect(x.installments.first.item.roundIn(m), 6);
    expect(x.installments.first.item.endMonth, DateTime(2027, 9));
  });

  test('고정비, 변동비, 저축과 투자 — 빠지는 돈이 없고 보내는 돈은 따로', () {
    final x = calc([
      ...sheet,
      it(me, '고정비', '폰 할부', 11, start: DateTime(2026, 10), months: 24),
      it(me, '내가 지은 묶음', '꽃', 1),
    ], incomes, earned: earned);
    expect([for (final s in x[me].sections) (s.name, s.planned / 10000)],
        [('고정비', 61), ('변동비', 81), ('저축과 투자', 70), ('부부공동으로', 100)]);
    expect([for (final s in x.sections) (s.kind.label, s.planned / 10000)],
        [('고정비', 131), ('변동비', 86), ('저축과 투자', 245)]);
    expect(x.sections.fold(0.0, (n, s) => n + s.planned), x.planned);
    // 갈래마다 맨 끝 묶음은 화면에 «기타».
    expect(['고정비', '기타', '저축', '월세'].map(MoneyKind.groupLabel), ['기타', '기타', '기타', '월세']);
    expect(x[me].groups.firstWhere((g) => g.movesTo != null).kind, isNull);
  });

  test('끝난 할부·시작 전 항목은 합계에 없다', () {
    final x = calc([
      it(me, '고정비', '끝난 할부', 4, start: DateTime(2026, 10), months: 3),
      it(me, '생활비', '다음 달부터', 4, start: DateTime(2027, 4)),
      it(me, '생활비', '생활비', 80),
    ], incomes);
    expect(x[me].finished.single.name, '끝난 할부');
    expect(x[me].upcoming.single.name, '다음 달부터');
    expect(x[me].planned, 800000);

    // 지난 달을 볼 때 — 지금은 이미 시작한 항목이 «시작 전»으로 쏟아지지 않는다.
    final past = MoneyMonth.of(
        month: DateTime(2027, 1),
        salaries: incomes,
        items: [it(me, '생활비', '2월부터', 4, start: DateTime(2027, 2))],
        spends: const [],
        earned: const {},
        today: DateTime(2027, 3, 5));
    expect(past[me].upcoming, isEmpty);
    expect(past[me].lines, isEmpty);
  });

  test('이 달 수입을 안 적으면 지난 달 값으로 — 예상 표시', () {
    final x = calc(sheet, [
      inc(me, DateTime(2027, 1), 280),
      inc(me, DateTime(2027, 2), 300),
      inc(me, DateTime(2027, 4), 999), // 앞으로의 값은 안 쓴다
      inc(couple, m, 200),
    ]);
    expect(x[me].income, 3000000);
    expect(x[me].guessed, isTrue);
    expect(x[me].row, isNull);
    expect(x[couple].guessed, isFalse);
  });

  test('받는 주머니에 수입을 안 적었으면 온 돈만큼은 들어온 것', () {
    final x = calc(sheet, [inc(me, m, 300)]);
    expect(x[couple].income, 1000000);
    expect(x.income, 3000000); // 두 번 세지 않는다
  });

  test('확인 — 이 달 것만. 확인한 뒤 정한 돈이 바뀐 줄은 다시 확인해야 한다', () {
    final x = calc(sheet, incomes, spends: [
      sp('생활비', 75), // 75 일 때 눌렀는데 지금은 80
      sp('주식', 45, byHand: true), // 일부러 다르게 보냈다
      sp('비상금', 20),
      sp('교육', 50, month: DateTime(2027, 2)),
    ])[me];
    expect({for (final l in x.lines) l.item.name: (l.done, l.stale)}, {
      '부부투자': (false, false),
      '주식': (true, false),
      '비상금': (true, false),
      '생활비': (false, true),
      '교육': (false, false),
    });
    expect((x.doneCount, x.lineCount), (2, 5));
    expect(x.sent, 1400000); // 보낸 돈은 기록대로 — 75 + 45 + 20
  });

  test('쉬는 항목은 확인 기록이 남아 있어도 나눈 돈에도 보낸 돈에도 없다', () {
    final x = calc([
      it(me, '생활비', '생활비', 80),
      it(me, '수익', '코인', 15, active: false),
    ], incomes, spends: [sp('생활비', 80), sp('코인', 15)]);
    expect((x[me].planned, x[me].sent, x[me].lineCount), (800000, 800000, 1));
    expect((x.planned, x.sent), (800000, 800000));
    expect(x[me].paused.single.name, '코인');
  });

  test('번 돈이 0 이어도 % 항목으로 보낸 돈은 종합에서 안 빠진다', () {
    final x = calc(sheet, incomes, spends: [sp('확장', 10, byHand: true)]);
    expect((x[biz].sent, x.sent), (100000, 100000));
  });

  test('지난 달은 그때 확인한 금액 그대로 — 뒤에 고치거나 쉬게 해도', () {
    final feb = DateTime(2027, 2);
    MoneyMonth at(DateTime month) => MoneyMonth.of(
          month: month,
          salaries: [inc(me, feb, 300), inc(me, m, 300)],
          items: [
            it(me, '수익', '주식', 70), // 2월엔 50 이었다
            it(me, '수익', '코인', 15, active: false), // 3월부터 쉰다
            it(me, '생활비', '생활비', 80), // 2월에 확인 안 했다
          ],
          spends: [sp('주식', 50, month: feb), sp('코인', 15, month: feb), sp('주식', 60)],
          earned: const {},
          today: DateTime(2027, 3, 5),
        );
    final x = at(feb)[me];
    expect({for (final l in x.lines) l.item.name: l.planned / 10000},
        {'주식': 50, '코인': 15, '생활비': 80});
    expect(x.paused, isEmpty);
    // 이번 달은 지금 정한 금액과 보낸 돈을 따로 본다.
    final now = at(m)[me];
    expect(now.lines.map((l) => (l.planned / 10000, (l.spent ?? 0) / 10000)), [(70, 60), (80, 0)]);
    expect(now.paused.single.name, '코인');
  });

  test('회차 — 쉬게 해도 그 달의 회차는 그대로, 기간 밖이면 없다', () {
    final phone = it(me, '고정비', '폰', 9, start: DateTime(2027), months: 6, active: false);
    expect(phone.roundIn(DateTime(2027, 2)), 2);
    expect(phone.roundIn(DateTime(2026, 12)), isNull);
    expect(phone.roundIn(DateTime(2027, 7)), isNull);
    expect(phone.runsIn(DateTime(2027, 2)), isFalse);
  });

  test('종합 — 나눈 돈과 보낸 돈도 한 번만 센다', () {
    final x = calc(sheet, incomes,
        spends: [sp('부부투자', 100), sp('경매', 120), sp('생활비', 75)], earned: earned);
    expect(x.planned, 4500000);
    expect(x.sent, 1950000); // 부부투자 100 은 주머니를 옮긴 것이라 안 센다
  });

  test('안 나눈 돈은 맨 끝에', () {
    final x = calc([it(me, '생활비', '생활비', 80)], [inc(me, m, 300)]);
    expect(man(x), {'생활비': 80, kLeftGroup: 220});
  });

  test('빚 — 기한 가까운 것부터, 기한 없는 것은 뒤에 큰 것부터', () {
    Asset a(String name, double man, {String cat = '부채', DateTime? due}) => Asset(
        id: name, name: name, category: cat, amount: man * 10000, sortOrder: 0,
        updatedAt: m, dueOn: due);
    final d = debtsOf([
      a('기한 없음 작은 것', 10),
      a('기한 없음 큰 것', 500),
      a('내년', 300, due: DateTime(2028, 1, 1)),
      a('올해', 100, due: DateTime(2027, 6, 1)),
      a('통장', 900, cat: '현금·예금'),
      a('다 갚음', 0),
    ]);
    expect(d.map((x) => x.name), ['올해', '내년', '기한 없음 큰 것', '기한 없음 작은 것']);
  });

  test('% 글자', () {
    expect(pctOf(70, 100), '70%');
    expect(pctOf(1, 32), '3.1%');
    expect(pctOf(1, 0), '');
  });

  test('주머니가 비었으면 내 월급, 자기 주머니로는 안 보낸다', () {
    final i = BudgetItem.fromMap({'id': 'a', 'name': '월세', 'category': '고정비', 'amount': 10});
    expect(i.pool, me);
    expect(i.movesTo, isNull);
    expect(it(couple, '부부공동', '남김', 1).movesTo, isNull); // 자기 주머니로는 안 보낸다
  });
}
