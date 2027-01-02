// 돈 관리 화면이 같이 쓰는 모양 — 주머니 색·아이콘, 가릴 수 있는 금액 글자, «확인» 칸.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import 'money_math.dart';

const kMoneyColor = AppColors.gold;

/// 주머니 색 — 막대가 세 색으로 붙어 있어서 색약이어도 갈리는 셋으로 골랐다
/// (앱 기본 초록·노랑은 색약에게 거의 같은 색이다). 순위가 바뀌어도 색은 안 바뀐다.
extension MoneyPoolLook on MoneyPool {
  Color get color => switch (this) {
        MoneyPool.me => const Color(0xFF16A34A),
        MoneyPool.couple => const Color(0xFFE0559B),
        MoneyPool.biz => const Color(0xFF3B82F6),
      };

  IconData get icon => switch (this) {
        MoneyPool.me => Icons.person_rounded,
        MoneyPool.couple => Icons.favorite_rounded,
        MoneyPool.biz => Icons.storefront_rounded,
      };
}

/// 가린 금액 — 자릿수를 흘리지 않게 늘 같은 길이.
const kMoneyMask = '●●●●';

extension MoneyMaskRef on WidgetRef {
  /// build 안에서 쓰는 금액 글자. 눈 아이콘으로 가리면 점으로 바뀐다.
  String won(num v, {bool unit = true}) => watch(moneyMaskedProvider)
      ? kMoneyMask
      : '${Won.compact(v)}${unit ? '원' : ''}';
}

/// 가릴 수 있는 금액.
class WonText extends ConsumerWidget {
  final num value;
  final TextStyle? style;

  /// 끝에 «원»을 붙일지 — 표처럼 촘촘한 곳은 뺀다.
  final bool unit;
  final String prefix;
  const WonText(this.value,
      {super.key, this.style, this.unit = true, this.prefix = ''});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Text(
        '$prefix${ref.won(value, unit: unit)}',
        maxLines: 1,
        softWrap: false,
        style: style,
      );
}

const kFaint = TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption);
const kSub =
    TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label);

/// 이름 + 금액 한 쌍 — «나눈 돈 300만원».
class LabeledWon extends StatelessWidget {
  final String label;
  final num value;
  final Color? color;
  final bool unit;
  const LabeledWon(this.label, this.value,
      {super.key, this.color, this.unit = true});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: kSub),
          const Gap(6),
          WonText(value,
              unit: unit,
              style: TextStyle(
                  fontSize: AppFont.label,
                  fontWeight: FontWeight.w800,
                  color: color ?? AppColors.textPrimary)),
        ],
      );
}

/// 주머니 색 점.
class PoolDot extends StatelessWidget {
  final MoneyPool pool;
  const PoolDot(this.pool, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
            color: pool.color, borderRadius: BorderRadius.circular(3)),
      );
}

/// 그 달 그 항목의 «확인». [spent] 가 null 이면 확인 취소, [byHand] 는 직접 적은 금액.
typedef SpentSetter = void Function(BudgetItem item, double? spent,
    {bool byHand});

const kCheckW = 42.0;

/// 시트의 «확인» 칸. 확인한 뒤에 정한 돈이 바뀐 줄은 노란 빈 체크 — 누르면 맞는다.
class SpentCheck extends StatelessWidget {
  final PoolLine l;
  final SpentSetter onSpent;
  const SpentCheck(this.l, {super.key, required this.onSpent});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: l.stale
            ? '지금 금액으로 확인'
            : l.done
                ? '확인 취소'
                : '확인',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: kCheckW, height: 40),
        onPressed: () => onSpent(l.item, l.done ? null : l.planned),
        icon: Icon(
            l.stale
                ? Icons.check_circle_outline_rounded
                : l.done
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
            size: 21,
            color: l.stale
                ? AppColors.gold
                : l.done
                    ? l.item.pool.color
                    : AppColors.textFaint),
      );
}

/// 정한 돈과 다르게 보낸 줄에 붙는 «보낸 돈 75만원».
class SentNote extends StatelessWidget {
  final PoolLine l;
  const SentNote(this.l, {super.key});

  /// 붙일 게 있나.
  static bool on(PoolLine l) =>
      l.spent != null && (l.spent! - l.planned).abs() >= 1;

  @override
  Widget build(BuildContext context) => WonText(l.spent!,
      prefix: '보낸 돈 ',
      style: kFaint.copyWith(
          color: AppColors.gold, fontWeight: FontWeight.w700));
}

String monthLabel(DateTime m) => '${m.year}년 ${m.month}월';

/// 저장된 이름·메모의 가운뎃점을 띄어쓰기로 — 화면에는 «·»를 쓰지 않는다
/// (2026-12-17 «중간점? 그건 절대 쓰지마»). 저장된 글자는 그대로 둔다.
String noDot(String s) => s.replaceAll(' · ', '   ').replaceAll('·', ' ');
