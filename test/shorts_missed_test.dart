@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/shorts/shorts_screen.dart';

void main() {
  test('완료된 새로고침에서 못 읽은 줄만 보인다', () {
    expect(
        missedLines('예약·유튜브 구독자 최신으로 바꿈\n최근 영상 못 읽음: 정치실검: 유튜브 로그인이 풀림'),
        ['최근 영상 못 읽음: 정치실검: 유튜브 로그인이 풀림']);
    expect(missedLines('예약·유튜브 구독자 최신으로 바꿈'), isEmpty);
    expect(missedLines(''), isEmpty);
  });
}
