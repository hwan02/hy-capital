import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'cook_plan.dart';
import 'cook_widgets.dart';
import 'menu_data.dart';

/// 장볼 것 — 가게별로 묶고, 담거나 집에 있으면 눌러서 지운다.
class ShopList extends ConsumerStatefulWidget {
  final CookPlan plan;
  const ShopList(this.plan, {super.key});

  @override
  ConsumerState<ShopList> createState() => _ShopListState();
}

class _ShopListState extends ConsumerState<ShopList> {
  static const _dayChoices = [1, 3, 5, 7, 14];

  /// 몇 명이 몇 번 해 먹을지 고치는 중인가. 살 것이 먼저 보이게 접어 둔다.
  bool _amount = false;

  /// 마지막으로 누른 날.
  int? _tapped;

  CookPlan get plan => widget.plan;

  Future<void> _copy() async {
    final bar = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: plan.listText));
    bar
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('장볼 것을 복사했어요')));
  }

  @override
  Widget build(BuildContext context) {
    final needs = plan.needs;
    if (needs.isEmpty) {
      return const CookEmpty(
          icon: Icons.shopping_cart_outlined, message: '메뉴를 고르면 장볼 것이 나와요');
    }
    final ctl = ref.read(cookProvider.notifier);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: SectionHeader('장볼 것',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  ChoicePill(
                    label: '${plan.people}명 ${plan.meals}끼',
                    icon: _amount
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: kCookColor,
                    selected: _amount,
                    onTap: () => setState(() => _amount = !_amount),
                  ),
                  IconButton(
                    tooltip: '복사',
                    onPressed: _copy,
                    icon: const Icon(Icons.copy_rounded,
                        size: 18, color: AppColors.textSecondary),
                  ),
                ])),
          ),
          if (_amount) _amounts(ctl),
          for (final shop in Shop.values) ..._group(shop, needs, ctl),
          // 처음 체크할 때 위 줄이 밀리지 않게 맨 아래에 둔다.
          if (needs.keys.any(plan.have.contains))
            Center(
              child: CookAction(
                  '체크 지우기', AppColors.textSecondary, ctl.clearHave),
            ),
        ],
      ),
    );
  }

  /// 지금 횟수가 딱 며칠 치인가. 메뉴마다 따로 바꿨으면 null.
  /// 메뉴가 많으면 1일과 3일이 같을 수 있어 방금 누른 날을 먼저 본다.
  int? get _days {
    for (final n in [?_tapped, ..._dayChoices]) {
      if (mapEquals(plan.picks, plan.spread(n))) return n;
    }
    return null;
  }

  /// 따로 바꿔 둔 횟수가 지워질 때만 되돌리기를 띄운다.
  void _setDays(CookController ctl, int n) {
    if (_days == null) {
      changeWithUndo(
          context, ctl, plan, '모두 $n일 치로 바꿨어요', () => ctl.setDays(n));
    } else {
      ctl.setDays(n);
    }
    setState(() => _tapped = n);
  }

  /// 몇 명, 며칠, 그리고 메뉴마다 몇 번.
  Widget _amounts(CookController ctl) {
    final days = _days;
    return Container(
      margin: const EdgeInsets.fromLTRB(2, 10, 2, 0),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 22, runSpacing: 10, children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final n in const [1, 2, 3, 4])
              ChoicePill(
                label: '$n명',
                color: kCookColor,
                selected: plan.people == n,
                onTap: () => ctl.setPeople(n),
              ),
          ]),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final n in _dayChoices)
              ChoicePill(
                label: '$n일',
                color: kCookColor,
                selected: days == n,
                onTap: () => _setDays(ctl, n),
              ),
          ]),
        ]),
        const Gap(8),
        for (final meal in Meal.values)
          for (final e in plan.picks.entries)
            if (kDishById[e.key]!.meal == meal)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(child: DishName(kDishById[e.key]!.name)),
                  const Gap(8),
                  TimesStepper(e.key, e.value),
                ]),
              ),
      ]),
    );
  }

  List<Widget> _group(
      Shop shop, Map<String, double> needs, CookController ctl) {
    final ids =
        needs.keys.where((id) => kIngredients[id]!.shop == shop).toList();
    if (ids.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 4),
        child: Row(children: [
          Expanded(
            child: Text(shop.label,
                style: const TextStyle(
                    color: kCookColor,
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w800)),
          ),
          Text('${ids.where(plan.have.contains).length} / ${ids.length}',
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: AppFont.label)),
        ]),
      ),
      for (final id in ids)
        _ShopRow(id, needs[id]!,
            done: plan.have.contains(id), onTap: () => ctl.toggleHave(id)),
    ];
  }
}

class _ShopRow extends StatelessWidget {
  final String id;
  final double need;
  final bool done;
  final VoidCallback onTap;
  const _ShopRow(this.id, this.need, {required this.done, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final i = kIngredients[id]!;
    final style = TextStyle(
      fontSize: AppFont.body,
      color: done ? AppColors.textFaint : AppColors.textPrimary,
      decoration: done ? TextDecoration.lineThrough : null,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(children: [
          Icon(
              done
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 21,
              color: done ? kCookColor : AppColors.textFaint),
          const Gap(10),
          Expanded(
            // 체크하면 «얼리기»가 빠져도 줄 높이는 그대로.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 24),
              child: Wrap(
                spacing: 8,
                runSpacing: 2,
                runAlignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(i.name, style: style),
                  if (i.freeze && !done) const Pill('얼리기'),
                ],
              ),
            ),
          ),
          const Gap(8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(buyText(id, need),
                style: style.copyWith(fontWeight: FontWeight.w800)),
            if (id == 'rice' && !done)
              Text('쌀 ${_num1(need * kRicePerBowl / 1000)}kg',
                  style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppFont.caption)),
          ]),
        ]),
      ),
    );
  }

  static String _num1(double v) => ((v * 10).ceil() / 10).toStringAsFixed(1);
}
