import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/trend_chart.dart';
import '../../models/models.dart';
import 'shorts_ypp.dart';

/// 채널 선 색 — kYppChannels 순서. 모르는 채널은 회색.
const _channelColors = [
  AppColors.rose, AppColors.violet, AppColors.sky, Color(0xFF14B8A6), Color(0xFF6366F1),
  Color(0xFFF97316),
];

/// 콘텐츠 › Shorts 탭 — 채널별 구독자·유효 Shorts 조회수(90일) 추이.
///
/// shorts_stats(0090)를 읽는다. 하루 한 줄은 scripts/ypp_shorts.py(스킬 hy-ypp)가
/// 수익화 숫자를 고칠 때 같이 남긴다(2026-12-09 사용자: «shorts에는 추이 볼 수 있게»).
class ShortsTrendCard extends ConsumerStatefulWidget {
  const ShortsTrendCard({super.key});

  @override
  ConsumerState<ShortsTrendCard> createState() => _ShortsTrendCardState();
}

class _ShortsTrendCardState extends ConsumerState<ShortsTrendCard> {
  bool _views = false; // false=구독자 · true=Shorts 조회수(90일)
  int _days = 30; // 0=전체

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(shortsStatsProvider).asData?.value ??
        const <ShortsStat>[];
    final now = DateTime.now();
    final since = _days == 0
        ? null
        : DateTime(now.year, now.month, now.day - _days);
    final rows =
        all.where((r) => since == null || !r.day.isBefore(since)).toList();
    final names = {for (final r in all) r.channel}.toList()
      ..sort((a, b) => _rank(a).compareTo(_rank(b)));

    final series = [
      for (final n in names)
        TrendSeries(n, _color(n), {
          for (final r in rows.where((r) => r.channel == n))
            r.day: (_views ? r.views : r.subscribers).toDouble(),
        }),
    ];

    return GlassCard(
      accent: AppColors.rose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('채널 추이'),
          const Gap(14),
          Wrap(spacing: 6, runSpacing: 6, children: [
            ChoicePill(
                label: '구독자',
                color: AppColors.rose,
                selected: !_views,
                onTap: () => setState(() => _views = false)),
            ChoicePill(
                label: 'Shorts 조회수(90일)',
                color: AppColors.rose,
                selected: _views,
                onTap: () => setState(() => _views = true)),
            const SizedBox(width: 10),
            for (final d in const [30, 90, 0])
              ChoicePill(
                  label: d == 0 ? '전체' : '$d일',
                  color: AppColors.textSecondary,
                  selected: _days == d,
                  onTap: () => setState(() => _days = d)),
          ]),
          const Gap(16),
          TrendChart(
            series: series,
            fromZero: false,
            format: (v) => Won.compact(v),
          ),
          if (rows.isNotEmpty) ...[
            const Gap(14),
            Wrap(spacing: 22, runSpacing: 10, children: [
              for (final s in series)
                if (s.points.isNotEmpty) _delta(s),
            ]),
          ],
        ],
      ),
    );
  }

  static int _rank(String name) {
    final i = kYppChannels.indexOf(name);
    return i < 0 ? kYppChannels.length : i;
  }

  static Color _color(String name) {
    final i = kYppChannels.indexOf(name);
    return i < 0 || i >= _channelColors.length
        ? AppColors.textSecondary
        : _channelColors[i];
  }

  /// 기간 안 처음 → 마지막 값과 늘어난 만큼.
  Widget _delta(TrendSeries s) {
    final e = s.points.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final last = e.last.value, diff = last - e.first.value;
    final unit = _views ? '회' : '명';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(s.label,
          style: const TextStyle(
              color: AppColors.textSecondary, fontSize: AppFont.caption)),
      const Gap(3),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${Won.compact(last)}$unit',
            style: const TextStyle(
                fontSize: AppFont.body, fontWeight: FontWeight.w800)),
        const Gap(6),
        Text('${diff >= 0 ? '+' : ''}${Won.compact(diff)}',
            style: TextStyle(
                color: diff > 0
                    ? AppColors.primary
                    : diff < 0
                        ? AppColors.rose
                        : AppColors.textFaint,
                fontSize: AppFont.caption,
                fontWeight: FontWeight.w700)),
      ]),
    ]);
  }
}
