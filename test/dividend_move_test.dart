import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hy_capital/core/data/data_providers.dart';
import 'package:hy_capital/core/data/fx_provider.dart';
import 'package:hy_capital/core/format/formatters.dart';
import 'package:hy_capital/core/supabase/supabase_providers.dart';
import 'package:hy_capital/features/dividend/dividend_screen.dart';
import 'package:hy_capital/models/models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<Map<String, dynamic>> patches;

  Future<void> pump(WidgetTester t, List<DividendHolding> holdings) async {
    patches = [];
    final sb = SupabaseClient(
      'https://x.supabase.co',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        if (req.method == 'PATCH') {
          patches.add(jsonDecode(req.body) as Map<String, dynamic>);
        }
        return http.Response('[]', 200,
            headers: {'content-type': 'application/json'}, request: req);
      }),
    );
    await t.binding.setSurfaceSize(const Size(900, 4000));
    await t.pumpWidget(ProviderScope(
      overrides: [
        supabaseProvider.overrideWithValue(sb),
        usdKrwProvider.overrideWith((ref) async => 1400),
        monthlyEntriesProvider('dividend').overrideWith((ref) async => const []),
        dividendProvider.overrideWith((ref) async => holdings),
      ],
      child: const MaterialApp(home: Scaffold(body: DividendScreen())),
    ));
    await t.pumpAndSettle();
  }

  DividendHolding holding({DateTime? createdAt}) => DividendHolding(
      id: 'a', ticker: '가상배당A', market: '국장',
      purchasePrice: 10000, price: 10000, shares: 10, annualYield: 6,
      createdAt: createdAt);

  testWidgets('배당 종목을 끌어 와이프 ISA 칸에 놓으면 그 칸으로 옮겨 저장한다', (t) async {
    await pump(t, [holding()]);

    // 와이프 칸의 «ISA» 배지 — 공용엔 ISA 가 없어서 첫 번째가 와이프다.
    // 사람 이름은 맨 위 합산 카드에도 있어서 마지막 것(칸 제목), 종목 이름은 원형 범례에도 있어서 마지막 것(종목 줄).
    final isa = find.text('ISA').first;
    final row = find.text('가상배당A').last;
    final wifeTop = t.getTopLeft(find.text('와이프').last).dy;
    final husbandTop = t.getTopLeft(find.text('남편').last).dy;
    expect(t.getTopLeft(row).dy, lessThan(wifeTop)); // 처음엔 공용

    final g = await t.startGesture(t.getCenter(find.byIcon(Icons.drag_indicator_rounded)));
    await g.moveBy(const Offset(0, 20));
    await t.pump();
    await g.moveTo(t.getCenter(isa));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();

    expect(patches, [
      {'owner': '와이프', 'account': 'ISA'}
    ]);
    final y = t.getTopLeft(row).dy;
    expect(y, greaterThan(t.getTopLeft(isa).dy)); // ISA 칸 안
    expect(y, lessThan(husbandTop));
  });

  testWidgets('배당 월별 추적 ‹ › — 앞 달·뒤 달로 옮겨 본다', (t) async {
    final now = DateTime.now();
    DateTime mo(int i) => DateTime(now.year, now.month + i);
    await pump(t, [holding(createdAt: mo(-10))]);

    // 처음엔 4달 전 ~ 3달 뒤 예상(넓은 화면 8칸)
    expect(find.text(Dates.ym(mo(-4))), findsOneWidget);
    expect(find.text(Dates.ym(mo(-5))), findsNothing);
    expect(find.text('${Dates.ym(mo(3))} 예상'), findsOneWidget);

    await t.tap(find.byIcon(Icons.chevron_left_rounded));
    await t.pump();
    expect(find.text(Dates.ym(mo(-5))), findsOneWidget);
    expect(find.text('${Dates.ym(mo(3))} 예상'), findsNothing);

    await t.tap(find.byIcon(Icons.chevron_right_rounded));
    await t.pump();
    await t.tap(find.byIcon(Icons.chevron_right_rounded));
    await t.pump();
    expect(find.text(Dates.ym(mo(-4))), findsNothing);
    expect(find.text('${Dates.ym(mo(4))} 예상'), findsOneWidget);
  });
}
