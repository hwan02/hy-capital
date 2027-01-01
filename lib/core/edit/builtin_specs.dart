import '../theme/app_theme.dart';
import 'field_spec.dart';
import 'package:flutter/material.dart';

/// 기존(내장) 모듈의 편집 폼 정의: 테이블명 + 필드 + 강조색.
class BuiltinSpec {
  final String table;
  final String title;
  final Color accent;
  final List<FieldSpec> fields;

  /// 입력 중인 글을 이 기기에 임시저장한다(껐다 켜도 이어서 쓴다).
  final bool draft;
  const BuiltinSpec({
    required this.table,
    required this.title,
    required this.accent,
    required this.fields,
    this.draft = false,
  });
}

const goalsSpec = BuiltinSpec(
  table: 'goals',
  title: '목표',
  accent: AppColors.violet,
  fields: [
    FieldSpec(key: 'title', label: '목표 이름', type: FieldType.text, required: true),
    FieldSpec(key: 'unit', label: '단위', type: FieldType.select, required: true,
        options: ['KRW', 'count', 'percent']),
    FieldSpec(key: 'target_value', label: '목표값', type: FieldType.number),
    FieldSpec(key: 'current_value', label: '현재값', type: FieldType.number),
    FieldSpec(key: 'target_date', label: '목표일', type: FieldType.date),
    FieldSpec(key: 'status', label: '상태', type: FieldType.select,
        options: ['active', 'done']),
  ],
);

/// 자산 한 줄 (assets). 분류가 대시보드 «자산» 카드의 묶음이 된다.
const assetSpec = BuiltinSpec(
  table: 'assets',
  title: '자산',
  accent: AppColors.gold,
  fields: [
    FieldSpec(key: 'name', label: '이름 (계좌·사업)', type: FieldType.text, required: true),
    FieldSpec(key: 'category', label: '분류', type: FieldType.select, required: true,
        options: kAssetCategories),
    FieldSpec(key: 'amount', label: '지금 잔액', type: FieldType.money),
    FieldSpec(key: 'memo', label: '메모', type: FieldType.text),
  ],
);

/// 돈 관리 — 나누기 묶음. 다른 주머니 이름을 고르면 «그리로 보내는 돈»이 된다(money_math.dart).
const kMoneyGroups = [
  '안전', '수익', '연금', '단기', '비상금', '보험', '생활비', '월세', '교육',
  '세금', '사업확장', '고정비', '기타',
];

/// 돈 관리 — 나누기 항목 한 줄(시트 한 줄). 묶음 목록이 주머니마다 달라 그때그때 만든다.
/// [full] — 0107 을 돌린 뒤(어디로·% 칸이 있다).
BuiltinSpec moneyItemSpec({
  required Color accent,
  required List<String> groups,
  Map<String, String> groupLabels = const {},
  bool full = true,
}) =>
    BuiltinSpec(
      table: 'budget_items',
      title: '항목',
      accent: accent,
      fields: [
        const FieldSpec(key: 'name', label: '항목', required: true),
        FieldSpec(key: 'category', label: '묶음', type: FieldType.select,
            required: true, options: groups, optionLabels: groupLabels),
        FieldSpec(key: 'amount', label: '한 달 금액', type: FieldType.money,
            required: !full),
        if (full) ...[
          const FieldSpec(key: 'percent', label: '금액 대신 들어온 돈의 몇 %',
              type: FieldType.percent),
          const FieldSpec(key: 'place', label: '어디로 (계좌)'),
        ],
        const FieldSpec(key: 'pay_day', label: '나가는 날', type: FieldType.number),
        const FieldSpec(key: 'memo', label: '메모'),
      ],
    );

/// 돈 관리 — 할부. 개월 수가 있으면 끝나는 달과 남은 돈이 저절로 나온다.
BuiltinSpec moneyInstallmentSpec({
  required Color accent,
  List<String> parents = const [],
  Map<String, String> parentLabels = const {},
}) =>
    BuiltinSpec(
      table: 'budget_items',
      title: '할부',
      accent: accent,
      fields: [
        const FieldSpec(key: 'name', label: '무엇', required: true),
        const FieldSpec(key: 'amount', label: '한 달에 내는 돈',
            type: FieldType.money, required: true),
        const FieldSpec(key: 'start_month', label: '첫 달',
            type: FieldType.date, required: true),
        const FieldSpec(key: 'months', label: '몇 개월',
            type: FieldType.number, required: true),
        const FieldSpec(key: 'total', label: '총액', type: FieldType.money),
        if (parents.isNotEmpty)
          FieldSpec(key: 'parent_id', label: '어느 항목에서 나가나',
              type: FieldType.select, options: parents,
              optionLabels: parentLabels),
        const FieldSpec(key: 'pay_day', label: '나가는 날', type: FieldType.number),
        const FieldSpec(key: 'memo', label: '메모'),
      ],
    );

/// 돈 관리 — 한 주머니의 한 달 수입.
BuiltinSpec moneyIncomeSpec({
  required String title,
  required Color accent,
  bool salary = false,
}) =>
    BuiltinSpec(
      table: 'salary_months',
      title: title,
      accent: accent,
      fields: [
        FieldSpec(key: 'net', label: salary ? '실수령액' : '들어온 돈',
            type: FieldType.money, required: true),
        if (salary)
          const FieldSpec(key: 'gross', label: '세전', type: FieldType.money),
        const FieldSpec(key: 'paid_on', label: '들어온 날', type: FieldType.date),
        const FieldSpec(key: 'memo', label: '메모'),
      ],
    );

/// 자산 분류 — 이 순서대로 카드에 쌓인다. 부채는 순자산에서 뺀다.
const kAssetCategories = ['사업', '투자', '현금·예금', '연금', '부동산', '부채'];

/// 계획 한 줄 (plan_items). 기간·갈래로 «계획» 화면에 묶인다.
const planItemSpec = BuiltinSpec(
  table: 'plan_items',
  title: '계획',
  accent: AppColors.gold,
  fields: [
    FieldSpec(key: 'title', label: '할 일', type: FieldType.text, required: true),
    FieldSpec(key: 'horizon', label: '기간', type: FieldType.select, required: true,
        options: kPlanHorizons),
    FieldSpec(key: 'track', label: '갈래', type: FieldType.select, required: true,
        options: kPlanTracks),
    FieldSpec(key: 'metric', label: '어느 숫자 목표를 위한 일', type: FieldType.select,
        options: ['', ...kPlanMetrics], optionLabels: {'': '없음'}),
    FieldSpec(key: 'detail', label: '어떻게 · 기준', type: FieldType.longtext),
    FieldSpec(key: 'due_date', label: '기한', type: FieldType.date),
    FieldSpec(key: 'period_start', label: kPlanPeriodLabel, type: FieldType.date),
    FieldSpec(key: 'note', label: '내가 적은 것', type: FieldType.longtext, minLines: 4),
  ],
);

/// 할 일·숫자 목표가 «몇 주차·몇 개월차» 칸에 들어가는지 — 그 칸 안의 아무 날.
const kPlanPeriodLabel = '어느 주·달의 계획인지 (그 안의 아무 날)';

/// 계획 할 일에 «적기» — 제목이 곧 질문이라 칸 하나만. 쓰는 동안 임시저장.
BuiltinSpec planNoteSpec(String title) => BuiltinSpec(
      table: 'plan_items',
      title: title,
      accent: AppColors.gold,
      draft: true,
      fields: const [
        FieldSpec(key: 'note', label: '내가 적은 것', type: FieldType.longtext, minLines: 8),
      ],
    );

/// 계획의 «숫자 목표» 한 줄 — 같은 plan_items 표, target 이 있는 줄.
/// 갈래·이름은 폼에 없다 — 저장할 때 kPlanGoalFixed 로 채운다.
const planGoalSpec = BuiltinSpec(
  table: 'plan_items',
  title: '숫자 목표',
  accent: AppColors.primary,
  fields: [
    FieldSpec(key: 'horizon', label: '기간', type: FieldType.select, required: true,
        options: kPlanHorizons),
    FieldSpec(key: 'metric', label: '무엇', type: FieldType.select, required: true,
        options: kPlanMetrics),
    FieldSpec(key: 'target', label: '목표 (현금흐름은 한 달에)', type: FieldType.money,
        required: true),
    FieldSpec(key: 'detail', label: '어떻게 만드나', type: FieldType.longtext),
    FieldSpec(key: 'due_date', label: '기한', type: FieldType.date),
    FieldSpec(key: 'period_start', label: kPlanPeriodLabel, type: FieldType.date),
  ],
);
const kPlanGoalFixed = {'track': '목표', 'title': '숫자 목표'};

/// 숫자 목표 — 순자산과 월 현금흐름(월급 제외). 현금흐름은 법인·개인을 나누지 않는다 —
/// 어느 쪽 명의로 할지는 그때그때 유리한 쪽을 고른다(11/05).
const kPlanMetrics = ['순자산', '월 현금흐름'];

/// 여행 버킷리스트 한 곳. 좌표는 폼에 없다 — 저장할 때 이름으로 찾는다(travel_screen.dart).
const travelPlaceSpec = BuiltinSpec(
  table: 'travel_places',
  title: '가고 싶은 곳',
  accent: AppColors.violet,
  fields: [
    FieldSpec(key: 'name', label: '어디 (도시·장소 — 예: 교토, 파타고니아)', type: FieldType.text,
        required: true),
    FieldSpec(key: 'country', label: '나라 (비우면 지도에서 찾은 나라)', type: FieldType.text),
    FieldSpec(key: 'memo', label: '거기서 하고 싶은 것', type: FieldType.longtext),
    FieldSpec(key: 'visited_on', label: '다녀온 날 (아직이면 비워 둔다)', type: FieldType.date),
  ],
);

/// 계획 기간 — 긴 것부터. 화면의 칩 순서도 이것.
const kPlanHorizons = ['10년', '5년', '3년', '1년', '6개월', '3개월', '1개월', '1주'];

/// 계획 갈래 — «비전»은 맨 위 큰 목표 칸, 나머지는 길라잡이.
/// 사업 = 공간 사업(에비·고시원·공유오피스·스터디카페…), 교육 = 월천 강의·커뮤니티.
const kPlanTracks = ['비전', '경공매', '사업', '교육', '인스타', '재무', '여행'];

const airbnbSpec = BuiltinSpec(
  table: 'airbnb_units',
  title: '에비 호점',
  accent: AppColors.sky,
  fields: [
    FieldSpec(key: 'name', label: '호점 이름', type: FieldType.text, required: true),
    FieldSpec(key: 'status', label: '상태', type: FieldType.select, required: true,
        options: ['planning', 'preparing', 'open']),
    FieldSpec(key: 'reserve_fund', label: '준비금', type: FieldType.money),
    FieldSpec(key: 'target_fund', label: '목표자금', type: FieldType.money),
    FieldSpec(key: 'expected_open', label: '예상 오픈일', type: FieldType.date),
    FieldSpec(key: 'monthly_profit', label: '이번 달 순이익', type: FieldType.money),
    FieldSpec(key: 'monthly_target', label: '월 목표 순이익', type: FieldType.money),
    // 매월 10일 «월세 (자동)» 고정비로 들어간다(scripts/airbnb_rent.py).
    FieldSpec(key: 'monthly_rent', label: '월세 (매월 10일 자동 고정비)', type: FieldType.money),
  ],
);

const shortsSpec = BuiltinSpec(
  table: 'shorts_channels',
  title: '숏폼 채널',
  accent: AppColors.rose,
  fields: [
    FieldSpec(key: 'name', label: '채널명', type: FieldType.text, required: true),
    FieldSpec(key: 'platform', label: '플랫폼', type: FieldType.select, required: true,
        options: ['YouTube', 'TikTok', 'Instagram']),
    FieldSpec(key: 'link', label: '채널 링크', type: FieldType.text),
    FieldSpec(key: 'uploads', label: '업로드 수', type: FieldType.number),
    FieldSpec(key: 'views', label: '조회수', type: FieldType.number),
    FieldSpec(key: 'revenue', label: '매출', type: FieldType.money),
    FieldSpec(key: 'net_profit', label: '순이익', type: FieldType.money),
  ],
);

const landSpec = BuiltinSpec(
  table: 'land_projects',
  title: '토지 프로젝트',
  accent: Color(0xFFB4844E),
  fields: [
    FieldSpec(key: 'name', label: '후보지', type: FieldType.text, required: true),
    FieldSpec(key: 'status', label: '상태', type: FieldType.select, required: true,
        options: ['reviewing', 'holding', 'sold']),
    FieldSpec(key: 'principal', label: '원금', type: FieldType.money),
    FieldSpec(key: 'target_price', label: '목표 매도가', type: FieldType.money),
    FieldSpec(key: 'reserve_fund', label: '사업자금 적립', type: FieldType.money),
    FieldSpec(key: 'target_fund', label: '사업자금 목표', type: FieldType.money),
    FieldSpec(key: 'catalyst', label: '개발호재', type: FieldType.longtext),
    FieldSpec(key: 'analysis', label: '분석', type: FieldType.longtext),
    FieldSpec(key: 'expert_opinion', label: '전문가 의견', type: FieldType.longtext),
  ],
);

const auctionSpec = BuiltinSpec(
  table: 'auction_properties',
  title: '경매 물건',
  accent: Color(0xFF14B8A6),
  fields: [
    FieldSpec(key: 'title', label: '물건명/단지', type: FieldType.text, required: true),
    FieldSpec(key: 'address', label: '주소', type: FieldType.text),
    FieldSpec(key: 'case_no', label: '사건번호', type: FieldType.text),
    FieldSpec(
        key: 'status',
        label: '상태',
        type: FieldType.select,
        required: true,
        options: [
          'interest',
          'researching',
          'visited',
          'bidding',
          'won',
          'sold',
          'pass'
        ]),
    FieldSpec(key: 'current_price', label: '현재시세', type: FieldType.money),
    FieldSpec(key: 'expected_sale_price', label: '예상매도가', type: FieldType.money),
    FieldSpec(key: 'min_price', label: '최저가', type: FieldType.money),
    FieldSpec(key: 'bid_price', label: '예상입찰가', type: FieldType.money),
    FieldSpec(key: 'loan_amount', label: '경락잔금대출', type: FieldType.money),
    FieldSpec(key: 'acquisition_cost', label: '취득·등기비', type: FieldType.money),
    FieldSpec(key: 'repair_cost', label: '수리/인테리어', type: FieldType.money),
    FieldSpec(key: 'eviction_cost', label: '명도비', type: FieldType.money),
    FieldSpec(key: 'other_cost', label: '기타/예비비/미납관리비', type: FieldType.money),
    FieldSpec(key: 'sale_cost', label: '매도비용(중개 등)', type: FieldType.money),
    FieldSpec(key: 'finance_cost', label: '대출이자/금융비용', type: FieldType.money),
    FieldSpec(key: 'target_profit', label: '목표수익', type: FieldType.money),
    FieldSpec(key: 'score', label: '투자점수(0~100)', type: FieldType.number),
    FieldSpec(
        key: 'verdict',
        label: '판단',
        type: FieldType.select,
        options: ['GO', 'HOLD', 'PASS']),
    FieldSpec(key: 'memo', label: '조사·메모 (#시세 #대출 #권리 #명도 #현장 …)', type: FieldType.longtext),
  ],
);

const dividendSpec = BuiltinSpec(
  table: 'dividend_holdings',
  title: '배당 종목',
  accent: AppColors.primary,
  fields: [
    // 티커만 적으면 이름·현재가·연배당률은 저장할 때 받아 채운다(withDividendQuote, 12/17 «평가액을 적는게
    // 맞아?? 알아서 판단 가능하잖아», «티커만 넣으면 찾아서 이름 찾아올수있지않아?»).
    FieldSpec(key: 'symbol', label: '티커/코드 (국장 6자리 예 441800, 미장 심볼 예 AGNC)', type: FieldType.text,
        required: true),
    FieldSpec(key: 'ticker', label: '종목 이름 (비우면 티커로 찾아 넣음)', type: FieldType.text),
    FieldSpec(key: 'owner', label: '누구', type: FieldType.select, required: true,
        options: ['와이프', '남편']),
    FieldSpec(key: 'account', label: '계좌', type: FieldType.select, required: true,
        options: ['일반', '연금', 'ISA', 'IRP']),
    FieldSpec(key: 'market', label: '시장', type: FieldType.select, required: true,
        options: ['국장', '미장']),
    FieldSpec(key: 'shares', label: '수량(주)', type: FieldType.number),
    FieldSpec(key: 'purchase_amount', label: '매입액 (주당, 미장은 \$)', type: FieldType.number),
  ],
);

const taskSpec = BuiltinSpec(
  table: 'tasks',
  title: '할 일',
  accent: AppColors.primary,
  fields: [
    // 할 일은 길게 적는 경우가 많다 — 한 줄 칸이면 수정할 때 끝이 안 보였다.
    FieldSpec(
        key: 'title',
        label: '할 일',
        type: FieldType.longtext,
        minLines: 3,
        required: true,
        showLabel: false),
    FieldSpec(
        key: 'module',
        label: '분류',
        showLabel: false,
        type: FieldType.select,
        options: ['airbnb', 'shorts', '토지', '경매', '배당금']),
    FieldSpec(
        key: 'due_date', label: '기한', type: FieldType.date, showLabel: false),
    FieldSpec(key: 'done', label: '완료', type: FieldType.boolean),
  ],
);

/// 대시보드 빠른 메모. 제목을 짓게 하면 안 쓰게 된다 — 본문 하나만.
const memoSpec = BuiltinSpec(
  table: 'memos',
  title: '메모',
  accent: AppColors.gold,
  // 쓰다가 앱을 껐다 켜서 날아간 적이 있다(11/04).
  draft: true,
  fields: [
    // 메모는 길게 쓴다 — 2줄 칸이면 쓰는 동안 한 줄씩 밀려 답답했다.
    FieldSpec(
        key: 'body',
        label: '메모',
        type: FieldType.longtext,
        required: true,
        minLines: 8),
    FieldSpec(key: 'pinned', label: '위에 고정', type: FieldType.boolean),
  ],
);

const cashFlowSpec = BuiltinSpec(
  table: 'cash_flows',
  title: '자금 흐름',
  accent: AppColors.gold,
  fields: [
    FieldSpec(key: 'source', label: '유입원', type: FieldType.text, required: true),
    FieldSpec(key: 'target', label: '배분처', type: FieldType.text, required: true),
    FieldSpec(key: 'amount', label: '금액', type: FieldType.money, required: true),
    FieldSpec(key: 'occurred_on', label: '일자', type: FieldType.date),
    FieldSpec(key: 'is_salary', label: '월급 여부', type: FieldType.boolean),
    FieldSpec(key: 'memo', label: '메모', type: FieldType.text),
  ],
);

const dividendHoldingSpec = dividendSpec;

const incomeSpec = BuiltinSpec(
  table: 'income_sources',
  title: '들어오는 돈',
  accent: AppColors.gold,
  fields: [
    FieldSpec(key: 'label', label: '수입원', type: FieldType.text, required: true),
    FieldSpec(key: 'monthly_amount', label: '월 금액', type: FieldType.money, required: true),
  ],
);

const allocationSpec = BuiltinSpec(
  table: 'allocations',
  title: '자금 분배',
  accent: AppColors.gold,
  fields: [
    FieldSpec(key: 'label', label: '배분처', type: FieldType.text, required: true),
    FieldSpec(key: 'pool', label: '자금 종류', type: FieldType.select, required: true,
        options: ['business', 'salary']),
    FieldSpec(key: 'monthly_amount', label: '월 배분액', type: FieldType.money, required: true),
    FieldSpec(key: 'memo', label: '메모', type: FieldType.text),
  ],
);

/// 목표·기준선 설정 (profiles 는 id 로 update).
const profileSpec = BuiltinSpec(
  table: 'profiles',
  title: '목표 · 기준선',
  accent: AppColors.primary,
  fields: [
    FieldSpec(key: 'display_name', label: '이름', type: FieldType.text),
    FieldSpec(
        key: 'freedom_target',
        label: '월 목표 현금흐름 (Freedom 기준선)',
        type: FieldType.money,
        required: true),
    FieldSpec(key: 'monthly_expenses', label: '월 생활비', type: FieldType.money),
    FieldSpec(key: 'net_worth_goal', label: '순자산 목표', type: FieldType.money),
  ],
);

/// 이번 달 재무 현황 입력 (financial_snapshots).
const snapshotSpec = BuiltinSpec(
  table: 'financial_snapshots',
  title: '재무 현황',
  accent: AppColors.gold,
  fields: [
    FieldSpec(key: 'as_of', label: '기준일', type: FieldType.date, required: true),
    FieldSpec(key: 'net_worth', label: '순자산', type: FieldType.money),
    FieldSpec(key: 'cash', label: '현금', type: FieldType.money),
    FieldSpec(
        key: 'non_salary_cashflow',
        label: '월급 제외 현금흐름',
        type: FieldType.money),
    FieldSpec(key: 'salary_cashflow', label: '월급 현금흐름', type: FieldType.money),
  ],
);

/// 공모주 청약. 수익금·수익률은 계산값이므로 입력 필드에 없다.
const ipoSpec = BuiltinSpec(
  table: 'ipo_subscriptions',
  title: '공모주',
  accent: Color(0xFF6366F1),
  fields: [
    FieldSpec(key: 'name', label: '종목', type: FieldType.text, required: true),
    FieldSpec(
        key: 'broker',
        label: '증권사',
        type: FieldType.select,
        options: [
          '한투',
          '신한투자',
          '삼성',
          '나무',
          'KB',
          '미래에셋',
          '키움',
          'NH',
          '대신',
          '하나',
          '기타'
        ]),
    FieldSpec(key: 'offer_price', label: '공모가 (주당)', type: FieldType.money, required: true),
    FieldSpec(key: 'shares', label: '배정 수량(주)', type: FieldType.number),
    FieldSpec(key: 'sell_price', label: '매도가 (주당 · 비우면 미매도)', type: FieldType.money),
    FieldSpec(key: 'sub_start', label: '청약 시작', type: FieldType.date),
    FieldSpec(key: 'sub_end', label: '청약 마감', type: FieldType.date),
    FieldSpec(key: 'refund_date', label: '환불일', type: FieldType.date),
    FieldSpec(key: 'listing_date', label: '상장일', type: FieldType.date),
    FieldSpec(key: 'band_low', label: '희망공모가 하단', type: FieldType.money),
    FieldSpec(key: 'band_high', label: '희망공모가 상단', type: FieldType.money),
    FieldSpec(key: 'invested', label: '청약금(증거금)', type: FieldType.money),
    FieldSpec(key: 'competition_rate', label: '경쟁률', type: FieldType.number),
    FieldSpec(key: 'memo', label: '메모', type: FieldType.text),
  ],
);

/// 서울 25개 자치구 — 모아타운·신통기획은 서울시 제도라 서울이 기본이다.
/// 서울 외 지역(경기 등)은 '서울 외'를 고르고 구역명에 적는다.
const seoulDistricts = [
  '강남구', '강동구', '강북구', '강서구', '관악구', '광진구', '구로구', '금천구',
  '노원구', '도봉구', '동대문구', '동작구', '마포구', '서대문구', '서초구',
  '성동구', '성북구', '송파구', '양천구', '영등포구', '용산구', '은평구',
  '종로구', '중구', '중랑구', '서울 외',
];

/// 구역 — 모아타운·신통기획 선정지.
const zoneSpec = BuiltinSpec(
  table: 'zones',
  title: '구역',
  accent: AppColors.violet,
  fields: [
    FieldSpec(key: 'name', label: '구역명 (예: 강서구 화곡동 354)', type: FieldType.text, required: true),
    FieldSpec(
        key: 'kind',
        label: '종류',
        type: FieldType.select,
        required: true,
        options: ['모아타운', '신통기획', '일반']),
    FieldSpec(
        key: 'district',
        label: '자치구',
        type: FieldType.select,
        options: seoulDistricts),
    FieldSpec(key: 'consent_rate', label: '조합설립 동의율(%)', type: FieldType.percent),
    FieldSpec(key: 'union_expected', label: '조합설립 예상 시기', type: FieldType.date),
    FieldSpec(key: 'memo', label: '메모 (강의 사례·특이사항)', type: FieldType.longtext),
  ],
);

/// 단지 — 조사·임장이 붙는 단위.
const complexSpec = BuiltinSpec(
  table: 'complexes',
  title: '단지',
  accent: AppColors.sky,
  fields: [
    FieldSpec(key: 'name', label: '단지명 (예: 남성아트빌)', type: FieldType.text, required: true),
    FieldSpec(
        key: 'kind',
        label: '종류',
        type: FieldType.select,
        required: true,
        options: ['빌라', '다세대', '연립', '아파트', '기타']),
    FieldSpec(
        key: 'district',
        label: '자치구',
        type: FieldType.select,
        options: seoulDistricts),
    FieldSpec(key: 'address', label: '주소', type: FieldType.text),
    FieldSpec(key: 'memo', label: '메모', type: FieldType.longtext),
  ],
);

/// 단타 사례 (flip_cases, 0095). 부동산 › 단타 사례 탭.
const flipCaseSpec = BuiltinSpec(
  table: 'flip_cases',
  title: '단타 사례',
  accent: AppColors.primary,
  draft: true,
  fields: [
    FieldSpec(key: 'title', label: '한 줄 (예: 은천2구역 법인 빌라 3개월 세전 2천)', type: FieldType.text, required: true),
    FieldSpec(key: 'who', label: '누구 (닉네임)', type: FieldType.text),
    FieldSpec(key: 'course', label: '들은 강의 (예: 서투반, 서투스 5·6기)', type: FieldType.text),
    FieldSpec(key: 'source', label: '출처', type: FieldType.select, options: ['카페', '수업', '책', '기타']),
    FieldSpec(key: 'url', label: '원문 링크', type: FieldType.text),
    FieldSpec(key: 'zone', label: '지역·구역', type: FieldType.text),
    FieldSpec(key: 'zone_kind', label: '사업', type: FieldType.select,
        options: ['모아타운', '신통', '재개발', '가로주택', '기타']),
    FieldSpec(key: 'stage_at_buy', label: '살 때 단계', type: FieldType.text),
    FieldSpec(key: 'exit_point', label: '판 시점 (예: 조합설립인가 전)', type: FieldType.text),
    FieldSpec(key: 'buy_way', label: '사는 방법', type: FieldType.select, options: ['경매', '공매', '일반매매']),
    FieldSpec(key: 'owner', label: '명의', type: FieldType.select, options: ['법인', '개인', '공투']),
    FieldSpec(key: 'official_price', label: '공주가', type: FieldType.money),
    FieldSpec(key: 'buy_price', label: '낙찰가·매수가', type: FieldType.money),
    FieldSpec(key: 'sell_price', label: '매도가', type: FieldType.money),
    FieldSpec(key: 'profit', label: '세전 수익', type: FieldType.money),
    FieldSpec(key: 'hold_months', label: '보유 개월', type: FieldType.number),
    FieldSpec(key: 'bought_on', label: '산 날', type: FieldType.date),
    FieldSpec(key: 'sold_on', label: '판 날 (잔금)', type: FieldType.date),
    FieldSpec(key: 'lesson', label: '배울 점', type: FieldType.longtext),
    FieldSpec(key: 'detail', label: '자세한 내용 (수업·책)', type: FieldType.longtext),
  ],
);

/// 성공사례 (success_cases, 0106). 부동산 › 성공사례 탭.
const successCaseSpec = BuiltinSpec(
  table: 'success_cases',
  title: '성공사례',
  accent: AppColors.gold,
  draft: true,
  fields: [
    FieldSpec(key: 'category', label: '분류 (예: 공주가 1억 이하, 다가구 현금흐름)', type: FieldType.text, required: true),
    FieldSpec(key: 'title', label: '한 줄', type: FieldType.text, required: true),
    FieldSpec(key: 'who', label: '누구 (닉네임)', type: FieldType.text),
    FieldSpec(key: 'url', label: '원문 링크', type: FieldType.text),
    FieldSpec(key: 'posted_on', label: '글 날짜', type: FieldType.date),
    FieldSpec(key: 'region', label: '지역', type: FieldType.text),
    FieldSpec(key: 'property_type', label: '종류 (빌라, 다가구 …)', type: FieldType.text),
    FieldSpec(key: 'buy_way', label: '사는 방법', type: FieldType.select, options: ['경매', '공매', '일반매매']),
    FieldSpec(key: 'strategy', label: '전략 (단타 매도, 월세 현금흐름 …)', type: FieldType.text),
    FieldSpec(key: 'official_price', label: '공주가', type: FieldType.money),
    FieldSpec(key: 'buy_price', label: '낙찰가·매수가', type: FieldType.money),
    FieldSpec(key: 'invest', label: '실투자', type: FieldType.money),
    FieldSpec(key: 'sell_price', label: '매도가', type: FieldType.money),
    FieldSpec(key: 'monthly_cashflow', label: '월 순수익', type: FieldType.money),
    FieldSpec(key: 'profit', label: '세전 수익', type: FieldType.money),
    FieldSpec(key: 'hold_months', label: '보유 개월', type: FieldType.number),
    FieldSpec(key: 'summary', label: '핵심', type: FieldType.longtext),
    FieldSpec(key: 'lesson', label: '배울 점', type: FieldType.longtext),
  ],
);

/// 대출 상담사. 표가 아니라 비공개 파일에 저장한다(consultants_store.dart). table 은 임시저장 이름으로만 쓴다.
const consultantSpec = BuiltinSpec(
  table: 'loan_consultants',
  title: '상담사',
  accent: AppColors.sky,
  draft: true,
  fields: [
    FieldSpec(key: 'name', label: '이름', type: FieldType.text),
    FieldSpec(key: 'org', label: '소속', type: FieldType.text),
    FieldSpec(key: 'phone', label: '번호', type: FieldType.text, required: true),
    FieldSpec(key: 'status', label: '상태', type: FieldType.select, required: true, 
        options: ['가능', '조건부', '통화 필요', '어려움']),
    FieldSpec(key: 'recommended', label: '추천', type: FieldType.boolean),
    FieldSpec(key: 'last_reply', label: '마지막 답장', type: FieldType.date),
    FieldSpec(key: 'limit', label: '한도', type: FieldType.longtext),
    FieldSpec(key: 'rate', label: '금리', type: FieldType.text),
    FieldSpec(key: 'note', label: '메모', type: FieldType.longtext),
    FieldSpec(key: 'replied', label: '답한 문의', type: FieldType.text),
  ],
);
