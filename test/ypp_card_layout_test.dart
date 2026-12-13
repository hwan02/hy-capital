import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/data/data_providers.dart';
import 'package:hy_capital/features/shorts/shorts_ypp.dart';
import 'package:hy_capital/models/models.dart';

ShortsChannel ch(String n, int s, int v) => ShortsChannel(
    id: n, name: n, platform: 'YouTube', uploads: 0, views: v, rpm: 0, revenue: 0,
    netProfit: 0, roi: 0, reinvestRatio: 0, monthlyTarget: 0, subscribers: s,
    statsAt: DateTime(2026, 12, 13));

void main() {
  for (final w in [320.0, 400.0, 1100.0]) {
    testWidgets('no overflow at $w', (t) async {
      t.view.physicalSize = Size(w, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = DateTime.now();
      await t.pumpWidget(ProviderScope(
        overrides: [
          shortsProvider.overrideWith((ref) async =>
              [ch('생명의 순간', 1330, 250000), ch('요정다이어리', 218, 220000), ch('정치실검', 5550, 12345678)]),
          shortsStatsProvider.overrideWith((ref) async => [
                ShortsStat(channel: '생명의 순간', day: DateTime(d.year, d.month, d.day - 8), subscribers: 1200, views: 200000),
                ShortsStat(channel: '정치실검', day: DateTime(d.year, d.month, d.day - 3), subscribers: 5600, views: 230000),
              ]),
        ],
        child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: YppProgressCard()))),
      ));
      await t.pumpAndSettle();
      expect(find.text('1,330명'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
