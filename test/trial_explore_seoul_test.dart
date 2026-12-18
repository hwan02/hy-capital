import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/shorts/content_trial_explore.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  test('지역이 서울인지 — 주소, 동네 이름만, 서울 밖', () {
    for (final r in ['서울 마포구', '서울 강남구 강남대로152길 64 (신사동)', '왕십리/성수', '강남', '신촌/홍대', '잠실새내']) {
      expect(isSeoulRegion(r), isTrue, reason: r);
    }
    for (final r in [
      '경기 고양',
      '경기 하남시 미사강변중앙로 40 (풍산동, 코스트코 홀세일 하남점)',
      '전북특별자치도 전주시 완산구 서신로 45 (서신동, 서울모터스정비센터)',
      '전남광주통합특별시 여수시 동문로 10',
      '부산 강서구',
      '부산 가락', // 동네 이름이 서울과 겹쳐도
      '양평',
      '하남/미사',
      '광명',
      '',
      null,
    ]) {
      expect(isSeoulRegion(r), isFalse, reason: r);
    }
  });

  TrialFind f(String kind, String region, {String title = '[강남] 파스타 가게', String? offer}) => TrialFind(
        id: 'x',
        site: 'revu',
        siteName: '레뷰',
        itemId: '1',
        title: title,
        kind: kind,
        region: region,
        offer: offer,
        how: 'claude',
        state: '새로',
      );

  test('방문형만 서울로 거르고 술집은 뺀다 — 배송형은 지역과 상관없다', () {
    expect(keepTrialFind(f('방문형', '서울 강남')), isTrue);
    expect(keepTrialFind(f('방문형', '경기 수원')), isFalse);
    expect(keepTrialFind(f('방문형', '서울 마포', title: '[홍대] 이자카야 모모')), isFalse);
    expect(keepTrialFind(f('방문형', '청담', offer: '칵테일 2잔')), isFalse);
    expect(keepTrialFind(f('배송형', '제주 제주시')), isTrue);
  });
}
