import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

import '../format/formatters.dart';
import '../theme/app_theme.dart';

/// 추이 그래프의 선 하나 — 날짜(그날 자정) → 값.
class TrendSeries {
  final String label;
  final Color color;
  final Map<DateTime, double> points;
  const TrendSeries(this.label, this.color, this.points);
}

/// 날짜별 추이 선그래프 — 콘텐츠 메뉴(Shorts 채널·블로그 방문자·수수료)가 같이 쓴다.
/// 위에 범례, 마우스를 올리면 그날 값들. 기록이 없는 날은 선을 잇기만 한다.
class TrendChart extends StatelessWidget {
  final List<TrendSeries> series;

  /// 세로축·툴팁 숫자 표기. 기본은 «1.2만».
  final String Function(double v)? format;

  /// 세로축을 0 부터 — 방문자·클릭처럼 하루치 숫자는 true,
  /// 구독자처럼 쌓이는 숫자는 false 로 두어야 변화가 보인다.
  final bool fromZero;
  final double height;

  const TrendChart({
    super.key,
    required this.series,
    this.format,
    this.fromZero = true,
    this.height = 190,
  });

  String _f(double v) => format?.call(v) ?? Won.compact(v);

  static int _days(DateTime a, DateTime b) =>
      (b.difference(a).inHours / 24).round();

  @override
  Widget build(BuildContext context) {
    final live = series.where((s) => s.points.isNotEmpty).toList();
    if (live.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text('아직 쌓인 기록이 없어요. 매일 한 줄씩 쌓입니다.',
              style: TextStyle(
                  color: AppColors.textFaint, fontSize: AppFont.caption)),
        ),
      );
    }
    final days = {for (final s in live) ...s.points.keys}.toList()..sort();
    final first = days.first;
    final span = _days(first, days.last).toDouble();
    final values = [for (final s in live) ...s.points.values];
    var lo = values.reduce((a, b) => a < b ? a : b);
    var hi = values.reduce((a, b) => a > b ? a : b);
    final pad = hi > lo ? (hi - lo) * 0.15 : (hi.abs() * 0.1 + 1);
    lo = fromZero ? 0 : (lo - pad).clamp(0, double.infinity).toDouble();
    hi = hi + pad;
    // 눈금은 1·2·5×10ⁿ 간격 — «2, 5, 7» 같은 어색한 숫자가 안 나오게 끝을 맞춘다.
    final step = _niceStep((hi - lo) / 4);
    lo = (lo / step).floorToDouble() * step;
    hi = (hi / step).ceilToDouble() * step;
    final xStep = span <= 6 ? 1.0 : (span / 5).ceilToDouble();
    final dots = days.length <= 20;

    final chart = LineChart(LineChartData(
      minX: 0,
      maxX: span == 0 ? 1 : span,
      minY: lo,
      maxY: hi,
      lineBarsData: [
        for (final s in live)
          LineChartBarData(
            spots: [
              for (final e in (s.points.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key))))
                FlSpot(_days(first, e.key).toDouble(), e.value),
            ],
            color: s.color,
            barWidth: 2.2,
            isCurved: false,
            dotData: FlDotData(
              show: dots,
              getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                  radius: 2.6, color: s.color, strokeWidth: 0),
            ),
            belowBarData: BarAreaData(
                show: live.length == 1,
                color: s.color.withValues(alpha: 0.10)),
          ),
      ],
      gridData: FlGridData(
        drawVerticalLine: false,
        horizontalInterval: step,
        getDrawingHorizontalLine: (_) =>
            const FlLine(color: AppColors.border, strokeWidth: 1),
      ),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles:
            const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 44,
            interval: step,
            getTitlesWidget: (v, meta) => SideTitleWidget(
              meta: meta,
              child: Text(_f(v),
                  style: const TextStyle(
                      color: AppColors.textFaint, fontSize: AppFont.micro)),
            ),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 24,
            interval: xStep,
            getTitlesWidget: (v, meta) {
              if (v != v.roundToDouble() || v > span) {
                return const SizedBox.shrink();
              }
              final d = first.add(Duration(days: v.round()));
              return SideTitleWidget(
                meta: meta,
                child: Text('${d.month}/${d.day}',
                    style: const TextStyle(
                        color: AppColors.textFaint, fontSize: AppFont.micro)),
              );
            },
          ),
        ),
      ),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (_) => AppColors.surfaceAlt,
          tooltipBorder: const BorderSide(color: AppColors.border),
          fitInsideHorizontally: true,
          fitInsideVertically: true,
          getTooltipItems: (spots) => [
            for (var i = 0; i < spots.length; i++)
              LineTooltipItem(
                '${i == 0 ? '${_md(first, spots[i].x)}\n' : ''}'
                '${live[spots[i].barIndex].label} ${_f(spots[i].y)}',
                TextStyle(
                    color: live[spots[i].barIndex].color,
                    fontSize: AppFont.caption,
                    height: 1.5,
                    fontWeight: FontWeight.w700),
              ),
          ],
        ),
      ),
    ));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (live.length > 1) ...[
          Wrap(spacing: 14, runSpacing: 4, children: [
            for (final s in live) _legend(s.color, s.label),
          ]),
          const Gap(12),
        ],
        SizedBox(height: height, child: chart),
      ],
    );
  }

  static double _niceStep(double raw) {
    if (raw <= 0) return 1;
    var mag = 1.0;
    while (mag * 10 <= raw) {
      mag *= 10;
    }
    while (mag > raw) {
      mag /= 10;
    }
    for (final m in const [1, 2, 5, 10]) {
      if (m * mag >= raw) return (m * mag).clamp(1, double.infinity).toDouble();
    }
    return mag * 10;
  }

  static String _md(DateTime first, double x) {
    final d = first.add(Duration(days: x.round()));
    return '${d.month}월 ${d.day}일';
  }

  Widget _legend(Color c, String label) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
                color: c, borderRadius: BorderRadius.circular(3))),
        const Gap(5),
        Text(label,
            style: const TextStyle(
                fontSize: AppFont.micro,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary)),
      ]);
}
