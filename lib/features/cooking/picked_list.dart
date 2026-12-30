import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'cook_plan.dart';
import 'cook_widgets.dart';
import 'menu_data.dart';

/// 고른 것 — 메뉴가 아무리 많아도 해 먹을 것만 모아 두고, 누르면 레시피가 열린다.
class PickedList extends ConsumerWidget {
  final CookPlan plan;
  const PickedList(this.plan, {super.key});

  void _remove(BuildContext context, CookController ctl, String done,
      VoidCallback change) {
    change();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(done),
        action:
            SnackBarAction(label: '되돌리기', onPressed: () => ctl.restore(plan)),
      ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (plan.picks.isEmpty) {
      return const CookEmpty(
          icon: Icons.restaurant_menu_rounded, message: '아직 고른 메뉴가 없어요');
    }
    final ctl = ref.read(cookProvider.notifier);
    final times = plan.times;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: SectionHeader('고른 것',
                trailing: CookAction(
                    '비우기',
                    AppColors.textSecondary,
                    () => _remove(
                        context, ctl, '메뉴를 비웠어요', ctl.clearAll))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
            child: Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('1명 하루 단백질',
                    style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppFont.label)),
                Text('${plan.proteinPerDay.round()}g',
                    style: const TextStyle(
                        fontSize: AppFont.display,
                        fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          for (final meal in Meal.values)
            for (final (i, id) in times.keys
                .where((id) => kDishById[id]!.meal == meal)
                .indexed) ...[
              if (i == 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 14, 10, 4),
                  child: Text(meal.label,
                      style: const TextStyle(
                          color: kCookColor,
                          fontSize: AppFont.body,
                          fontWeight: FontWeight.w800)),
                ),
              _PickedRow(
                kDishById[id]!,
                times: times[id]!,
                people: plan.people,
                onRemove: () => _remove(context, ctl,
                    '${kDishById[id]!.name} 뺐어요', () => ctl.toggleDish(id)),
              ),
            ],
        ],
      ),
    );
  }
}

class _PickedRow extends StatelessWidget {
  final Dish dish;
  final int times;
  final int people;
  final VoidCallback onRemove;

  static const _small =
      TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption);

  const _PickedRow(this.dish,
      {required this.times, required this.people, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final e in dish.per1.entries)
        if (e.value > 0) portionText(e.key, e.value * people)
    ];
    return InkWell(
      onTap: () => openRecipe(dish),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 0, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(width: 84, height: 63, child: DishPhoto(dish)),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DishName(dish.name),
                    Pill('$times회', color: kCookColor),
                  ],
                ),
                const Gap(3),
                // 재료 이름이 줄 끝에서 끊기지 않게 하나씩 둔다.
                Wrap(spacing: 4, children: [
                  Text('$people인분', style: _small),
                  for (final (i, s) in parts.indexed)
                    Text(i < parts.length - 1 ? '$s,' : s, style: _small),
                ]),
                const Gap(5),
                DishSource(dish),
              ],
            ),
          ),
          IconButton(
            tooltip: '빼기',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded,
                size: 18, color: AppColors.textSecondary),
          ),
        ]),
      ),
    );
  }
}
