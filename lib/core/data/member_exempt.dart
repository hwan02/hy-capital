// 조합설립인가 뒤 경매라도 조합원 지위가 승계되는가 — 경매 신청채권자로 가른다.
//
// 왜 (2026-12-17 사용자: «조합설립인가 이후 더라도 국가 지자체 은행에 대해서는 지위승계 되잖아 그거 필터치는거는 없어?»)
//   투기과열지구(서울 전역)에서 조합설립인가 뒤 산 집은 조합원이 못 된다(도정법 39조②, 소규모주택정비법 24조②).
//   국가·지자체·금융기관 채무를 못 갚아 넘어간 경매·공매는 예외다(도정법 시행령 37조③5호, 소규모 시행령 22조③4호).
//   금융기관 = 은행·중소기업은행·저축은행·보험회사(주택법 시행령 71조 1호) + 농협·축협·수협·신협·새마을금고·
//   산림조합(조합과 중앙회)·한국주택금융공사·우체국(같은 시행규칙). HUG·캐피탈·카드·대부업·신용보증재단은 아니다.
//   채권이 넘어간 경매(유동화회사·NPL 대부·자산관리회사)는 «원 채권자»로 본다(국토부 2023.8.29, 서울시 2023.1.3)
//   — 원 채권자 이름이 적혀 있으면 예외, 없으면 «확인».
// 채권자 이름은 행크 목록의 creditor(신청채권자)다. 공매는 채권자가 비어 있어 가르지 않는다.

enum MemberExempt {
  /// 국가·지자체·금융기관이 직접 신청한 경매.
  yes,

  /// 금융기관 채권이 넘어간 뒤 신청한 경매(원 채권자 이름이 적혀 있다).
  moved,

  /// 유동화·대부·자산관리회사인데 원 채권자 이름이 없다 — 등기부 을구로 확인한다.
  check,
}

typedef Exemption = ({MemberExempt kind, String who});

const _seoulGu = {
  '강남구', '강동구', '강북구', '강서구', '관악구', '광진구', '구로구', '금천구', '노원구', '도봉구', '동대문구', '동작구',
  '마포구', '서대문구', '서초구', '성동구', '성북구', '송파구', '양천구', '영등포구', '용산구', '은평구', '종로구', '중구',
  '중랑구',
};
final _gov = RegExp(r'대한민국|세무서|국세청|특별시|광역시|특별자치|[가-힣]+(시|구|군)청');
final _inst = RegExp(r'[가-힣A-Za-z]*(은행|보험(?!공단)|주택금융공사|농협|축협|수협|신협|새마을\s*금고|산림조합|우체국|'
    r'농업협동조합|축산업협동조합|수산업협동조합|신용협동조합)');
// 이름에 «새마을금고·농협»이 들어 있어도 금융기관이 아닌 것 — 자산관리회사(AMC), 캐피탈·카드사.
final _amc = RegExp(r'(새마을금고|농협)\s*자산(관리)?\s*회사');
final _notInst = RegExp(r'\S*(캐피탈|카드)\S*');
final _moved = RegExp(r'유동화|자산관리|자산회사|대부|엔피엘|NPL|양수인|승계인|양도');
// 빚 때문이 아닌 경매(공유물분할·청산 형식적 경매)는 예외가 아니다.
final _noDebt = RegExp(r'공유물분할|형식적');

/// 신청채권자 [creditor]·경매 종류 [procedure] → 승계 예외. 예외가 아니면 null.
Exemption? memberExemption(String? creditor, String? procedure) {
  final s = (creditor ?? '').trim();
  if (s.isEmpty || _noDebt.hasMatch(procedure ?? '')) return null;
  final rest = s.replaceAll(_amc, '').replaceAll(_notInst, '');
  final kind = _moved.hasMatch(s) ? MemberExempt.moved : MemberExempt.yes;
  if (_gov.hasMatch(rest) || _seoulGu.contains(rest.replaceFirst(RegExp(r'^서울\s*'), ''))) {
    return (kind: kind, who: s);
  }
  final inst = _inst.firstMatch(rest)?.group(0);
  if (inst != null) return (kind: kind, who: inst);
  return kind == MemberExempt.moved ? (kind: MemberExempt.check, who: s) : null;
}

/// 카드 배지 글.
String exemptionLabel(Exemption e) => switch (e.kind) {
      MemberExempt.yes => '승계 예외: ${e.who} 경매',
      MemberExempt.moved => '승계 예외: ${e.who} 채권 넘어옴',
      MemberExempt.check => '승계 예외? 원 채권자 확인',
    };
