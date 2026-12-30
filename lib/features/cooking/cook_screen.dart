import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import 'cook_plan.dart';
import 'cook_widgets.dart';
import 'menu_browser.dart';
import 'menu_data.dart';
import 'picked_list.dart';
import 'shop_list.dart';

enum _Tab { menu, picked, shop }

/// 요리 — 먹고 싶은 메뉴를 누르면 장볼 것이 나온다.
///
/// 넓은 화면은 왼쪽 메뉴, 오른쪽 장볼 것과 고른 것. 폰은 탭 셋으로 나눈다.
class CookScreen extends ConsumerStatefulWidget {
  const CookScreen({super.key});

  @override
  ConsumerState<CookScreen> createState() => _CookScreenState();
}

class _CookScreenState extends ConsumerState<CookScreen> {
  /// 처음 여는 탭 — 살 것이 남았으면 장볼 것(매장에서 바로 보게),
  /// 다 샀으면 고른 것(레시피를 열어 만들게), 고른 것이 없으면 메뉴.
  _Tab? _tab;

  /// 폰에서 메뉴 탭을 연 적이 있나. 매장에서 장볼 것만 볼 때 사진을 받지 않게.
  bool _browsed = false;
  final _tabs = GlobalKey();
  final _browser = GlobalKey();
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

  void _show(_Tab tab) {
    setState(() => _tab = tab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _tabs.currentContext;
      if (c != null) Scrollable.ensureVisible(c);
    });
  }

  /// 아직 안 담은 것. 양념은 거의 집에 있어 세지 않는다.
  int _left(CookPlan p) => p.needs.keys
      .where((id) =>
          kIngredients[id]!.shop != Shop.pantry && !p.have.contains(id))
      .length;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(cookProvider);
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final plan = async.value;
    final left = plan == null ? 0 : _left(plan);
    if (plan != null) {
      _tab ??= left > 0
          ? _Tab.shop
          : plan.picks.isEmpty
              ? _Tab.menu
              : _Tab.picked;
    }
    _browsed |= _tab == _Tab.menu;

    return ModulePage(
      title: '요리',
      icon: Icons.restaurant_rounded,
      color: kCookColor,
      maxWidth: 1240,
      action: plan == null || plan.synced
          ? null
          : TextButton.icon(
              onPressed: ref.read(cookProvider.notifier).push,
              style: TextButton.styleFrom(foregroundColor: AppColors.rose),
              icon: const Icon(Icons.sync_problem_rounded, size: 18),
              label: const Text('다시 저장',
                  style: TextStyle(
                      fontSize: AppFont.label, fontWeight: FontWeight.w700)),
            ),
      fab: wide || plan == null || plan.picks.isEmpty || _tab != _Tab.menu
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _show(_Tab.shop),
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
          data: (plan) => wide ? _wide(plan, left) : _narrow(plan, left),
        ),
      ],
    );
  }

  Widget _wide(CookPlan plan, int left) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
              flex: 63, child: MenuBrowser(key: _browser, picks: plan.picks)),
          const Gap(Insets.gap),
          Expanded(
            flex: 37,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _bar(const [_Tab.shop, _Tab.picked], plan, left),
                const Gap(12),
                _list(plan),
              ],
            ),
          ),
        ],
      );

  Widget _narrow(CookPlan plan, int left) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyedSubtree(key: _tabs, child: _bar(_Tab.values, plan, left)),
          const Gap(12),
          // 다른 탭에 다녀와도 고르던 자리와 검색이 그대로 남는다.
          if (_browsed)
            Visibility(
              visible: _tab == _Tab.menu,
              maintainState: true,
              child: MenuBrowser(key: _browser, picks: plan.picks),
            ),
          if (_tab == _Tab.menu)
            const Gap(40) // 마지막 줄이 «장볼 것» 버튼에 가리지 않게
          else
            _list(plan),
        ],
      );

  Widget _list(CookPlan plan) =>
      _tab == _Tab.picked ? PickedList(plan) : ShopList(plan);

  Widget _bar(List<_Tab> tabs, CookPlan plan, int left) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final tab in tabs)
          ModuleTab(
            label: switch (tab) {
              _Tab.menu => '메뉴',
              _Tab.picked => '고른 것 ${plan.picks.length}',
              _Tab.shop => '장볼 것 $left',
            },
            icon: switch (tab) {
              _Tab.menu => Icons.restaurant_menu_rounded,
              _Tab.picked => Icons.check_circle_outline_rounded,
              _Tab.shop => Icons.shopping_cart_rounded,
            },
            color: kCookColor,
            // 넓은 화면에는 메뉴 탭이 없다 — 그때는 장볼 것이 열려 있다.
            selected: tab == _tab ||
                (tab == _Tab.shop && !tabs.contains(_tab)),
            onTap: () => _show(tab),
          ),
      ]);
}
