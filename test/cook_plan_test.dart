import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/cooking/cook_plan.dart';
import 'package:hy_capital/features/cooking/menu_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 계정 저장소 흉내 — 못 읽거나 못 쓰는 경우까지.
class FakeStore implements CookStore {
  String? body;
  bool readFails = false, writeFails = false;
  Future<void>? hold; // 읽기를 붙잡아 둔다
  final writes = <String>[];
  FakeStore([this.body]);

  @override
  Future<String?> read() async {
    if (hold != null) await hold;
    if (readFails) throw Exception('오프라인');
    return body;
  }

  @override
  Future<void> write(String b) async {
    if (writeFails) throw Exception('오프라인');
    writes.add(b);
    body = b;
  }

  int photoCalls = 0;
  Set<String> missing = {};

  @override
  Future<Map<String, String>> photoUrls(List<String> files, Duration life) async {
    photoCalls++;
    return {
      for (final f in files)
        if (!missing.contains(f)) f: 'https://photo.test/$f?$photoCalls'
    };
  }
}

ProviderContainer open(FakeStore s) {
  final c = ProviderContainer(
    overrides: [cookStoreProvider.overrideWithValue(s)],
    retry: (_, _) => null,
  );
  addTearDown(c.dispose);
  c.listen(cookProvider, (_, _) {}, onError: (_, _) {});
  return c;
}

Future<void> saved() =>
    Future<void>.delayed(CookController.saveDelay + const Duration(milliseconds: 80));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('메뉴 데이터', () {
    test('재료 id 가 모두 있고 메뉴 id 는 겹치지 않는다', () {
      for (final d in kDishes) {
        for (final e in d.per1.entries) {
          final i = kIngredients[e.key];
          expect(i, isNotNull, reason: '${d.name} ${e.key}');
          // 양념만 양이 0 이다.
          expect(e.value == 0, i!.shop == Shop.pantry, reason: '${d.name} ${i.name}');
        }
      }
      expect(kDishById.length, kDishes.length);
      expect(kStarter.every(kDishById.containsKey), isTrue);
    });
    test('끼니마다 고를 것이 5개 이상, 오트밀은 없다', () {
      for (final m in Meal.values) {
        expect(kDishes.where((d) => d.meal == m).length, greaterThanOrEqualTo(5));
      }
      final words = [...kDishes.map((d) => d.name), ...kIngredients.values.map((i) => i.name)].join();
      expect(words.contains('오트'), isFalse);
      expect(words.contains('·'), isFalse);
    });
    test('메뉴마다 채널, 레시피 주소, 완성 사진이 있다', () {
      for (final d in kDishes) {
        expect(kChannels, contains(d.by), reason: d.name);
        final uri = Uri.parse(d.url);
        expect(uri.scheme, 'https', reason: d.name);
        // 채널 이름과 여는 곳이 어긋나지 않게.
        expect(
            uri.host,
            switch (d.by) {
              kMangae => 'www.10000recipe.com',
              kRaybang => anyOf('www.youtube.com', 'www.instagram.com'),
              _ => 'www.instagram.com',
            },
            reason: d.name);
        expect(d.isVideo, d.by != kMangae, reason: d.name);
        // 남의 영상 화면은 저장소에 넣지 않고 비공개 폴더의 파일 이름만 적는다.
        if (d.isVideo) {
          expect(d.photo, 'cook/${d.id}.jpg');
        } else {
          expect(d.photo, startsWith('https://'));
        }
      }
      // 하루 식단 릴스 하나만 세 끼로 나눠 넣어 주소가 같다.
      final urls = <String>{};
      expect({for (final d in kDishes) if (!urls.add(d.url)) d.url},
          {'https://www.instagram.com/reel/Df_kZdIBdWb/'}, reason: '같은 주소를 두 번 썼다');
      expect({for (final d in kDishes) d.photo}.length, kDishes.length, reason: '같은 사진을 두 번 썼다');
    });
    test('메뉴가 없는 채널은 고르는 칩에 나오지 않는다', () {
      expect({for (final d in kDishes) d.by}, kChannels.keys.toSet());
    });
    test('이름, 재료, 채널, 계정으로 찾는다', () {
      Set<String> find(String q) => {for (final d in kDishes) if (d.matches(q)) d.id};
      expect(find(''), hasLength(kDishes.length));
      expect(find('  '), hasLength(kDishes.length));
      expect(find('하몽'), {'persimmon'});
      expect(find('현미 볶음밥'), {'raybeefrice', 'beefrice', 'shrimprice'}); // 이름과 재료에 나뉘어 있어도
      expect(find('연어 요거트'), {'salmonopen', 'salmonsand'}); // 둘 다 든 것
      expect(find('훈제 연어'), find('훈제연어')); // 띄어 써도 같다
      final thursday = {for (final d in kDishes) if (d.by == kThursday) d.id};
      expect(find('목요식당'), thursday);
      expect(find('ThursdayKitchen'), thursday);
      expect(find('aera'), {'pumpkinsand'});
      expect(find('오트밀'), isEmpty);
      // 이름 끝과 재료 앞이 이어 붙어 엉뚱하게 걸리지 않는다.
      expect(find('볶음밥레이방'), isEmpty);
    });

    test('안 쓰는 재료가 없다', () {
      final used = {for (final d in kDishes) ...d.per1.keys};
      expect(kIngredients.keys.toSet().difference(used), isEmpty);
    });
  });

  group('횟수와 양', () {
    /// [ids] 를 한 번씩 고른 것.
    CookPlan once(List<String> ids) => CookPlan(picks: {for (final id in ids) id: 1});

    test('메뉴마다 고른 횟수만큼만 산다', () {
      const p = CookPlan(picks: {'avotomato': 1, 'beefrice': 3});
      expect(p.meals, 4);
      // 토스트는 한 번 — 볶음밥을 세 번 해도 그대로다.
      expect(p.needs['bread'], 2);
      expect(p.needs['avocado'], 1);
      expect(p.needs['beef'], 120 * 3 * 2);
      expect(p.needs['rice'], 6);
    });
    test('며칠 치로 맞추면 끼니마다 날을 고르게 나눈다', () {
      final p = once(['burrito', 'turkish', 'pancake', 'beefrice']);
      expect(p.spread(1), {'burrito': 1, 'turkish': 1, 'pancake': 1, 'beefrice': 1});
      expect(p.spread(7), {'burrito': 3, 'turkish': 2, 'pancake': 2, 'beefrice': 7});
      // 이미 바꿔 둔 횟수와 상관없이 같다.
      expect(const CookPlan(picks: {'burrito': 9, 'turkish': 1}).spread(3), {'burrito': 2, 'turkish': 1});
    });
    test('날보다 많이 고르면 한 번씩', () {
      final p = once(['burrito', 'turkish', 'pancake', 'avotoast']);
      expect(p.spread(3), p.picks);
      expect(p.spread(3).keys, p.picks.keys); // 고른 순서도 그대로
    });
    test('추천 메뉴, 2명 7일 장볼 양', () {
      final p = once(kStarter).copyWith(picks: once(kStarter).spread(7));
      expect(p.meals, 28);
      String buy(String id) => buyText(id, p.needs[id]!);
      expect(buy('egg'), '30개'); // (2×4 + 1×3 + 1×4) × 2명
      expect(buy('tortilla'), '8장');
      expect(buy('bread'), '16장');
      expect(buy('chicken'), '800g');
      expect(buy('beef'), '1kg'); // 960g
      expect(buy('salmon'), '750g');
      expect(buy('yogurt'), '2.1kg'); // 2,040g
      expect(buy('rice'), '20공기');
      expect(buy('tuna'), '6캔');
      expect(buy('shake'), '8병');
      expect(buy('banana'), '3개');
      expect(buy('onion'), '2개');
      expect(buy('oil'), '');
      expect(p.proteinPerDay, inInclusiveRange(110, 125));
    });
    test('하루 단백질은 자주 먹는 메뉴 쪽으로 간다', () {
      double g(int burrito, int avotomato) =>
          CookPlan(picks: {'burrito': burrito, 'avotomato': avotomato}).proteinPerDay;
      final a = kDishById['burrito']!.protein, b = kDishById['avotomato']!.protein;
      expect(g(1, 1), closeTo((a + b) / 2, 0.01));
      expect(g(3, 1), closeTo((3 * a + b) / 4, 0.01));
    });
    test('인원과 횟수를 늘리면 양도 는다', () {
      const p = CookPlan(picks: {'boiledegg': 7});
      expect(p.needs['egg'], 28);
      expect(p.copyWith(people: 4).needs['egg'], 56);
      expect(p.copyWith(picks: {'boiledegg': 14}).needs['egg'], 56);
    });
    test('모자라지 않게 올리고, 딱 맞으면 그대로', () {
      expect(buyText('beef', 301), '350g');
      expect(buyText('beef', 1000), '1kg');
      expect(buyText('beef', 1010), '1.1kg');
      expect(buyText('milk', 1400), '1.4L');
      expect(buyText('onion', 0.25), '1개');
      expect(buyText('onion', 0.1 * 30), '3개'); // 3.0000000000000004
      expect(portionText('avocado', 0.5), '아보카도 ½개');
      expect(portionText('egg', 2), '달걀 2개');
      expect(portionText('bread', 1.5), '통밀식빵 1½장');
      expect(portionText('onion', 0.25 * 3), '양파 ¾개');
      expect(portionText('onion', 0.1), '양파 조금');
      expect(portionText('onion', 0.1 * 4), '양파 0.4개');
      expect(portionText('beef', 240), '소고기 불고기감 240g');
      expect(portionText('oil', 0), '올리브유');
    });
    test('장볼 것은 재료 순서대로, 양념은 맨 뒤', () {
      final shops = once(kStarter).needs.keys.map((id) => kIngredients[id]!.shop.index).toList();
      expect(shops, [...shops]..sort());
    });
    test('복사 글에는 안 담은 것만', () {
      final t = const CookPlan(picks: {'burrito': 7}, have: {'egg', 'oil'}).listText;
      expect(t, '장볼 것 (2명 7끼)\n\n코스트코\n- 모차렐라 치즈 600g\n- 통밀 또띠아 14장\n\n동네 마트\n- 양송이버섯 600g');
    });
  });

  test('저장 글을 다시 읽어도 같고, 없어진 id 와 깨진 글은 버린다', () {
    const p = CookPlan(people: 3, picks: {'poke': 4, 'burrito': 1}, have: {'egg'}, at: 9);
    final q = CookPlan.decode(p.encode())!;
    expect((q.people, q.at), (3, 9));
    expect(q.picks, {'burrito': 1, 'poke': 4});
    expect(q.picks.keys, ['poke', 'burrito']); // 누른 순서
    expect(q.have, {'egg'});
    final gone = CookPlan.decode(
        '{"people":2,"picks":["없는메뉴","poke"],"times":{"없는메뉴":3,"poke":2},"have":["없는재료"],"at":1}')!;
    expect(gone.picks, {'poke': 2});
    expect(gone.have, isEmpty);
    expect(CookPlan.decode('{깨짐'), isNull);
    expect(CookPlan.decode(null), isNull);
  });

  test('횟수가 없던 때 저장한 것은 한 번씩으로 읽고, 옛 화면도 새 글을 읽는다', () {
    final old = CookPlan.decode('{"people":2,"days":7,"picks":["avotomato","poke"],"have":[],"at":1}')!;
    expect(old.picks, {'avotomato': 1, 'poke': 1});
    // 옛 화면은 days 가 숫자이고 picks 가 목록이어야 읽는다. 못 읽으면 제 옛 목록으로 덮어쓴다.
    final m = jsonDecode(const CookPlan(picks: {'poke': 4}, at: 2).encode()) as Map;
    expect(m['days'], isA<num>());
    expect(m['picks'], ['poke']);
  });

  group('사진 주소', () {
    final files = {for (final d in kDishes) if (d.isPrivatePhoto) d.photo};
    Future<Map<String, String>> load(FakeStore s) => open(s).read(cookPhotosProvider.future);

    test('한 번 받으면 이 기기에 두고, 다시 열어도 같은 주소를 쓴다', () async {
      final s = FakeStore();
      final first = await load(s);
      expect(first.keys.toSet(), files);
      expect(await load(s), first);
      expect(s.photoCalls, 1);
    });
    test('끝날 때가 됐거나 새 사진이 생기면 다시 받는다', () async {
      final s = FakeStore();
      await load(s);
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('hy.cook.photos')!;
      final until = RegExp(r'"until":(\d+)').firstMatch(saved)![1]!;
      final days = Duration(milliseconds: int.parse(until) - DateTime.now().millisecondsSinceEpoch).inHours / 24;
      expect(days, closeTo(29, 0.1)); // 30일짜리를 하루 앞서 바꾼다
      await prefs.setString('hy.cook.photos', saved.replaceFirst(until, '1000'));
      await load(s);
      expect(s.photoCalls, 2);

      s.missing = {files.first}; // 아직 안 올린 사진
      await prefs.remove('hy.cook.photos');
      expect(await load(s), isNot(contains(files.first)));
      s.missing = {};
      expect(await load(s), contains(files.first));
      expect(s.photoCalls, 4);
    });
    test('적어 둔 것이 깨졌으면 새로 받는다', () async {
      SharedPreferences.setMockInitialValues({'hy.cook.photos': '{깨짐'});
      expect((await load(FakeStore())).keys.toSet(), files);
    });
  });

  group('저장', () {
    test('처음엔 비어 있고, 연달아 눌러도 한 번만 올린다', () async {
      final s = FakeStore();
      final c = open(s);
      expect((await c.read(cookProvider.future)).picks, isEmpty);
      final ctl = c.read(cookProvider.notifier);
      ctl.toggleDish('burrito');
      ctl.toggleDish('poke');
      ctl.toggleDish('burrito');
      ctl.toggleHave('smoked');
      expect(c.read(cookProvider).value!.picks, {'poke': 1}); // 화면은 바로
      expect(s.writes, isEmpty);
      await saved();
      expect(s.writes.length, 1);
      expect(CookPlan.decode(s.body)!.have, {'smoked'});
    });

    test('PC에서 고른 것이 폰에 보인다 (다른 기기, 옛 사본이 있어도)', () async {
      SharedPreferences.setMockInitialValues({'hy.cooking': const CookPlan(picks: {'poke': 1}, at: 10).encode()});
      final c = open(FakeStore(const CookPlan(picks: {'burrito': 1}, at: 20).encode()));
      expect((await c.read(cookProvider.future)).picks, {'burrito': 1});
    });

    test('끊긴 채 체크한 것이 더 새것이면 그것을 쓰고 올린다', () async {
      SharedPreferences.setMockInitialValues(
          {'hy.cooking': const CookPlan(picks: {'poke': 1}, have: {'smoked'}, at: 30).encode()});
      final s = FakeStore(const CookPlan(picks: {'poke': 1}, at: 20).encode());
      final c = open(s);
      expect((await c.read(cookProvider.future)).have, {'smoked'});
      await saved();
      expect(CookPlan.decode(s.body)!.have, {'smoked'});
    });

    test('못 읽었고 사본도 없으면 오류 — 빈 목록으로 덮어쓰지 않는다', () async {
      final s = FakeStore(const CookPlan(picks: {'burrito': 1}, at: 5).encode())..readFails = true;
      final c = open(s);
      await expectLater(c.read(cookProvider.future), throwsA(anything));
      c.read(cookProvider.notifier).toggleDish('poke');
      await saved();
      expect(s.writes, isEmpty);
    });

    test('못 읽었지만 사본이 있으면 그것으로 보이고, 저장 못 함을 알린다', () async {
      SharedPreferences.setMockInitialValues({'hy.cooking': const CookPlan(picks: {'poke': 1}, at: 30).encode()});
      final c = open(FakeStore()..readFails = true);
      final p = await c.read(cookProvider.future);
      expect(p.picks, {'poke': 1});
      expect(p.synced, isFalse);
    });

    test('올리기에 실패하면 알리고, 다시 누르면 올라간다', () async {
      final s = FakeStore()..writeFails = true;
      final c = open(s);
      await c.read(cookProvider.future);
      final ctl = c.read(cookProvider.notifier)..toggleDish('poke');
      await saved();
      expect(c.read(cookProvider).value!.synced, isFalse);
      s.writeFails = false;
      await ctl.push();
      expect(c.read(cookProvider).value!.synced, isTrue);
      expect(CookPlan.decode(s.body)!.picks, {'poke': 1});
    });

    test('새로 읽는 사이에 누른 것이 사라지지 않는다', () async {
      final s = FakeStore(const CookPlan(picks: {'burrito': 2}, at: 5).encode());
      final c = open(s);
      await c.read(cookProvider.future);
      s.hold = Future<void>.delayed(const Duration(milliseconds: 60));
      c.invalidate(cookProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      c.read(cookProvider.notifier).toggleDish('poke');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(c.read(cookProvider).value!.picks, {'burrito': 2, 'poke': 1});
      await saved();
      expect(CookPlan.decode(s.body)!.picks, {'burrito': 2, 'poke': 1});
    });

    test('화면을 바로 떠나도 미뤄 둔 저장이 올라간다', () async {
      final s = FakeStore();
      final c = open(s);
      await c.read(cookProvider.future);
      c.read(cookProvider.notifier).toggleDish('poke');
      c.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(CookPlan.decode(s.body)!.picks, {'poke': 1});
    });

    test('다른 기기 시계가 빨라도 방금 고친 것이 이긴다', () async {
      final future = DateTime.now().millisecondsSinceEpoch + 3600000;
      final s = FakeStore(CookPlan(picks: const {'burrito': 1}, at: future).encode());
      final c = open(s);
      await c.read(cookProvider.future);
      c.read(cookProvider.notifier).toggleDish('burrito');
      expect(c.read(cookProvider).value!.at, greaterThan(future));
    });

    test('고르면 한 번, 횟수는 그 메뉴만 바뀌고 저장된다', () async {
      final s = FakeStore();
      final c = open(s);
      await c.read(cookProvider.future);
      Map<String, int> picks() => c.read(cookProvider).value!.picks;
      final ctl = c.read(cookProvider.notifier)
        ..toggleDish('avotomato')
        ..toggleDish('burrito')
        ..addTimes('burrito', 1)
        ..addTimes('burrito', 1);
      expect(picks(), {'avotomato': 1, 'burrito': 3});
      expect(picks().keys, ['avotomato', 'burrito']);
      ctl.addTimes('avotomato', -1); // 한 번 밑으로 내려가거나 빠지지 않는다
      expect(picks(), {'avotomato': 1, 'burrito': 3});
      ctl.setDays(7);
      expect(picks(), {'avotomato': 4, 'burrito': 3});
      ctl.addTimes('avotomato', 99);
      expect(picks()['avotomato'], CookPlan.maxTimes);
      ctl.setDays(1);
      expect(picks(), {'avotomato': 1, 'burrito': 1});
      ctl.addTimes('burrito', 1);
      await saved();
      expect(CookPlan.decode(s.body)!.picks, {'avotomato': 1, 'burrito': 2});
      // 뺐다가 다시 고르면 한 번부터.
      ctl
        ..toggleDish('burrito')
        ..toggleDish('burrito');
      expect(picks(), {'avotomato': 1, 'burrito': 1});
    });

    test('비우기와 되돌리기, 추천 담기', () async {
      final c = open(FakeStore());
      await c.read(cookProvider.future);
      final ctl = c.read(cookProvider.notifier)
        ..toggleDish('poke')
        ..toggleDish('burrito')
        ..addTimes('burrito', 2)
        ..toggleHave('egg');
      final before = c.read(cookProvider).value!;
      ctl.clearAll();
      expect(c.read(cookProvider).value!.needs, isEmpty);
      ctl.restore(before);
      expect(c.read(cookProvider).value!.have, {'egg'});
      expect(c.read(cookProvider).value!.picks, {'poke': 1, 'burrito': 3});
      ctl.addStarter();
      final picks = c.read(cookProvider).value!.picks;
      expect(picks.keys.take(2), ['poke', 'burrito']);
      expect(picks, {for (final id in kStarter) id: 1, 'poke': 1, 'burrito': 3});
    });
  });
}
