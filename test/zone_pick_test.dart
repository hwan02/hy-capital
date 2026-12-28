import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  // 모아·신통 경계 둘 다 안 — 앱 구역은 신통(조합설립인가 뒤)이 더 가깝다.
  final both = MarketAuction.fromMap({
    'id': 1,
    'map_moa': true,
    'map_sintong': true,
    'zone_names': ['어느 모아타운', '어느 신통'],
    'zone_kinds': ['모아타운', '신속통합기획'],
    'zone_stages': ['관리지역고시', '기획완료'],
    'app_zone_names': ['어느 신통', '어느 모아타운'],
    'app_zone_kinds': ['신통기획', '모아타운'],
    'app_zone_dist': [100, 200],
    'app_zone_stages': [8, 4],
  });
  final moaOnly = MarketAuction.fromMap({
    'id': 2,
    'map_moa': true,
    'zone_names': ['다른 모아타운'],
    'zone_kinds': ['모아타운'],
    'zone_stages': ['관리지역고시'],
    'app_zone_names': ['다른 모아타운'],
    'app_zone_kinds': ['모아타운'],
    'app_zone_dist': [90],
    'app_zone_stages': [7],
  });
  final sinOnly = MarketAuction.fromMap({
    'id': 3,
    'map_sintong': true,
    'zone_names': ['독산1구역재개발구역', '독산1구역재개발구역'],
    'zone_kinds': ['신속통합기획', '재개발(주택정비형)'],
    'zone_stages': ['기획완료', '조합설립인가'],
    'app_zone_names': ['독산1구역'],
    'app_zone_kinds': ['신통기획'],
    'app_zone_dist': [250],
    'app_zone_stages': [5],
  });
  final all = [both, moaOnly, sinOnly];

  Set<int> pick(Set<String> zones, Set<String> stages, {bool noUnion = false}) => {
        for (final a in all)
          if (zones.any((z) => a.zonePick(z, stages, noUnion: noUnion))) a.id,
      };

  test('모아와 신통을 같이 고르면 따로 고른 결과를 합친 것과 같다', () {
    for (final noUnion in [false, true]) {
      for (final stages in [<String>{}, {'신통기획|8'}, {'모아타운|4'}, {'모아타운|7', '신통기획|8'}]) {
        expect(pick({'모아', '신통'}, stages, noUnion: noUnion),
            pick({'모아'}, stages, noUnion: noUnion).union(pick({'신통'}, stages, noUnion: noUnion)),
            reason: 'noUnion $noUnion, stages $stages');
      }
    }
  });

  test('두 경계 안 물건은 단계를 종류마다 따로 본다', () {
    expect(both.zonePick('모아', {'모아타운|4'}), isTrue);
    expect(both.zonePick('신통', {'신통기획|8'}), isTrue);
    expect(both.zonePick('모아', {'모아타운|7'}), isFalse);
  });

  test('한 종류 단계만 골라도 다른 종류 구역은 그대로 다 본다', () {
    expect(pick({'모아', '신통'}, {'신통기획|8'}), {1, 2, 3});
    expect(pick({'신통'}, {'신통기획|8'}), {1, 3});
  });

  test('면적 칩 구간 — 8평, 10평, 15평에서 끊고, 면적을 모르면 어느 칩에도 안 든다', () {
    int? band(num? py) => MarketAuction.fromMap({'id': 9, 'bldg_py': py}).areaBand;
    expect([band(5.7), band(7.99), band(8), band(9.9), band(10), band(14.9), band(15), band(47)],
        [0, 0, 1, 1, 2, 2, 3, 3]);
    expect(band(null), isNull);
    expect(band(0), isNull);
    expect(MarketAuction.areaBands.length, 4);
  });

  test('경계 밖 물건은 옆에 앱 구역이 있어도 모아 신통 어느 칩에도 안 든다', () {
    // 수유동 535-130 북한산타운힐즈 공매 — 914m 옆 신통 «수유동 310-15 일대»뿐
    final outside = MarketAuction.fromMap({
      'id': 4,
      'app_zone_names': ['수유동 310-15 일대'],
      'app_zone_kinds': ['신통기획'],
      'app_zone_dist': [914],
      'app_zone_stages': [3],
    });
    for (final z in ['모아', '신통']) {
      expect(outside.zonePick(z, const {}), isFalse);
    }
  });

  test('조합설립 뒤 빼기 — 같이 골라도 모아 쪽 단계가 전이면 남는다', () {
    expect(pick({'모아', '신통'}, const {}, noUnion: true), {1, 2});
    expect(pick({'신통'}, const {}, noUnion: true), isEmpty); // 독산1 지도 «조합설립인가»
  });
}
