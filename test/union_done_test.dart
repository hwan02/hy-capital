import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  // 대조동 호안빌 2026-50436 — 모아타운 «관리지역고시» 안 가로주택 A2 «조합설립인가».
  final hoan = MarketAuction.fromMap({
    'id': 1665294,
    'zone_names': ['대조동 89번지 일대', '대조동 92-5번지 일대 가로주택정비사업'],
    'zone_kinds': ['모아타운', '가로주택'],
    'zone_stages': ['관리지역고시', '조합설립인가'],
    'map_moa': true,
    'app_zone_names': ['대조동 89번지 일대'],
    'app_zone_kinds': ['모아타운'],
    'app_zone_dist': [145],
    'app_zone_stages': [7],
  });

  test('«모아»만 골라도 그 안 가로주택이 조합설립인가면 승계 제한', () {
    expect(hoan.unionDone(-1, {'모아'}), isTrue);
    expect(hoan.unionDone(-1), isTrue);
  });

  test('지도 경계 안 모아의 앱 구역이 조합설립인가 뒤면 승계 제한', () {
    final m = MarketAuction.fromMap({
      'id': 1,
      'zone_names': ['어느 모아타운'],
      'zone_kinds': ['모아타운'],
      'zone_stages': ['관리지역고시'],
      'map_moa': true,
      'app_zone_names': ['어느 모아타운'],
      'app_zone_kinds': ['모아타운'],
      'app_zone_dist': [120],
      'app_zone_stages': [9],
    });
    expect(m.unionDone(-1, {'모아'}), isTrue);
  });

  test('경계 밖이면 옆 앱 구역 단계로 막지 않는다', () {
    final m = MarketAuction.fromMap({
      'id': 2,
      'map_moa': false,
      'app_zone_names': ['옆 모아타운'],
      'app_zone_kinds': ['모아타운'],
      'app_zone_dist': [120],
      'app_zone_stages': [9],
    });
    expect(m.unionDone(-1, {'모아'}), isFalse);
  });
}
