// 돈 관리의 셈 — 화면 없이 숫자만(테스트: test/money_math_test.dart).
//
// 규칙
//   · 들어온 돈 = 그 달에 적은 값. 안 적었으면 가장 가까운 지난 달 값(«예상»).
//     다른 주머니에서 온 돈보다 적게 적혀 있으면 온 돈만큼은 들어온 것으로 본다.
//   · 묶음 이름이 주머니 이름이면 «보내는 돈»이다(부부투자 → 부부공동). 받는 주머니가
//     다시 나누므로 종합에서는 한 번만 센다.
//   · 할부가 이미 나눈 항목 «안에서» 나가면(parentId) 그 항목 밑에 보여 주기만 하고
//     합계엔 다시 더하지 않는다.
//   · 지난 달은 그때 «확인»한 금액이 맞는 값이다. 뒤에 항목 금액을 고치거나 쉬게 해도
//     지난 달 내역은 바뀌지 않는다.
import 'dart:math' as math;

import '../../models/models.dart';

const kInstallmentGroup = '할부';
const kEmergencyGroup = '비상금';
const kLeftGroup = '안 나눈 돈';

/// 시트의 노란 칸 — 월급·배당금·수입의 10%는 무조건 비상금.
const kEmergencyShare = 0.10;

/// 시트 한 줄 — 항목 하나의 이 달.
class PoolLine {
  final BudgetItem item;
  final double planned;

  /// «확인»하며 적은 돈. null = 아직 안 보냈다.
  final double? spent;

  /// 이 항목 안에서 나가는 할부.
  final List<BudgetItem> installments;
  const PoolLine(this.item, this.planned, this.spent,
      [this.installments = const []]);

  bool get done => spent != null;
}

/// 묶음 하나 — 안전, 수익, 비상금…
class PoolGroup {
  final String name;

  /// 다른 주머니로 보내는 묶음이면 그 주머니.
  final MoneyPool? movesTo;
  final List<PoolLine> lines;
  const PoolGroup(this.name, this.movesTo, this.lines);

  double get planned => lines.fold(0, (s, l) => s + l.planned);
  bool get done => lines.every((l) => l.done);
}

/// 한 주머니의 한 달.
class PoolMonth {
  final MoneyPool pool;
  final DateTime month;

  /// 이 달에 적어 둔 수입 줄. 없으면 null(고치기 대신 새로 넣는다).
  final SalaryMonth? row;
  final double income;

  /// 이 달 걸 안 적어서 지난 값을 쓴 것.
  final bool guessed;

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
    required this.received,
    required this.groups,
    required this.upcoming,
    required this.finished,
    required this.paused,
  });

  Iterable<PoolLine> get lines => groups.expand((g) => g.lines);
  double get planned => lines.fold(0, (s, l) => s + l.planned);
  double get sent => lines.fold(0, (s, l) => s + (l.spent ?? 0));
  int get lineCount => lines.length;
  int get doneCount => lines.where((l) => l.done).length;

  /// 안 나눈 돈. 음수면 들어온 것보다 더 나눴다. 1원 미만은 % 셈의 끝자리라 0.
  double get left {
    final v = income - planned;
    return v.abs() < 1 ? 0 : v;
  }

  /// 이 달에 나가는 할부 전부 — 항목 안에서 나가는 것까지.
  List<BudgetItem> get installments => [
        for (final l in lines) ...[
          if (l.item.isInstallment) l.item,
          ...l.installments,
        ],
      ];
}

/// 종합 — 묶음 하나에 어느 주머니에서 얼마 가나.
class FlowGroup {
  final String name;
  final Map<MoneyPool, double> by = {};
  final List<(MoneyPool, PoolLine)> lines = [];
  FlowGroup(this.name);

  double get total => by.values.fold(0, (s, v) => s + v);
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
  double get planned => groups
      .where((g) => g.name != kLeftGroup)
      .fold(0, (s, g) => s + g.total);

  /// «확인»한 돈.
  double get sent => groups
      .expand((g) => g.lines)
      .fold(0, (s, l) => s + (l.$2.spent ?? 0));

  double get emergency =>
      groups.where((g) => g.name == kEmergencyGroup).firstOrNull?.total ?? 0;

  /// 이 달에 나가는 할부 — 먼저 끝나는 것부터.
  List<BudgetItem> get installments =>
      [for (final p in pools.values) ...p.installments]
        ..sort((a, b) => a.endMonth!.compareTo(b.endMonth!));

  static MoneyMonth of({
    required DateTime month,
    required List<SalaryMonth> salaries,
    required List<BudgetItem> items,
    required List<BudgetSpend> spends,
    DateTime? today,
  }) {
    final now = today ?? DateTime.now();
    final m = DateTime(month.year, month.month);
    final spent = {
      for (final s in spends)
        if (_same(s.month, m)) s.itemId: s.spent,
    };
    final past = m.isBefore(DateTime(now.year, now.month));
    double plan(BudgetItem i, double income) =>
        (past ? spent[i.id] : null) ?? i.planned(income);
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
    var income = {for (final e in entered.entries) e.key: e.value.$1};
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
          p: math.max(
              entered[p]!.$1, got[p]!.values.fold(0.0, (s, v) => s + v)),
      };
    }
    final received = moved();

    final pools = <MoneyPool, PoolMonth>{};
    for (final p in MoneyPool.values) {
      final mine = items.where((i) => i.pool == p).toList();
      pools[p] = PoolMonth(
        pool: p,
        month: m,
        row: rows[p],
        income: income[p]!,
        guessed: entered[p]!.$2,
        received: received[p]!,
        groups: _groups(running[p]!, (i) => plan(i, income[p]!), spent),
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

  /// (들어온 돈, 예상인가). 0 으로 적힌 달은 안 적은 것으로 본다.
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

  static List<PoolGroup> _groups(List<BudgetItem> running,
      double Function(BudgetItem) plan, Map<String, double> spent) {
    final hosts = {
      for (final i in running)
        if (!i.isInstallment) i.id,
    };
    // 부모가 쉬거나 없으면 할부 혼자 센다.
    bool inside(BudgetItem i) => i.isInstallment && hosts.contains(i.parentId);

    final by = <String, List<PoolLine>>{};
    for (final i in running) {
      if (inside(i)) continue;
      by.putIfAbsent(i.groupOf, () => []).add(PoolLine(
            i,
            plan(i),
            spent[i.id],
            [
              for (final c in running)
                if (inside(c) && c.parentId == i.id) c,
            ],
          ));
    }
    return [
      // 묶음은 시트에 처음 나온 순서, 따로 나가는 할부는 맨 끝.
      for (final e in by.entries)
        if (e.key != kInstallmentGroup)
          PoolGroup(e.key, e.value.first.item.movesTo, e.value),
      if (by[kInstallmentGroup] case final inst?)
        PoolGroup(kInstallmentGroup, null, inst),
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
        f.lines.addAll(g.lines.map((l) => (p.pool, l)));
      }
      if (p.left > 0) left.by[p.pool] = p.left;
    }
    // 금액이 같으면 나온 순서대로(Dart 의 sort 는 안정 정렬이 아니다).
    final list = by.values.where((g) => g.total > 0).toList();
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
