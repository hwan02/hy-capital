import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/edit/builtin_crud.dart';
import '../../core/edit/builtin_specs.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';

/// 부동산 › 단타 사례 (flip_cases, 0095).
///
/// 왜 (2026-12-10 사용자: «자료실에 정리해주지 말고 따로 탭을 파서 정리해줘»):
/// 자료실은 글 묶음이라 사례끼리 «언제 사서 언제 팔았나»와 숫자를 나란히 못 본다.
/// 카드마다 «살 때 단계 → 판 시점»을 맨 앞에 둔다 — 사례들의 공통점이 «다음 단계 직전에 판다»라서.
class FlipCasesView extends ConsumerWidget {
  const FlipCasesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(flipCasesProvider).when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.trending_up_rounded,
                message: '단타 사례가 아직 없어요.\n오른쪽 위 «사례»로 추가하세요.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Summary(items),
                const Gap(16),
                LayoutBuilder(builder: (context, c) {
                  final two = c.maxWidth >= 900;
                  final w = two ? (c.maxWidth - 16) / 2 : c.maxWidth;
                  return Wrap(spacing: 16, runSpacing: 16, children: [
                    for (final f in items)
                      SizedBox(width: w, child: _CaseCard(f)),
                  ]);
                }),
              ],
            );
          },
        );
  }
}

class _Summary extends StatelessWidget {
  final List<FlipCase> items;
  const _Summary(this.items);

  @override
  Widget build(BuildContext context) {
    final months = [
      for (final f in items)
        if (f.holdMonths != null && f.holdMonths! > 0) f.holdMonths!
    ];
    final profits = [
      for (final f in items)
        if (f.profit > 0) f.profit
    ]..sort();
    final avgMonths =
        months.isEmpty ? null : months.reduce((a, b) => a + b) / months.length;
    return GlassCard(
      accent: AppColors.primary,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 24, runSpacing: 8, children: [
          _stat('사례', '${items.length}건'),
          if (avgMonths != null)
            _stat('평균 보유', '${avgMonths.toStringAsFixed(1)}개월'),
          if (profits.isNotEmpty)
            _stat(
                '세전 수익',
                profits.length == 1
                    ? Won.compact(profits.first)
                    : '${Won.compact(profits.first)} ~ ${Won.compact(profits.last)}'),
        ]),
        const Gap(10),
        const Text(
          '살 때 단계와 판 시점을 같이 본다. 다음 단계(승인고시, 조합설립인가)가 나기 직전에 판 사례가 많다.',
          style: TextStyle(
              color: AppColors.textSecondary, fontSize: AppFont.label),
        ),
      ]),
    );
  }

  Widget _stat(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: AppFont.caption)),
          const Gap(2),
          Text(value,
              style: const TextStyle(
                  fontSize: AppFont.title, fontWeight: FontWeight.w700)),
        ],
      );
}

class _CaseCard extends ConsumerStatefulWidget {
  final FlipCase f;
  const _CaseCard(this.f);

  @override
  ConsumerState<_CaseCard> createState() => _CaseCardState();
}

class _CaseCardState extends ConsumerState<_CaseCard> {
  bool _open = false;

  Map<String, dynamic> _initial(FlipCase f) {
    String? ymd(DateTime? d) => d?.toIso8601String().substring(0, 10);
    num? won(double v) => v > 0 ? v.round() : null;
    return {
      'title': f.title,
      'who': f.who,
      'course': f.course,
      'source': f.source,
      'url': f.url,
      'zone': f.zone,
      'zone_kind': f.zoneKind,
      'stage_at_buy': f.stageAtBuy,
      'exit_point': f.exitPoint,
      'buy_way': f.buyWay,
      'owner': f.owner,
      'official_price': won(f.officialPrice),
      'buy_price': won(f.buyPrice),
      'sell_price': won(f.sellPrice),
      'profit': won(f.profit),
      'hold_months': f.holdMonths,
      'bought_on': ymd(f.boughtOn),
      'sold_on': ymd(f.soldOn),
      'lesson': f.lesson,
      'detail': f.detail,
    };
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    String months(double m) =>
        m == m.roundToDouble() ? '${m.round()}개월' : '${m.toStringAsFixed(1)}개월';
    final pills = <Widget>[
      if (f.zoneKind != null) Pill(f.zoneKind!, color: AppColors.violet),
      if (f.owner != null) Pill(f.owner!, color: AppColors.gold),
      if (f.buyWay != null) Pill(f.buyWay!, color: AppColors.sky),
      if (f.holdMonths != null) Pill(months(f.holdMonths!), color: AppColors.sky),
      if (f.profit > 0)
        Pill('세전 ${Won.compact(f.profit)}', color: AppColors.primary),
    ];
    final prices = [
      if (f.officialPrice > 0) '공시가 ${Won.compact(f.officialPrice)}',
      if (f.buyPrice > 0) '매수 ${Won.compact(f.buyPrice)}',
      if (f.sellPrice > 0) '매도 ${Won.compact(f.sellPrice)}',
    ];
    final by = [
      if (f.who != null) f.who!,
      if (f.course != null) f.course!,
      if (f.source != null) f.source!,
    ];
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text(f.title,
                style: const TextStyle(
                    fontSize: AppFont.section, fontWeight: FontWeight.w700)),
          ),
          RecordMenu(
            onEdit: () => editBuiltinRecord(context, ref, flipCaseSpec,
                initial: _initial(f), id: f.id),
            onDelete: () => deleteBuiltinRecord(
                context, ref, flipCaseSpec, f.id,
                name: f.title),
          ),
        ]),
        if (by.isNotEmpty) ...[
          const Gap(2),
          Text(by.join('  |  '),
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: AppFont.caption)),
        ],
        if (pills.isNotEmpty) ...[
          const Gap(10),
          Wrap(spacing: 6, runSpacing: 6, children: pills),
        ],
        if (f.zone != null) ...[
          const Gap(12),
          _line('구역', f.zone!),
        ],
        if (f.stageAtBuy != null || f.exitPoint != null) ...[
          const Gap(6),
          _line('살 때 → 판 시점',
              '${f.stageAtBuy ?? '?'}  →  ${f.exitPoint ?? '?'}'),
        ],
        if (prices.isNotEmpty) ...[
          const Gap(6),
          _line('금액', prices.join('  →  ')),
        ],
        if (f.lesson != null) ...[
          const Gap(12),
          Text(f.lesson!,
              style: const TextStyle(fontSize: AppFont.body, height: 1.5)),
        ],
        if (f.detail != null) ...[
          const Gap(10),
          Text(f.detail!,
              maxLines: _open ? null : 3,
              overflow: _open ? null : TextOverflow.ellipsis,
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppFont.label,
                  height: 1.5)),
          TextButton(
            onPressed: () => setState(() => _open = !_open),
            child: Text(_open ? '접기' : '자세히',
                style: const TextStyle(fontSize: AppFont.label)),
          ),
        ],
        if (f.url != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(f.url!),
                  webOnlyWindowName: '_blank'),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('원문',
                  style: TextStyle(fontSize: AppFont.label)),
            ),
          ),
      ]),
    );
  }

  Widget _line(String label, String value) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label,
                style: const TextStyle(
                    color: AppColors.textFaint, fontSize: AppFont.label)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: AppFont.label, height: 1.4)),
          ),
        ],
      );
}
