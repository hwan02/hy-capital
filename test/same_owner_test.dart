import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/data/same_owner.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  // 2026-12-22 DB 값 그대로 — 롯데블르빌 403호(독산1), 삼성프라임 303호(독산2).
  final lotte403 = MarketAuction.fromMap({
    'id': 1660365,
    'map_sintong': true,
    'zone_names': ['독산2동', '독산1구역재개발구역', '독산1구역재개발구역'],
    'zone_kinds': ['도시재생활성화지역', '신속통합기획', '재개발(주택정비형)'],
    'zone_stages': ['PP1605', '기획완료', '조합설립인가'],
    'app_zone_names': ['독산2구역', '독산1구역', '시흥1동 864번지 일대'],
    'app_zone_kinds': ['신통기획', '신통기획', '모아타운'],
    'app_zone_dist': [185, 250, 459],
    'app_zone_stages': [5, 5, 7],
  });
  final samsung303 = MarketAuction.fromMap({
    'id': 1680595,
    'map_sintong': true,
    'zone_names': ['독산2구역재개발구역', '독산2구역'],
    'zone_kinds': ['재개발(주택정비형)', '신속통합기획'],
    'zone_stages': ['조합설립인가', '기획완료'],
    'app_zone_names': ['독산2구역', '시흥1동 864번지 일대'],
    'app_zone_kinds': ['신통기획', '모아타운'],
    'app_zone_dist': [133, 181],
    'app_zone_stages': [5, 7],
  });

  test('서울시 지도, 앱, 행크 구역 이름이 같아진다', () {
    expect(MarketAuction.zoneNorm('독산1구역재개발구역'), '독산1');
    expect(MarketAuction.zoneNorm('독산1구역'), '독산1');
    expect(MarketAuction.zoneNorm('독산1 (행크)'), '독산1');
    expect(MarketAuction.zoneNorm('신림10구역'), isNot(MarketAuction.zoneNorm('신림1구역')));
  });

  test('구역은 가까운 곳이 아니라 이름으로 맞춘다 — 403호는 독산1', () {
    expect(lotte403.appZoneNames[lotte403.appFor('독산1구역재개발구역', '신통기획')], '독산1구역');
  });

  test('신통 단계는 지도 재개발 «조합설립인가»까지 올린다', () {
    expect(samsung303.zoneStage('신통기획'), (0, 8));
    expect(lotte403.zoneStage('신통기획'), (1, 8));
    expect(samsung303.zoneStage('모아타운'), isNull); // 모아 경계 밖
  });

  test('지도에 조합설립이 없으면 앱 단계 그대로', () {
    final m = MarketAuction.fromMap({
      'id': 3,
      'map_sintong': true,
      'zone_names': ['어느 신통'],
      'zone_kinds': ['신속통합기획'],
      'zone_stages': ['대상지선정'],
      'app_zone_names': ['어느 신통'],
      'app_zone_kinds': ['신통기획'],
      'app_zone_dist': [90],
      'app_zone_stages': [4],
    });
    expect(m.zoneStage('신통기획'), (0, 4));
  });

  test('가려진 이름은 맞추지 않는다', () {
    expect(isNamedOwner('사형택'), isTrue);
    expect(isNamedOwner('김경순 외1'), isTrue);
    expect(isNamedOwner('박OO'), isFalse);
    expect(isNamedOwner('○○○'), isFalse);
    expect(isNamedOwner(null), isFalse);
  });

  test('도시재생은 구역으로 안 친다', () {
    expect(projectZones(['독산2동', '독산1구역재개발구역'], ['도시재생활성화지역', '재개발(주택정비형)']), {'독산1'});
  });

  test('같은 구역 같은 소유자만 묶고, 지난 사건도 센다', () {
    final r = sameOwnerCases([
      (id: 1, caseNo: '2026-4544', building: '문정파크 Ⅱ', gone: false, owner: '고완석', zones: {'독산2동380'}),
      (id: 2, caseNo: '2026-3260', building: 'J펠리체', gone: false, owner: '고완석', zones: {'독산2동380'}),
      (id: 3, caseNo: '2026-4612', building: '문정파크 Ⅰ', gone: true, owner: '고완석', zones: {'독산2동380'}),
      (id: 4, caseNo: '2025-12858', building: '한나래', gone: false, owner: '고완석', zones: <String>{}),
      // 황신비: 독산1 403호와 독산2 롯데블르빌3차 303호 — 구역이 달라 안 묶는다.
      (id: 5, caseNo: '2026-4340', building: '롯데블르빌', gone: false, owner: '황신비', zones: {'독산1'}),
      (id: 6, caseNo: '2025-9749', building: '롯데블르빌3차', gone: true, owner: '황신비', zones: {'독산2'}),
    ]);
    expect(r[1], ['2026-3260 J펠리체', '2026-4612 문정파크 Ⅰ 지난 사건']);
    expect(r[2], hasLength(2));
    expect(r.containsKey(3), isFalse); // 지난 사건은 화면에 없다
    expect(r.containsKey(4), isFalse); // 구역 밖
    expect(r.containsKey(5), isFalse);
  });

  test('배지 글에 중간점을 쓰지 않는다', () {
    expect(sameOwnerLabel(['a', 'b', 'c', 'd']), isNot(contains('·')));
    expect(sameOwnerLabel(['a', 'b', 'c', 'd']), endsWith('외 1건'));
  });
}
