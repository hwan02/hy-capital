import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/data/data_providers.dart';
import 'package:hy_capital/features/shorts/content_blog.dart';
import 'package:hy_capital/features/shorts/content_campaigns.dart';
import 'package:hy_capital/features/shorts/shorts_trend.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime ago(int d) => today.subtract(Duration(days: d));

  group('체험단 진행 상태 — 엑셀 «진행 상태(자동)» 수식과 같게', () {
    Campaign c({String? receipt, String? review, DateTime? due}) => Campaign(
        no: 1, title: '캠페인', receipt: receipt, review: review, dueOn: due);

    test('업로드완료면 마감이 지나도 완료', () {
      expect(c(review: '업로드완료', due: ago(3)).status, '완료');
    });
    test('마감이 지나고 안 올렸으면 마감지연', () {
      expect(c(receipt: '수령완료', review: '미작성', due: ago(1)).status, '마감지연');
    });
    test('받았으면 후기작성대기, 아직이면 수령/방문대기', () {
      expect(c(receipt: '수령완료', due: today).status, '후기작성대기');
      expect(c(receipt: '방문완료').status, '후기작성대기');
      expect(c(receipt: '수령대기', due: today.add(const Duration(days: 2))).status,
          '수령/방문대기');
    });
    test('남은 날', () {
      expect(c(due: today).daysLeft, 0);
      expect(c(due: today.add(const Duration(days: 3))).daysLeft, 3);
      expect(c().daysLeft, isNull);
    });
  });

  Future<void> pump(WidgetTester t, Widget child, List overrides) async {
    await t.binding.setSurfaceSize(const Size(420, 2400));
    await t.pumpWidget(ProviderScope(
      overrides: [...overrides],
      child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child))),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('체험단 탭 — 진행 중만 먼저, 마감 가까운 순', (t) async {
    await pump(t, const CampaignsTab(), [
      campaignsProvider.overrideWith((ref) async => [
            Campaign(no: 1, title: '끝난 것', review: '업로드완료', dueOn: ago(2)),
            Campaign(no: 2, title: '늦은 마감', review: '미작성',
                dueOn: today.add(const Duration(days: 9))),
            Campaign(no: 3, title: '급한 마감', review: '미작성', amount: 11000,
                dueOn: today.add(const Duration(days: 1))),
          ]),
    ]);
    expect(find.text('끝난 것'), findsNothing);
    final urgent = t.getTopLeft(find.text('급한 마감')).dy;
    final later = t.getTopLeft(find.text('늦은 마감')).dy;
    expect(urgent, lessThan(later));
    await t.tap(find.text('완료 1'));
    await t.pumpAndSettle();
    expect(find.text('끝난 것'), findsOneWidget);
  });

  testWidgets('블로그 탭 — 기록이 없어도 그려진다', (t) async {
    await pump(t, const BlogTab(), [
      blogStatsProvider.overrideWith((ref) async => const <BlogStat>[]),
      blogRevenueProvider.overrideWith((ref) async => const <BlogRevenue>[]),
    ]);
    expect(find.text('핏체크'), findsOneWidget);
    expect(find.text('핑펜'), findsOneWidget);
  });

  testWidgets('블로그 탭 — 방문자·수익 합계', (t) async {
    await pump(t, const BlogTab(), [
      blogStatsProvider.overrideWith((ref) async => [
            BlogStat(blog: 'fit_check', day: ago(1), visitors: 148),
            BlogStat(blog: 'ssh6582', day: ago(1), visitors: 195),
            BlogStat(blog: 'fit_check', day: today, visitors: 54,
                totalVisitors: 1226, neighbors: 62, posts: 33),
            BlogStat(blog: 'ssh6582', day: today, visitors: 79,
                totalVisitors: 5387, neighbors: 51, posts: 23),
          ]),
      blogRevenueProvider.overrideWith((ref) async => [
            BlogRevenue(blog: 'fit_check', day: ago(1), source: '쇼핑커넥트',
                clicks: 7, orders: 1, sales: 30000, commission: 1500),
          ]),
    ]);
    expect(find.text('133명'), findsOneWidget); // 오늘 방문자 54 + 79
    expect(find.text('113명'), findsOneWidget); // 이웃 62 + 51
  });

  testWidgets('Shorts 채널 추이 — 늘어난 만큼', (t) async {
    await pump(t, const ShortsTrendCard(), [
      shortsStatsProvider.overrideWith((ref) async => [
            ShortsStat(channel: '정치실검', day: ago(5), subscribers: 1072, views: 41000),
            ShortsStat(channel: '정치실검', day: today, subscribers: 2050, views: 110000),
          ]),
    ]);
    expect(find.text('+978'), findsOneWidget);
  });
}
