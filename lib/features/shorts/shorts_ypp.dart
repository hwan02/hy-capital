import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../models/models.dart';
import 'shorts_uploads.dart';

/// 유튜브 수익화(YPP) 광고 수익 기준.
const _adsSubs = 1000.0, _adsViews = 10000000.0;
/// 채널 순서 — scripts/ypp_shorts.py CHANNELS 와 같게. «채널 추이»도 이 순서다.
const kYppChannels = ['생명의 순간', '요정다이어리', '정치실검', '사실은요', '포커스온', '버블망고'];

/// 채널 카드 색 — kYppChannels 순서.
const _chColors = [
  AppColors.primary, AppColors.violet, AppColors.gold, Color(0xFF14B8A6), Color(0xFF6366F1),
  Color(0xFFF97316),
];
const _subsC = AppColors.rose, _viewsC = AppColors.sky;

/// 채널 프로필 사진 — scripts/yt_public.py --avatars 가 유튜브 공개 페이지에서 web/yt/ 에 받아 둔다(이름도 거기와 같게).
/// 2026-12-16 사용자: «세모 프로필 말고 실제 그 채널의 프로필».
const _avatars = {
  '생명의 순간': 'yt/life.jpg', '요정다이어리': 'yt/fairy.jpg', '정치실검': 'yt/politics.jpg',
  '사실은요': 'yt/sasileunyo.jpg', '포커스온': 'yt/focuson.jpg',
  '버블망고': 'yt/bubblemango.jpg',
};

/// 콘텐츠 › Shorts 탭 맨 위 — 채널마다 카드 하나: 구독자·유효 Shorts 조회수(90일)를 같은 크기로 나란히,
/// 각각 수익화 목표까지 진행바와 하루·7일 증감, 오른쪽 위 수익화 % 고리.
///
/// 2026-12-13 사용자: «계정마다 구독자수» → «조회수도 중요한데 좀더 시각적으로».
/// shorts_channels 의 subscribers·views, 증감은 shorts_stats(하루 한 줄).
/// 구독자는 새로고침 때 공개 채널 페이지에서(scripts/yt_public.py), 조회수는 스튜디오(scripts/ypp_auto.py — 매일 아침 8시, 또는 조회수 칸을 누르면 그 채널만).
/// «Shorts 조회수(90일)» 칸을 눌러 맥이 스튜디오에서 그 채널 조회수만 읽는 중·실패.
enum YppViewsState { busy, failed }

class YppProgressCard extends ConsumerWidget {
  /// «유튜브 채널» 제목 옆 버튼(새로고침) — ShortsScreen 이 준다.
  final Widget? action;

  /// 채널 이름 → 조회수 읽기 상태(없으면 null). 2026-12-22 주인: «Shorts 조회수(90일)는 클릭하면 그것만 가져오는 걸로
  /// 하자. 못 가져오면 조그맣게 실패 이렇게 뜨게 해줘».
  final YppViewsState? Function(String name)? viewsState;
  final void Function(String name)? onViewsTap;
  const YppProgressCard({super.key, this.action, this.viewsState, this.onViewsTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(shortsProvider).asData?.value ??
        const <ShortsChannel>[];
    final stats = ref.watch(shortsStatsProvider).asData?.value ?? const <ShortsStat>[];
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
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // 제목 옆엔 새로고침 버튼 하나(12/13 «유튜브 채널 옆에 리셋 버튼 하나»). 채널 예약은 카드를 누른다.
        SectionHeader('유튜브 채널', trailing: action),
        const Gap(10),
        ResponsiveGrid(
          minTileWidth: 300,
          children: [
            for (final c in channels)
              _ChannelCard(
                _Ypp(c, stats.where((s) => s.channel == c.name).toList()),
                color: _chColors[rank(c) % _chColors.length],
                // 카드를 누르면 그 채널에 걸린 예약(Shorts «예약»과 같은 시트) — 2026-12-09
                onTap: () => showUploadSheet(context, c.name),
                viewsState: viewsState?.call(c.name),
                onViewsTap: onViewsTap == null ? null : () => onViewsTap!(c.name),
              ),
          ],
        ),
      ]),
    );
  }
}

class _Ypp {
  final ShortsChannel ch;
  final List<ShortsStat> history;
  _Ypp(this.ch, this.history);

  String get name => ch.name;
  double get subsValue => ch.subscribers.toDouble();
  double get viewsValue => ch.views.toDouble();
  DateTime? get updated => ch.statsAt;

  /// 두 조건 중 덜 찬 쪽 — 유튜브 스튜디오가 보여 주는 %와 같다.
  double get pct {
    final a = (subsValue / _adsSubs).clamp(0.0, 1.0);
    final b = (viewsValue / _adsViews).clamp(0.0, 1.0);
    return a < b ? a : b;
  }

  /// [n]일 전(그날 기록이 없으면 그 앞 가장 가까운 날, 그것도 없으면 가장 오래된 날)과 비교한 증감.
  /// 비교할 날이 없으면 null. 2026-12-18 사용자: «하루대비 얼마나 구독자수 증가했는지» — 하루와 7일을 같이 본다.
  ({int subs, int views, int days})? delta(int n) {
    if (history.isEmpty) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final since = today.subtract(Duration(days: n));
    final sorted = [...history]..sort((a, b) => a.day.compareTo(b.day));
    final older = sorted.where((s) => !s.day.isAfter(since)).toList();
    final base = older.isNotEmpty ? older.last : sorted.first;
    final days = today.difference(base.day).inDays;
    if (days <= 0) return null;
    return (subs: ch.subscribers - base.subscribers, views: ch.views - base.views, days: days);
  }
}

/// 채널 프로필 사진(동그라미). 사진이 없는 채널은 채널 색 동그라미에 ▶.
class _Avatar extends StatelessWidget {
  final String name;
  final Color color;
  const _Avatar(this.name, this.color);

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.18), shape: BoxShape.circle),
      child: Icon(Icons.play_arrow_rounded, color: color, size: 20),
    );
    final path = _avatars[name];
    if (path == null) return fallback;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 1.5)),
      child: ClipOval(
        child: Image.network(Uri.base.resolve(path).toString(),
            fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  final _Ypp c;
  final Color color;
  final VoidCallback onTap;
  final YppViewsState? viewsState;
  final VoidCallback? onViewsTap;
  const _ChannelCard(this.c,
      {required this.color, required this.onTap, this.viewsState, this.onViewsTap});

  static String _p(double v) {
    final p = v * 100;
    return '${p >= 10 ? p.toStringAsFixed(0) : p.toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final d1 = c.delta(1), d7 = c.delta(7);
    // 기록이 며칠 없으면 두 비교가 같은 날을 기준으로 한다 — 그때는 한 번만.
    final week = d7 != null && d7.days != d1?.days ? d7 : null;
    final updated = c.updated;
    return GlassCard(
      accent: color,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _Avatar(c.name, color),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w800)),
              Wrap(spacing: 8, children: [
                if (c.ch.uploads > 0)
                  Text('영상 ${c.ch.uploads}개',
                      style: const TextStyle(fontSize: AppFont.micro, color: AppColors.textFaint)),
                if (updated != null)
                  Text('조회수 ${Dates.md(updated)} 기준',
                      style: const TextStyle(fontSize: AppFont.micro, color: AppColors.textFaint)),
              ]),
            ]),
          ),
          _Ring(value: c.pct, label: _p(c.pct), color: color),
        ]),
        const Gap(14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: _Metric(
              label: '구독자',
              value: '${Won.compact(c.subsValue)}명',
              deltas: [
                if (d1 != null) (d1.subs, d1.days),
                if (week != null) (week.subs, week.days),
              ],
              color: _subsC,
            ),
          ),
          const Gap(14),
          Expanded(
            child: _Metric(
              label: 'Shorts 조회수(90일)',
              value: '${Won.compact(c.viewsValue)}회',
              deltas: [
                if (d1 != null) (d1.views, d1.days),
                if (week != null) (week.views, week.days),
              ],
              color: _viewsC,
              state: viewsState,
              onTap: viewsState == YppViewsState.busy ? null : onViewsTap,
            ),
          ),
        ]),
        const Gap(10),
        if (c.ch.latestVideo case final v?)
          _Latest(v, color: color)
        else
          Visibility.maintain(
              visible: false,
              child: _Latest(LatestVideo(id: '', title: ' ', views: 0, at: DateTime(2000)), color: color)),
      ]),
    );
  }
}

/// 가장 최근에 올린 영상 — 제목과 조회수. 누르면 그 영상.
class _Latest extends StatelessWidget {
  final LatestVideo v;
  final Color color;
  const _Latest(this.v, {required this.color});

  @override
  Widget build(BuildContext context) {
    final at = v.at;
    return Material(
      color: AppColors.surfaceAlt.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => launchUrl(Uri.parse(v.url), webOnlyWindowName: '_blank'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(at == null ? '최근 업로드' : '최근 업로드 ${Dates.md(at)}',
                    style: const TextStyle(fontSize: AppFont.micro, color: AppColors.textFaint)),
                Text(v.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: AppFont.label, fontWeight: FontWeight.w600)),
              ]),
            ),
            const Gap(10),
            Text('${Won.compact(v.views.toDouble())}회',
                style: TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.w800, color: color)),
          ]),
        ),
      ),
    );
  }
}

/// 수익화 % 고리.
class _Ring extends StatelessWidget {
  final double value;
  final String label;
  final Color color;
  const _Ring({required this.value, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 56,
        height: 56,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: value.clamp(0.0, 1.0),
              strokeWidth: 5,
              strokeCap: StrokeCap.round,
              backgroundColor: AppColors.surfaceAlt,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label,
                style: const TextStyle(fontSize: AppFont.caption, fontWeight: FontWeight.w800)),
            const Text('수익화',
                style: TextStyle(fontSize: AppFont.micro, color: AppColors.textFaint)),
          ]),
        ]),
      );
}

class _Metric extends StatelessWidget {
  final String label, value;

  /// (증감, 며칠 사이) — 1일, 7일 순.
  final List<(int, int)> deltas;
  final Color color;

  /// 누르면 이 값만 새로 읽는다(조회수 칸). 상태는 라벨 옆에 작게.
  final YppViewsState? state;
  final VoidCallback? onTap;
  const _Metric({
    required this.label,
    required this.value,
    required this.deltas,
    required this.color,
    this.state,
    this.onTap,
  });

  /// 증감 한 줄 — 왼쪽에 «1일»·«7일» 딱지. 2026-12-18 사용자: «구분좀 해줘라 시각적으로 눈에 안들어온다 1일 7일»
  /// → 줄을 나누고, 1일은 채널 색 딱지에 큰 글자, 7일은 회색 딱지에 작은 글자.
  Widget _delta(int dl, int days, {required bool main}) {
    final c = dl == 0 ? AppColors.textFaint : (dl > 0 ? AppColors.primary : AppColors.rose);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 30,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 1),
        decoration: BoxDecoration(
          color: main ? color.withValues(alpha: 0.22) : AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text('$days일',
            style: TextStyle(
                fontSize: AppFont.micro,
                fontWeight: FontWeight.w800,
                color: main ? color : AppColors.textSecondary)),
      ),
      const Gap(6),
      Flexible(
        child: Text(dl == 0 ? '0' : '${dl > 0 ? '▲' : '▼'} ${Won.compact(dl.abs().toDouble())}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: main ? AppFont.label : AppFont.caption,
                fontWeight: main ? FontWeight.w800 : FontWeight.w600,
                color: main ? c : c.withValues(alpha: 0.75))),
      ),
    ]);
  }

  Widget? _status() => switch (state) {
        YppViewsState.busy => SizedBox(
            width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.4, color: color)),
        YppViewsState.failed => const Text('실패',
            style: TextStyle(fontSize: AppFont.micro, fontWeight: FontWeight.w700, color: AppColors.rose)),
        null => onTap == null
            ? null
            : const Icon(Icons.refresh_rounded, size: 12, color: AppColors.textFaint),
      };

  @override
  Widget build(BuildContext context) {
    final status = _status();
    final box = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textSecondary)),
          ),
          if (status != null) ...[const Gap(5), status],
        ]),
        const Gap(4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value,
              style: TextStyle(fontSize: AppFont.display, fontWeight: FontWeight.w800, color: color)),
        ),
        const Gap(2),
        // 증감 줄은 늘 두 칸 높이 — 기록이 짧은 채널도 카드 크기가 같게(2026-12-22 주인: «크기좀 맞춰라 동일하게»).
        // 빈 칸은 같은 모양을 보이지 않게 그려 자리만 차지한다.
        for (var i = 0; i < 2; i++) ...[
          if (i > 0) const Gap(4),
          if (i < deltas.length)
            _delta(deltas[i].$1, deltas[i].$2, main: i == 0)
          else if (i == 0 && deltas.isEmpty)
            const Text('변화 없음',
                style: TextStyle(
                    fontSize: AppFont.label, fontWeight: FontWeight.w700, color: AppColors.textFaint))
          else
            Visibility.maintain(visible: false, child: _delta(0, 7, main: i == 0)),
        ],
      ]),
    );
    if (onTap == null && state != YppViewsState.busy) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap ?? () {}, // 읽는 중엔 눌러도 카드(예약 시트)가 열리지 않게 삼킨다
        child: box,
      ),
    );
  }
}
