import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/data/calendar_link.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  // 봉천동 41-135 2026타경101255 — 모아 «관리지역고시» 안 가로주택 A4 «조합설립인가».
  // 달력 칸은 «성현동 1021 일대»만 보여서 인가 전처럼 보였다(2026-12-17 사용자).
  test('달력 경고 글은 인가 난 가로주택 이름을 쓴다', () {
    final a = MarketAuction.fromMap({
      'id': 1692562,
      'zone_names': ['성현동 1021 일대', '봉천동 41-695(A4) (행크)'],
      'zone_kinds': ['모아타운', '가로주택'],
      'zone_stages': ['관리지역고시', '조합설립인가'],
      'map_moa': true,
    });
    expect(a.unionDone(-1), isTrue);
    expect(unionDoneLabel(a), '가로 봉천동 41-695(A4) 조합설립인가');
  });
}
