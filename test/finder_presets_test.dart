import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/auction/finder_presets.dart';

void main() {
  Map<String, dynamic> f(String gu) => {'cat': '다세대/빌라', 'gu': gu, 'zones': ['모아']};

  test('최근은 같은 조건을 앞으로 옮기고 6개까지만', () {
    var p = FinderPresets.empty;
    for (final gu in ['은평구', '중랑구', '금천구', '관악구', '강서구', '구로구', '도봉구']) {
      p = p.pushRecent(f(gu));
    }
    expect(p.recent.length, FinderPresets.maxRecent);
    expect(p.recent.first['gu'], '도봉구');
    expect(p.recent.any((r) => r['gu'] == '은평구'), isFalse);

    p = p.pushRecent(f('금천구'));
    expect(p.recent.first['gu'], '금천구');
    expect(p.recent.where((r) => r['gu'] == '금천구').length, 1);
  });

  test('즐겨찾기는 같은 이름이면 바꾸고, 지우면 빠진다', () {
    var p = FinderPresets.empty.addSaved(FinderPreset('은평 모아', f('은평구')));
    p = p.addSaved(FinderPreset('은평 모아', f('중랑구')));
    expect(p.saved.length, 1);
    expect(p.saved.single.f['gu'], '중랑구');
    expect(p.removeSaved(p.saved.single).saved, isEmpty);
  });

  test('저장했다 읽어도 같은 조건으로 본다', () {
    final a = {'maxMin': 2e8, 'zones': ['모아']};
    final b = FinderPreset.fromJson(FinderPreset('x', a).toJson()).f;
    expect(FinderPresets.key(b), FinderPresets.key(a));
  });
}
