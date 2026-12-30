import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/cooking/cook_plan.dart';
import 'package:hy_capital/features/cooking/cook_screen.dart';
import 'package:hy_capital/features/cooking/menu_data.dart';
import 'package:hy_capital/features/shell/modules.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeStore implements CookStore {
  String? body;
  FakeStore([this.body]);
  @override
  Future<String?> read() async => body;
  @override
  Future<void> write(String b) async => body = b;
}

Future<FakeStore> pump(WidgetTester t, double w, {CookPlan? plan}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = Size(w, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final s = FakeStore(plan?.encode());
  await t.pumpWidget(ProviderScope(
    overrides: [cookStoreProvider.overrideWithValue(s)],
    child: const MaterialApp(home: Scaffold(body: CookScreen())),
  ));
  await t.pumpAndSettle();
  return s;
}

Future<void> tap(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text).first);
  await t.pumpAndSettle();
  await t.tap(find.text(text).first);
  await t.pumpAndSettle(CookController.saveDelay + const Duration(milliseconds: 50));
}

final _dot = find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('·'));

void main() {
  test('사이드 메뉴에 보이고 화면과 색이 같다', () {
    final m = kModules.singleWhere((m) => m.path == '/cook');
    expect((m.label, m.color, m.hidden), ('요리', kCookColor, false));
  });

  for (final w in [320.0, 390.0, 800.0, 1100.0, 1440.0]) {
    testWidgets('폭 $w — 메뉴를 전부 골라도 넘치지 않고 중간점이 없다', (t) async {
      final all = CookPlan(
          picks: [for (final d in kDishes) d.id],
          have: const {'egg'},
          days: 14,
          people: 4,
          at: 1);
      await pump(t, w, plan: all);
      expect(t.takeException(), isNull);
      expect(find.text('코스트코'), findsOneWidget); // 폰도 고른 것이 있으면 장볼 것부터
      expect(_dot, findsNothing);
      if (w < 1100) {
        await tap(t, '메뉴');
        expect(t.takeException(), isNull);
        expect(find.text('아침'), findsOneWidget);
        expect(_dot, findsNothing);
      }
    });
  }

  testWidgets('PC — 누르면 오른쪽에 장볼 것이 바로 나오고 저장된다', (t) async {
    final s = await pump(t, 1440);
    expect(find.text('메뉴를 누르면 장볼 것이 나와요'), findsOneWidget);
    await tap(t, '소고기 현미볶음밥');
    expect(find.text('7회'), findsOneWidget);
    expect(find.text('1.7kg'), findsOneWidget); // 120g × 7 × 2명 = 1,680g
    expect(find.text('14공기'), findsOneWidget);
    expect(find.text('쌀 1.2kg'), findsOneWidget);
    await tap(t, '소고기 버섯덮밥');
    expect(find.text('4회'), findsOneWidget);
    expect(find.text('3회'), findsOneWidget);
    await tap(t, '4명');
    expect(find.text('28공기'), findsOneWidget);
    expect(CookPlan.decode(s.body)!.picks, ['beefrice', 'beefmushroom']);
    await tap(t, '소고기 현미볶음밥'); // 다시 누르면 빠진다
    expect(CookPlan.decode(s.body)!.picks, ['beefmushroom']);
  });

  testWidgets('폰 — 고르면 아래 버튼으로 장볼 것을 보고, 담으면 개수가 준다', (t) async {
    final s = await pump(t, 390);
    expect(find.byType(FloatingActionButton).hitTestable(), findsNothing);
    await tap(t, '삶은 달걀');
    await tap(t, '단백질 음료');
    expect(find.text('아침'), findsOneWidget); // 첫 메뉴를 눌러도 화면이 넘어가지 않는다
    await t.tap(find.widgetWithText(FloatingActionButton, '장볼 것 2'));
    await t.pumpAndSettle();
    expect(find.text('0 / 2'), findsOneWidget);
    await tap(t, '달걀');
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('장볼 것 1'), findsOneWidget);
    expect(CookPlan.decode(s.body)!.have, {'egg'});
    await tap(t, '체크 지우기');
    expect(find.text('0 / 2'), findsOneWidget);
    expect(find.text('체크 지우기'), findsNothing);
  });

  testWidgets('고르거나 체크해도 아래 줄이 밀리지 않는다', (t) async {
    await pump(t, 390);
    double gap(String a, String b) =>
        t.getTopLeft(find.text(b)).dy - t.getTopLeft(find.text(a)).dy;
    final menu = gap('아침', '저녁');
    await tap(t, '달걀 치즈 부리또');
    expect(gap('아침', '저녁'), moreOrLessEquals(menu));
    await tap(t, '장볼 것 4');
    final list = gap('코스트코', '동네 마트');
    await tap(t, '모차렐라 치즈');
    expect(find.text('1 / 3'), findsOneWidget);
    expect(gap('코스트코', '동네 마트'), moreOrLessEquals(list));
  });

  testWidgets('글자 버튼도 앱 글꼴을 쓴다', (t) async {
    await pump(t, 1440);
    String? font(String s) =>
        DefaultTextStyle.of(t.element(find.text(s))).style.fontFamily;
    expect(font('달걀 치즈 부리또'), isNotNull);
    expect(font('추천 4끼 담기'), font('달걀 치즈 부리또'));
  });

  testWidgets('레시피를 누르면 그 메뉴의 주소가 열리고, 고른 것은 그대로다', (t) async {
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (MethodCall c) async {
      opened.add((c.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    for (final w in [360.0, 1440.0]) {
      opened.clear();
      final s = await pump(t, w);
      final cooked = kDishes.where((d) => d.recipe != null).toList();
      expect(find.text('레시피'), findsNWidgets(cooked.length));
      // 화면 순서가 폭마다 달라, 메뉴 이름과 같은 줄에 있는 것을 누른다.
      for (final d in cooked) {
        final row = find
            .ancestor(of: find.text(d.name), matching: find.byType(Material))
            .first;
        final link = find.descendant(of: row, matching: find.text('레시피'));
        await t.ensureVisible(link);
        await t.pumpAndSettle();
        await t.tap(link);
        await t.pump();
      }
      expect(opened, [for (final d in cooked) d.recipe]);
      // 글자를 살짝 빗나가 시간 쪽을 눌러도 레시피다.
      final burrito = find
          .ancestor(
              of: find.text('달걀 치즈 부리또'), matching: find.byType(Material))
          .first;
      final time = find.descendant(of: burrito, matching: find.text('10분'));
      await t.ensureVisible(time);
      await t.pumpAndSettle();
      await t.tap(time);
      await t.pumpAndSettle(CookController.saveDelay * 2);
      expect(opened.last, kDishById['burrito']!.recipe);
      expect(s.body, isNull); // 아무것도 고르지 않았다
    }
  });

  testWidgets('폰 — 다 샀으면 메뉴부터 열린다', (t) async {
    const plan = CookPlan(picks: ['boiledegg', 'proteindrink'], at: 1);
    await pump(t, 390, plan: plan.copyWith(have: {'egg'}));
    expect(find.text('코스트코'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await pump(t, 390, plan: plan.copyWith(have: {'egg', 'shake'}));
    expect(find.text('코스트코'), findsNothing);
    expect(find.text('아침'), findsOneWidget);
  });

  testWidgets('비우면 되돌릴 수 있다', (t) async {
    final s = await pump(t, 1440);
    await tap(t, '추천 4끼 담기');
    expect(CookPlan.decode(s.body)!.picks, kStarter);
    expect(find.text('추천 4끼 담기'), findsNothing);
    await tap(t, '비우기');
    expect(CookPlan.decode(s.body)!.picks, isEmpty);
    await tap(t, '되돌리기');
    expect(CookPlan.decode(s.body)!.picks, kStarter);
  });

  testWidgets('글자를 크게 해도 폰에서 넘치지 않는다', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(t, 360,
        plan: const CookPlan(picks: kStarter, have: {'egg'}, at: 1));
    expect(t.takeException(), isNull);
    await tap(t, '메뉴');
    expect(t.takeException(), isNull);
  });
}
