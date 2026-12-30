import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/supabase_providers.dart';
import 'menu_data.dart';

/// 고른 메뉴와 장보기 상태 한 벌.
class CookPlan {
  /// 한 메뉴를 가장 많이 해 먹는 횟수.
  static const maxTimes = 30;

  final int people;

  /// 고른 메뉴 id 와 몇 번 해 먹을지. 누른 순서대로.
  final Map<String, int> picks;

  /// 담았거나 집에 있는 재료 id.
  final Set<String> have;

  /// 마지막으로 고친 시각(ms). 폰과 PC 중 나중에 고친 쪽을 쓴다.
  final int at;

  /// 계정에 저장됐나. 못 했으면 화면에 알린다(저장하지 않는 값).
  final bool synced;

  const CookPlan({
    this.people = 2,
    this.picks = const {},
    this.have = const {},
    this.at = 0,
    this.synced = true,
  });

  CookPlan copyWith({
    int? people,
    Map<String, int>? picks,
    Set<String>? have,
    int? at,
    bool? synced,
  }) =>
      CookPlan(
        people: people ?? this.people,
        picks: picks ?? this.picks,
        have: have ?? this.have,
        at: at ?? this.at,
        synced: synced ?? this.synced,
      );

  String encode() => jsonEncode({
        'people': people,
        'picks': picks.keys.toList(),
        'times': picks,
        // 메뉴마다 횟수가 없던 옛 화면을 열어 둔 기기도 읽게 남긴다.
        // 못 읽으면 그 기기의 옛 목록으로 덮어쓴다.
        'days': 1,
        'have': have.toList(),
        'at': at,
      });

  /// 비었거나 깨졌으면 null. 없어진 메뉴와 재료는 버리고, 횟수가 없으면 한 번으로 본다.
  static CookPlan? decode(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final times = m['times'] as Map? ?? const {};
      return CookPlan(
        people: (m['people'] as num).toInt().clamp(1, 20),
        picks: {
          for (final id in m['picks'] as List)
            if (kDishById.containsKey(id))
              id as String:
                  ((times[id] ?? 1) as num).toInt().clamp(1, maxTimes)
        },
        have: {
          for (final id in m['have'] as List)
            if (kIngredients.containsKey(id)) id as String
        },
        at: (m['at'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  /// 고른 메뉴를 다 해 먹으면 모두 몇 끼인가.
  int get meals => picks.values.fold(0, (s, n) => s + n);

  /// [days] 일치로 맞춘 횟수 — 끼니마다 날을 고른 메뉴에 고르게 나눈다.
  /// 날보다 많이 골랐으면 한 번씩.
  Map<String, int> spread(int days) {
    final out = {...picks};
    for (final meal in Meal.values) {
      final ids =
          picks.keys.where((id) => kDishById[id]!.meal == meal).toList();
      for (final (i, id) in ids.indexed) {
        out[id] =
            max(1, days ~/ ids.length + (i < days % ids.length ? 1 : 0));
      }
    }
    return out;
  }

  /// 1명이 하루에 먹는 단백질(g) — 끼니마다 고른 메뉴의 평균을 더한다.
  double get proteinPerDay {
    var sum = 0.0;
    for (final meal in Meal.values) {
      final ids = picks.keys.where((id) => kDishById[id]!.meal == meal);
      if (ids.isEmpty) continue;
      final total =
          ids.fold(0.0, (s, id) => s + picks[id]! * kDishById[id]!.protein);
      sum += total / ids.fold(0, (s, id) => s + picks[id]!);
    }
    return sum;
  }

  /// 사야 할 재료 id 와 양. 양념은 0. [kIngredients] 순서.
  Map<String, double> get needs {
    final sum = <String, double>{};
    picks.forEach((id, n) {
      kDishById[id]!.per1.forEach((ing, q) {
        sum[ing] = (sum[ing] ?? 0) + q * n * people;
      });
    });
    return {
      for (final ing in kIngredients.keys)
        if (sum.containsKey(ing)) ing: sum[ing]!
    };
  }

  /// 아직 안 담은 것만, 붙여 넣기 좋은 글로.
  String get listText {
    final left = needs.keys.where((id) => !have.contains(id)).toList();
    return [
      '장볼 것 ($people명 $meals끼)',
      for (final shop in Shop.values)
        if (left.any((id) => kIngredients[id]!.shop == shop)) ...[
          '',
          shop.label,
          for (final id in left.where((id) => kIngredients[id]!.shop == shop))
            '- ${kIngredients[id]!.name} ${buyText(id, needs[id]!)}'.trimRight(),
        ],
    ].join('\n');
  }
}

String _num(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

/// 살 양 — 모자라지 않게 올린다. 양념은 빈칸.
String buyText(String id, double need) {
  final unit = kIngredients[id]!.unit;
  final n = need - 1e-6; // 소수 오차로 한 단위가 더 붙지 않게
  if (unit.isEmpty) return '';
  if (unit != 'g' && unit != 'ml') return '${n.ceil()}$unit';
  final v = (n / 50).ceil() * 50;
  if (v < 1000) return '$v$unit';
  return '${_num((v / 100).ceil() / 10)}${unit == 'g' ? 'kg' : 'L'}';
}

/// 한 번 만들 때 쓰는 양. 반 개, 4분의 1개는 분수로.
String portionText(String id, double q) {
  final i = kIngredients[id]!;
  if (i.unit.isEmpty) return i.name;
  if (i.unit == 'g' || i.unit == 'ml') return '${i.name} ${_num(q)}${i.unit}';
  if (q < 0.25) return '${i.name} 조금';
  final whole = q.floor();
  final part = switch (q - whole) { 0.25 => '¼', 0.5 => '½', 0.75 => '¾', _ => null };
  final n = part == null ? _num(q) : '${whole == 0 ? '' : whole}$part';
  return '${i.name} $n${i.unit}';
}

/// 계정 저장소. 경매 찾기 즐겨찾기(finder_presets.dart)와 같은 비공개 폴더라 SQL 이 필요 없다.
class CookStore {
  final SupabaseClient _sb;
  CookStore(this._sb);

  static const _bucket = 'knowledge';

  String get _uid =>
      _sb.auth.currentUser?.id ?? (throw StateError('로그인이 필요해요'));
  String get _path => '$_uid/settings/cooking.json';

  /// 아직 저장한 적이 없으면 null. 못 읽은 것은 던진다 — 빈 목록으로 알고 덮어쓰지 않게.
  Future<String?> read() async {
    try {
      final bytes = await _sb.storage.from(_bucket).download(_path,
          queryParams: {'t': '${DateTime.now().millisecondsSinceEpoch}'});
      return utf8.decode(bytes);
    } on StorageException catch (e) {
      if (e.statusCode == '404' || e.message.contains('not_found')) return null;
      rethrow;
    }
  }

  Future<void> write(String body) => _sb.storage.from(_bucket).uploadBinary(
      _path, utf8.encode(body),
      fileOptions: const FileOptions(
          upsert: true, contentType: 'application/json', cacheControl: '0'));

  /// 비공개 폴더에 둔 사진들의 주소. 없는 파일은 빠진다.
  Future<Map<String, String>> photoUrls(
      List<String> files, Duration life) async {
    final uid = _uid;
    final signed = await _sb.storage.from(_bucket).createSignedUrlsResult(
        [for (final f in files) '$uid/$f'], life.inSeconds);
    return {
      for (final r in signed)
        if (r is SignedUrlSuccess) r.path.substring(uid.length + 1): r.signedUrl
    };
  }
}

final cookStoreProvider =
    Provider<CookStore>((ref) => CookStore(ref.watch(supabaseProvider)));

/// 비공개 폴더에 둔 완성 사진의 주소 — [Dish.photo] 로 찾는다.
///
/// 받을 때마다 주소가 달라져 브라우저가 사진을 또 내려받는다. 그래서 한 번 받은
/// 주소를 이 기기에 두고, 끝나기 하루 전이거나 새 사진이 생겼을 때만 다시 받는다.
final cookPhotosProvider = FutureProvider<Map<String, String>>((ref) async {
  const key = 'hy.cook.photos', life = Duration(days: 30);
  final store = ref.watch(cookStoreProvider);
  final files = [
    for (final d in kDishes)
      if (d.isPrivatePhoto) d.photo
  ];
  final prefs = await SharedPreferences.getInstance();
  final now = DateTime.now().millisecondsSinceEpoch;
  try {
    final m = jsonDecode(prefs.getString(key) ?? '') as Map<String, dynamic>;
    final urls = (m['urls'] as Map).cast<String, String>();
    if ((m['until'] as num) > now && files.every(urls.containsKey)) return urls;
  } catch (_) {
    // 처음이거나 깨졌으면 새로 받는다.
  }
  final urls = await store.photoUrls(files, life);
  final until = now + (life - const Duration(days: 1)).inMilliseconds;
  prefs.setString(key, jsonEncode({'until': until, 'urls': urls})).ignore();
  return urls;
});

/// 화면을 떠나면 버리고, 다시 들어오면 계정에서 새로 읽는다.
final cookProvider = AsyncNotifierProvider.autoDispose<CookController, CookPlan>(
    CookController.new);

/// 누르면 화면과 이 기기에 바로 적고, 잠시 뒤 계정에 올린다.
/// 매장에서 인터넷이 끊겨도 체크한 것이 남고, 다시 열 때 올라간다.
class CookController extends AsyncNotifier<CookPlan> {
  static const _key = 'hy.cooking';
  static const saveDelay = Duration(milliseconds: 700);

  late SharedPreferences _prefs;
  Timer? _timer;

  @override
  Future<CookPlan> build() async {
    final store = ref.watch(cookStoreProvider);
    ref.onDispose(() {
      if (!(_timer?.isActive ?? false)) return;
      _timer!.cancel(); // 미뤄 둔 저장을 바로 올린다
      final last = CookPlan.decode(_prefs.getString(_key));
      if (last != null) store.write(last.encode()).ignore();
    });

    _prefs = await SharedPreferences.getInstance();
    CookPlan? remote;
    Object? error;
    try {
      remote = CookPlan.decode(
          await store.read().timeout(const Duration(seconds: 8)));
    } catch (e) {
      error = e;
    }
    // 받는 사이에 눌렀을 수 있어 이 기기 것은 나중에 읽는다.
    final local = CookPlan.decode(_prefs.getString(_key));
    if (error != null) {
      if (local == null) throw error;
      return local.copyWith(synced: false);
    }
    if (local != null && local.at > (remote?.at ?? 0)) {
      _later(); // 지난번에 못 올린 것
      return local;
    }
    if (remote == null) return const CookPlan();
    _prefs.setString(_key, remote.encode()).ignore();
    return remote;
  }

  void _later() {
    _timer?.cancel();
    _timer = Timer(saveDelay, push);
  }

  void _set(CookPlan next) {
    // 다른 기기 시계가 빨라도 방금 고친 것이 이기게.
    final at = max(DateTime.now().millisecondsSinceEpoch,
        (state.value?.at ?? 0) + 1);
    final p = next.copyWith(at: at);
    state = AsyncData(p);
    _prefs.setString(_key, p.encode()).ignore();
    _later();
  }

  Future<void> push() async {
    final p = state.value;
    if (p == null) return;
    var ok = true;
    try {
      await ref.read(cookStoreProvider).write(p.encode());
    } catch (_) {
      ok = false;
    }
    if (!ref.mounted) return;
    final now = state.value;
    if (now != null && now.synced != ok) {
      state = AsyncData(now.copyWith(synced: ok));
    }
  }

  void _edit(CookPlan Function(CookPlan p) f) {
    final p = state.value;
    if (p != null) _set(f(p));
  }

  /// 처음 고르면 한 번 해 먹는 것으로 담는다.
  void toggleDish(String id) => _edit((p) => p.copyWith(
      picks: p.picks.containsKey(id)
          ? ({...p.picks}..remove(id))
          : {...p.picks, id: 1}));

  /// 그 메뉴만 [by] 번 더(음수면 덜) 해 먹는다. 한 번 밑으로는 안 내려간다.
  void addTimes(String id, int by) => _edit((p) => p.copyWith(
      picks: {...p.picks}..update(
          id, (n) => (n + by).clamp(1, CookPlan.maxTimes),
          ifAbsent: () => 1)));

  void toggleHave(String id) => _edit((p) => p.copyWith(
      have: p.have.contains(id)
          ? (p.have.where((x) => x != id).toSet())
          : {...p.have, id}));

  void setPeople(int n) => _edit((p) => p.copyWith(people: n));

  /// 고른 메뉴의 횟수를 모두 [n] 일치로 맞춘다.
  void setDays(int n) => _edit((p) => p.copyWith(picks: p.spread(n)));

  /// 이미 고른 것은 두고 추천을 더한다.
  void addStarter() => _edit((p) => p.copyWith(picks: {
        ...p.picks,
        for (final id in kStarter)
          if (!p.picks.containsKey(id)) id: 1,
      }));

  void clearHave() => _edit((p) => p.copyWith(have: const {}));
  void clearAll() => _edit((p) => p.copyWith(picks: const {}, have: const {}));

  /// «되돌리기» — [old] 의 메뉴와 체크로.
  void restore(CookPlan old) =>
      _edit((p) => p.copyWith(picks: old.picks, have: old.have));
}
