import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import 'shorts_uploads.dart';

/// 유튜브 수익화(YPP) 기준 — 1단계와 광고 수익.
const _stage1Subs = 500.0, _stage1Views = 3000000.0;
const _adsSubs = 1000.0, _adsViews = 10000000.0;
/// 채널 순서 — scripts/ypp_shorts.py CHANNELS 와 같게. «채널 추이»도 이 순서다.
const kYppChannels = ['생명의 순간', '요정다이어리', '정치실검'];

/// 콘텐츠 › Shorts 탭 맨 위 — 채널별 수익화 진행을 한 번에.
///
/// shorts_channels 의 구독자(subscribers)·유효 Shorts 조회수 90일(views)을 읽는다.
/// 매일 갱신은 scripts/ypp_shorts.py(스킬 hy-ypp).
class YppProgressCard extends ConsumerWidget {
  const YppProgressCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(shortsProvider).asData?.value ??
        const <ShortsChannel>[];
    final channels = all.where((c) => c.platform == 'YouTube').toList();
    if (channels.isEmpty) return const SizedBox.shrink();
    // 채널 순서는 scripts/ypp_shorts.py CHANNELS 와 같게. 모르는 채널은 뒤로.
    int rank(ShortsChannel c) {
      final i = kYppChannels.indexOf(c.name);
      return i < 0 ? kYppChannels.length : i;
    }
    channels.sort((a, b) => rank(a).compareTo(rank(b)));
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GlassCard(
        accent: AppColors.rose,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader('유튜브 수익화',
                subtitle: '광고 수익: 구독자 1,000명, 유효 Shorts 조회수(90일) 1,000만회\n'
                    '1단계: 구독자 500명, 조회수 300만회'),
            for (final c in channels) ...[
              const Divider(height: 28, color: AppColors.border),
              // 채널 줄을 누르면 그 채널에 걸린 예약(Shorts «예약»과 같은 시트) — 2026-12-09
              InkWell(
                onTap: () => showUploadSheet(context, c.name),
                borderRadius: BorderRadius.circular(8),
                child: _YppRow(_Ypp(c)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Ypp {
  final ShortsChannel ch;
  _Ypp(this.ch);

  String get name => ch.name;
  double get subsValue => ch.subscribers.toDouble();
  double get viewsValue => ch.views.toDouble();
  DateTime? get updated => ch.statsAt;

  /// 두 조건 중 덜 찬 쪽 — 유튜브 스튜디오가 보여 주는 %와 같다.
  double pct(double s, double v) {
    final a = (subsValue / s).clamp(0.0, 1.0);
    final b = (viewsValue / v).clamp(0.0, 1.0);
    return a < b ? a : b;
  }
}

class _YppRow extends StatelessWidget {
  final _Ypp c;
  const _YppRow(this.c);

  static String _p(double v) {
    final p = v * 100;
    return '${p >= 10 ? p.toStringAsFixed(0) : p.toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final ads = c.pct(_adsSubs, _adsViews);
    final stage1 = c.pct(_stage1Subs, _stage1Views);
    final updated = c.updated;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Row(children: [
              Flexible(
                child: Text(c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: AppFont.body, fontWeight: FontWeight.w800)),
              ),
              const Gap(8),
              if (updated != null)
                Pill('${Dates.md(updated)} 기준', color: AppColors.textFaint),
              const Gap(6),
              const Pill('예약 보기 ›', color: AppColors.sky),
            ]),
          ),
          const Gap(8),
          Text(_p(ads),
              style: const TextStyle(
                  color: AppColors.rose,
                  fontSize: AppFont.section,
                  fontWeight: FontWeight.w800)),
        ]),
        const Gap(10),
        ProgressBar(value: ads, color: AppColors.rose),
        const Gap(10),
        Wrap(spacing: 20, runSpacing: 8, children: [
          _metric('구독자', '${Won.compact(c.subsValue)}명',
              c.subsValue >= _adsSubs),
          _metric('Shorts 조회수(90일)', '${Won.compact(c.viewsValue)}회',
              c.viewsValue >= _adsViews),
          _metric('1단계', _p(stage1), stage1 >= 1),
        ]),
      ],
    );
  }

  Widget _metric(String label, String value, bool met) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: AppFont.caption)),
          const Gap(3),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text(value,
                style: const TextStyle(
                    fontSize: AppFont.body, fontWeight: FontWeight.w800)),
            if (met) ...[
              const Gap(4),
              const Icon(Icons.check_circle_rounded,
                  size: 14, color: AppColors.primary),
            ],
          ]),
        ],
      );
}
