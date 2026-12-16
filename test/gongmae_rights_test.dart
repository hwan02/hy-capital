// 공매 권리분석 — 실제 온비드 공매재산명세서 PDF(2026-12)를 pdf.js로 뽑은 줄로 돌려 본다.
// (주소 번지·건물명은 바꿔 둠. 이름은 명세서 원문부터 김** 로 가려져 있다.)
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/features/auction/rights/rights_sheet.dart';

const kGeumcheonLines = <String>[
  "압류재산 공매재산 명세서",
  "처 분 청 금천세무서 관리번호 2026-17780-001",
  "공매공고일 2026-09-21 배분요구의 종기일자 2026-10-26",
  "공매재산의 표시 다세대",
  "공매재산의 표시 서울특별시 금천구 시흥동 0-0 외 1필지 테스트빌 제비동 제2층 제201호",
  "공매재산의 표시 대 35.14㎡ 지분(총면적 344㎡ 344.0분의35.14 지분)",
  "공매재산의 표시 건물 61.49㎡",
  "공매(매각)예정가격/입찰서제출(입찰)기간/개찰일자/매각결정기일 온비드 입찰정보 참조",
  "공 매 보 증 금",
  "▣ 공매재산 이용 및 점유현황 [ 조사일자 : 2026-09-28 / 정보출처 : 현황조사서]",
  "공매재산의 현황 다세대",
  "1.본건 개요 및 현황",
  "- 본건 서울특별시 금천구 시흥동에 소재하며 주거용 주택으로 이용중인 것으로 탐",
  "문됨",
  "2.열람내역",
  "공매재산 기타 - 전입세대열람 내역상 김** 세대 등록됨",
  "3.점유관계 현황",
  "- 본건 임차인(보증금 미상) 점유중인 것으로 조사됨",
  "- 본건 점유자의 구두진술에 의하여 작성하였으므로 정확한 이용상태 및 점유관계",
  "등은 별도 확인이 필요함",
  "전입신고일자",
  "점유",
  "성명 계약일자 (사업자등록 확정일자 보증금 차임 임차부분 비고",
  "관계",
  "신청일자)",
  "전입세",
  "김** 미상 2018-04-17 미상 미상",
  "대주",
  "▣ 임차인 배분 요구 및 채권신고 현황",
  "전입신고일자",
  "임대차 배분요구 채권신고",
  "성명 계약일자 (사업자등록 확정일자 보증금 차임 임차부분 비고",
  "구분 일자 일자",
  "신청일자)",
  "▣ 배분요구 및 채권신고 현황",
  "압류/설정 법정기일 배분요구",
  "번호 권리관계 성명 설정금액(원) 배분요구일",
  "(등기)일자 (납부기한) 채권액(원)",
  "1 임차인 임차인 0 0",
  "물건지지방자치",
  "2 금천구청 2026-07-10 ~ 2026-09-10 0 135,030 2026-09-02",
  "단체",
  "3 가압류 서울신용보증재단 2020-10-19 9,898,476 12,365,813 2026-09-28",
  "4 위임기관 금천세무서 2021-03-17 2019-07-25 ~ 2023-05-01 0 19,044,460 2026-08-25",
  "* 채권신고 및 배분요구현황은 배분요구서를 기준으로 작성하였으며 신고된 채권액은 변동될 수 있습니다.",
  "* 배분요구일자 미등록 건에 대해서는 담당자를 통해 배분요구 여부를 반드시 확인하여 주시기 바랍니다.",
  "▣ 공매재산에 대하여 등기된 권리 또는 가처분으로서 매각으로 그 효력을 잃지 아니하는 것",
  "▣ 매각에 따라 설정된 것으로 보게 되는 지상권의 개요",
  "▣ 기타 유의 사항",
  "- 본건은 주민등록 등재사실에 의한 전입세대가 존재하며, 매수인에게 인수되는 임차보증금이 있을 수 있사오니 사",
  "전조사 후 입찰바람",
  "2026.12.03",
  "한국자산관리공사 서울서부지역본부",
];

// 2025-15105-001 (은평구 불광동 지하) — 임차권등기만 있고 임차인 표는 빈 명세서.
// 말소기준 근저당의 신고 채권 0, 세금 법정기일이 기간으로 적힌 줄. 번지·이름은 가림.
const kBulgwangLines = <String>[
  "압류재산 공매재산 명세서",
  "처 분 청 서울특별시 관리번호 2025-15105-001",
  "공매공고일 2026-10-14 배분요구의 종기일자 2026-04-13",
  "공매재산의 표시 다세대",
  "공매재산의 표시 서울특별시 은평구 불광동 0-0 제지하층 제2호",
  "▣ 공매재산 이용 및 점유현황 [ 조사일자 : 2026-01-10 / 정보출처 : 현황조사서]",
  "공매재산의 현황 다세대",
  "- 본건 2회 이상 방문하였으나 폐문부재중이고 조사를 완료하므로 정확한 점유관계",
  "▣ 임차인 배분 요구 및 채권신고 현황",
  "▣ 배분요구 및 채권신고 현황",
  "번호 권리관계 성명 설정금액(원) 배분요구일",
  "1 임차인 임차인 0 0",
  "2 임차권 강**(개명전 : 2005-05-27 20,000,000 0",
  "강*)",
  "3 근저당권 (주)국민은행 1998-01-05 36,000,000 0 2025-01-09",
  "4 압류 서울특별시 서부수 2000-11-23 0 0",
  "도사업소",
  "6 압류 이천세무서 2002-11-13 2002-01-05 ~ 2002-01-05 0 17,044,290 2026-07-18",
  "물건지지방자치",
  "7 은평구청 2007-05-11 1999-06-10 ~ 2005-09-10 0 283,350 2025-11-13",
  "단체",
  "8 가압류 신용보증기금 1999-03-12 40,000,000 0",
  "21 위임기관 서울특별시 2001-03-22 2001-04-10 ~ 2001-12-10 0 30,063,180 2025-10-16",
  "* 채권신고 및 배분요구현황은 배분요구서를 기준으로 작성하였으며 신고된 채권액은 변동될 수 있습니다.",
  "▣ 공매재산에 대하여 등기된 권리 또는 가처분으로서 매각으로 그 효력을 잃지 아니하는 것",
  "▣ 기타 유의 사항",
  "- 압류에 우선하는 가등기(가처분)가 등재되어 있으나, 대금 완납 후 소유권이전등기 시 권리자가 가등기말소 협조",
  "약속한 사항임.",
  "- 말소여부를 확인할 수 없는 임차권이 등재되어 있으므로, 사전 조사후 입찰바람.",
  "2026.12.04",
];

void main() {
  test('온비드 명세서 줄 → 권리·임차인·세금', () {
    final s = parseGongmaeSpec(kGeumcheonLines);
    expect(s.no, '2026-17780-001');
    expect(s.agency, '금천세무서');
    expect(s.noticeDate, '2026-09-21');
    expect(s.claimDeadline, '2026-10-26');
    expect(s.use, '다세대');
    expect(s.addr, startsWith('서울특별시 금천구 시흥동'));
    expect(s.rights.map((r) => '${r.date} ${r.type} ${r.who}').toList(), [
      '2020-10-19 가압류 서울신용보증재단 9,898,476원',
      '2021-03-17 압류 금천세무서',
    ]);
    expect(s.taxes.map((t) => '${t.date} ${t.who}').toList(), [
      '2019-07-25 금천세무서 19,044,460원',
      '2026-07-10 금천구청 135,030원',
    ]);
    expect(s.tenants, hasLength(1));
    final t = s.tenants.single;
    expect(t.name, '김○○');
    expect(t.move, '2018-04-17');
    expect(t.fix, '');
    expect(t.deposit, 0);
    expect(t.requested, false);
    expect(s.warnings.single, contains('인수되는 임차보증금'));

    final v = analyzeRights(s);
    expect(v.base!.date, '2020-10-19');
    expect(v.level, 2); // 대항력 있음 + 보증금 미상
    expect(v.notes.first, contains('보증금 미상'));
  });

  test('전입이 말소기준보다 늦으면 인수 없음 (원본 연습지의 base.d 버그 재발 방지)', () {
    final s = RightsSheet()
      ..rights = [
        RightRow(date: '2003-08-20', type: '가압류', who: 'A'),
        RightRow(date: '2006-10-16', type: '압류', who: 'B'),
      ]
      ..tenants = [
        TenantRow(name: '양○○', move: '2015-02-17', fix: '2010-10-22', deposit: 20000000),
      ];
    final v = analyzeRights(s);
    expect(v.level, 0);
    expect(v.total, 0);
    expect(v.timeline.first.tag, '말소기준권리');
    expect(v.notes.single, contains('대항력 없음'));
  });

  test('대항력 + 배분요구 안 함 → 전액 인수', () {
    final s = RightsSheet()
      ..rights = [
        RightRow(date: '2022-03-30', type: '압류', who: '국민건강보험공단'),
        RightRow(date: '2026-03-20', type: '근저당', who: '서울특별시'),
      ]
      ..tenants = [
        TenantRow(name: '이○○', move: '2020-02-27', deposit: 60000000, requested: false),
      ];
    final v = analyzeRights(s);
    expect(v.level, 2);
    expect(v.total, 60000000);
  });

  test('대항력 + 배분요구 + 예상 배분 부족 → 부족분만 인수', () {
    final s = RightsSheet()
      ..rights = [RightRow(date: '2025-07-14', type: '압류', who: '국')]
      ..tenants = [
        TenantRow(name: '신○○', move: '2023-03-24', fix: '2023-03-08', deposit: 170000000, pay: 120000000),
      ];
    final v = analyzeRights(s);
    expect(v.level, 2);
    expect(v.total, 50000000);
  });

  test('임차권등기 → 임차인으로 합침 · 빈 근저당 · 세금 기간', () {
    final s = parseGongmaeSpec(kBulgwangLines);
    expect(s.no, '2025-15105-001');
    expect(s.rights.map((r) => '${r.date} ${r.type} ${r.who}').toList(), [
      '1998-01-05 근저당 (주)국민은행 36,000,000원',
      '1999-03-12 가압류 신용보증기금 40,000,000원',
      '2000-11-23 압류 서울특별시 서부수',
      '2001-03-22 압류 서울특별시',
      '2002-11-13 압류 이천세무서',
      '2005-05-27 임차권 강○○ 20,000,000원',
      '2007-05-11 압류 은평구청',
    ]);
    expect(s.rights.first.claim, 0);
    expect(s.taxes.map((t) => '${t.date}~${t.end} ${t.who}').toList(), [
      '1999-06-10~2005-09-10 은평구청 283,350원',
      '2001-04-10~2001-12-10 서울특별시 30,063,180원',
      '2002-01-05~2002-01-05 이천세무서 17,044,290원',
    ]);
    final t = s.tenants.single;
    expect(t.name, '강○○');
    expect(t.deposit, 20000000);
    expect(t.leaseReg, '2005-05-27');
    expect(t.requested, true); // 공매공고 전 등기 → 배분 대상
    expect(t.move, '');
    expect(s.warnings, hasLength(2));

    // 전입일을 모를 때 — 임차권은 «소멸»이 아니라 전입일 확인
    var v = analyzeRights(s);
    expect(v.base!.date, '1998-01-05');
    expect(v.level, 1);
    String tagOf(String text) => v.timeline.firstWhere((e) => e.text.contains(text)).tag;
    expect(tagOf('임차권'), startsWith('전입일 확인'));
    expect(v.notes.any((n) => n.contains('등기부 임차권 칸')), true);
    expect(v.notes.any((n) => n.contains('신고 채권 0')), true);

    // 등기부에서 전입·확정일자를 채우면 — 대항력 있음, 배분 대상이지만 예상 배분 미입력이면 최악 전액
    t
      ..move = '1995-05-15'
      ..fix = '1999-10-29';
    v = analyzeRights(s);
    expect(v.level, 2);
    expect(v.total, 20000000);
    expect(tagOf('임차권'), startsWith('대항력 있음'));
    expect(v.notes.any((n) => n.contains('제76조')), true);
    expect(tagOf('은평구청 283,350원'), startsWith('일부 건만'));
    expect(tagOf('서울특별시 30,063,180원'), startsWith('최초 법정기일도'));
    expect(tagOf('이천세무서 17,044,290원'), startsWith('최초 법정기일도'));

    // 예상 배분이 보증금 이상이면 인수 없음 (담당자 확인)
    t.pay = 20000000;
    v = analyzeRights(s);
    expect(v.level, 1);
    expect(v.total, 0);
  });

  test('날짜 입력 정리', () {
    expect(normalizeDate('2020.10.19'), '2020-10-19');
    expect(normalizeDate('20201019'), '2020-10-19');
    expect(normalizeDate('2020-1-9'), '2020-01-09');
    expect(normalizeDate('abc'), 'abc');
  });

  // 행크 공매 상세(auction_market.onbid_spec)의 모양 그대로 — 값은 지어낸 것.
  test('행크 공매 상세 → 명세서와 같은 연습지', () {
    final s = sheetFromHankOnbid({
      'base': {
        'mgmtNo': '2026-00000-001',
        'cltrNm': '서울특별시 양천구 신월동 0-0 테스트빌 제2층 제201호',
        'ctgrNm': '기타주거용건물',
        'orgNm': '한국자산관리공사',
        'dlgtOrg': '',
        'dstbEndDt': '2026-11-09',
        'etcDtl': '1.본건 개요 및 현황\n- 본건 주거용 주택으로 이용중인 것으로 탐\n문됨\n'
            '3.점유관계 현황\n- 본건 점유자는 보증금 2억에 임차하여 거주중인 것으로 조사됨',
      },
      'dstb': [
        {'dvsnNm': '임차인', 'irpsNm': '임차인', 'rqrAmt': 0, 'stupAmt': 0},
        {'dvsnNm': '질권', 'irpsNm': '테스트은행', 'rgstDt': '2020-12-23', 'rqrAmt': 150000000, 'stupAmt': 150000000},
        {'dvsnNm': '가압류', 'irpsNm': '주택도시보증공사', 'rgstDt': '2023-06-12', 'rqrAmt': 200000000, 'stupAmt': 100000000},
        {'dvsnNm': '위임기관', 'irpsNm': '테스트세무서', 'rgstDt': '2023-06-28', 'rqrAmt': 80000000, 'stupAmt': 0,
         'lglDt': '2021-11-19 ~ 2023-05-10'},
        {'dvsnNm': '교부청구', 'irpsNm': '테스트구청', 'rqrAmt': 500000, 'stupAmt': 0, 'lglDt': '2022-01-10 ~ 2026-01-10'},
      ],
      'rg': [
        {'rgNm': '소유권이전', 'rcDt': '2021-02-09', 'prsn': '홍길동', 'cAmt': 0},
        {'rgNm': '가압류', 'rcDt': '2023-06-12', 'prsn': '주택도시보증공사', 'cAmt': 100000000},
        {'rgNm': '압류', 'rcDt': '2023-06-28', 'prsn': '국', 'cAmt': 0},
        {'rgNm': '근저당권설정', 'rcDt': '2024-01-05', 'prsn': '테스트캐피탈', 'cAmt': 30000000},
      ],
      'leas': [],
      'ocpy': [
        {'nm': '이**', 'mvnDt': '2021-01-12', 'rltnNm': '전입세대주'},
      ],
    });
    expect(s.no, '2026-00000-001');
    expect(s.agency, '테스트세무서'); // dlgtOrg 가 비면 «위임기관» 줄
    expect(s.claimDeadline, '2026-11-09');
    expect(s.rights.map((r) => '${r.date} ${r.type} ${r.who}').toList(), [
      '2020-12-23 기타 테스트은행 150,000,000원 (질권)',
      '2023-06-12 가압류 주택도시보증공사 100,000,000원',
      '2023-06-28 압류 테스트세무서',
      '2024-01-05 근저당 테스트캐피탈 30,000,000원 · 등기부', // 배분요구 표에 없는 등기
    ]);
    expect(s.taxes.map((t) => '${t.date}~${t.end} ${t.who}').toList(), [
      '2021-11-19~2023-05-10 테스트세무서 80,000,000원',
      '2022-01-10~2026-01-10 테스트구청 500,000원',
    ]);
    expect(s.tenants.single.name, '이○○');
    expect(s.tenants.single.move, '2021-01-12');
    expect(s.tenants.single.requested, false);
    expect(s.warnings, [
      '본건 주거용 주택으로 이용중인 것으로 탐문됨',
      '본건 점유자는 보증금 2억에 임차하여 거주중인 것으로 조사됨',
    ]);

    final v = analyzeRights(s);
    expect(v.base!.date, '2023-06-12'); // 질권은 말소기준이 못 된다
    expect(v.level, 2); // 말소기준보다 먼저 전입 + 보증금 미상
  });
}
