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

/// 부동산 › 성공사례 (success_cases, 0106).
///
/// 왜 (2026-12-29 사용자: «공주가 1억이하 임반장 그리고 금강작가님꺼도 찾아서 성공사례 탭 만들어서 분류별로 넣어줘 참고하게»):
/// 단타 사례는 재개발 빌라 «살 때 단계 → 판 시점»만 보는 표라, 다가구 월세·공주가 1억 이하 같은 유형은 따로 모은다.
/// 위 칩으로 분류를 고르고, 카드마다 실투자와 월 순수익·세전 수익을 맨 앞에 둔다.
class SuccessCasesView extends ConsumerStatefulWidget {
  const SuccessCasesView({super.key});

  @override
  ConsumerState<SuccessCasesView> createState() => _SuccessCasesViewState();
}

class _SuccessCasesViewState extends ConsumerState<SuccessCasesView> {
  String? _cat; // null = 전체

  @override
  Widget build(BuildContext context) {
    return ref.watch(successCasesProvider).when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.emoji_events_rounded,
                message: '성공사례가 아직 없어요.\n오른쪽 위 «사례»로 추가하세요.',
              );
            }
            // 분류는 처음 나온 순서대로(사례가 많은 분류가 먼저 오게 건수로 정렬)
            final counts = <String, int>{};
            for (final c in items) {
              counts[c.category] = (counts[c.category] ?? 0) + 1;
            }
            final cats = counts.keys.toList()
              ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
            final shown = _cat == null
                ? items
                : items.where((c) => c.category == _cat).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ChoicePill(
                    label: '전체 ${items.length}',
                    selected: _cat == null,
                    color: AppColors.gold,
                    onTap: () => setState(() => _cat = null),
                  ),
                  for (final c in cats)
                    ChoicePill(
                      label: '$c ${counts[c]}',
                      selected: _cat == c,
                      color: AppColors.gold,
                      onTap: () => setState(() => _cat = c),
                    ),
                ]),
                const Gap(16),
                if (_cat == null)
                  for (final c in cats) ...[
                    SectionHeader(c),
                    _Grid(items.where((x) => x.category == c).toList()),
                    const Gap(20),
                  ]
                else
                  _Grid(shown),
              ],
            );
          },
        );
  }
}

class _Grid extends StatelessWidget {
  final List<SuccessCase> items;
  const _Grid(this.items);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final two = c.maxWidth >= 900;
        final w = two ? (c.maxWidth - 16) / 2 : c.maxWidth;
        return Wrap(spacing: 16, runSpacing: 16, children: [
          for (final s in items) SizedBox(width: w, child: _CaseCard(s)),
        ]);
      });
}

class _CaseCard extends ConsumerStatefulWidget {
  final SuccessCase s;
  const _CaseCard(this.s);

  @override
  ConsumerState<_CaseCard> createState() => _CaseCardState();
}

class _CaseCardState extends ConsumerState<_CaseCard> {
  bool _open = false;

  Map<String, dynamic> _initial(SuccessCase s) {
    num? won(double v) => v > 0 ? v.round() : null;
    return {
      'category': s.category,
      'title': s.title,
      'who': s.who,
      'url': s.url,
      'posted_on': s.postedOn?.toIso8601String().substring(0, 10),
      'region': s.region,
      'property_type': s.propertyType,
      'buy_way': s.buyWay,
      'strategy': s.strategy,
      'official_price': won(s.officialPrice),
      'buy_price': won(s.buyPrice),
      'invest': won(s.invest),
      'sell_price': won(s.sellPrice),
      'monthly_cashflow': won(s.monthlyCashflow),
      'profit': won(s.profit),
      'hold_months': s.holdMonths,
      'summary': s.summary,
      'lesson': s.lesson,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    String months(double m) =>
        m == m.roundToDouble() ? '${m.round()}개월' : '${m.toStringAsFixed(1)}개월';
    final pills = <Widget>[
      if (s.propertyType != null) Pill(s.propertyType!, color: AppColors.violet),
      if (s.buyWay != null) Pill(s.buyWay!, color: AppColors.sky),
      if (s.strategy != null) Pill(s.strategy!, color: AppColors.gold),
      if (s.holdMonths != null) Pill(months(s.holdMonths!), color: AppColors.sky),
    ];
    final money = <(String, double)>[
      if (s.officialPrice > 0) ('공주가', s.officialPrice),
      if (s.buyPrice > 0) ('매수', s.buyPrice),
      if (s.invest > 0) ('실투자', s.invest),
      if (s.sellPrice > 0) ('매도', s.sellPrice),
      if (s.monthlyCashflow > 0) ('월 순수익', s.monthlyCashflow),
      if (s.profit > 0) ('세전 수익', s.profit),
    ];
    final by = [
      if (s.who != null) s.who!,
      if (s.region != null) s.region!,
      if (s.postedOn != null) Dates.ymd(s.postedOn!),
    ];
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text(s.title,
                style: const TextStyle(
                    fontSize: AppFont.section, fontWeight: FontWeight.w700)),
          ),
          RecordMenu(
            onEdit: () => editBuiltinRecord(context, ref, successCaseSpec,
                initial: _initial(s), id: s.id),
            onDelete: () => deleteBuiltinRecord(
                context, ref, successCaseSpec, s.id,
                name: s.title),
          ),
        ]),
        if (by.isNotEmpty) ...[
          const Gap(2),
          Wrap(spacing: 12, children: [
            for (final b in by)
              Text(b,
                  style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppFont.caption)),
          ]),
        ],
        if (pills.isNotEmpty) ...[
          const Gap(10),
          Wrap(spacing: 6, runSpacing: 6, children: pills),
        ],
        if (money.isNotEmpty) ...[
          const Gap(12),
          Wrap(spacing: 20, runSpacing: 8, children: [
            for (final (label, v) in money)
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label,
                    style: const TextStyle(
                        color: AppColors.textFaint, fontSize: AppFont.caption)),
                Text(Won.compact(v),
                    style: TextStyle(
                        fontSize: AppFont.body,
                        fontWeight: FontWeight.w700,
                        color: label == '월 순수익' || label == '세전 수익'
                            ? AppColors.primary
                            : AppColors.textPrimary)),
              ]),
          ]),
        ],
        if (s.summary != null) ...[
          const Gap(12),
          Text(s.summary!,
              maxLines: _open ? null : 4,
              overflow: _open ? null : TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppFont.label, height: 1.55)),
        ],
        if (_open && s.lesson != null) ...[
          const Gap(10),
          Text(s.lesson!,
              style: const TextStyle(
                  color: AppColors.gold, fontSize: AppFont.label, height: 1.5)),
        ],
        Row(children: [
          if ((s.summary ?? '').length > 80 || s.lesson != null)
            TextButton(
              onPressed: () => setState(() => _open = !_open),
              child: Text(_open ? '접기' : '자세히',
                  style: const TextStyle(fontSize: AppFont.label)),
            ),
          if (s.url != null)
            TextButton.icon(
              onPressed: () =>
                  launchUrl(Uri.parse(s.url!), webOnlyWindowName: '_blank'),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('원문', style: TextStyle(fontSize: AppFont.label)),
            ),
        ]),
      ]),
    );
  }
}
