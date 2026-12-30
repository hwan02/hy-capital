import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show JSONMessageCodec, MethodCall, MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/widgets/common.dart';
import 'package:hy_capital/features/cooking/cook_plan.dart';
import 'package:hy_capital/features/cooking/cook_screen.dart';
import 'package:hy_capital/features/cooking/cook_widgets.dart';
import 'package:hy_capital/features/cooking/menu_browser.dart';
import 'package:hy_capital/features/cooking/menu_data.dart';
import 'package:hy_capital/features/shell/modules.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeStore implements CookStore {
  String? body;
  bool writeFails = false;
  FakeStore([this.body]);
  @override
  Future<String?> read() async => body;
  @override
  Future<void> write(String b) async {
    if (writeFails) throw Exception('오프라인');
    body = b;
  }

  @override
  Future<Map<String, String>> photoUrls(List<String> files, Duration life) async =>
      {for (final f in files) f: 'https://photo.test/$f'};
}

/// 어떤 사진 주소든 1×1 그림을 준다 — 테스트 환경은 모든 주소에 400 을 준다.
class FakePhotos extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client();
}

class _Client extends Fake implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request();
}

class _Request extends Fake implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => _Response();
}

class _Response extends Fake implements HttpClientResponse {
  static final _png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _png.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(_png).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
}

Future<FakeStore> pump(WidgetTester t, double w,
    {CookPlan? plan, Widget screen = const CookScreen()}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = Size(w, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(const SizedBox());
  final s = FakeStore(plan?.encode());
  await t.pumpWidget(ProviderScope(
    overrides: [cookStoreProvider.overrideWithValue(s)],
    child: MaterialApp(home: Scaffold(body: screen)),
  ));
  await t.pumpAndSettle();
  return s;
}

Future<void> tapOn(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle(CookController.saveDelay + const Duration(milliseconds: 50));
}

Finder named(String dish) =>
    find.byWidgetPredicate((w) => w is DishName && w.name == dish);

Future<void> tap(WidgetTester t, String text) {
  final f = find.text(text);
  return tapOn(t, (f.evaluate().isEmpty ? named(text) : f).first);
}

Future<void> search(WidgetTester t, String q) async {
  await t.enterText(find.byType(TextField), q);
  await t.pumpAndSettle();
}

/// 지금 화면에 나온 메뉴 id, 나온 순서대로.
List<String> shown(WidgetTester t) =>
    [for (final w in t.widgetList<DishSource>(find.byType(DishSource))) w.dish.id];

Finder source(String id) =>
    find.byWidgetPredicate((w) => w is DishSource && w.dish.id == id);

/// [id] 메뉴의 «− 1회 +» 에서 [tip] 버튼.
Finder step(String id, String tip) => find.descendant(
    of: find.byWidgetPredicate((w) => w is TimesStepper && w.id == id),
    matching: find.byTooltip(tip));

/// 켜져 있는 날 칩.
List<String> daysOn(WidgetTester t) => [
      for (final p in t.widgetList<ChoicePill>(find.byType(ChoicePill)))
        if (p.selected && RegExp(r'^\d+일$').hasMatch(p.label)) p.label
    ];

List<String> ids(bool Function(Dish d) test) =>
    [for (final m in Meal.values) for (final d in kDishes) if (d.meal == m && test(d)) d.id];

/// 누른 링크를 모은다.
List<String> catchLinks(WidgetTester t) {
  final opened = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final m = t.binding.defaultBinaryMessenger;
  m.setMockMethodCallHandler(channel, (MethodCall c) async {
    opened.add((c.arguments as Map)['url'] as String);
    return true;
  });
  addTearDown(() => m.setMockMethodCallHandler(channel, null));
  return opened;
}

final _dot = find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('·'));

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = FakePhotos();
  });

  test('사이드 메뉴에 보이고 화면과 색이 같다', () {
    final m = kModules.singleWhere((m) => m.path == '/cook');
    expect((m.label, m.color, m.hidden), ('요리', kCookColor, false));
  });

  for (final w in [320.0, 390.0, 800.0, 1100.0, 1440.0]) {
    testWidgets('폭 $w — 메뉴를 전부 골라도 넘치지 않고 중간점이 없다', (t) async {
      final all = CookPlan(
          picks: {for (final d in kDishes) d.id: CookPlan.maxTimes},
          have: const {'egg'},
          people: 4,
          at: 1);
      void ok() {
        expect(t.takeException(), isNull);
        expect(_dot, findsNothing);
      }

      await pump(t, w, plan: all);
      ok();
      expect(find.text('코스트코'), findsOneWidget); // 폰도 살 것이 있으면 장볼 것부터
      await tap(t, '4명 ${all.meals}끼');
      ok();
      expect(find.byType(TimesStepper), findsNWidgets(kDishes.length));
      await tap(t, '고른 것 ${kDishes.length}');
      ok();
      expect(find.text('1명 하루 단백질'), findsOneWidget);
      if (w < 1100) await tap(t, '메뉴');
      await tap(t, '채널 ${kChannels.length - 3}개 더');
      ok();
      for (final m in Meal.values) {
        await tap(t, m.label);
        ok();
      }
    });
  }

  testWidgets('PC — 누르면 오른쪽에 장볼 것이 바로 나오고 저장된다', (t) async {
    final s = await pump(t, 1440);
    expect(find.text('메뉴를 고르면 장볼 것이 나와요'), findsOneWidget);
    await tap(t, '저녁');
    await tap(t, '소고기 현미볶음밥');
    expect(find.text('250g'), findsOneWidget); // 한 번 — 120g × 2명
    expect(find.text('2공기'), findsOneWidget);
    await tap(t, '소고기 버섯덮밥');
    await tap(t, '2명 2끼');
    await tap(t, '7일');
    expect(find.text('1.7kg'), findsOneWidget); // 120g × 7 × 2명 = 1,680g
    expect(find.text('14공기'), findsOneWidget);
    expect(find.text('쌀 1.2kg'), findsOneWidget);
    await tap(t, '4명');
    expect(find.text('28공기'), findsOneWidget);
    await tap(t, '고른 것 2');
    expect(find.text('4회'), findsOneWidget);
    expect(find.text('3회'), findsOneWidget);
    expect(CookPlan.decode(s.body)!.picks, {'beefrice': 4, 'beefmushroom': 3});
    await tap(t, '소고기 현미볶음밥'); // 왼쪽 카드를 다시 누르면 빠진다
    expect(CookPlan.decode(s.body)!.picks, {'beefmushroom': 3});
  });

  testWidgets('한 번 할 메뉴는 한 번 치만 사고, 횟수는 메뉴마다 따로 바꾼다', (t) async {
    for (final w in [320.0, 390.0, 1440.0]) {
      final s = await pump(t, w,
          plan: const CookPlan(picks: {'avotomato': 1, 'beefrice': 1}, at: 1));
      Map<String, int> saved() => CookPlan.decode(s.body)!.picks;
      void toastOnce() => expect(find.text('2장'), findsOneWidget); // 통밀식빵 1장 × 2명
      toastOnce();
      expect(find.text('250g'), findsOneWidget); // 불고기감 120g × 2명
      expect(find.byType(TimesStepper), findsNothing); // 접혀 있다

      await tap(t, '2명 2끼');
      expect(daysOn(t), ['1일']);
      await tapOn(t, step('beefrice', '더 하기'));
      await tapOn(t, step('beefrice', '더 하기'));
      expect(saved(), {'avotomato': 1, 'beefrice': 3});
      expect(find.text('2명 4끼'), findsOneWidget);
      expect(find.text('750g'), findsOneWidget); // 볶음밥만 세 번 — 720g
      toastOnce();
      expect(daysOn(t), isEmpty); // 며칠 치도 아니다

      // 한 번 밑으로는 내려가지 않는다. 빼는 것은 «고른 것»에서.
      await tapOn(t, step('avotomato', '덜 하기'));
      expect(saved(), {'avotomato': 1, 'beefrice': 3});

      // 날을 누르면 다 바뀌니, 따로 바꿔 둔 것은 되돌릴 수 있다.
      await tap(t, '5일');
      expect(saved(), {'avotomato': 5, 'beefrice': 5});
      expect(daysOn(t), ['5일']);
      await tap(t, '되돌리기');
      expect(saved(), {'avotomato': 1, 'beefrice': 3});
      await tap(t, '1일');
      expect(saved(), {'avotomato': 1, 'beefrice': 1});
      await t.pumpAndSettle(const Duration(seconds: 5));
      expect(find.text('되돌리기'), findsNothing); // 저절로 사라진다
      await tap(t, '3일');
      expect(find.text('되돌리기'), findsNothing); // 날에서 날로 바꿀 때는 안 뜬다
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('1일과 3일이 같아도 방금 누른 날이 켜진다', (t) async {
    await pump(t, 390, plan: CookPlan(picks: {for (final id in ids((d) => d.meal == Meal.dinner).take(3)) id: 1}, at: 1));
    await tap(t, '2명 3끼');
    expect(daysOn(t), ['1일']);
    await tap(t, '3일');
    expect(daysOn(t), ['3일']);
    await tap(t, '1일');
    expect(daysOn(t), ['1일']);
  });

  testWidgets('폰 — 고르면 아래 버튼으로 장볼 것을 보고, 담으면 개수가 준다', (t) async {
    final s = await pump(t, 390);
    expect(find.byType(FloatingActionButton).hitTestable(), findsNothing);
    await tap(t, '간식');
    await tap(t, '삶은 달걀');
    await tap(t, '단백질 음료');
    expect(find.text('검색'), findsNothing);
    expect(find.byType(TextField), findsOneWidget); // 골라도 화면이 넘어가지 않는다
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

  testWidgets('고르거나 체크해도 다른 줄이 밀리지 않는다', (t) async {
    await pump(t, 390);
    Offset at(String s) => t.getTopLeft(find.text(s).last);
    Offset gap(String a, String b) => at(b) - at(a);
    final menu = gap('아침', '저녁');
    await tap(t, '요거트 스무디볼');
    expect(gap('아침', '저녁'), offsetMoreOrLessEquals(menu));
    await tap(t, '장볼 것 4');
    final list = gap('코스트코', '동네 마트');
    await tap(t, '냉동 블루베리');
    expect(find.text('1 / 3'), findsOneWidget);
    expect(gap('코스트코', '동네 마트'), offsetMoreOrLessEquals(list));
  });

  testWidgets('글꼴이 늦게 오면 카드 높이를 다시 잰다', (t) async {
    await pump(t, 390);
    final before = t.renderObject(source('rayburrito'));
    await t.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/system',
        const JSONMessageCodec().encodeMessage({'type': 'fontsChange'}), (_) {});
    await t.pumpAndSettle();
    expect(t.renderObject(source('rayburrito')), isNot(same(before)));
    expect(t.takeException(), isNull);
  });

  testWidgets('글자 버튼도 앱 글꼴을 쓴다', (t) async {
    await pump(t, 1440);
    String? font(String s) =>
        DefaultTextStyle.of(t.element(find.text(s))).style.fontFamily;
    expect(font('스무디볼'), isNotNull);
    expect(font('추천 메뉴 담기'), font('스무디볼'));
  });

  group('채널과 검색', () {
    testWidgets('채널을 고르면 그 채널 것만 나오고, 다시 누르면 다 나온다', (t) async {
      for (final w in [360.0, 1440.0]) {
        await pump(t, w);
        final all = shown(t);
        final few = all.length ~/ Meal.values.length; // 처음 화면에 끼니마다 나오는 수
        for (final name in [kThursday, kRaybang]) {
          await tapOn(t, find.widgetWithText(ChoicePill, name));
          expect(shown(t), [
            for (final m in Meal.values)
              ...ids((d) => d.by == name && d.meal == m).take(few)
          ]);
        }
        // 많은 끼니는 열면 그 채널 것이 다 나온다.
        final snacks = ids((d) => d.by == kRaybang && d.meal == Meal.snack);
        expect(snacks.length, greaterThan(few));
        await tap(t, '${snacks.length}개 모두 보기');
        expect(shown(t), snacks);
        await tap(t, '전체');
        await tapOn(t, find.widgetWithText(ChoicePill, kRaybang));
        expect(shown(t), all);
        await tapOn(t, find.widgetWithText(ChoicePill, kMangae));
        await tap(t, '모든 채널');
        expect(shown(t), all);
      }
    });

    testWidgets('접힌 채널을 펴서 고르면 다시 접히고, 고른 채널은 남아 보인다', (t) async {
      await pump(t, 390);
      Finder chip(String s) => find.widgetWithText(ChoicePill, s);
      expect(chip('박민혁셰프'), findsNothing);
      await tap(t, '채널 ${kChannels.length - 3}개 더');
      for (final name in kChannels.keys) {
        expect(chip(name), findsOneWidget);
      }
      await tapOn(t, chip('박민혁셰프'));
      expect(shown(t), ['burratasalad']);
      expect(chip('박민혁셰프'), findsOneWidget);
      expect(chip('희원홈'), findsNothing);
      await tap(t, '채널 ${kChannels.length - 4}개 더');
      await tap(t, '접기');
      expect(chip('희원홈'), findsNothing);
    });

    testWidgets('끼니, 채널, 검색을 함께 쓰고, 없으면 한 번에 지운다', (t) async {
      await pump(t, 390);
      final all = shown(t);
      await search(t, '하몽');
      expect(shown(t), ['persimmon']);
      await tap(t, '아침');
      expect(find.text('맞는 메뉴가 없어요'), findsOneWidget);
      await tap(t, '조건 지우기');
      expect(shown(t), all);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);

      await tapOn(t, find.widgetWithText(ChoicePill, kThursday));
      await tap(t, '점심');
      expect(shown(t), ids((d) => d.by == kThursday && d.meal == Meal.lunch));
      await search(t, '감');
      expect(shown(t), ['persimmon']);
      await tapOn(t, find.byTooltip('지우기'));
      expect(shown(t), hasLength(2));
    });

    testWidgets('폰 — 다른 탭에 다녀와도 고르던 채널과 검색이 그대로다', (t) async {
      await pump(t, 390);
      await tapOn(t, find.widgetWithText(ChoicePill, kThursday));
      await search(t, '당근');
      expect(shown(t), ['carrotegg', 'carrotsand']);
      await tap(t, '장볼 것 0');
      expect(find.byType(TextField), findsNothing);
      await tap(t, '메뉴');
      expect(shown(t), ['carrotegg', 'carrotsand']);
      expect(find.text('당근'), findsOneWidget);
    });
  });

  group('메뉴가 많이 늘어도', () {
    final many = [
      for (var i = 0; i < 15; i++)
        for (final d in kDishes)
          Dish('${d.id}$i', d.meal, '${d.name} $i', d.minutes, d.per1,
              by: d.by, url: d.url, photo: d.photo),
    ];
    int count(Meal m) => many.where((d) => d.meal == m).length;
    Widget page(List<Dish> dishes) => SingleChildScrollView(
        child: MenuBrowser(picks: const {}, dishes: dishes));

    for (final (w, few, page1) in [(362.0, 4, 12), (640.0, 6, 18), (760.0, 4, 16), (1000.0, 5, 20)]) {
      testWidgets('폭 $w — 처음 화면 길이가 같고, 끼니를 열면 조금씩 나온다', (t) async {
        await pump(t, w, screen: page(kDishes));
        final before = t.getSize(find.byType(MenuBrowser)).height;
        await pump(t, w, screen: page(many));
        expect(shown(t), hasLength(few * Meal.values.length));
        expect(t.getSize(find.byType(MenuBrowser)).height,
            moreOrLessEquals(before, epsilon: 60)); // 이름이 길어 한 줄 는 것만큼

        await tap(t, '${count(Meal.lunch)}개 모두 보기');
        expect(shown(t), hasLength(page1));
        expect(shown(t), everyElement(isIn([for (final d in many) if (d.meal == Meal.lunch) d.id])));
        await tap(t, '더 보기 (${count(Meal.lunch) - page1}개 남음)');
        expect(shown(t), hasLength(page1 * 2));
        // 조건을 바꾸면 처음부터 다시 조금씩.
        await tapOn(t, find.widgetWithText(ChoicePill, kMangae));
        expect(shown(t), hasLength(page1));
        await tap(t, '전체');
        expect(shown(t).length, lessThanOrEqualTo(few * Meal.values.length));
      });
    }

    testWidgets('아래쪽에서 모두 보기를 누르면 그 끼니 처음으로 올라간다', (t) async {
      await pump(t, 362, screen: page(many));
      await tapOn(t, find.textContaining('모두 보기').last);
      expect(t.getTopLeft(find.byType(TextField)).dy, inInclusiveRange(0, 60));
      expect(find.widgetWithText(SectionHeader, '저녁'), findsOneWidget);
      expect(find.widgetWithText(SectionHeader, '아침'), findsNothing);
    });

    testWidgets('마지막까지 열면 빠진 메뉴가 없다', (t) async {
      await pump(t, 390);
      final seen = <String>[];
      for (final m in Meal.values) {
        await tapOn(t, find.widgetWithText(ChoicePill, m.label));
        final more = find.textContaining('더 보기');
        while (more.evaluate().isNotEmpty) {
          await tapOn(t, more);
        }
        seen.addAll(shown(t));
      }
      expect(seen, ids((_) => true));
    });
  });

  testWidgets('카드 아래 채널 이름을 누르면 그 레시피가 열리고, 고른 것은 그대로다', (t) async {
    final opened = catchLinks(t);
    for (final w in [360.0, 1440.0]) {
      opened.clear();
      final s = await pump(t, w);
      final want = <String>[];
      for (final m in Meal.values) {
        await tapOn(t, find.widgetWithText(ChoicePill, m.label));
        final more = find.textContaining('더 보기');
        while (more.evaluate().isNotEmpty) {
          await tapOn(t, more);
        }
        for (final d in kDishes.where((d) => d.meal == m)) {
          expect(find.descendant(of: source(d.id), matching: find.text(d.by)), findsOneWidget);
          await t.ensureVisible(source(d.id));
          await t.pumpAndSettle();
          // 글자를 빗나가 줄 오른쪽 끝을 눌러도 레시피다.
          final r = t.getRect(source(d.id));
          await t.tapAt(d.per1.length.isEven ? r.centerRight : r.centerLeft + const Offset(4, 0));
          await t.pump();
          want.add(d.url);
        }
      }
      await t.pumpAndSettle(CookController.saveDelay * 2);
      expect(opened, want);
      expect(want.toSet(), {for (final d in kDishes) d.url});
      expect(s.body, isNull); // 아무것도 고르지 않았다
    }
  });

  testWidgets('완성 사진 — 만개의레시피는 그 주소, 나머지는 비공개 폴더 주소로', (t) async {
    await pump(t, 1440);
    String url(String id) {
      final photo = find.byWidgetPredicate((w) => w is DishPhoto && w.dish.id == id);
      final image = t.widget<Image>(find.descendant(of: photo, matching: find.byType(Image)));
      return (image.image as NetworkImage).url;
    }

    expect(url('rayburrito'), 'https://photo.test/cook/rayburrito.jpg');
    expect(url('smoothiebowl'), kDishById['smoothiebowl']!.photo);
    expect(find.byType(DishPhoto), findsNWidgets(shown(t).length));
  });

  group('고른 것', () {
    const plan = CookPlan(
        picks: {'raybeefrice': 7, 'rayburrito': 7, 'frenchtoast': 7},
        have: {'steak', 'rice', 'tortilla', 'egg', 'mozzarella', 'mushroom', 'bread', 'milk', 'strawberry'},
        at: 1);

    testWidgets('폰 — 다 샀으면 고른 것부터 열리고, 누르면 레시피가 열린다', (t) async {
      final opened = catchLinks(t);
      final s = await pump(t, 390, plan: plan);
      expect(shown(t), ['rayburrito', 'frenchtoast', 'raybeefrice']); // 끼니 순서
      expect(find.text('7회'), findsNWidgets(3));
      expect(find.textContaining('통밀식빵 3장'), findsOneWidget); // 1½장 × 2명
      expect(find.textContaining('소고기 치맛살 300g'), findsOneWidget);
      await tap(t, '치맛살 현미볶음밥');
      expect(opened, [kDishById['raybeefrice']!.url]);
      expect(s.body, plan.encode());
    });

    testWidgets('하나를 빼거나 비워도 되돌릴 수 있다', (t) async {
      for (final w in [390.0, 1440.0]) {
        final s = await pump(t, w, plan: plan);
        CookPlan saved() => CookPlan.decode(s.body)!;
        void same() {
          expect(saved().picks, plan.picks);
          expect(saved().have, plan.have);
        }

        await tapOn(t, find.byTooltip('빼기').first);
        expect(saved().picks, {'raybeefrice': 7, 'frenchtoast': 7});
        await tap(t, '되돌리기');
        same();
        await tap(t, '비우기');
        expect(saved().picks, isEmpty);
        expect(saved().have, isEmpty);
        expect(find.text('아직 고른 메뉴가 없어요'), findsOneWidget);
        await tap(t, '되돌리기');
        same();
      }
    });

    testWidgets('횟수를 바꾸면 그 메뉴만 바뀌고, 숫자를 눌러도 레시피가 열리지 않는다', (t) async {
      final opened = catchLinks(t);
      for (final w in [320.0, 390.0, 1440.0]) {
        final s = await pump(t, w,
            plan: const CookPlan(picks: {'rayburrito': 1, 'raybeefrice': 2}, at: 1));
        Map<String, int> saved() => CookPlan.decode(s.body)!.picks;
        await tap(t, '고른 것 2');
        await tapOn(t, step('raybeefrice', '더 하기'));
        expect(saved(), {'rayburrito': 1, 'raybeefrice': 3});
        await tapOn(t, step('raybeefrice', '덜 하기'));
        await tapOn(t, step('raybeefrice', '덜 하기'));
        expect(saved(), {'rayburrito': 1, 'raybeefrice': 1});
        await tapOn(t, step('rayburrito', '덜 하기')); // 꺼진 버튼
        await tapOn(t, find.text('1회').first);
        expect(saved(), {'rayburrito': 1, 'raybeefrice': 1});
        expect(find.byTooltip('빼기'), findsNWidgets(2));
        expect(t.takeException(), isNull);
      }
      expect(opened, isEmpty);
    });

    testWidgets('비어 있으면 추천으로 채울 수 있다', (t) async {
      for (final (w, tab) in [(390.0, '고른 것 0'), (390.0, '장볼 것 0'), (1440.0, '장볼 것 0')]) {
        final s = await pump(t, w);
        await tap(t, tab);
        await tap(t, '추천 메뉴 담기');
        expect(CookPlan.decode(s.body)!.picks, {for (final id in kStarter) id: 1});
        expect(find.text('추천 메뉴 담기'), findsNothing);
      }
    });
  });

  testWidgets('폰 — 아무것도 안 골랐으면 메뉴부터 열린다', (t) async {
    await pump(t, 390);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('폰 — 장볼 것만 볼 때는 메뉴 사진을 받지 않는다', (t) async {
    await pump(t, 390, plan: const CookPlan(picks: {'burrito': 1}, at: 1));
    expect(find.byType(DishPhoto, skipOffstage: false), findsNothing);
    await tap(t, '메뉴');
    expect(find.byType(DishPhoto), findsWidgets);
  });

  testWidgets('저장하지 못하면 알리고, 누르면 다시 저장한다', (t) async {
    final s = await pump(t, 390)..writeFails = true;
    expect(find.text('다시 저장'), findsNothing);
    await tap(t, '요거트 스무디볼');
    expect(find.text('다시 저장'), findsOneWidget);
    s.writeFails = false;
    await tap(t, '다시 저장');
    expect(find.text('다시 저장'), findsNothing);
    expect(CookPlan.decode(s.body)!.picks, {'smoothiebowl': 1});
  });

  testWidgets('글자를 크게 해도 폰에서 넘치지 않는다', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final w in [320.0, 360.0]) {
      await pump(t, w,
          plan: CookPlan(picks: {for (final id in kStarter) id: 14}, have: const {'egg'}, at: 1));
      expect(t.takeException(), isNull);
      for (final tab in ['2명 112끼', '고른 것 8', '메뉴', '아침']) {
        await tap(t, tab);
        expect(t.takeException(), isNull);
      }
    }
  });
}
