import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/data/member_exempt.dart';

void main() {
  MemberExempt? kind(String c, [String p = '임의경매']) => memberExemption(c, p)?.kind;

  test('국가 지자체 금융기관이 신청한 경매는 예외', () {
    for (final c in [
      '하나은행', '국민은행', '중소기업은행', '수협은행', '하나은행 외 1', '웰컴저축은행', '케이비저축은행 외 1',
      '서울보증보험(주)', '한국주택금융공사', '서울원예농협', '평택축협(平澤畜産業協同組合)', '화곡신협',
      '사직동 새마을 금고', '구로새마을금고(변경 전 : 구로2동새마을금고)', '목포수협', '서울특별시종로구', '대한민국',
    ]) {
      expect(kind(c), MemberExempt.yes, reason: c);
    }
    expect(memberExemption('국민은행', '강제경매')?.who, '국민은행');
  });

  test('금융기관 채권이 넘어간 경매는 원 채권자 기준', () {
    for (final c in [
      '국민은행의 양수인 유에이치케이제육차유동화전문유한회사',
      '중소기업은행의 승계인 유아이제삼십육차유동화전문 유한회사',
      '케이에프더블유이육공삼유동화전문유한회사(양도인 : 우리은행)',
      '(주)온라이프건설(양도인:한국주택금융공사)',
      '(주)새마을금고자산관리회사(변경전 :은평새마을금고)',
      '(주)새마을금고자산회사(양도인:산본새마을금고)',
    ]) {
      expect(kind(c), MemberExempt.moved, reason: c);
    }
    expect(memberExemption('케이에프더블유이육공삼유동화전문유한회사(양도인 : 우리은행)', '임의경매')?.who, '우리은행');
  });

  test('원 채권자 이름이 없는 유동화 대부 자산관리회사는 확인', () {
    for (final c in ['농협자산관리회사', '(주)새마을금고자산관리회사', '케이씨유엔피엘대부(주)', '에프더블유2503유동화전문 유한회사', '한국자산관리공사']) {
      expect(kind(c), MemberExempt.check, reason: c);
    }
  });

  test('HUG 캐피탈 카드 신용보증재단 개인은 예외 아님', () {
    for (final c in [
      '주택도시보증공사', '우리금융캐피탈(주)', 'NH농협캐피탈(주)', '신한카드(주)', '서울신용보증재단', '중소벤처기업진흥공단',
      '국민건강보험공단', '한일이앤씨(주)(변경전:한일개발(주))', '정종록', '박준호 외1', '알씨아이파이낸셜서비스코리아(주)',
    ]) {
      expect(kind(c), isNull, reason: c);
    }
    expect(memberExemption(null, '강제경매'), isNull);
  });

  test('빚 때문이 아닌 경매는 은행이 신청해도 예외 아님', () {
    expect(kind('국민은행', '공유물분할을위한경매'), isNull);
    expect(kind('국민은행', '청산을위한형식적경매()'), isNull);
  });

  test('배지 글에 중간점이 없다', () {
    for (final c in ['하나은행', '국민은행의 양수인 유에이치케이제육차유동화전문유한회사', '농협자산관리회사']) {
      expect(exemptionLabel(memberExemption(c, '임의경매')!).contains('·'), isFalse);
    }
  });
}
