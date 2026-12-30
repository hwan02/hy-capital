import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/auction/consultants_view.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}

// 모두 지어낸 사람이다. 번호도 쓰이지 않는 000 국번이다.
Map<String, dynamic> _p(String name, String status, {bool pick = false, String limit = ''}) => {
      'name': name,
      'org': '',
      'phone': '000-0000-0001',
      'status': status,
      'recommended': pick,
      'limit': limit,
      'rate': '',
      'note': '',
      'last_reply': '2026-01-02',
    };

Future<void> _pump(WidgetTester t, List<Map<String, dynamic>> rows) async {
  t.view.physicalSize = const Size(360, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      consultantsProvider.overrideWith(
          (ref) async => [for (final r in rows) Consultant.fromMap(r)])
    ],
    child: const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: ConsultantsView()))),
  ));
  await t.pumpAndSettle();
}

void main() {
  final rows = [
    _p('가짜어려움', '어려움'),
    _p('가짜통화', '통화 필요'),
    _p('가짜조건', '조건부'),
    _p('가짜가능', '가능', limit: '농협·수협 70%까지 되는데 감정가와 낙찰가 가운데 적은 금액으로 본다'),
    _p('가짜추천', '조건부', pick: true),
  ];

  testWidgets('추천이 맨 위, 다음은 상태 순서', (t) async {
    await _pump(t, rows);
    final y = [
      for (final n in ['가짜추천', '가짜가능', '가짜조건', '가짜통화', '가짜어려움'])
        t.getTopLeft(find.text(n)).dy
    ];
    expect(y, [...y]..sort());
    expect(y.toSet().length, 5);
    expect(t.takeException(), isNull);
  });

  testWidgets('상태로 고르고, 빈 칸은 줄이 없고, 중간점이 없다', (t) async {
    await _pump(t, rows);
    expect(find.text('한도'), findsOneWidget);
    expect(find.text('금리'), findsNothing);
    expect(find.text('메모'), findsNothing);
    expect(
        find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('·')),
        findsNothing);
    await t.tap(find.text('조건부 2'));
    await t.pumpAndSettle();
    expect(find.text('가짜추천'), findsOneWidget);
    expect(find.text('가짜조건'), findsOneWidget);
    expect(find.text('가짜가능'), findsNothing);
  });

  testWidgets('번호는 전화, 문자 버튼은 문자 앱', (t) async {
    final l = _Launcher();
    UrlLauncherPlatform.instance = l;
    await _pump(t, [rows.first]);
    await t.tap(find.text('000-0000-0001'));
    await t.tap(find.byTooltip('문자'));
    expect(l.urls, ['tel:00000000001', 'sms:00000000001']);
  });
}
