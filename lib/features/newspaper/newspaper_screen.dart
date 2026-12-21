// 신문 — 해외 신문(나라별)과 경제 매체 주요 기사를 한국어로 (2026-12-22).
//
// 기사는 scripts/newspaper.py 가 매일 RSS·공개 헤드라인에서 받아 한국어로 옮겨
// news_items 에 넣는다. 못 가져온 매체는 news_sources.ok=false — 카드에 작게
// «못 가져옴»만 띄운다. 지표(공포탐욕·달러 인덱스·브렌트유)는 market_indicators.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../core/widgets/trend_chart.dart';
import '../../models/models.dart';

const kNewsColor = Color(0xFFF97316);

/// 매체 로고 대신 쓰는 모노그램 — (배경, 글자색, 글자, 세리프).
const _brand = <String, (Color, Color, String, bool)>{
  'nyt': (Color(0xFFF3F5FA), Color(0xFF111111), 'T', true),
  'wapo': (Color(0xFF111111), Color(0xFFF3F5FA), 'Wp', true),
  'wsj': (Color(0xFF0B0B0B), Color(0xFFF3F5FA), 'WSJ', true),
  'cnn': (Color(0xFFCC0000), Colors.white, 'CNN', false),
  'fox': (Color(0xFF003366), Colors.white, 'FOX', false),
  'houston': (Color(0xFF1C4E80), Colors.white, 'HC', true),
  'ft': (Color(0xFFFCD0B1), Color(0xFF33302E), 'FT', true),
  'times': (Color(0xFF1A1A1A), Color(0xFFF3F5FA), 'T', true),
  'reuters': (Color(0xFFFF8000), Colors.white, 'R', false),
  'ein_ru': (Color(0xFF0F4C81), Colors.white, 'EIN', false),
  'asahi': (Color(0xFFE60012), Colors.white, '朝', true),
  'yomiuri': (Color(0xFF00418F), Colors.white, '読', true),
  'nikkei': (Color(0xFF0B2C5F), Colors.white, '日経', true),
  'yahoojp': (Color(0xFFFF0033), Colors.white, 'Y!', false),
  'globaltimes': (Color(0xFFB71C1C), Colors.white, 'GT', false),
  'peoples': (Color(0xFFD32F2F), Color(0xFFFFE082), '人民', true),
  'jordantimes': (Color(0xFF007A3D), Colors.white, 'JT', true),
  'lemonde': (Color(0xFF1A1A1A), Color(0xFFF3F5FA), 'M', true),
  'figaro': (Color(0xFF163860), Colors.white, 'F', true),
  'spiegel': (Color(0xFFE64415), Colors.white, 'S', false),
  'welt': (Color(0xFF00205B), Colors.white, 'W', true),
  'guardian': (Color(0xFF052962), Colors.white, 'G', true),
  'faz': (Color(0xFF1A1A1A), Color(0xFFF3F5FA), 'FAZ', true),
  'yfinance': (Color(0xFF6001D2), Colors.white, 'Y!', false),
  'cnbc': (Color(0xFF005594), Colors.white, 'CNBC', false),
  'bloomberg': (Color(0xFF000000), Color(0xFFF3F5FA), 'B', false),
  'marketscreener': (Color(0xFF0D47A1), Colors.white, 'MS', false),
  'investing': (Color(0xFFF9A825), Color(0xFF1A1A1A), 'inv', false),
  'finviz': (Color(0xFF1E88E5), Colors.white, 'FV', false),
  'dividend': (Color(0xFF2E7D32), Colors.white, 'D', false),
  'fed': (Color(0xFF1B3A5C), Color(0xFFF5C24B), 'FED', true),
  'marketbeat': (Color(0xFF00897B), Colors.white, 'MB', false),
  'whalewisdom': (Color(0xFF204165), Colors.white, 'WW', false),
  'tipranks': (Color(0xFF2962FF), Colors.white, 'TR', false),
  'seekingalpha': (Color(0xFFFF7300), Colors.white, 'α', true),
  'marks': (Color(0xFF00573F), Colors.white, 'HM', true),
  'hk_consensus': (Color(0xFF00467F), Colors.white, '한경', false),
  'paxnet': (Color(0xFFE53935), Colors.white, 'pax', false),
  'naver_fin': (Color(0xFF03C75A), Colors.white, 'N', false),
};

/// 나라 → 국기 그리는 법(_FlagPainter)·화면 순서.
const _countries = ['미국', '영국', '러시아', '일본', '중국', '중동', '프랑스', '독일'];
const _econGroups = ['주요 기사', '연준', '종목 조사', '한국'];
const _econIcon = <String, IconData>{
  '주요 기사': Icons.trending_up_rounded,
  '연준': Icons.account_balance_rounded,
  '종목 조사': Icons.manage_search_rounded,
  '한국': Icons.flag_circle_rounded,
};

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 60) return '${math.max(1, d.inMinutes)}분 전';
  if (d.inHours < 24) return '${d.inHours}시간 전';
  if (d.inDays < 30) return '${d.inDays}일 전';
  return '${t.month}/${t.day}';
}

void _open(String url) => launchUrl(Uri.parse(url),
    mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');

class NewspaperScreen extends ConsumerStatefulWidget {
  /// 주소 #/news?tab=econ 이면 경제 탭으로 연다.
  final bool econ;
  const NewspaperScreen({super.key, this.econ = false});

  @override
  ConsumerState<NewspaperScreen> createState() => _NewspaperScreenState();
}

class _NewspaperScreenState extends ConsumerState<NewspaperScreen> {
  late int _tab = widget.econ ? 1 : 0; // 0 해외 신문, 1 경제
  String? _country; // null = 전체

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(newsItemsProvider);
    final sources = ref.watch(newsSourcesProvider).asData?.value ?? const <NewsSource>[];
    final byId = {for (final s in sources) s.source: s};
    final latest = sources.isEmpty
        ? null
        : sources.map((s) => s.checkedAt).reduce((a, b) => a.isAfter(b) ? a : b);

    return ModulePage(
      title: '신문',
      icon: Icons.newspaper_rounded,
      color: kNewsColor,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ModuleTab(
                label: '해외 신문',
                icon: Icons.public_rounded,
                color: kNewsColor,
                selected: _tab == 0,
                onTap: () => setState(() => _tab = 0)),
            ModuleTab(
                label: '경제',
                icon: Icons.show_chart_rounded,
                color: AppColors.primary,
                selected: _tab == 1,
                onTap: () => setState(() => _tab = 1)),
            if (latest != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.schedule_rounded, size: 13, color: AppColors.textFaint),
                  const Gap(4),
                  Text('${latest.month}/${latest.day} '
                      '${latest.hour.toString().padLeft(2, '0')}:'
                      '${latest.minute.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                          color: AppColors.textFaint, fontSize: AppFont.caption)),
                ]),
              ),
          ],
        ),
        const Gap(16),
        items.when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (list) {
            if (sources.isEmpty) {
              return const EmptyState(
                  icon: Icons.newspaper_rounded, message: '아직 모은 기사가 없어요.');
            }
            final bySource = <String, List<PaperItem>>{};
            for (final it in list) {
              bySource.putIfAbsent(it.source, () => []).add(it);
            }
            return _tab == 0
                ? _world(sources, bySource)
                : _econ(sources, bySource, byId);
          },
        ),
      ],
    );
  }

  Widget _world(List<NewsSource> sources, Map<String, List<PaperItem>> bySource) {
    final world = sources.where((s) => s.section == 'world').toList();
    final shown = world.where((s) => _country == null || s.grp == _country).toList();
    final okCount = world.where((s) => s.ok).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoicePill(
              label: '전체 $okCount/${world.length}',
              selected: _country == null,
              color: kNewsColor,
              onTap: () => setState(() => _country = null)),
          for (final c in _countries)
            if (world.any((s) => s.grp == c))
              _CountryPill(
                  country: c,
                  selected: _country == c,
                  onTap: () => setState(() => _country = c)),
        ]),
        const Gap(14),
        _Masonry(children: [
          for (final s in shown)
            _SourceCard(source: s, items: bySource[s.source] ?? const [], showFlag: true),
        ]),
      ],
    );
  }

  Widget _econ(List<NewsSource> sources, Map<String, List<PaperItem>> bySource,
      Map<String, NewsSource> byId) {
    final econ = sources.where((s) => s.section == 'econ').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Indicators(status: byId),
        for (final g in _econGroups)
          if (econ.any((s) => s.grp == g)) ...[
            const Gap(22),
            Row(children: [
              Icon(_econIcon[g], size: 18, color: AppColors.primary),
              const Gap(6),
              Expanded(child: SectionHeader(g)),
            ]),
            _Masonry(children: [
              for (final s in econ.where((s) => s.grp == g))
                _SourceCard(source: s, items: bySource[s.source] ?? const []),
            ]),
          ],
      ],
    );
  }
}

// ── 지표 ─────────────────────────────────────────────────

class _Indicators extends ConsumerStatefulWidget {
  final Map<String, NewsSource> status;
  const _Indicators({required this.status});

  @override
  ConsumerState<_Indicators> createState() => _IndicatorsState();
}

class _IndicatorsState extends ConsumerState<_Indicators> {
  int _days = 90;

  @override
  Widget build(BuildContext context) {
    final pts = ref.watch(marketIndicatorsProvider).asData?.value ?? const <MarketPoint>[];
    List<MarketPoint> of(String k) => pts.where((p) => p.key == k).toList();
    bool failed(String k) => widget.status['ind_$k']?.ok == false;

    final fg = _FearGreedCard(points: of('fear_greed'), failed: failed('fear_greed'));
    final dxy = _PriceCard(
        title: '달러 인덱스',
        tag: 'DXY',
        color: AppColors.sky,
        points: of('dxy'),
        days: _days,
        failed: failed('dxy'),
        url: 'https://www.cnbc.com/quotes/.DXY');
    final brent = _PriceCard(
        title: '브렌트유',
        tag: 'ICE 런던',
        unit: '\$',
        color: AppColors.gold,
        points: of('brent'),
        days: _days,
        failed: failed('brent'),
        url: 'https://www.cnbc.com/quotes/@LCO.1');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Icon(Icons.speed_rounded, size: 18, color: AppColors.primary),
          const Gap(6),
          const Expanded(child: SectionHeader('지표')),
          Wrap(spacing: 6, children: [
            for (final d in const [30, 90, 180])
              ChoicePill(
                  label: d == 30 ? '1개월' : d == 90 ? '3개월' : '6개월',
                  selected: _days == d,
                  color: AppColors.primary,
                  onTap: () => setState(() => _days = d)),
          ]),
        ]),
        const Gap(8),
        LayoutBuilder(builder: (context, c) {
          if (c.maxWidth < 760) {
            return Column(children: [fg, const Gap(12), dxy, const Gap(12), brent]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: fg),
            const Gap(12),
            Expanded(child: dxy),
            const Gap(12),
            Expanded(child: brent),
          ]);
        }),
      ],
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed();
  @override
  Widget build(BuildContext context) => const Pill('못 가져옴', color: AppColors.rose);
}

/// 지표 카드 공통 틀 — 세 카드가 줄마다 같은 높이·같은 글자 크기가 되게
/// (2026-12-22 주인 «크기 좀 맞춰라»). 제목 줄 → 큰 숫자 → 보조 줄 → 그림(150).
const _kIndVisual = 150.0;

class _IndicatorFrame extends StatelessWidget {
  final String title;
  final Widget tag;
  final String value;
  final Color color;
  final String? badge; // 큰 숫자 옆 작은 글(공포탐욕 등급)
  final List<Widget> sub;
  final Widget visual;
  final VoidCallback onTap;
  const _IndicatorFrame({
    required this.title,
    required this.tag,
    required this.value,
    required this.color,
    this.badge,
    required this.sub,
    required this.visual,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => GlassCard(
        accent: color,
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 26,
            child: Row(children: [
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: AppFont.section,
                        fontWeight: FontWeight.w800)),
              ),
              tag,
            ]),
          ),
          const Gap(8),
          SizedBox(
            height: 42,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(value,
                  style: TextStyle(
                      color: color,
                      fontSize: AppFont.hero,
                      fontWeight: FontWeight.w900,
                      height: 1.1)),
              if (badge != null) ...[
                const Gap(8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(badge!,
                      style: TextStyle(
                          color: color, fontSize: AppFont.body, fontWeight: FontWeight.w800)),
                ),
              ],
            ]),
          ),
          const Gap(4),
          SizedBox(
            height: 22,
            child: Row(children: [
              for (var i = 0; i < sub.length; i++) ...[
                if (i > 0) const Gap(12),
                sub[i],
              ],
            ]),
          ),
          const Gap(10),
          SizedBox(height: _kIndVisual, child: visual),
        ]),
      );
}

/// 보조 줄 한 칸 — «어제 45», «전일 ▲0.23%».
Widget _subCell(String name, Widget v) => Row(mainAxisSize: MainAxisSize.min, children: [
      Text(name, style: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
      const Gap(4),
      v,
    ]);

Widget _noValue() => const Center(
    child: Text('값이 아직 없어요',
        style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)));

/// CNN 공포탐욕지수 — 큰 숫자 + 등급, 아래 반원 게이지.
class _FearGreedCard extends StatelessWidget {
  final List<MarketPoint> points;
  final bool failed;
  const _FearGreedCard({required this.points, required this.failed});

  static (String, Color) rating(double v) {
    if (v < 25) return ('극단적 공포', const Color(0xFFEF4444));
    if (v < 45) return ('공포', const Color(0xFFF97316));
    if (v <= 55) return ('중립', const Color(0xFFEAB308));
    if (v <= 75) return ('탐욕', const Color(0xFF84CC16));
    return ('극단적 탐욕', const Color(0xFF22C55E));
  }

  double? _ago(int days) {
    if (points.isEmpty) return null;
    final target = points.last.day.subtract(Duration(days: days));
    MarketPoint? best;
    for (final p in points) {
      if (!p.day.isAfter(target)) best = p;
    }
    return best?.value;
  }

  @override
  Widget build(BuildContext context) {
    final v = points.isEmpty ? null : points.last.value;
    final (label, color) = v == null ? ('', AppColors.textFaint) : rating(v);
    return _IndicatorFrame(
      title: '공포탐욕지수',
      tag: failed ? const _Failed() : const Pill('CNN', color: AppColors.textSecondary),
      value: v == null ? '—' : v.round().toString(),
      color: color,
      badge: v == null ? null : label,
      sub: [
        for (final (name, d) in const [('어제', 1), ('1주 전', 7), ('1달 전', 30)])
          if (_ago(d) case final p?)
            _subCell(
                name,
                Text(p.round().toString(),
                    style: TextStyle(
                        color: rating(p).$2,
                        fontSize: AppFont.label,
                        fontWeight: FontWeight.w800))),
      ],
      visual: v == null
          ? _noValue()
          : Center(
              child: AspectRatio(aspectRatio: 2, child: CustomPaint(painter: _GaugePainter(v))),
            ),
      onTap: () => _open('https://edition.cnn.com/markets/fear-and-greed'),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double value;
  _GaugePainter(this.value);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.height * 0.16;
    final r = math.min(size.width / 2, size.height) - stroke / 2 - 2;
    final center = Offset(size.width / 2, size.height - 2);
    final rect = Rect.fromCircle(center: center, radius: r);
    const zones = [
      (0.0, 25.0, Color(0xFFEF4444)),
      (25.0, 45.0, Color(0xFFF97316)),
      (45.0, 55.0, Color(0xFFEAB308)),
      (55.0, 75.0, Color(0xFF84CC16)),
      (75.0, 100.0, Color(0xFF22C55E)),
    ];
    for (final (a, b, c) in zones) {
      final start = math.pi + math.pi * a / 100;
      final sweep = math.pi * (b - a) / 100 - 0.03;
      canvas.drawArc(
          rect,
          start + 0.015,
          sweep,
          false,
          Paint()
            ..color = c.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke);
    }
    // 바늘
    final ang = math.pi + math.pi * value.clamp(0, 100) / 100;
    final tip = center + Offset(math.cos(ang), math.sin(ang)) * (r - stroke * 0.2);
    final base = center + Offset(math.cos(ang), math.sin(ang)) * (r - stroke * 1.4);
    canvas.drawLine(
        base,
        tip,
        Paint()
          ..color = AppColors.textPrimary
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(tip, 5, Paint()..color = AppColors.textPrimary);
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.value != value;
}

/// 달러 인덱스·브렌트유 — 큰 숫자, 전일·기간 대비, 추이 선그래프.
class _PriceCard extends StatelessWidget {
  final String title;
  final String tag;
  final String unit;
  final Color color;
  final List<MarketPoint> points;
  final int days;
  final bool failed;
  final String url;
  const _PriceCard({
    required this.title,
    required this.tag,
    this.unit = '',
    required this.color,
    required this.points,
    required this.days,
    required this.failed,
    required this.url,
  });

  @override
  Widget build(BuildContext context) {
    final last = points.isEmpty ? null : points.last;
    final prev = points.length < 2 ? null : points[points.length - 2];
    final since = DateTime.now().subtract(Duration(days: days));
    final range = points.where((p) => p.day.isAfter(since)).toList();
    final first = range.isEmpty ? null : range.first;
    double? pct(MarketPoint? a) =>
        (a == null || last == null || a.value == 0) ? null : (last.value / a.value - 1) * 100;

    Widget? delta(String name, double? p) {
      if (p == null) return null;
      final up = p >= 0;
      final c = up ? AppColors.primary : AppColors.rose;
      return _subCell(
          name,
          Text('${up ? '▲' : '▼'}${p.abs().toStringAsFixed(2)}%',
              style: TextStyle(color: c, fontSize: AppFont.label, fontWeight: FontWeight.w800)));
    }

    return _IndicatorFrame(
      title: title,
      tag: failed ? const _Failed() : Pill(tag, color: color),
      value: last == null ? '—' : '$unit${last.value.toStringAsFixed(2)}',
      color: color,
      sub: [
        ?delta('전일', pct(prev)),
        ?delta(days == 30 ? '1개월' : days == 90 ? '3개월' : '6개월', pct(first)),
      ],
      visual: range.isEmpty
          ? _noValue()
          : TrendChart(
              series: [TrendSeries(title, color, {for (final p in range) p.day: p.value})],
              format: (v) => v.toStringAsFixed(1),
              fromZero: false,
              height: _kIndVisual,
            ),
      onTap: () => _open(url),
    );
  }
}

// ── 매체 카드 ─────────────────────────────────────────────

class _SourceCard extends StatelessWidget {
  final NewsSource source;
  final List<PaperItem> items;
  final bool showFlag;
  const _SourceCard({required this.source, required this.items, this.showFlag = false});

  @override
  Widget build(BuildContext context) {
    final b = _brand[source.source] ?? (AppColors.surfaceAlt, AppColors.textPrimary, source.name.characters.first, false);
    // 검정·흰색·짙은 남색 로고는 번호·줄이 배경에 묻힌다 — 그땐 신문 주황.
    final lum = b.$1.computeLuminance();
    final accent = (lum < 0.06 || lum > 0.8) ? kNewsColor : b.$1;
    final headlinesOnly = (source.note ?? '').startsWith('구글 뉴스');
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _Logo(bg: b.$1, fg: b.$2, text: b.$3, serif: b.$4),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(source.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppFont.section,
                      fontWeight: FontWeight.w800)),
              if (showFlag)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _Flag(source.grp, height: 11),
                    const Gap(5),
                    Text(source.grp,
                        style: const TextStyle(
                            color: AppColors.textFaint, fontSize: AppFont.micro)),
                  ]),
                ),
            ]),
          ),
          if (!source.ok)
            Tooltip(message: source.note ?? '', child: const _Failed())
          else if (headlinesOnly || source.note != null)
            Tooltip(
              message: source.note ?? '',
              child: const Icon(Icons.info_outline_rounded,
                  size: 15, color: AppColors.textFaint),
            ),
        ]),
        const Gap(8),
        Container(height: 2, color: accent.withValues(alpha: 0.5)),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text('못 가져옴',
                style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
          ),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.border),
          _ArticleTile(item: items[i], n: i + 1, color: accent, source: source, brand: b),
        ],
      ]),
    );
  }
}

class _ArticleTile extends StatelessWidget {
  final PaperItem item;
  final int n;
  final Color color;
  final NewsSource source;
  final (Color, Color, String, bool) brand;
  const _ArticleTile({
    required this.item,
    required this.n,
    required this.color,
    required this.source,
    required this.brand,
  });

  @override
  Widget build(BuildContext context) {
    final orig = item.titleOrig;
    final showOrig = orig != null && orig.isNotEmpty && orig != item.title;
    return InkWell(
      // 원문은 유료 안내가 뜨는 곳이 많다 — 앱 안 팝업으로 먼저 읽는다(2026-12-22 주인).
      onTap: () => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
        builder: (_) => _ArticleSheet(item: item, source: source, brand: brand, color: color),
      ),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 22,
            child: Text('$n',
                style: TextStyle(
                    color: color, fontSize: AppFont.title, fontWeight: FontWeight.w900, height: 1.1)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w700,
                      height: 1.35)),
              if ((item.summary ?? '').isNotEmpty) ...[
                const Gap(4),
                Text(item.summary!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: AppFont.label, height: 1.4)),
              ],
              const Gap(4),
              Row(children: [
                if (showOrig)
                  Expanded(
                    child: Text(orig,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: AppColors.textFaint,
                            fontSize: AppFont.micro,
                            fontStyle: FontStyle.italic)),
                  )
                else
                  const Spacer(),
                if (item.publishedAt != null) ...[
                  const Gap(8),
                  Text(_ago(item.publishedAt!),
                      style: const TextStyle(
                          color: AppColors.textFaint, fontSize: AppFont.micro)),
                ],
                const Gap(4),
                const Icon(Icons.chevron_right_rounded, size: 14, color: AppColors.textFaint),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final Color bg;
  final Color fg;
  final String text;
  final bool serif;
  const _Logo({required this.bg, required this.fg, required this.text, required this.serif});

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(text,
                style: TextStyle(
                    color: fg,
                    fontSize: text.length <= 2 ? AppFont.title : AppFont.label,
                    fontWeight: FontWeight.w900,
                    fontFamily: serif ? 'serif' : null,
                    letterSpacing: -0.3)),
          ),
        ),
      );
}

/// 두 칸(넓을 때) 엇갈려 쌓기 — 카드 높이가 매체마다 달라 격자 대신 쓴다.
class _Masonry extends StatelessWidget {
  final List<Widget> children;
  const _Masonry({required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 760 ? 2 : 1;
        if (cols == 1) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final w in children) Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
          ]);
        }
        final lanes = List.generate(cols, (_) => <Widget>[]);
        for (var i = 0; i < children.length; i++) {
          lanes[i % cols].add(Padding(padding: const EdgeInsets.only(bottom: 12), child: children[i]));
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < cols; i++) ...[
            if (i > 0) const Gap(12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: lanes[i])),
          ],
        ]);
      });
}

// ── 국기 ─────────────────────────────────────────────────

class _CountryPill extends StatelessWidget {
  final String country;
  final bool selected;
  final VoidCallback onTap;
  const _CountryPill({required this.country, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? kNewsColor.withValues(alpha: 0.18) : Colors.transparent,
            border: Border.all(
                color: selected ? kNewsColor : AppColors.border, width: selected ? 1.4 : 1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _Flag(country, height: 12),
            const Gap(6),
            Text(country,
                style: TextStyle(
                    color: selected ? kNewsColor : AppColors.textSecondary,
                    fontSize: AppFont.label,
                    fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class _Flag extends StatelessWidget {
  final String country;
  final double height;
  const _Flag(this.country, {this.height = 12});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          width: height * 1.5,
          height: height,
          child: CustomPaint(painter: _FlagPainter(country)),
        ),
      );
}

/// 이모지 국기는 웹에서 글꼴을 따로 받아야 해서 간단히 직접 그린다.
class _FlagPainter extends CustomPainter {
  final String country;
  _FlagPainter(this.country);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    Paint p(int c) => Paint()..color = Color(c);
    void hBands(List<int> cs) {
      for (var i = 0; i < cs.length; i++) {
        canvas.drawRect(Rect.fromLTWH(0, h * i / cs.length, w, h / cs.length + 0.5), p(cs[i]));
      }
    }

    void vBands(List<int> cs) {
      for (var i = 0; i < cs.length; i++) {
        canvas.drawRect(Rect.fromLTWH(w * i / cs.length, 0, w / cs.length + 0.5, h), p(cs[i]));
      }
    }

    switch (country) {
      case '미국':
        for (var i = 0; i < 7; i++) {
          canvas.drawRect(Rect.fromLTWH(0, h * i / 7, w, h / 7 + 0.5),
              p(i.isEven ? 0xFFB22234 : 0xFFFFFFFF));
        }
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.42, h * 4 / 7), p(0xFF3C3B6E));
      case '영국':
        canvas.drawRect(Offset.zero & s, p(0xFF012169));
        final wh = Paint()
          ..color = Colors.white
          ..strokeWidth = h * 0.22;
        canvas.drawLine(Offset.zero, Offset(w, h), wh);
        canvas.drawLine(Offset(w, 0), Offset(0, h), wh);
        canvas.drawRect(Rect.fromLTWH(w * 0.4, 0, w * 0.2, h), p(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.35, w, h * 0.3), p(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(w * 0.45, 0, w * 0.1, h), p(0xFFC8102E));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.42, w, h * 0.16), p(0xFFC8102E));
      case '러시아':
        hBands([0xFFFFFFFF, 0xFF0039A6, 0xFFD52B1E]);
      case '일본':
        canvas.drawRect(Offset.zero & s, p(0xFFFFFFFF));
        canvas.drawCircle(Offset(w / 2, h / 2), h * 0.3, p(0xFFBC002D));
      case '중국':
        canvas.drawRect(Offset.zero & s, p(0xFFDE2910));
        canvas.drawCircle(Offset(w * 0.2, h * 0.3), h * 0.16, p(0xFFFFDE00));
        for (final o in const [Offset(0.36, 0.12), Offset(0.42, 0.26), Offset(0.42, 0.42), Offset(0.36, 0.55)]) {
          canvas.drawCircle(Offset(w * o.dx, h * o.dy), h * 0.05, p(0xFFFFDE00));
        }
      case '중동': // 요르단
        hBands([0xFF000000, 0xFFFFFFFF, 0xFF007A3D]);
        canvas.drawPath(
            Path()
              ..moveTo(0, 0)
              ..lineTo(w * 0.5, h / 2)
              ..lineTo(0, h)
              ..close(),
            p(0xFFCE1126));
      case '프랑스':
        vBands([0xFF0055A4, 0xFFFFFFFF, 0xFFEF4135]);
      case '독일':
        hBands([0xFF000000, 0xFFDD0000, 0xFFFFCE00]);
      default:
        canvas.drawRect(Offset.zero & s, p(0xFF5D6B88));
    }
  }

  @override
  bool shouldRepaint(_FlagPainter old) => old.country != country;
}


/// 기사 팝업 — 한국어 제목, 자세한 요약, 매체와 시각, 맨 아래 작은 «원문 보기».
class _ArticleSheet extends StatelessWidget {
  final PaperItem item;
  final NewsSource source;
  final (Color, Color, String, bool) brand;
  final Color color;
  const _ArticleSheet({
    required this.item,
    required this.source,
    required this.brand,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final body = (item.detail ?? '').trim().isNotEmpty ? item.detail! : (item.summary ?? '');
    final paras = body
        .split(RegExp(r'(?<=[.!?])\s+(?=\S)'))
        .where((p) => p.trim().isNotEmpty)
        .toList();
    // 두 문장씩 한 문단으로 — 긴 글이 한 덩어리로 보이지 않게.
    final blocks = <String>[
      for (var i = 0; i < paras.length; i += 2)
        paras.skip(i).take(2).join(' '),
    ];
    final t = item.publishedAt;
    final orig = item.titleOrig;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 28),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const Gap(16),
              Row(children: [
                _Logo(bg: brand.$1, fg: brand.$2, text: brand.$3, serif: brand.$4),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(source.name,
                        style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: AppFont.body,
                            fontWeight: FontWeight.w800)),
                    if (t != null)
                      Text(
                          '${t.month}월 ${t.day}일 '
                          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}'
                          '  ${_ago(t)}',
                          style: const TextStyle(
                              color: AppColors.textFaint, fontSize: AppFont.caption)),
                  ]),
                ),
                IconButton(
                  tooltip: '닫기',
                  icon: const Icon(Icons.close_rounded, color: AppColors.textFaint),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ]),
              const Gap(16),
              Text(item.title,
                  style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppFont.display,
                      fontWeight: FontWeight.w800,
                      height: 1.35)),
              const Gap(10),
              Container(height: 3, width: 48, color: color),
              const Gap(16),
              if (blocks.isEmpty)
                const Text('공개된 설명이 없는 기사예요.',
                    style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.body))
              else
                for (final b in blocks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(b,
                        style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppFont.section,
                            height: 1.75)),
                  ),
              if (orig != null && orig.isNotEmpty && orig != item.title) ...[
                const Gap(6),
                Text(orig,
                    style: const TextStyle(
                        color: AppColors.textFaint,
                        fontSize: AppFont.caption,
                        fontStyle: FontStyle.italic)),
              ],
              const Gap(20),
              const Divider(height: 1, color: AppColors.border),
              const Gap(10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _open(item.url),
                  icon: const Icon(Icons.open_in_new_rounded, size: 13, color: AppColors.textFaint),
                  label: const Text('원문 보기',
                      style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
