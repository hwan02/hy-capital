import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'cook_plan.dart';
import 'menu_data.dart';

const kCookColor = Color(0xFF84CC16);

/// 채널에 올라온 레시피를 새 탭으로 연다.
Future<void> openRecipe(Dish dish) =>
    launchUrl(Uri.parse(dish.url), webOnlyWindowName: '_blank');

/// 완성된 음식 사진. 받는 중이거나 못 받으면 빈 그림을 둔다.
class DishPhoto extends ConsumerWidget {
  final Dish dish;
  const DishPhoto(this.dish, {super.key});

  static const _blank = ColoredBox(
    color: AppColors.surfaceAlt,
    child: Center(
        child: Icon(Icons.restaurant_rounded, color: AppColors.textFaint)),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = dish.isPrivatePhoto
        ? ref.watch(cookPhotosProvider.select((a) => a.value?[dish.photo]))
        : dish.photo;
    if (url == null) return _blank;
    return Image.network(
      url,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      frameBuilder: (_, image, frame, now) =>
          frame == null && !now ? _blank : image,
      errorBuilder: (_, _, _) => _blank,
    );
  }
}

/// 메뉴 이름. 낱말 가운데에서 줄이 끊기지 않게 낱말마다 따로 둔다.
class DishName extends StatelessWidget {
  final String name;
  const DishName(this.name, {super.key});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 4, children: [
        for (final word in name.split(' '))
          Text(word,
              style: const TextStyle(
                  fontSize: AppFont.body, fontWeight: FontWeight.w700)),
      ]);
}

/// 누구 레시피인지 — 영상이면 재생, 글이면 책 그림과 채널 이름.
class DishSource extends StatelessWidget {
  final Dish dish;
  const DishSource(this.dish, {super.key});

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(
            dish.isVideo
                ? Icons.play_circle_outline_rounded
                : Icons.menu_book_rounded,
            size: 15,
            color: kCookColor),
        const Gap(5),
        Flexible(
          child: Text(dish.by,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: kCookColor,
                  fontSize: AppFont.label,
                  fontWeight: FontWeight.w700)),
        ),
      ]);
}

/// 글자만 있는 작은 버튼.
class CookAction extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const CookAction(this.label, this.color, this.onTap, {super.key});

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

/// 몇 번 해 먹을지 — 이 메뉴만 «− 1회 +»로 바꾼다. 아예 빼는 것은 «고른 것»에서 한다.
class TimesStepper extends ConsumerWidget {
  final String id;
  final int times;
  const TimesStepper(this.id, this.times, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget button(String tip, IconData icon, int by, {required bool on}) =>
        IconButton(
          tooltip: tip,
          onPressed: on
              ? () => ref.read(cookProvider.notifier).addTimes(id, by)
              : null,
          color: kCookColor,
          disabledColor: AppColors.textFaint,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
          icon: Icon(icon, size: 18),
        );
    // 숫자나 꺼진 버튼을 눌러도 뒤에 있는 줄이 눌려 레시피가 열리지 않게 한다.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: () {},
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        button('덜 하기', Icons.remove_rounded, -1, on: times > 1),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Text('$times회',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: kCookColor,
                  fontSize: AppFont.label,
                  fontWeight: FontWeight.w800)),
        ),
        button('더 하기', Icons.add_rounded, 1, on: times < CookPlan.maxTimes),
      ]),
    );
  }
}

/// 바꾸고 «되돌리기»를 띄운다. 누르면 바꾸기 전 [old] 로 돌아간다.
void changeWithUndo(BuildContext context, CookController ctl, CookPlan old,
    String done, VoidCallback change) {
  change();
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text(done),
      persist: false, // 버튼이 있으면 안 사라지는 것이 기본값이라 목록을 계속 가린다
      action:
          SnackBarAction(label: '되돌리기', onPressed: () => ctl.restore(old)),
    ));
}

/// 아직 고른 것이 없을 때 — 추천으로 바로 채울 수 있게 한다.
class CookEmpty extends ConsumerWidget {
  final IconData icon;
  final String message;
  const CookEmpty({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context, WidgetRef ref) => GlassCard(
        child: Column(children: [
          EmptyState(icon: icon, message: message),
          CookAction('추천 메뉴 담기', kCookColor,
              ref.read(cookProvider.notifier).addStarter),
        ]),
      );
}
