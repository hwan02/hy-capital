// 돈 관리 셈 — 숫자는 모두 지어낸 것(공개 저장소).
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/money/money_math.dart';
import 'package:hy_capital/models/models.dart';

const me = MoneyPool.me, couple = MoneyPool.couple, biz = MoneyPool.biz;
final m = DateTime(2027, 3);
var _n = 0;

BudgetItem it(MoneyPool pool, String group, String name, double man,
        {double? percent, String? parent, DateTime? start, int? months, bool active = true}) =>
    BudgetItem(
        id: name,
        pool: pool,
        category: group,
        name: name,
        amount: man * 10000,
        percent: percent,
        parentId: parent,
        startMonth: start,
        months: months,
        active: active,
        sortOrder: _n++);

SalaryMonth inc(MoneyPool pool, DateTime month, double man) =>
    SalaryMonth(id: '$pool$month', pool: pool, month: month, net: man * 10000);

BudgetSpend sp(String item, double man, [DateTime? month]) =>
    BudgetSpend(id: item, itemId: item, month: month ?? m, spent: man * 10000);

MoneyMonth calc(List<BudgetItem> items, List<SalaryMonth> salaries,
        [List<BudgetSpend> spends = const []]) =>
    MoneyMonth.of(month: m, salaries: salaries, items: items, spends: spends, today: DateTime(2027, 3, 5));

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
  final incomes = [inc(me, m, 300), inc(couple, m, 200), inc(biz, m, 50)];

  test('세 주머니를 모으면 — 주고받은 돈은 한 번만, 묶음은 큰 것부터', () {
    final x = calc(sheet, incomes);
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

  test('% 항목은 들어온 돈을 따라간다', () {
    final x = calc(sheet, [...incomes.take(2), inc(biz, m, 80)]);
    expect(x[biz].lines.map((l) => l.planned), [560000, 80000, 160000]);
    expect(x[biz].left, 0);
  });

  test('할부 — 항목 안에서 나가면 합계에 다시 안 더하고, 따로 나가면 더한다', () {
    final start = DateTime(2026, 10);
    final x = calc([
      ...sheet,
      it(me, '고정비', '강의 할부', 4, parent: '교육', start: start, months: 12),
      it(me, '고정비', '폰 할부', 9, start: start, months: 24),
    ], incomes);
    final edu = x[me].lines.firstWhere((l) => l.item.name == '교육');
    expect(edu.installments.single.name, '강의 할부');
    expect(edu.installments.single.roundIn(m), 6);
    expect(edu.installments.single.endMonth, DateTime(2027, 9));
    expect(x[me].groups.last.name, '할부');
    expect(x[me].planned, 3090000); // 300 + 폰 9
    expect(x[me].left, -90000); // 더 나눴다
    expect(x.installments.map((i) => i.name), ['강의 할부', '폰 할부']); // 먼저 끝나는 것부터
  });

  test('묶어 둔 항목을 쉬게 하면 할부는 혼자 센다', () {
    final x = calc([
      it(me, '교육', '교육', 50, active: false),
      it(me, '고정비', '강의 할부', 4, parent: '교육', start: DateTime(2026, 10), months: 12),
    ], incomes);
    expect(x[me].groups.single.name, '할부');
    expect(x[me].planned, 40000);
    expect(x[me].paused.single.name, '교육');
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
    expect(x[biz].income, 0);
    expect(x[biz].guessed, isFalse);
  });

  test('받는 주머니에 수입을 안 적었으면 온 돈만큼은 들어온 것', () {
    final x = calc(sheet, [inc(me, m, 300)]);
    expect(x[couple].income, 1000000);
    expect(x.income, 3000000); // 두 번 세지 않는다
  });

  test('확인 — 이 달 것만, 보낸 돈은 적은 값대로', () {
    final x = calc(sheet, incomes, [
      sp('생활비', 75),
      sp('주식', 50),
      sp('교육', 50, DateTime(2027, 2)),
    ]);
    expect(x[me].doneCount, 2);
    expect(x[me].lineCount, 5);
    expect(x[me].sent, 1250000);
    expect(x[me].groups.firstWhere((g) => g.name == '수익').done, isTrue);
    expect(x[me].groups.firstWhere((g) => g.name == '교육').done, isFalse);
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
          spends: [sp('주식', 50, feb), sp('코인', 15, feb), sp('주식', 60)],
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
    final x = calc(sheet, incomes, [sp('부부투자', 100), sp('경매', 120), sp('생활비', 75)]);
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
