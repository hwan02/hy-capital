// 돈 관리 — 옛 «자금 흐름»과 «월급»을 합쳤다(2027-01-01).
//
// 탭: 종합 · 내 월급 · 부부공동 · 사업. 달은 네 탭이 같이 쓴다.
// 셈은 money_math.dart, 넣고 고치기는 money_edit.dart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../models/models.dart';
import 'lock.dart';
import 'money_edit.dart';
import 'money_look.dart';
import 'money_math.dart';
import 'overview_tab.dart';
import 'pool_tab.dart';

class MoneyScreen extends ConsumerStatefulWidget {
  /// 주소의 ?tab= — me·couple·biz. 없으면 종합.
  final String? tab;
  const MoneyScreen({super.key, this.tab});

  @override
  ConsumerState<MoneyScreen> createState() => _MoneyScreenState();
}

DateTime _monthOf(DateTime d) => DateTime(d.year, d.month);

class _MoneyScreenState extends ConsumerState<MoneyScreen> {
  /// 고른 주머니. null = 종합.
  late MoneyPool? _pool = _fromUrl(widget.tab);
  late DateTime _month = _monthOf(DateTime.now());

  /// 방금 누른 «확인» — 저장이 끝나고 다시 읽을 때까지 화면이 먼저 바뀌어 있게.
  final _pending = <(String, DateTime), (double?, int)>{};
  int _seq = 0;

  /// 확인은 누른 순서대로 하나씩 저장한다 — 켰다 끈 것이 뒤바뀌지 않게.
  Future<void> _saving = Future.value();

  static MoneyPool? _fromUrl(String? tab) =>
      MoneyPool.values.where((p) => p.name == tab).firstOrNull;

  @override
  void didUpdateWidget(MoneyScreen old) {
    super.didUpdateWidget(old);
    if (old.tab != widget.tab) _pool = _fromUrl(widget.tab);
  }

  void _setSpent(BudgetItem item, double? spent) {
    final month = _month;
    final key = (item.id, month);
    final n = ++_seq;
    setState(() => _pending[key] = (spent, n));
    // 화면을 떠나도 저장과 다시 읽기는 끝나야 한다.
    final box = ProviderScope.containerOf(context, listen: false);
    _saving = _saving.then((_) async {
      try {
        await saveSpent(box.read(supabaseProvider), item, month, spent);
      } catch (e) {
        if (mounted) showSaveError(context, e);
      }
      box.invalidate(budgetSpendsProvider);
      try {
        await box.read(budgetSpendsProvider.future);
      } catch (_) {/* 다시 읽기가 안 되면 저장된 값으로 돌아간다 */}
      if (mounted && _pending[key]?.$2 == n) {
        setState(() => _pending.remove(key));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(moneyLockProvider);
    final pin = lock.value;
    final locked = pin != null && !ref.watch(moneyUnlockedProvider);
    // 잠겼는지 알기 전에는 금액을 그리지 않는다.
    final waiting = lock.isLoading && !lock.hasValue;
    return ModulePage(
      title: '돈 관리',
      icon: Icons.account_balance_wallet_rounded,
      color: kMoneyColor,
      action: locked || waiting ? null : const MoneyHeaderActions(),
      children: locked
          ? [MoneyLockGate(hash: pin.hash, salt: pin.salt)]
          : waiting
              ? [AsyncStatus.loading()]
              : [_bar(), const Gap(18), _body()],
    );
  }

  /// 탭과 달.
  Widget _bar() {
    // 폰에서는 아이콘을 빼야 탭 넷이 한 줄에 들어간다.
    Widget tabs({required bool icons}) =>
        Wrap(spacing: 8, runSpacing: 8, children: [
          ModuleTab(
              label: '종합',
              icon: icons ? Icons.donut_small_rounded : null,
              color: kMoneyColor,
              selected: _pool == null,
              onTap: () => setState(() => _pool = null)),
          for (final p in MoneyPool.values)
            ModuleTab(
                label: p.label,
                icon: icons ? p.icon : null,
                color: p.color,
                selected: _pool == p,
                onTap: () => setState(() => _pool = p)),
        ]);
    final now = _monthOf(DateTime.now());
    Widget step(int by, IconData icon, String tip) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: () => setState(
              () => _month = DateTime(_month.year, _month.month + by)),
          icon: Icon(icon, size: 22, color: AppColors.textSecondary),
        );
    final months = Row(mainAxisSize: MainAxisSize.min, children: [
      if (_month != now) ...[
        ChoicePill(
            label: '이번 달',
            selected: false,
            color: kMoneyColor,
            onTap: () => setState(() => _month = now)),
        const Gap(4),
      ],
      step(-1, Icons.chevron_left_rounded, '지난달'),
      Text(monthLabel(_month),
          style: const TextStyle(
              fontSize: AppFont.section, fontWeight: FontWeight.w800)),
      step(1, Icons.chevron_right_rounded, '다음 달'),
    ]);
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 720
          ? Row(children: [Expanded(child: tabs(icons: true)), months])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tabs(icons: c.maxWidth >= 410),
                const Gap(10),
                Align(alignment: Alignment.centerRight, child: months),
              ]),
    );
  }

  Widget _body() {
    final salaries = ref.watch(salaryMonthsProvider);
    final items = ref.watch(budgetItemsProvider);
    final spends = ref.watch(budgetSpendsProvider);
    // 아직 모르면 된 것으로 본다 — 여는 순간 안내가 번쩍이지 않게.
    final ready = ref.watch(moneyPoolsReadyProvider).value ?? true;
    for (final a in [salaries, items, spends]) {
      if (a.hasValue) continue;
      return a.hasError ? AsyncStatus.error(a.error!) : AsyncStatus.loading();
    }

    final pool = _pool;
    if (!ready && pool != null && pool != MoneyPool.me) return const _SqlNotice();

    final m = MoneyMonth.of(
      month: _month,
      salaries: salaries.requireValue,
      items: items.requireValue,
      spends: [
        for (final s in spends.requireValue)
          if (!_pending.containsKey((s.itemId, _monthOf(s.month)))) s,
        for (final e in _pending.entries)
          if (e.value.$1 case final spent?)
            BudgetSpend(
                id: '', itemId: e.key.$1, month: e.key.$2, spent: spent),
      ],
    );
    if (pool != null) return PoolTab(m[pool], onSpent: _setSpent);
    final overview = OverviewTab(m,
        onPool: (p) => setState(() => _pool = p),
        onPickMonth: (d) => setState(() => _month = _monthOf(d)));
    return ready
        ? overview
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [const _SqlNotice(), const Gap(14), overview]);
  }
}

/// 0107 을 아직 안 돌렸을 때 — 조용히 비워 두면 왜 비었는지 알 길이 없다.
class _SqlNotice extends StatelessWidget {
  const _SqlNotice();

  @override
  Widget build(BuildContext context) => const GlassCard(
        accent: kMoneyColor,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('SQL을 한 번 실행해 주세요',
              style: TextStyle(
                  fontSize: AppFont.section, fontWeight: FontWeight.w800)),
          Gap(8),
          Text(
              'Supabase SQL Editor에 supabase/private/0107_시트_넣기.sql 을 '
              '통째로 붙여 넣고 실행하면 부부공동과 사업이 열리고 시트 숫자가 들어옵니다.',
              style: TextStyle(
                  fontSize: AppFont.body,
                  color: AppColors.textSecondary,
                  height: 1.5)),
        ]),
      );
}
