import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../core/widgets/trend_chart.dart';
import '../../models/models.dart';
import 'shorts_uploads.dart';

/// 네이버 블로그 둘 — 순서·아이디는 scripts/content_sync.py BLOGS 와 같게.
class _Blog {
  final String id;
  final String name;
  final String about;
  final Color color;
  const _Blog(this.id, this.name, this.about, this.color);
}

const _blogs = [
  _Blog('fit_check', '핏체크', 'FIT CHECK Closet · 패션', AppColors.sky),
  _Blog('ssh6582', '핑펜', '미식여행가 핑펜 · 여행·맛집', AppColors.gold),
];

_Blog _blogOf(String id) => _blogs.firstWhere((b) => b.id == id,
    orElse: () => _Blog(id, id, '', AppColors.textSecondary));

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 콘텐츠 › 블로그 — fit_check(패션)·핑펜(여행) 방문자·이웃 추이와 수수료 수익.
///
/// blog_stats·blog_revenue(0090). 방문자는 로그인 없이 받는 공개 숫자(매일 Actions + 이 맥),
/// 수수료는 브랜드커넥트 실적(이 맥 launchd, 블로그 프로필 «읽기만»).
class BlogTab extends ConsumerWidget {
  const BlogTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats =
        ref.watch(blogStatsProvider).asData?.value ?? const <BlogStat>[];
    final revenue =
        ref.watch(blogRevenueProvider).asData?.value ?? const <BlogRevenue>[];
    final today = _today();
    final month = DateTime(today.year, today.month);

    final todayVisitors = stats
        .where((s) => _sameDay(s.day, today))
        .fold<int>(0, (a, s) => a + (s.visitors ?? 0));
    final monthVisitors = stats
        .where((s) => !s.day.isBefore(month))
        .fold<int>(0, (a, s) => a + (s.visitors ?? 0));
    final neighbors = _blogs.fold<int>(
        0, (a, b) => a + (_latest(stats, b.id, (s) => s.neighbors) ?? 0));
    final monthCommission = revenue
        .where((r) => !r.day.isBefore(month))
        .fold<double>(0, (a, r) => a + r.commission);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 블로그에 걸린 예약 발행 — 맥(scripts/upload_board.py BLOGS)이 올린다. 12/09
        const SectionHeader('걸린 예약', subtitle: '누르면 상세 · 맥이 5분마다 올림'),
        const Gap(10),
        const UploadBoardList(blogs: true),
        const Gap(20),
        ResponsiveGrid(minTileWidth: 150, children: [
          StatTile(
              label: '오늘 방문자',
              value: '${Won.compact(todayVisitors)}명',
              icon: Icons.person_rounded,
              color: AppColors.sky),
          StatTile(
              label: '이번 달 방문자',
              value: '${Won.compact(monthVisitors)}명',
              icon: Icons.groups_rounded,
              color: AppColors.violet),
          StatTile(
              label: '이웃',
              value: '${Won.compact(neighbors)}명',
              icon: Icons.favorite_rounded,
              color: AppColors.rose),
          StatTile(
              label: '이번 달 예상 수익',
              value: '${Won.compact(monthCommission)}원',
              icon: Icons.payments_rounded,
              color: AppColors.gold),
        ]),
        const Gap(18),
        ResponsiveGrid(minTileWidth: 320, children: [
          for (final b in _blogs) _BlogCard(b, stats, revenue),
        ]),
        const Gap(20),
        _VisitorTrend(stats),
        const Gap(20),
        _RevenueCard(revenue),
      ],
    );
  }
}

/// 그 블로그에서 값이 있는 가장 최근 날의 값.
int? _latest(List<BlogStat> stats, String blog, int? Function(BlogStat) f) {
  for (final s in stats.reversed) {
    if (s.blog == blog && f(s) != null) return f(s);
  }
  return null;
}

class _BlogCard extends StatelessWidget {
  final _Blog b;
  final List<BlogStat> stats;
  final List<BlogRevenue> revenue;
  const _BlogCard(this.b, this.stats, this.revenue);

  @override
  Widget build(BuildContext context) {
    final today = _today();
    final mine = stats.where((s) => s.blog == b.id).toList();
    int? on(DateTime d) =>
        mine.where((s) => _sameDay(s.day, d)).firstOrNull?.visitors;
    final month = DateTime(today.year, today.month);
    final rev = revenue.where((r) => r.blog == b.id && !r.day.isBefore(month));
    final clicks = rev.fold<int>(0, (a, r) => a + r.clicks);
    final commission = rev.fold<double>(0, (a, r) => a + r.commission);

    return GlassCard(
      accent: b.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Text(b.name,
                        style: const TextStyle(
                            fontSize: AppFont.section,
                            fontWeight: FontWeight.w800)),
                    const Gap(8),
                    Pill(b.id, color: b.color),
                  ]),
                  const Gap(3),
                  Text(b.about,
                      style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppFont.caption)),
                ],
              ),
            ),
            IconButton(
              tooltip: '블로그 열기',
              visualDensity: VisualDensity.compact,
              onPressed: () => launchUrl(
                  Uri.parse('https://blog.naver.com/${b.id}'),
                  mode: LaunchMode.externalApplication,
                  webOnlyWindowName: '_blank'),
              icon: Icon(Icons.open_in_new_rounded, size: 18, color: b.color),
            ),
          ]),
          const Gap(14),
          Wrap(spacing: 20, runSpacing: 12, children: [
            _metric('오늘', on(today), '명'),
            _metric('어제', on(today.subtract(const Duration(days: 1))), '명'),
            _metric('누적', _latest(stats, b.id, (s) => s.totalVisitors), '명'),
            _metric('이웃', _latest(stats, b.id, (s) => s.neighbors), '명'),
            _metric('글', _latest(stats, b.id, (s) => s.posts), '개'),
          ]),
          const Divider(height: 26, color: AppColors.border),
          Text(
              '이번 달 수수료  클릭 ${Won.compact(clicks)} · '
              '예상 수익 ${Won.compact(commission)}원',
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppFont.label,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _metric(String label, int? v, String unit) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: AppFont.caption)),
          const Gap(3),
          Text(v == null ? '-' : '${Won.compact(v)}$unit',
              style: const TextStyle(
                  fontSize: AppFont.body, fontWeight: FontWeight.w800)),
        ],
      );
}

/// 기간 고르기 칩 — 14일·30일·90일·전체(받아 둔 180일).
Widget _rangePills(int days, ValueChanged<int> onPick) =>
    Wrap(spacing: 6, runSpacing: 6, children: [
      for (final d in const [14, 30, 90, 0])
        ChoicePill(
            label: d == 0 ? '전체' : '$d일',
            color: AppColors.textSecondary,
            selected: days == d,
            onTap: () => onPick(d)),
    ]);

bool _inRange(DateTime day, int days) =>
    days == 0 || !day.isBefore(_today().subtract(Duration(days: days - 1)));

class _VisitorTrend extends StatefulWidget {
  final List<BlogStat> stats;
  const _VisitorTrend(this.stats);

  @override
  State<_VisitorTrend> createState() => _VisitorTrendState();
}

class _VisitorTrendState extends State<_VisitorTrend> {
  int _metric = 0; // 0=방문자 · 1=이웃 · 2=글
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    int? pick(BlogStat s) => switch (_metric) {
          0 => s.visitors,
          1 => s.neighbors,
          _ => s.posts,
        };
    final series = [
      for (final b in _blogs)
        TrendSeries(b.name, b.color, {
          for (final s in widget.stats)
            if (s.blog == b.id && pick(s) != null && _inRange(s.day, _days))
              s.day: pick(s)!.toDouble(),
        }),
    ];
    return GlassCard(
      accent: AppColors.sky,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('방문자 추이',
              subtitle: '방문자는 하루 단위, 이웃·글 수는 그날 읽은 값'),
          const Gap(14),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (i, label) in [(0, '방문자'), (1, '이웃'), (2, '글 수')])
              ChoicePill(
                  label: label,
                  color: AppColors.sky,
                  selected: _metric == i,
                  onTap: () => setState(() => _metric = i)),
          ]),
          const Gap(8),
          _rangePills(_days, (d) => setState(() => _days = d)),
          const Gap(16),
          TrendChart(series: series, fromZero: _metric == 0),
        ],
      ),
    );
  }
}

class _RevenueCard extends StatefulWidget {
  final List<BlogRevenue> revenue;
  const _RevenueCard(this.revenue);

  @override
  State<_RevenueCard> createState() => _RevenueCardState();
}

class _RevenueCardState extends State<_RevenueCard> {
  bool _money = false; // false=클릭 · true=예상 수익
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final rows = widget.revenue.where((r) => _inRange(r.day, _days)).toList();
    final last = widget.revenue.isEmpty ? null : widget.revenue.last.day;

    // 블로그 × 출처(쇼핑커넥트·여행커넥트) 합계 — 아무 숫자도 없는 줄은 뺀다.
    final groups = <(String, String), List<BlogRevenue>>{};
    for (final r in rows) {
      groups.putIfAbsent((r.blog, r.source), () => []).add(r);
    }
    final lines = groups.entries
        .where((e) => e.value.any((r) => r.clicks > 0 || r.commission > 0))
        .toList()
      ..sort((a, b) => _blogs
          .indexWhere((x) => x.id == a.key.$1)
          .compareTo(_blogs.indexWhere((x) => x.id == b.key.$1)));

    // 그래프는 블로그별 하루 합(출처 합침).
    final series = [
      for (final b in _blogs)
        TrendSeries(b.name, b.color, () {
          final m = <DateTime, double>{};
          for (final r in rows.where((r) => r.blog == b.id)) {
            m[r.day] = (m[r.day] ?? 0) +
                (_money ? r.commission : r.clicks.toDouble());
          }
          return m;
        }()),
    ];
    final total = rows.fold<double>(0, (a, r) => a + r.commission);

    return GlassCard(
      accent: AppColors.gold,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader('수수료 수익',
              subtitle: '네이버 브랜드커넥트 쇼핑·여행 커넥트 실적'
                  '${last == null ? '' : ' · ${Dates.md(last)}까지'}',
              trailing: Text('${Won.compact(total)}원',
                  style: const TextStyle(
                      color: AppColors.gold,
                      fontSize: AppFont.section,
                      fontWeight: FontWeight.w800))),
          const Gap(14),
          Wrap(spacing: 6, runSpacing: 6, children: [
            ChoicePill(
                label: '클릭',
                color: AppColors.gold,
                selected: !_money,
                onTap: () => setState(() => _money = false)),
            ChoicePill(
                label: '예상 수익',
                color: AppColors.gold,
                selected: _money,
                onTap: () => setState(() => _money = true)),
          ]),
          const Gap(8),
          _rangePills(_days, (d) => setState(() => _days = d)),
          const Gap(16),
          TrendChart(
            series: series,
            format: _money ? (v) => '${Won.compact(v)}원' : null,
          ),
          if (lines.isNotEmpty) ...[
            const Gap(14),
            for (final e in lines) ...[
              const Divider(height: 20, color: AppColors.border),
              _line(e.key.$1, e.key.$2, e.value),
            ],
          ],
          const Gap(12),
          const Text(
              '예상 수익은 주문 기준이라 취소·반품이 빠지기 전 값이다. '
              '정산은 구매확정 뒤 매월 22일 확정, 다음 달 15일 지급.',
              style: TextStyle(
                  color: AppColors.textFaint,
                  fontSize: AppFont.caption,
                  height: 1.45)),
        ],
      ),
    );
  }

  Widget _line(String blog, String source, List<BlogRevenue> rs) {
    final b = _blogOf(blog);
    int sum(int Function(BlogRevenue) f) => rs.fold(0, (a, r) => a + f(r));
    final sales = rs.fold<double>(0, (a, r) => a + r.sales);
    final commission = rs.fold<double>(0, (a, r) => a + r.commission);
    return Row(children: [
      Expanded(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(b.name,
                style: TextStyle(
                    color: b.color,
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w800)),
            Pill(source, color: AppColors.textSecondary),
            Text(
                '클릭 ${Won.compact(sum((r) => r.clicks))} · '
                '주문 ${sum((r) => r.orders)} · '
                '판매 ${Won.compact(sales)}원',
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: AppFont.label)),
          ],
        ),
      ),
      const Gap(8),
      Text('${Won.compact(commission)}원',
          style: const TextStyle(
              fontSize: AppFont.body, fontWeight: FontWeight.w800)),
    ]);
  }
}
