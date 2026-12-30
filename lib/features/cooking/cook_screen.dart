import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import 'cook_plan.dart';
import 'menu_data.dart';

const kCookColor = Color(0xFF84CC16);

/// 요리 — 먹고 싶은 메뉴를 누르면 장볼 것이 나온다.
///
/// 넓은 화면은 왼쪽 메뉴, 오른쪽 장볼 것. 폰은 탭 둘로 나눈다.
class CookScreen extends ConsumerStatefulWidget {
  const CookScreen({super.key});

  @override
  ConsumerState<CookScreen> createState() => _CookScreenState();
}

class _CookScreenState extends ConsumerState<CookScreen> {
  /// 폰에서 장볼 것을 보는 중인가. 처음엔 살 것이 남았으면 장볼 것부터 — 매장에서 바로 보게.
  /// 다 샀으면 메뉴부터 — 레시피를 열어 만들게.
  bool? _list;
  final _tabs = GlobalKey();
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // 폰에 열어 둔 채 PC에서 골라도 옛 목록을 보지 않게, 돌아올 때마다 다시 읽는다.
    _life = AppLifecycleListener(onResume: () => ref.invalidate(cookProvider));
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  void _show(bool list) {
    setState(() => _list = list);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _tabs.currentContext;
      if (c != null) Scrollable.ensureVisible(c);
    });
  }

  void _clear(CookPlan before) {
    final ctl = ref.read(cookProvider.notifier);
    ctl.clearAll();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: const Text('메뉴를 비웠어요'),
        action:
            SnackBarAction(label: '되돌리기', onPressed: () => ctl.restore(before)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(cookProvider);
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final plan = async.value;
    final left = plan == null ? 0 : _left(plan);
    if (plan != null) _list ??= left > 0;

    return ModulePage(
      title: '요리',
      icon: Icons.restaurant_rounded,
      color: kCookColor,
      maxWidth: 1240,
      fab: wide || plan == null || plan.picks.isEmpty || _list == true
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _show(true),
              backgroundColor: kCookColor,
              foregroundColor: const Color(0xFF132000),
              icon: const Icon(Icons.shopping_cart_rounded),
              label: Text('장볼 것 $left',
                  style: const TextStyle(
                      fontSize: AppFont.body, fontWeight: FontWeight.w800)),
            ),
      children: [
        async.when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (plan) => wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 63, child: _menus(plan, wide: true)),
                  const Gap(Insets.gap),
                  Expanded(flex: 37, child: _ShopList(plan)),
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(key: _tabs, spacing: 8, runSpacing: 8, children: [
                      ModuleTab(
                        label: '메뉴',
                        icon: Icons.restaurant_menu_rounded,
                        color: kCookColor,
                        selected: _list != true,
                        onTap: () => _show(false),
                      ),
                      ModuleTab(
                        label: '장볼 것 $left',
                        icon: Icons.shopping_cart_rounded,
                        color: kCookColor,
                        selected: _list == true,
                        onTap: () => _show(true),
                      ),
                    ]),
                    const Gap(Insets.gap),
                    _list == true ? _ShopList(plan) : _menus(plan, wide: false),
                  ],
                ),
        ),
      ],
    );
  }

  /// 아직 안 담은 것. 양념은 거의 집에 있어 세지 않는다.
  int _left(CookPlan p) => p.needs.keys
      .where((id) =>
          kIngredients[id]!.shop != Shop.pantry && !p.have.contains(id))
      .length;

  Widget _menus(CookPlan plan, {required bool wide}) {
    final times = plan.times;
    Widget card(Meal m) => _MealCard(meal: m, times: times);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Controls(plan, onClear: () => _clear(plan)),
      const Gap(Insets.gap),
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, col) in const [
            [Meal.breakfast, Meal.snack],
            [Meal.lunch, Meal.dinner],
          ].indexed) ...[
            if (i > 0) const Gap(Insets.gap),
            Expanded(
              child: Column(children: [
                for (final m in col) ...[card(m), const Gap(Insets.gap)],
              ]),
            ),
          ],
        ])
      else
        for (final m in Meal.values) ...[card(m), const Gap(Insets.gap)],
    ]);
  }
}

/// 몇 명이 며칠 먹을지, 그렇게 먹으면 단백질이 얼마인지.
class _Controls extends ConsumerWidget {
  final CookPlan plan;
  final VoidCallback onClear;
  const _Controls(this.plan, {required this.onClear});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(cookProvider.notifier);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
              for (final n in const [3, 5, 7, 14])
                ChoicePill(
                  label: '$n일',
                  color: kCookColor,
                  selected: plan.days == n,
                  onTap: () => ctl.setDays(n),
                ),
            ]),
          ]),
          const Gap(12),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('1명 하루 단백질',
                  style: TextStyle(
                      color: AppColors.textSecondary, fontSize: AppFont.label)),
              Text('${plan.proteinPerDay.round()}g',
                  style: const TextStyle(
                      fontSize: AppFont.display, fontWeight: FontWeight.w800)),
              if (!kStarter.every(plan.picks.contains))
                _TextAction('추천 4끼 담기', kCookColor, ctl.addStarter),
              if (plan.picks.isNotEmpty)
                _TextAction('비우기', AppColors.textSecondary, onClear),
              if (!plan.synced)
                _TextAction('저장 못 함, 다시 저장', AppColors.rose, ctl.push),
            ],
          ),
        ],
      ),
    );
  }
}

class _TextAction extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _TextAction(this.label, this.color, this.onTap);

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: color,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        ),
        // styleFrom 의 textStyle 로 주면 앱 글꼴이 빠져 한글이 잠깐 네모로 나온다.
        child: Text(label,
            style: const TextStyle(
                fontSize: AppFont.label, fontWeight: FontWeight.w700)),
      );
}

class _MealCard extends ConsumerWidget {
  final Meal meal;
  final Map<String, int> times;
  const _MealCard({required this.meal, required this.times});

  @override
  Widget build(BuildContext context, WidgetRef ref) => GlassCard(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: SectionHeader(meal.label),
            ),
            const Gap(6),
            for (final d in kDishes.where((d) => d.meal == meal))
              _DishRow(d,
                  times: times[d.id],
                  onTap: () =>
                      ref.read(cookProvider.notifier).toggleDish(d.id)),
          ],
        ),
      );
}

class _DishRow extends StatelessWidget {
  final Dish dish;

  /// 고른 메뉴면 먹는 횟수, 아니면 null.
  final int? times;
  final VoidCallback onTap;
  const _DishRow(this.dish, {required this.times, required this.onTap});

  static const _small =
      TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption);

  @override
  Widget build(BuildContext context) {
    final on = times != null;
    final parts = [
      for (final e in dish.per1.entries)
        if (e.value > 0) portionText(e.key, e.value)
    ];
    final recipe = dish.recipe;
    final facts = Padding(
      padding: const EdgeInsets.fromLTRB(8, 9, 10, 9),
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(dish.minutes == 0 ? '바로' : '${dish.minutes}분', style: _small),
        const Gap(2),
        Text('단백질 ${dish.protein.round()}g', style: _small),
        if (recipe != null) ...[
          const Gap(4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.open_in_new_rounded, size: 13, color: kCookColor),
            const Gap(3),
            Text('레시피',
                style: _small.copyWith(
                    color: kCookColor, fontWeight: FontWeight.w700)),
          ]),
        ],
      ]),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: on ? kCookColor.withValues(alpha: 0.13) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Row(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 0, 9),
                child: Row(children: [
                  Icon(
                      on
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: on ? kCookColor : AppColors.textFaint),
                  const Gap(10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 횟수가 붙어도 줄 높이가 같아야 연달아 누를 때 아래가 밀리지 않는다.
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 24),
                          child: Wrap(
                            spacing: 7,
                            runAlignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(dish.name,
                                  style: const TextStyle(
                                      fontSize: AppFont.body,
                                      fontWeight: FontWeight.w700)),
                              if (on) Pill('$times회', color: kCookColor),
                            ],
                          ),
                        ),
                        // 재료 이름이 줄 끝에서 끊기지 않게 하나씩 둔다.
                        Wrap(spacing: 4, children: [
                          for (final (i, s) in parts.indexed)
                            Text(i < parts.length - 1 ? '$s,' : s,
                                style: _small),
                        ]),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            // 글자만 누르게 하면 빗나가 메뉴가 빠지니, 오른쪽 칸 전체가 레시피를 연다.
            if (recipe == null)
              facts
            else
              InkWell(
                onTap: () => launchUrl(Uri.parse(recipe),
                    webOnlyWindowName: '_blank'),
                borderRadius: BorderRadius.circular(12),
                child: facts,
              ),
          ]),
        ),
      ),
    );
  }
}

/// 장볼 것 — 가게별로 묶고, 담거나 집에 있으면 눌러서 지운다.
class _ShopList extends ConsumerWidget {
  final CookPlan plan;
  const _ShopList(this.plan);

  Future<void> _copy(BuildContext context) async {
    final bar = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: plan.listText));
    bar
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('장볼 것을 복사했어요')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needs = plan.needs;
    if (needs.isEmpty) {
      return const GlassCard(
        child: EmptyState(
            icon: Icons.shopping_cart_outlined,
            message: '메뉴를 누르면 장볼 것이 나와요'),
      );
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
                  Pill('${plan.people}명 ${plan.days}일', color: kCookColor),
                  if (needs.keys.any(plan.have.contains))
                    _TextAction(
                        '체크 지우기', AppColors.textSecondary, ctl.clearHave),
                  IconButton(
                    tooltip: '복사',
                    onPressed: () => _copy(context),
                    icon: const Icon(Icons.copy_rounded,
                        size: 18, color: AppColors.textSecondary),
                  ),
                ])),
          ),
          for (final shop in Shop.values) ..._group(shop, needs, ctl),
        ],
      ),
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
