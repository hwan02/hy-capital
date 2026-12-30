import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/edit/plain_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'cook_plan.dart';
import 'cook_widgets.dart';
import 'menu_data.dart';

/// 메뉴 고르기 — 끼니와 채널로 좁히거나 검색한다.
///
/// 처음에는 끼니마다 몇 개만 보여 주고, 끼니를 열어도 조금씩 더 보여 준다.
/// 메뉴가 수백 개로 늘어도 화면 길이는 그대로다.
class MenuBrowser extends ConsumerStatefulWidget {
  final Map<String, int> picks;
  final List<Dish> dishes;
  const MenuBrowser({super.key, required this.picks, this.dishes = kDishes});

  @override
  ConsumerState<MenuBrowser> createState() => _MenuBrowserState();
}

class _MenuBrowserState extends ConsumerState<MenuBrowser> {
  /// 접었을 때 보이는 채널 수.
  static const _fewChannels = 3;
  static const _space = 10.0;

  final _search = PlainController();
  final _top = GlobalKey();
  Meal? _meal;
  String? _by;
  bool _allChannels = false;
  int _pages = 1;

  // 글꼴이 늦게 오면 Flutter 가 IntrinsicHeight 용 옛 글자 폭을 안 지워 카드가 잘린다.
  // 글꼴이 바뀔 때 카드 줄을 새로 만든다(sale_calendar_view.dart 와 같다).
  int _fontEpoch = 0;
  void _onFonts() {
    if (mounted) setState(() => _fontEpoch++);
  }

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_onFonts);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_onFonts);
    _search.dispose();
    super.dispose();
  }

  void _filter(VoidCallback change) => setState(() {
        change();
        _pages = 1;
      });

  void _openMeal(Meal m) {
    _filter(() => _meal = m);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _top.currentContext;
      if (c != null) Scrollable.ensureVisible(c);
    });
  }

  @override
  Widget build(BuildContext context) {
    final found = [
      for (final d in widget.dishes)
        if ((_meal == null || d.meal == _meal) &&
            (_by == null || d.by == _by) &&
            d.matches(_search.text))
          d
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KeyedSubtree(key: _top, child: _filters()),
      const Gap(8),
      if (found.isEmpty)
        GlassCard(
          child: Column(children: [
            const EmptyState(
                icon: Icons.search_off_rounded, message: '맞는 메뉴가 없어요'),
            CookAction('조건 지우기', kCookColor, () {
              _search.clear();
              _filter(() => _meal = _by = null);
            }),
          ]),
        )
      else
        LayoutBuilder(builder: (context, c) {
          final cols = (c.maxWidth / 165).floor().clamp(2, 5);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in Meal.values)
                ..._section(
                    m, found.where((d) => d.meal == m).toList(), cols),
            ],
          );
        }),
    ]);
  }

  Widget _filters() {
    final names = kChannels.keys.toList();
    final shown = _allChannels
        ? names
        : [
            ...names.take(_fewChannels),
            if (_by != null && names.indexOf(_by!) >= _fewChannels) _by!,
          ];
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _search,
          onChanged: (_) => _filter(() {}),
          decoration: InputDecoration(
            isDense: true,
            hintText: '메뉴, 재료, 채널 검색',
            hintStyle: const TextStyle(color: AppColors.textFaint),
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '지우기',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => _filter(_search.clear),
                  ),
          ),
        ),
        const Gap(12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoicePill(
            label: '전체',
            color: kCookColor,
            selected: _meal == null,
            onTap: () => _filter(() => _meal = null),
          ),
          for (final m in Meal.values)
            ChoicePill(
              label: m.label,
              color: kCookColor,
              selected: _meal == m,
              onTap: () => _filter(() => _meal = m),
            ),
        ]),
        const Gap(10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoicePill(
            label: '모든 채널',
            selected: _by == null,
            onTap: () => _filter(() => _by = null),
          ),
          for (final name in shown)
            ChoicePill(
              label: name,
              selected: _by == name,
              onTap: () => _filter(() {
                _by = _by == name ? null : name;
                _allChannels = false;
              }),
            ),
          ChoicePill(
            label: _allChannels ? '접기' : '채널 ${names.length - shown.length}개 더',
            icon: _allChannels
                ? Icons.expand_less_rounded
                : Icons.expand_more_rounded,
            selected: false,
            onTap: () => setState(() => _allChannels = !_allChannels),
          ),
        ]),
      ]),
    );
  }

  List<Widget> _section(Meal meal, List<Dish> all, int cols) {
    if (all.isEmpty) return const [];
    final phone = cols < 4;
    final limit = _meal == null
        ? cols * (phone ? 2 : 1)
        : cols * (phone ? 6 : 4) * _pages;
    final hidden = all.length - limit;
    return [
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: SectionHeader(meal.label,
            trailing: _meal == null && hidden > 0
                ? CookAction('${all.length}개 모두 보기', kCookColor,
                    () => _openMeal(meal))
                : Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text('${all.length}개',
                        style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppFont.label)),
                  )),
      ),
      for (var i = 0; i < min(limit, all.length); i += cols)
        _row(all.skip(i).take(cols).toList(), cols),
      if (_meal != null && hidden > 0)
        Center(
          child: CookAction('더 보기 ($hidden개 남음)', kCookColor,
              () => setState(() => _pages++)),
        ),
      const Gap(8),
    ];
  }

  /// 한 줄의 카드는 높이가 같다.
  Widget _row(List<Dish> dishes, int cols) => Padding(
        padding: const EdgeInsets.only(bottom: _space),
        child: IntrinsicHeight(
          key: ValueKey(_fontEpoch),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cols; i++) ...[
                if (i > 0) const Gap(_space),
                Expanded(
                  child: i < dishes.length
                      ? _DishCard(
                          dishes[i],
                          on: widget.picks.containsKey(dishes[i].id),
                          onTap: () => ref
                              .read(cookProvider.notifier)
                              .toggleDish(dishes[i].id),
                        )
                      : const SizedBox(),
                ),
              ],
            ],
          ),
        ),
      );
}

/// 메뉴 하나. 카드를 누르면 고르고, 아래 채널 이름을 누르면 레시피가 열린다.
class _DishCard extends StatelessWidget {
  final Dish dish;
  final bool on;
  final VoidCallback onTap;
  const _DishCard(this.dish, {required this.on, required this.onTap});

  static const _small =
      TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption);

  @override
  Widget build(BuildContext context) => Material(
        color: on
            ? Color.alphaBlend(
                kCookColor.withValues(alpha: 0.13), AppColors.surface)
            : AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: on ? kCookColor : AppColors.border, width: on ? 1.6 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 4 / 3,
                child: Stack(fit: StackFit.expand, children: [
                  DishPhoto(dish),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: on ? kCookColor : const Color(0xB3000000),
                      ),
                      child: Icon(on ? Icons.check_rounded : Icons.add_rounded,
                          size: 18,
                          color: on ? const Color(0xFF132000) : Colors.white),
                    ),
                  ),
                ]),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DishName(dish.name),
                      const Gap(3),
                      Wrap(spacing: 8, children: [
                        Text(dish.minutes == 0 ? '바로' : '${dish.minutes}분',
                            style: _small),
                        Text('단백질 ${dish.protein.round()}g', style: _small),
                      ]),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              InkWell(
                onTap: () => openRecipe(dish),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  child: DishSource(dish),
                ),
              ),
            ],
          ),
        ),
      );
}
