// 돈 관리의 셈 — 화면 없이 숫자만(테스트: test/money_math_test.dart).
//
// 규칙
//   · 들어온 돈 = 그 달에 적은 값. 안 적었으면 가장 가까운 지난 달 값(«예상»).
//     다른 주머니에서 온 돈보다 적게 적혀 있으면 온 돈만큼은 들어온 것으로 본다.
//   · 사업만은 적은 값이 «목표 금액»이다. 들어온 돈은 에비 순이익과 숏폼이 실제로 번 돈
//     (2027-01-02 «사업은 들어온 돈이 아니고 목표 금액», «에비 금액을 써줘야지 순이익»).
//     % 로 나누는 항목도 실제로 번 돈을 따라가되, 목표 금액의 몫을 줄마다 같이 보인다
//     (2027-01-02 번 돈의 몫만 보였더니 «목표금액 아닌가»).
//   · 묶음 이름이 주머니 이름이면 «보내는 돈»이다(부부투자 → 부부공동). 받는 주머니가
//     다시 나누므로 종합에서는 한 번만 센다.
//   · 할부는 늘 따로 한 줄이고 확인도 따로 한다(2027-01-02 «할부도 체크표시 따로»).
//     다른 항목 안에 넣지 않는다 — 넣어 두면 안 나간 것처럼 보인다.
//   · 나가는 돈은 갈래(고정비, 변동비, 저축과 투자) > 묶음 > 항목. 갈래는 묶음이 정한다.
//   · 지난 달은 그때 «확인»한 금액이 맞는 값이다. 뒤에 항목 금액을 고치거나 쉬게 해도
//     지난 달 내역은 바뀌지 않는다.
//   · 이 달은 «확인» = 정한 돈을 보냈다. 확인한 뒤에 정한 돈이 바뀌면(번 돈이 늘었다)
//     그 줄은 다시 확인해야 한다. 직접 적은 금액은 일부러 다르게 보낸 것이라 그대로 둔다.
//   · 쉬는 항목은 나눈 돈에도 보낸 돈에도 없다.
import 'dart:math' as math;

import '../../models/models.dart';

const kInstallmentGroup = '할부';
const kEmergencyGroup = '비상금';
const kLeftGroup = '안 나눈 돈';

/// 시트의 노란 칸 — 월급·배당금·수입의 10%는 무조건 비상금.
const kEmergencyShare = 0.10;

/// 사업 주머니에 돈을 벌어 오는 곳(bizIncomeByMonthProvider 의 이름). 배당은 투자다.
const kBizEngines = ['에비', '숏폼'];

/// 시트 한 줄 — 항목 하나의 이 달.
class PoolLine {
  final BudgetItem item;
  final double planned;

  /// 이 달 «확인» 기록. null = 아직 안 보냈다.
  final BudgetSpend? record;

  /// 사업의 % 항목만 — 목표 금액을 다 벌었을 때 이 줄의 몫.
  final double? goal;
  const PoolLine(this.item, this.planned, this.record, {this.goal});

  double? get spent => record?.spent;

  /// 확인한 뒤에 정한 돈이 바뀐 줄. 다시 누르면 지금 금액으로 맞는다.
  bool get stale =>
      record != null && !record!.byHand && (spent! - planned).abs() >= 1;
  bool get done => record != null && !stale;
}

/// 묶음과 갈래와 주머니가 같이 쓰는 합계와 «확인» 수.
mixin Lines {
  Iterable<PoolLine> get lines;

  double get planned => lines.fold(0, (s, l) => s + l.planned);
  double get sent => lines.fold(0, (s, l) => s + (l.spent ?? 0));
  int get lineCount => lines.length;
  int get doneCount => lines.where((l) => l.done).length;
}

/// 묶음 하나 — 안전, 수익, 비상금…
class PoolGroup with Lines {
  final String name;
  @override
  final List<PoolLine> lines;
  const PoolGroup(this.name, this.lines);

  /// 다른 주머니로 보내는 묶음이면 그 주머니.
  MoneyPool? get movesTo => lines.first.item.movesTo;
  MoneyKind? get kind => lines.first.item.kind;
}

/// 갈래 하나 — 고정비, 변동비, 저축과 투자. 다른 주머니로 보내는 돈도 한 갈래로 둔다.
class PoolSection with Lines {
  final List<PoolGroup> groups;
  const PoolSection(this.groups);

  @override
  Iterable<PoolLine> get lines => groups.expand((g) => g.lines);
  MoneyPool? get movesTo => groups.first.movesTo;
  String get name => movesTo == null
      ? groups.first.kind!.label
      : '${movesTo!.label}으로';
}

/// 한 주머니의 한 달.
class PoolMonth with Lines {
  final MoneyPool pool;
  final DateTime month;

  /// 이 달에 적어 둔 수입 줄. 없으면 null(고치기 대신 새로 넣는다).
  final SalaryMonth? row;
  final double income;

  /// 이 달 걸 안 적어서 지난 값을 쓴 것.
  final bool guessed;

  /// 사업만 — 목표 금액. 이 달 걸 안 적었으면 지난 목표 그대로.
  final double? goal;

  /// 사업만 — 이 달 실제로 번 돈 {'에비': 순이익, '숏폼': …}. null = 못 불러왔다.
  final Map<String, double>? earned;

  /// 다른 주머니에서 온 돈 — [income] 안에 들어 있다.
  final Map<MoneyPool, double> received;
  final List<PoolGroup> groups;

  /// 아직 시작 안 한 항목 · 끝난 할부 · 쉬는 항목 — 합계엔 없다.
  final List<BudgetItem> upcoming, finished, paused;

  const PoolMonth({
    required this.pool,
    required this.month,
    required this.row,
    required this.income,
    required this.guessed,
    required this.goal,
    required this.earned,
    required this.received,
    required this.groups,
    required this.upcoming,
    required this.finished,
    required this.paused,
  });

  @override
  Iterable<PoolLine> get lines => groups.expand((g) => g.lines);

  /// 갈래 순서대로, 다른 주머니로 보내는 돈은 맨 끝. 빈 갈래는 없다.
  List<PoolSection> get sections => [
        for (final k in MoneyKind.values)
          if (groups.any((g) => g.kind == k))
            PoolSection([for (final g in groups) if (g.kind == k) g]),
        for (final g in groups)
          if (g.movesTo != null) PoolSection([g]),
      ];

  /// 안 나눈 돈. 음수면 들어온 것보다 더 나눴다. 1원 미만은 % 셈의 끝자리라 0.
  double get left {
    final v = income - planned;
    return v.abs() < 1 ? 0 : v;
  }
}

/// 종합 — 묶음 하나에 어느 주머니에서 얼마 가나.
class FlowGroup with Lines {
  final String name;
  final Map<MoneyPool, double> by = {};
  @override
  final List<PoolLine> lines = [];
  FlowGroup(this.name);

  double get total => by.values.fold(0, (s, v) => s + v);

  /// 안 나눈 돈은 갈래가 없다.
  MoneyKind? get kind =>
      name == kLeftGroup ? null : MoneyKind.ofGroup(name);
}

/// 종합 — 갈래 하나. 안 나눈 돈은 여기 없다.
class FlowSection with Lines {
  final MoneyKind kind;
  final List<FlowGroup> groups;
  const FlowSection(this.kind, this.groups);

  @override
  Iterable<PoolLine> get lines => groups.expand((g) => g.lines);
}

/// 세 주머니를 모은 한 달.
class MoneyMonth {
  final DateTime month;
  final Map<MoneyPool, PoolMonth> pools;

  /// 어디로 가나 — 큰 것부터. 안 나눈 돈이 있으면 맨 끝.
  final List<FlowGroup> groups;
  const MoneyMonth._(this.month, this.pools, this.groups);

  PoolMonth operator [](MoneyPool p) => pools[p]!;

  /// 밖에서 들어온 돈 — 주머니끼리 주고받은 것은 한 번만.
  double get income =>
      pools.values.fold(0.0, (s, p) => s + p.income) -
      pools.values
          .expand((p) => p.received.values)
          .fold(0.0, (s, v) => s + v);

  /// 나눈 돈 — 안 나눈 돈은 빼고.
  double get planned => groups.fold(0, (s, g) => s + g.planned);

  /// «확인»한 돈.
  double get sent => groups.fold(0, (s, g) => s + g.sent);

  /// 고정비, 변동비, 저축과 투자. 빈 갈래는 없다.
  List<FlowSection> get sections => [
        for (final k in MoneyKind.values)
          if (groups.any((g) => g.kind == k))
            FlowSection(k, [for (final g in groups) if (g.kind == k) g]),
      ];

  /// 세 주머니 모두 나누고 남은 돈.
  FlowGroup? get left =>
      groups.where((g) => g.name == kLeftGroup).firstOrNull;

  double get emergency =>
      groups.where((g) => g.name == kEmergencyGroup).firstOrNull?.total ?? 0;

  /// 이 달에 나가는 할부 — 먼저 끝나는 것부터.
  List<PoolLine> get installments =>
      pools.values
          .expand((p) => p.lines)
          .where((l) => l.item.isInstallment)
          .toList()
        ..sort((a, b) => a.item.endMonth!.compareTo(b.item.endMonth!));

  /// [earned] — 그 달 사업이 실제로 번 돈. null 이면 못 불러온 것.
  static MoneyMonth of({
    required DateTime month,
    required List<SalaryMonth> salaries,
    required List<BudgetItem> items,
    required List<BudgetSpend> spends,
    required Map<String, double>? earned,
    DateTime? today,
  }) {
    final now = today ?? DateTime.now();
    final m = DateTime(month.year, month.month);
    final spent = {
      for (final s in spends)
        if (_same(s.month, m)) s.itemId: s,
    };
    final past = m.isBefore(DateTime(now.year, now.month));
    double plan(BudgetItem i, double income) =>
        (past ? spent[i.id]?.spent : null) ?? i.planned(income);
    final running = {
      for (final p in MoneyPool.values)
        p: items
            .where((i) =>
                i.pool == p &&
                (i.runsIn(m) || (past && spent.containsKey(i.id))))
            .toList(),
    };

    // 들어온 돈 — 적은 값, 그리고 다른 주머니에서 온 돈.
    final rows = {
      for (final p in MoneyPool.values)
        p: salaries.where((s) => s.pool == p && _same(s.month, m)).firstOrNull,
    };
    final entered = {
      for (final p in MoneyPool.values) p: _entered(p, m, rows[p], salaries),
    };
    final made = math.max(
        0.0, kBizEngines.fold(0.0, (s, k) => s + (earned?[k] ?? 0)));
    double incomeOf(MoneyPool p, double got) => p == MoneyPool.biz
        ? made + got
        : math.max(entered[p]!.$1, got);
    var income = {for (final p in MoneyPool.values) p: incomeOf(p, 0)};
    Map<MoneyPool, Map<MoneyPool, double>> moved() {
      final out = {
        for (final p in MoneyPool.values) p: <MoneyPool, double>{},
      };
      for (final from in MoneyPool.values) {
        for (final i in running[from]!) {
          final to = i.movesTo;
          if (to == null) continue;
          final v = plan(i, income[from]!);
          out[to]!.update(from, (sum) => sum + v, ifAbsent: () => v);
        }
      }
      return out;
    }

    // % 로 보내는 돈이 이어질 수 있어(내 월급 → 부부 → 사업) 주머니 수만큼 되풀이한다.
    for (var i = 0; i < MoneyPool.values.length; i++) {
      final got = moved();
      income = {
        for (final p in MoneyPool.values)
          p: incomeOf(p, got[p]!.values.fold(0.0, (s, v) => s + v)),
      };
    }
    final received = moved();

    final pools = <MoneyPool, PoolMonth>{};
    for (final p in MoneyPool.values) {
      final mine = items.where((i) => i.pool == p).toList();
      final goal = p == MoneyPool.biz ? entered[p]!.$1 : null;
      pools[p] = PoolMonth(
        pool: p,
        month: m,
        row: rows[p],
        income: income[p]!,
        guessed: p != MoneyPool.biz && entered[p]!.$2,
        goal: goal,
        earned: p == MoneyPool.biz ? earned : null,
        received: received[p]!,
        groups: _groups([
          for (final i in running[p]!)
            PoolLine(i, plan(i, income[p]!), spent[i.id],
                goal: goal == null || goal <= 0 || i.percent == null
                    ? null
                    : i.planned(goal)),
        ]),
        // «시작 전»은 진짜 오늘 기준 — 지난 달을 볼 때 그 뒤에 시작한 항목이 쏟아지지 않게.
        upcoming: mine
            .where((i) =>
                i.active &&
                i.startMonth != null &&
                i.startMonth!.isAfter(m) &&
                i.startMonth!.isAfter(DateTime(now.year, now.month)))
            .toList(),
        finished: mine
            .where((i) =>
                i.active && i.isInstallment && i.endMonth!.isBefore(m))
            .toList(),
        paused: mine
            .where((i) => !i.active && !running[p]!.contains(i))
            .toList(),
      );
    }
    return MoneyMonth._(m, pools, _flow(pools));
  }

  static bool _same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  /// (적은 값, 지난 달 것인가). 0 으로 적힌 달은 안 적은 것으로 본다.
  static (double, bool) _entered(MoneyPool p, DateTime m, SalaryMonth? row,
      List<SalaryMonth> salaries) {
    if (row != null && row.net > 0) return (row.net, false);
    SalaryMonth? last;
    for (final s in salaries) {
      if (s.pool != p || s.net <= 0 || !s.month.isBefore(m)) continue;
      if (last == null || s.month.isAfter(last.month)) last = s;
    }
    return last == null ? (0, false) : (last.net, true);
  }

  static List<PoolGroup> _groups(List<PoolLine> lines) {
    final by = <String, List<PoolLine>>{};
    for (final l in lines) {
      by.putIfAbsent(l.item.groupOf, () => []).add(l);
    }
    return [
      // 묶음은 시트에 처음 나온 순서, 할부는 맨 끝.
      for (final e in by.entries)
        if (e.key != kInstallmentGroup)
          PoolGroup(e.key, e.value),
      if (by[kInstallmentGroup] case final inst?)
        PoolGroup(kInstallmentGroup, inst),
    ];
  }

  static List<FlowGroup> _flow(Map<MoneyPool, PoolMonth> pools) {
    final by = <String, FlowGroup>{};
    final left = FlowGroup(kLeftGroup);
    for (final p in pools.values) {
      for (final g in p.groups) {
        if (g.movesTo != null) continue;
        final f = by.putIfAbsent(g.name, () => FlowGroup(g.name));
        f.by.update(p.pool, (v) => v + g.planned, ifAbsent: () => g.planned);
        f.lines.addAll(g.lines);
      }
      if (p.left > 0) left.by[p.pool] = p.left;
    }
    // 금액이 같으면 나온 순서대로(Dart 의 sort 는 안정 정렬이 아니다).
    final list = by.values.where((g) => g.total > 0 || g.sent > 0).toList();
    final order = {for (final (i, g) in list.indexed) g.name: i};
    list.sort((a, b) {
      final d = b.total.compareTo(a.total);
      return d != 0 ? d : order[a.name]!.compareTo(order[b.name]!);
    });
    return [...list, if (left.total > 0) left];
  }
}

/// 빚 — 기한이 가까운 것부터, 기한을 안 적은 것은 뒤에 큰 것부터.
List<Asset> debtsOf(List<Asset> assets) =>
    assets.where((a) => a.isDebt && a.amount > 0).toList()
      ..sort((a, b) {
        if (a.dueOn != null && b.dueOn != null) {
          return a.dueOn!.compareTo(b.dueOn!);
        }
        if (a.dueOn != null) return -1;
        if (b.dueOn != null) return 1;
        return b.amount.compareTo(a.amount);
      });

/// 0.0625 → «6.3%», 0.7 → «70%».
String pctOf(double part, double whole) {
  if (whole <= 0) return '';
  final s = (part / whole * 100).toStringAsFixed(1);
  return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}%';
}
