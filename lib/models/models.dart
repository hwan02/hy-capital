// HY CAPITAL 도메인 모델. Supabase row(Map)로부터 파싱.

double _d(dynamic v) => v == null ? 0 : (v as num).toDouble();
int _i(dynamic v) => v == null ? 0 : (v as num).toInt();
DateTime? _date(dynamic v) => v == null ? null : DateTime.parse(v as String);

class Profile {
  final String id;
  final String? displayName;
  final double monthlyExpenses;
  final double netWorthGoal;
  final double freedomTarget; // 월 목표 현금흐름 (Freedom Score 기준선)
  final String poolBusinessLabel;
  final String poolSalaryLabel;

  /// 경매에 쓸 수 있는 돈. 전체 현금과 분리해서 관리한다(0 이면 미설정).
  final double auctionBudget;

  Profile({
    required this.id,
    this.displayName,
    required this.monthlyExpenses,
    required this.netWorthGoal,
    required this.freedomTarget,
    required this.poolBusinessLabel,
    required this.poolSalaryLabel,
    this.auctionBudget = 0,
  });

  factory Profile.fromMap(Map<String, dynamic> m) => Profile(
        id: m['id'],
        displayName: m['display_name'],
        monthlyExpenses: _d(m['monthly_expenses']),
        netWorthGoal: _d(m['net_worth_goal']),
        freedomTarget:
            m['freedom_target'] == null ? 10000000 : _d(m['freedom_target']),
        poolBusinessLabel: m['pool_business_label'] ?? '사업자금',
        poolSalaryLabel: m['pool_salary_label'] ?? '월급·개인자금',
        auctionBudget: _d(m['auction_budget']),
      );
}

class FinancialSnapshot {
  final String id;
  final DateTime asOf;
  final double netWorth;
  final double cash;
  final double nonSalaryCashflow;
  final double salaryCashflow;

  FinancialSnapshot({
    required this.id,
    required this.asOf,
    required this.netWorth,
    required this.cash,
    required this.nonSalaryCashflow,
    required this.salaryCashflow,
  });

  factory FinancialSnapshot.fromMap(Map<String, dynamic> m) => FinancialSnapshot(
        id: m['id'],
        asOf: DateTime.parse(m['as_of']),
        netWorth: _d(m['net_worth']),
        cash: _d(m['cash']),
        nonSalaryCashflow: _d(m['non_salary_cashflow']),
        salaryCashflow: _d(m['salary_cashflow']),
      );
}

class CashFlow {
  final String id;
  final DateTime occurredOn;
  final String source;
  final String target;
  final double amount;
  final bool isSalary;
  final String? memo;

  CashFlow({
    required this.id,
    required this.occurredOn,
    required this.source,
    required this.target,
    required this.amount,
    required this.isSalary,
    this.memo,
  });

  factory CashFlow.fromMap(Map<String, dynamic> m) => CashFlow(
        id: m['id'],
        occurredOn: DateTime.parse(m['occurred_on']),
        source: m['source'],
        target: m['target'],
        amount: _d(m['amount']),
        isSalary: m['is_salary'] ?? false,
        memo: m['memo'],
      );
}

class AirbnbUnit {
  final String id;
  final String name;
  final String status; // planning|preparing|open
  final double reserveFund;
  final double targetFund;
  final DateTime? expectedOpen;
  final double monthlyProfit;
  final double monthlyTarget;
  final double monthlyRent; // 매월 10일 자동 고정비
  final double roi;
  final double occupancy;

  AirbnbUnit({
    required this.id,
    required this.name,
    required this.status,
    required this.reserveFund,
    required this.targetFund,
    required this.expectedOpen,
    required this.monthlyProfit,
    required this.monthlyTarget,
    this.monthlyRent = 0,
    required this.roi,
    required this.occupancy,
  });

  double get progress =>
      targetFund <= 0 ? 0 : (reserveFund / targetFund).clamp(0, 1).toDouble();

  factory AirbnbUnit.fromMap(Map<String, dynamic> m) => AirbnbUnit(
        id: m['id'],
        name: m['name'],
        status: m['status'],
        reserveFund: _d(m['reserve_fund']),
        targetFund: _d(m['target_fund']),
        expectedOpen: _date(m['expected_open']),
        monthlyProfit: _d(m['monthly_profit']),
        monthlyTarget: _d(m['monthly_target']),
        monthlyRent: _d(m['monthly_rent']),
        roi: _d(m['roi']),
        occupancy: _d(m['occupancy']),
      );
}

class ShortsChannel {
  final String id;
  final String name;
  final String platform;
  final String? link;
  final int uploads;
  final int views;
  final double rpm;
  final double revenue;
  final double netProfit;
  final double roi;
  final double reinvestRatio;
  final double monthlyTarget;

  /// 유튜브 수익화 — 구독자와 그 값을 스튜디오에서 읽은 날(0081).
  /// [views] 는 유효 Shorts 조회수(최근 90일)다. scripts/ypp_shorts.py 가 고친다.
  final int subscribers;
  final DateTime? statsAt;

  /// 가장 최근에 올린 영상(0101) — scripts/yt_public.py 가 공개 RSS 에서 채운다.
  final LatestVideo? latestVideo;

  ShortsChannel({
    required this.id,
    required this.name,
    required this.platform,
    this.link,
    required this.uploads,
    required this.views,
    required this.rpm,
    required this.revenue,
    required this.netProfit,
    required this.roi,
    required this.reinvestRatio,
    required this.monthlyTarget,
    this.subscribers = 0,
    this.statsAt,
    this.latestVideo,
  });

  factory ShortsChannel.fromMap(Map<String, dynamic> m) => ShortsChannel(
        id: m['id'],
        name: m['name'],
        platform: m['platform'],
        link: m['link'],
        uploads: _i(m['uploads']),
        views: _i(m['views']),
        rpm: _d(m['rpm']),
        revenue: _d(m['revenue']),
        netProfit: _d(m['net_profit']),
        roi: _d(m['roi']),
        reinvestRatio: _d(m['reinvest_ratio']),
        monthlyTarget: _d(m['monthly_target']),
        subscribers: _i(m['subscribers']),
        statsAt: _date(m['stats_at']),
        latestVideo: LatestVideo.fromMap(m['latest_video']),
      );
}

class LatestVideo {
  final String id;
  final String title;
  final int views;
  final DateTime? at;
  LatestVideo({required this.id, required this.title, required this.views, this.at});

  static LatestVideo? fromMap(dynamic m) {
    if (m is! Map || m['id'] == null) return null;
    return LatestVideo(
      id: m['id'] as String,
      title: (m['title'] as String?) ?? '',
      views: _i(m['views']),
      at: m['at'] == null ? null : DateTime.tryParse(m['at'] as String)?.toLocal(),
    );
  }

  String get url => 'https://www.youtube.com/shorts/$id';
}

class LandProject {
  final String id;
  final String name;
  final String? analysis;
  final String? catalyst;
  final double principal;
  final double targetPrice;
  final String? expertOpinion;
  final String status; // reviewing|holding|sold
  final double reserveFund; // 사업자금 적립
  final double targetFund;  // 사업자금 목표

  LandProject({
    required this.id,
    required this.name,
    this.analysis,
    this.catalyst,
    required this.principal,
    required this.targetPrice,
    this.expertOpinion,
    required this.status,
    required this.reserveFund,
    required this.targetFund,
  });

  double get expectedReturnPct =>
      principal <= 0 ? 0 : ((targetPrice - principal) / principal) * 100;

  double get fundProgress =>
      targetFund <= 0 ? 0 : (reserveFund / targetFund).clamp(0, 1).toDouble();

  factory LandProject.fromMap(Map<String, dynamic> m) => LandProject(
        id: m['id'],
        name: m['name'],
        analysis: m['analysis'],
        catalyst: m['catalyst'],
        principal: _d(m['principal']),
        targetPrice: _d(m['target_price']),
        expertOpinion: m['expert_opinion'],
        status: m['status'],
        reserveFund: _d(m['reserve_fund']),
        targetFund: _d(m['target_fund']),
      );
}

/// 부동산 경매 투자 판단 물건. 돈 관련 값은 원(₩) 단위.
/// 필요현금·순수익·ROI·최대입찰가는 저장하지 않고 계산으로 파생한다.
class AuctionProperty {
  final String id;
  final String title;
  final String? address;
  final String? caseNo;
  final String status; // interest|researching|visited|bidding|won|sold|pass
  final double currentPrice; // 현재시세
  final double expectedSalePrice; // 예상매도가
  final double minPrice; // 최저가
  final double bidPrice; // 예상입찰가
  final double loanAmount; // 경락잔금대출
  final double acquisitionCost; // 취득·등기비
  final double repairCost; // 수리/인테리어
  final double evictionCost; // 명도비
  final double otherCost; // 기타/예비비/미납관리비
  final double saleCost; // 매도비용
  final double financeCost; // 대출이자/금융비용
  final double targetProfit; // 목표수익
  final double score; // 투자점수 0~100
  final String verdict; // GO|HOLD|PASS
  final String? memo;
  final Map<String, dynamic> checklist; // 입찰 전 체크리스트(온라인·오프라인·권리·최종점검)
  final List<String> images; // 스크린샷 base64 data URL 목록
  final DateTime? bidDate; // 매각기일
  final String? court; // 입찰법원·계
  final double appraisalPrice; // 감정가
  final double deposit; // 입찰보증금 (통상 최저가 10%, 재매각은 20~30%)
  final String? propertyKind; // 아파트|빌라|다세대|오피스텔|기타
  final String strategy; // flip=아파트 차익 · plus=모아·신속 빌라 플피
  final double jeonsePrice; // 전세 시세 (플피 판정의 핵심)
  final String? districtType; // 모아타운|신통기획|없음
  final String? complexId; // 소속 단지 — 시세를 여기서 상속받는다
  final String acquisition; // auction=경매 · quick_sale=급매
  final String mode; // sim=모의 · real=실제 (모의투자 트레이닝)
  final double actualPrice; // 실제 낙찰가 (결과 회고용)
  final String? reason; // 입찰 판단 근거 — 왜 이 물건/이 가격
  final String? review; // 원인분석(회고) — 내 입찰가 vs 낙찰가
  final bool alertEnabled; // 매각기일 알림 받기 (D-3·2·1)
  final bool excluded; // 목록에서 제외(삭제 아님)
  final String? corpStatus; // 법인 취득세: ok(공주가1억↓·중과제외) | heavy(중과12%) | check(확인필요)
  // ── 모아타운 단타 판정(6게이트) ──
  final double officialPrice; // 공주가(시가표준액) 원
  final double landShare; // 대지지분 ㎡
  final String? projectZone; // 사업시행구역: out(미해당)|in(해당)|unknown
  final int recentDeals; // 최근 6~12개월 실거래 건수
  final int listingsCount; // 현재 매물 수
  final String? moaNote; // 권리산정일·입주권 승계·기타 임장 메모
  final Map<String, dynamic> checks; // 손품·발품 체크리스트 key→bool

  // ── 진행 일정 ──────────────────────────────────────────
  final DateTime? wonDate; // 낙찰일
  final DateTime? balanceDue; // 잔금 납부 기한 — 넘기면 보증금 몰수
  final DateTime? evictDue; // 명도 목표일 / 합의 이사일
  /// 건축물대장 사용승인일. «단독 판정 기준이 아니다» — 한 방향 추론에만 쓴다.
  /// 판정은 모아=허가·착공신고, 신통=보존등기 접수일로 한다(rightsCheck 참조).
  final DateTime? approvedOn;

  /// 건축허가일 — 모아타운(빈집법) 판정.
  final DateTime? permitOn;

  /// 착공신고일 — 모아타운(빈집법) 판정. 기준일«까지» 득했어야 분양대상.
  final DateTime? startOn;

  /// 소유권 보존등기 접수일 — 신통기획(도정법) 판정.
  /// 기준일 «다음 날까지» 접수됐으면 구분소유권 확보로 본다.
  final DateTime? registOn;
  final DateTime? repairDue; // 수리 완료 목표일
  final DateTime? exitDue; // 매도·전세 세팅 목표일
  final DateTime? soldDate; // 매도·전세 세팅 완료일

  AuctionProperty({
    required this.id,
    required this.title,
    this.address,
    this.caseNo,
    required this.status,
    required this.currentPrice,
    required this.expectedSalePrice,
    required this.minPrice,
    required this.bidPrice,
    required this.loanAmount,
    required this.acquisitionCost,
    required this.repairCost,
    required this.evictionCost,
    required this.otherCost,
    required this.saleCost,
    required this.financeCost,
    required this.targetProfit,
    required this.score,
    required this.verdict,
    this.memo,
    this.checklist = const {},
    this.images = const [],
    this.bidDate,
    this.court,
    this.appraisalPrice = 0,
    this.deposit = 0,
    this.propertyKind,
    this.strategy = 'flip',
    this.jeonsePrice = 0,
    this.districtType,
    this.complexId,
    this.acquisition = 'auction',
    this.mode = 'sim',
    this.actualPrice = 0,
    this.reason,
    this.review,
    this.alertEnabled = false,
    this.excluded = false,
    this.corpStatus,
    this.officialPrice = 0,
    this.landShare = 0,
    this.projectZone,
    this.recentDeals = 0,
    this.listingsCount = 0,
    this.moaNote,
    this.checks = const {},
    this.wonDate,
    this.balanceDue,
    this.evictDue,
    this.approvedOn,
    this.permitOn,
    this.startOn,
    this.registOn,
    this.repairDue,
    this.exitDue,
    this.soldDate,
  });

  /// 급매(일반 매매)인가. 경매와 계산 틀은 같고 이름만 다르다 —
  /// 최저가→호가, 입찰보증금→계약금, 예상입찰가→협상가.
  bool get isQuickSale => acquisition == 'quick_sale';
  String get priceLabel => isQuickSale ? '호가' : '최저가';
  String get bidLabel => isQuickSale ? '협상가' : '예상입찰가';
  String get depositLabel => isQuickSale ? '계약금' : '입찰보증금';

  /// 모아·신속 선정지 빌라 플피 전략인가.
  bool get isPlus => strategy == 'plus';

  /// 선투입 부대비용 — 매도 시점 비용(매도비용·금융비용)은 제외한다.
  double get _upfrontCosts =>
      acquisitionCost + repairCost + evictionCost + otherCost;

  /// 실투자금 (플피형) = 낙찰가 + 선투입비용 − 전세보증금.
  /// 음수면 돈이 남는다(플피). 전세를 놓으면 경락잔금대출은 통상 못 쓰므로
  /// 대출은 빼지 않는다.
  double get ownCash => bidPrice + _upfrontCosts - jeonsePrice;

  /// 플피 금액 — 실투자금이 음수일 때 남는 돈.
  double get plusPi => ownCash < 0 ? -ownCash : 0;
  bool get isPlusPiSet => jeonsePrice > 0 && ownCash <= 0;

  /// 전세가 ≥ 낙찰가 — 플피 전략의 성립 조건.
  bool get jeonseCoversBid => jeonsePrice > 0 && jeonsePrice >= bidPrice;

  /// 전략에 맞는 '내 돈' — 카드·계산기가 이 값을 보여준다.
  double get moneyIn => isPlus ? ownCash : cashNeeded;

  /// 입찰보증금. 저장값이 없으면 최저가의 10% 로 본다(통상 기준).
  double get depositDue => deposit > 0 ? deposit : minPrice * 0.1;

  /// 최저가 / 감정가 — 몇 회 유찰됐는지 가늠하는 값.
  double get minToAppraisal =>
      appraisalPrice <= 0 ? 0 : (minPrice / appraisalPrice) * 100;

  /// 입찰일까지 남은 날. 지났으면 음수.
  int? get daysToBid {
    if (bidDate == null) return null;
    final now = DateTime.now();
    return DateTime(bidDate!.year, bidDate!.month, bidDate!.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
  }

  bool get bidPassed => (daysToBid ?? 1) < 0;

  /// 자금 게이트 — 가용현금으로 입찰보증금이 되는가.
  /// 안 되면 조사할 이유가 없다(입찰 자체가 불가).
  /// cash 가 0(미입력)이면 판정하지 않는다.
  bool cashShort(double cash) => cash > 0 && depositDue > cash;
  double shortfall(double cash) => (depositDue - cash).clamp(0, double.infinity);

  // 모든 부대비용 합(입찰가 제외).
  double get _costs =>
      acquisitionCost +
      repairCost +
      evictionCost +
      otherCost +
      saleCost +
      financeCost;

  double get discountAmount => currentPrice - bidPrice; // 시세 대비 할인액
  double get discountRate =>
      currentPrice <= 0 ? 0 : (discountAmount / currentPrice) * 100;

  // 필요현금 = 낙찰가 - 대출 + 취득·등기비 + 수리비 + 명도비 + 기타선투입.
  double get cashNeeded =>
      bidPrice - loanAmount + acquisitionCost + repairCost + evictionCost + otherCost;

  // 예상순수익 = 예상매도가 - 낙찰가 - 모든 비용.
  double get netProfit => expectedSalePrice - bidPrice - _costs;

  double get roi => cashNeeded <= 0 ? 0 : (netProfit / cashNeeded) * 100;

  // 최대입찰가 = 예상매도가 - 모든 비용 - 목표수익.
  double get maxBid => expectedSalePrice - _costs - targetProfit;

  // 최대입찰가 초과 → 입찰 비추천.
  bool get overMaxBid => maxBid > 0 && bidPrice > maxBid;
  // 목표수익 미달.
  bool get belowTarget => targetProfit > 0 && netProfit < targetProfit;

  factory AuctionProperty.fromMap(Map<String, dynamic> m) => AuctionProperty(
        id: m['id'],
        title: m['title'] ?? '',
        address: m['address'],
        caseNo: m['case_no'],
        status: m['status'] ?? 'interest',
        currentPrice: _d(m['current_price']),
        expectedSalePrice: _d(m['expected_sale_price']),
        minPrice: _d(m['min_price']),
        bidPrice: _d(m['bid_price']),
        loanAmount: _d(m['loan_amount']),
        acquisitionCost: _d(m['acquisition_cost']),
        repairCost: _d(m['repair_cost']),
        evictionCost: _d(m['eviction_cost']),
        otherCost: _d(m['other_cost']),
        saleCost: _d(m['sale_cost']),
        financeCost: _d(m['finance_cost']),
        targetProfit: _d(m['target_profit']),
        score: _d(m['score']),
        verdict: m['verdict'] ?? 'HOLD',
        memo: m['memo'],
        checklist: (m['checklist'] as Map?)?.cast<String, dynamic>() ??
            const {},
        images: (m['images'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        bidDate: m['bid_date'] == null
            ? null
            : DateTime.tryParse(m['bid_date'].toString())?.toLocal(),
        court: m['court'],
        appraisalPrice: _d(m['appraisal_price']),
        deposit: _d(m['deposit']),
        propertyKind: m['property_kind'],
        strategy: m['strategy'] ?? 'flip',
        jeonsePrice: _d(m['jeonse_price']),
        districtType: m['district_type'],
        complexId: m['complex_id'],
        acquisition: m['acquisition'] ?? 'auction',
        mode: m['mode'] ?? 'sim',
        actualPrice: _d(m['actual_price']),
        reason: m['reason'],
        review: m['review'],
        alertEnabled: m['alert_enabled'] == true,
        excluded: m['excluded'] == true,
        corpStatus: m['corp_status'],
        officialPrice: _d(m['official_price']),
        landShare: _d(m['land_share']),
        projectZone: m['project_zone'],
        recentDeals: _i(m['recent_deals']),
        listingsCount: _i(m['listings_count']),
        moaNote: m['moa_note'],
        checks: (m['checks'] as Map?)?.cast<String, dynamic>() ?? const {},
        wonDate: _date(m['won_date']),
        balanceDue: _date(m['balance_due']),
        evictDue: _date(m['evict_due']),
        approvedOn: _date(m['approved_on']),
        permitOn: _date(m['permit_on']),
        startOn: _date(m['start_on']),
        registOn: _date(m['regist_on']),
        repairDue: _date(m['repair_due']),
        exitDue: _date(m['exit_due']),
        soldDate: _date(m['sold_date']),
      );

  /// 모의투자인가 (기본값 모의).
  bool get isSim => mode != 'real';

  /// 실제 낙찰가가 있고, 내 입찰가로 이겼을지.
  bool get wouldWin => actualPrice > 0 && bidPrice >= actualPrice;

  /// 내 입찰가 − 실제 낙찰가 (양수면 더 썼다).
  double get bidGap => actualPrice > 0 ? bidPrice - actualPrice : 0;
}

/// 경매 계산기 이력 — 입력값 전체를 inputs(jsonb)로 저장.
class CalcRecord {
  final String id;
  final String label;
  final Map<String, dynamic> inputs;
  final DateTime createdAt;
  CalcRecord({
    required this.id,
    required this.label,
    required this.inputs,
    required this.createdAt,
  });
  double num_(String k) => (inputs[k] as num?)?.toDouble() ?? 0;
  String str_(String k) => inputs[k] as String? ?? '';

  /// 어느 계산기에서 나온 이력인가 — 'auction'(경매) | 'redev'(정비구역).
  /// 컬럼을 늘리지 않으려고 inputs 안에 넣는다. 없으면 옛 경매 이력.
  String get kind => inputs['_kind'] as String? ?? 'auction';

  factory CalcRecord.fromMap(Map<String, dynamic> m) => CalcRecord(
        id: m['id'],
        label: m['label'] ?? '',
        inputs: (m['inputs'] as Map?)?.cast<String, dynamic>() ?? const {},
        createdAt: DateTime.parse(m['created_at']),
      );
}

/// 부동산 세제·규제 타임라인 이벤트.
class TaxEvent {
  final String id;
  final DateTime date;
  final String title;
  final String? description;
  final String kind; // 세제 | 정비
  final bool pending; // 국회 통과 전(확정 아님)
  final String? source;
  TaxEvent({
    required this.id,
    required this.date,
    required this.title,
    this.description,
    this.kind = '세제',
    this.pending = false,
    this.source,
  });
  factory TaxEvent.fromMap(Map<String, dynamic> m) => TaxEvent(
        id: m['id'],
        date: DateTime.parse(m['event_date']),
        title: m['title'] ?? '',
        description: m['description'],
        kind: m['kind'] ?? '세제',
        pending: m['pending'] == true,
        source: m['source'],
      );
}

class DividendHolding {
  final String id;
  final String ticker;
  final String market; // 국장 | 미장
  final double purchasePrice; // 매입액 (주당, 국장=KRW·미장=USD)
  final double price; // 평가액 (주당)
  final double shares; // 수량
  final double annualYield; // 연배당률 %
  final String? symbol; // 티커/코드 (국장=6자리, 미장=심볼) — 실시간 시세용
  final String owner; // 공용 | 와이프 | 남편 (0098)
  final String account; // 일반 | 연금 | ISA | IRP (0098 · 0099)

  /// 앱에 등록한 날. 산 날로 본다 — 이보다 앞선 분배락의 분배금은 못 받는다.
  final DateTime? createdAt;

  DividendHolding({
    required this.id,
    required this.ticker,
    required this.market,
    required this.purchasePrice,
    required this.price,
    required this.shares,
    required this.annualYield,
    this.symbol,
    this.owner = '공용',
    this.account = '일반',
    this.createdAt,
  });

  bool get isUsd => market == '미장';

  /// 다른 사람·계좌로 옮긴 모습 — 끌어다 놓은 뒤 저장 결과가 오기 전에 먼저 보인다.
  DividendHolding movedTo(String owner, String account) => DividendHolding(
        id: id,
        ticker: ticker,
        market: market,
        purchasePrice: purchasePrice,
        price: price,
        shares: shares,
        annualYield: annualYield,
        symbol: symbol,
        owner: owner,
        account: account,
        createdAt: createdAt,
      );

  // ── 원(native) 통화 기준 총액: 주당 값 × 수량 ──
  double get marketValue => price * shares; // 총 평가금액
  double get purchaseValue => purchasePrice * shares; // 총 매입금액
  double get annualDividend => marketValue * annualYield / 100; // 연배당
  double get monthlyDividend => annualDividend / 12; // 월배당
  double get yieldPct => annualYield;
  double get returnPct => purchaseValue <= 0
      ? 0
      : (marketValue - purchaseValue) / purchaseValue * 100;

  /// 환율 적용 KRW 값 (미장이면 ×rate).
  double krw(double v, double rate) => isUsd ? v * rate : v;

  factory DividendHolding.fromMap(Map<String, dynamic> m) => DividendHolding(
        id: m['id'],
        ticker: m['ticker'],
        market: m['market'] ?? '미장',
        purchasePrice: _d(m['purchase_amount']),
        price: _d(m['market_value']),
        shares: _d(m['shares']),
        annualYield: _d(m['annual_yield']),
        symbol: m['symbol'],
        owner: m['owner'] ?? '공용',
        account: m['account'] ?? '일반',
        createdAt: m['created_at'] == null
            ? null
            : DateTime.tryParse(m['created_at'].toString())?.toLocal(),
      );
}

class Goal {
  final String id;
  final String title;
  final double targetValue;
  final double currentValue;
  final String unit; // KRW|count|percent
  final DateTime? targetDate;
  final String status;

  /// 달성한 날 — DB 트리거가 찍는다(0063). 마이그레이션 전엔 null.
  final DateTime? achievedAt;

  Goal({
    required this.id,
    required this.title,
    required this.targetValue,
    required this.currentValue,
    required this.unit,
    required this.targetDate,
    required this.status,
    this.achievedAt,
  });

  double get progress =>
      targetValue <= 0 ? 0 : (currentValue / targetValue).clamp(0, 1).toDouble();

  /// 현재값이 목표에 닿았거나 직접 «done»으로 바꾼 목표.
  bool get achieved => status == 'done' || (targetValue > 0 && progress >= 1);

  /// 건수 목표의 하루 할당량 — 「하루 2건」 / 「3일에 1건」 / 「기한 지남 · 남은 5건」.
  /// 남은 건수를 오늘~목표일(둘 다 포함) 일수로 나눈 평균(소수 첫째 자리). 건수 목표·목표일이
  /// 있고 아직 달성 전일 때만.
  String? get dailyPace {
    if (unit != 'count' || targetDate == null || achieved) return null;
    final left = (targetValue - currentValue).ceil();
    if (left <= 0) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(targetDate!.year, targetDate!.month, targetDate!.day);
    final days = end.difference(today).inDays + 1;
    if (days <= 0) return '기한 지남 · 남은 $left건';
    final per = left / days;
    // 이틀에 한 건보다 드물 때만 「N일에 1건」 — 「1일에 1건」처럼 어색해지지 않게.
    if (per < 0.5) return '${(days / left).round()}일에 1건';
    final txt = per == per.roundToDouble()
        ? per.toStringAsFixed(0)
        : per.toStringAsFixed(1);
    return '하루 $txt건';
  }

  factory Goal.fromMap(Map<String, dynamic> m) => Goal(
        id: m['id'],
        title: m['title'],
        targetValue: _d(m['target_value']),
        currentValue: _d(m['current_value']),
        unit: m['unit'],
        targetDate: _date(m['target_date']),
        status: m['status'],
        achievedAt: _date(m['achieved_at']),
      );
}

/// 자산 한 줄 — 계좌·사업별 «지금 잔액». 분류별로 묶어 대시보드에 보인다(0064).
/// 경공매 달력의 한 칸 — 정비구역 안에 뜬 경매·공매 물건.
class SaleItem {
  final String id;
  final String zone; // 구역
  final String caseNo; // 2025타경102886 · 2026-10740-004
  final String source; // 경매 | 공매
  final String? kind;
  final double appraisal; // 감정가 (원)
  final double minPrice; // 최저가 (원)
  final int fails; // 유찰
  final DateTime saleDate; // 매각기일
  final String? address;
  final String? tag; // 관심 | 임장 | 입찰예정 | 추적 | 패스
  final String? memo;
  final String? url;

  // ── 오답노트 (0069) ── 내 예상 → 결과 → 왜 → 나중에 다시 보기.
  final double? guessPrice; // 내 예상 낙찰가
  final double? myBid; // 내 입찰가
  final String? result; // 낙찰 | 유찰 | 변경·취하
  final double? soldPrice; // 낙찰가
  final int? bidders; // 응찰자 수
  final double? secondPrice; // 2위 입찰가
  final List<String> reasons; // 왜 이 가격 — 요인 태그
  final String? why;
  final String? lesson;
  final DateTime? reviewOn; // 다시 볼 날
  final String? reviewNote;
  final String? verdict; // 맞았다 | 반반 | 틀렸다

  SaleItem({
    required this.id,
    required this.zone,
    required this.caseNo,
    required this.source,
    this.kind,
    required this.appraisal,
    required this.minPrice,
    required this.fails,
    required this.saleDate,
    this.address,
    this.tag,
    this.memo,
    this.url,
    this.guessPrice,
    this.myBid,
    this.result,
    this.soldPrice,
    this.bidders,
    this.secondPrice,
    this.reasons = const [],
    this.why,
    this.lesson,
    this.reviewOn,
    this.reviewNote,
    this.verdict,
  });

  /// 최저가 ÷ 감정가.
  double get ratio => appraisal <= 0 ? 0 : minPrice / appraisal;

  bool get isSold => result == '낙찰' && (soldPrice ?? 0) > 0;

  /// 낙찰가 ÷ 감정가 (낙찰가율). 낙찰 전이면 null.
  double? get soldRate =>
      !isSold || appraisal <= 0 ? null : soldPrice! / appraisal;

  /// 내 예상이 얼마나 빗나갔나 — (낙찰가 − 예상) ÷ 예상. +면 «예상보다 비쌌다».
  double? get guessError => !isSold || (guessPrice ?? 0) <= 0
      ? null
      : (soldPrice! - guessPrice!) / guessPrice!;

  /// 오답노트에 뭐라도 적었나.
  bool get hasNote =>
      (guessPrice ?? 0) > 0 ||
      (myBid ?? 0) > 0 ||
      result != null ||
      reasons.isNotEmpty ||
      (why ?? '').isNotEmpty ||
      (lesson ?? '').isNotEmpty ||
      reviewOn != null;

  factory SaleItem.fromMap(Map<String, dynamic> m) => SaleItem(
        id: m['id'],
        zone: m['zone'] ?? '',
        caseNo: m['case_no'] ?? '',
        source: m['source'] ?? '경매',
        kind: m['kind'],
        appraisal: _d(m['appraisal']),
        minPrice: _d(m['min_price']),
        fails: _i(m['fails']),
        saleDate: DateTime.parse(m['sale_date']),
        address: m['address'],
        tag: m['tag'],
        memo: m['memo'],
        url: m['url'],
        guessPrice: m['guess_price'] == null ? null : _d(m['guess_price']),
        myBid: m['my_bid'] == null ? null : _d(m['my_bid']),
        result: m['result'],
        soldPrice: m['sold_price'] == null ? null : _d(m['sold_price']),
        bidders: m['bidders'] == null ? null : _i(m['bidders']),
        secondPrice: m['second_price'] == null ? null : _d(m['second_price']),
        reasons: (m['reasons'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        why: m['why'],
        lesson: m['lesson'],
        reviewOn: _date(m['review_on']),
        reviewNote: m['review_note'],
        verdict: m['verdict'],
      );
}

class Asset {
  final String id;
  final String name;
  final String category; // 사업|투자|현금·예금|연금|부동산|부채
  final double amount;
  final String? memo;
  final int sortOrder;
  final DateTime updatedAt;

  /// 빚만 쓴다(0107) — 언제까지 갚나, 한 달에 얼마 갚나, 금리(%).
  final DateTime? dueOn;
  final double? payMonthly;
  final double? rate;

  Asset({
    required this.id,
    required this.name,
    required this.category,
    required this.amount,
    this.memo,
    required this.sortOrder,
    required this.updatedAt,
    this.dueOn,
    this.payMonthly,
    this.rate,
  });

  /// 부채는 순자산에서 «빼는» 쪽.
  bool get isDebt => category == '부채';

  factory Asset.fromMap(Map<String, dynamic> m) => Asset(
        id: m['id'],
        name: m['name'],
        category: m['category'] ?? '현금·예금',
        amount: _d(m['amount']),
        memo: m['memo'],
        sortOrder: _i(m['sort_order']),
        updatedAt: DateTime.parse(m['updated_at']),
        dueOn: _date(m['due_on']),
        payMonthly: m['pay_monthly'] == null ? null : _d(m['pay_monthly']),
        rate: m['rate'] == null ? null : _d(m['rate']),
      );
}

/// 계획 한 줄 (plan_items) — 10년 비전을 기간(horizon)·갈래(track)별로 쪼갠 할 일.
class PlanItem {
  final String id;
  final String horizon; // 10년|5년|3년|1년|6개월|3개월|1개월|1주
  final String track; // 비전|경공매|사업|교육|인스타|재무|여행 · 숫자 목표는 «목표»
  final String title;
  final String? detail;
  final DateTime? dueDate;
  final bool done;
  final DateTime? doneAt;
  final int sortOrder;

  /// 순자산 · 월 현금흐름 — 어느 숫자 목표에 묶였나(0066).
  final String? metric;

  /// 목표 금액. 있으면 이 줄은 할 일이 아니라 «숫자 목표»다.
  final double? target;

  /// 내가 적은 것 — 「3줄 적기」 같은 할 일의 답·메모(0070).
  final String? note;

  /// 어느 칸(몇 주차·몇 개월차)의 계획인가 — 그 칸 안의 아무 날(0071).
  final DateTime? periodStart;
  final DateTime? createdAt;

  PlanItem({
    required this.id,
    required this.horizon,
    required this.track,
    required this.title,
    this.detail,
    this.dueDate,
    required this.done,
    this.doneAt,
    required this.sortOrder,
    this.metric,
    this.target,
    this.note,
    this.periodStart,
    this.createdAt,
  });

  bool get isGoal => target != null && metric != null;

  /// 칸을 정하는 날 — 0071 전에 적은 건 «적은 날»(기한은 칸 밖일 수 있다:
  /// 1개월 계획의 기한이 다음 달 5일인 식).
  DateTime? get periodDay => periodStart ?? createdAt ?? dueDate;

  factory PlanItem.fromMap(Map<String, dynamic> m) => PlanItem(
        id: m['id'],
        horizon: m['horizon'],
        track: m['track'],
        title: m['title'],
        detail: m['detail'],
        dueDate: _date(m['due_date']),
        done: m['done'] == true,
        doneAt: _date(m['done_at']),
        sortOrder: _i(m['sort_order']),
        // 폼에서 «없음»을 고르면 빈 글자로 저장된다.
        metric: (m['metric'] as String?)?.isEmpty == true ? null : m['metric'],
        target: m['target'] == null ? null : _d(m['target']),
        note: m['note'],
        periodStart: _date(m['period_start']),
        createdAt: m['created_at'] == null
            ? null
            : DateTime.parse(m['created_at'] as String).toLocal(),
      );
}

/// 여행 버킷리스트 한 곳 (travel_places). 좌표는 이름으로 찾아 넣는다.
class TravelPlace {
  final String id;
  final String name;
  final String? country;
  final String? memo;
  final DateTime? visitedOn; // 비어 있으면 아직 «가고 싶은 곳»
  final double? lat;
  final double? lng;
  final String? geoName; // 지도가 찾은 정식 이름
  final bool pinned; // 지도를 눌러 찍은 곳 — 이름으로 좌표를 다시 찾지 않는다
  final int sortOrder;

  TravelPlace({
    required this.id,
    required this.name,
    this.country,
    this.memo,
    this.visitedOn,
    this.lat,
    this.lng,
    this.geoName,
    this.pinned = false,
    required this.sortOrder,
  });

  bool get visited => visitedOn != null;
  bool get onMap => lat != null && lng != null;

  factory TravelPlace.fromMap(Map<String, dynamic> m) => TravelPlace(
        id: m['id'],
        name: m['name'],
        country: m['country'],
        memo: m['memo'],
        visitedOn: _date(m['visited_on']),
        lat: m['lat'] == null ? null : _d(m['lat']),
        lng: m['lng'] == null ? null : _d(m['lng']),
        geoName: m['geo_name'],
        pinned: m['pinned'] == true,
        sortOrder: _i(m['sort_order']),
      );
}

class TodoTask {
  final String id;
  final String title;
  final String? module;
  final DateTime? dueDate;
  final bool done;

  /// 체크한 시각. 「지난 완료」를 날짜별로 묶는 기준.
  /// timestamptz 라 UTC 로 들어온다 — 날짜로 묶으려면 로컬이어야 한다.
  final DateTime? doneAt;

  /// 대시보드에서 끌어 옮긴 순서(0072). 없으면 맨 아래.
  final int? sortOrder;

  TodoTask({
    required this.id,
    required this.title,
    this.module,
    this.dueDate,
    required this.done,
    this.doneAt,
    this.sortOrder,
  });

  factory TodoTask.fromMap(Map<String, dynamic> m) => TodoTask(
        id: m['id'],
        title: m['title'],
        module: m['module'],
        dueDate: _date(m['due_date']),
        done: m['done'] ?? false,
        doneAt: _date(m['done_at'])?.toLocal(),
        sortOrder: m['sort_order'] as int?,
      );
}

/// 대시보드 빠른 메모. 제목 없이 본문 한 덩어리.
class Memo {
  final String id;
  final String body;
  final bool pinned;
  final DateTime createdAt;

  Memo({
    required this.id,
    required this.body,
    required this.pinned,
    required this.createdAt,
  });

  factory Memo.fromMap(Map<String, dynamic> m) => Memo(
        id: m['id'],
        body: m['body'] ?? '',
        pinned: m['pinned'] ?? false,
        createdAt: DateTime.parse(m['created_at']).toLocal(),
      );

  /// 목록에서 한 줄로 보여줄 첫 줄.
  String get firstLine {
    final t = body.trim();
    final i = t.indexOf('\n');
    return i < 0 ? t : t.substring(0, i);
  }

  bool get hasMore => body.trim().contains('\n');
}

class WeeklyReview {
  final String id;
  final DateTime weekStart;
  final String? wins;
  final String? misses;
  final String? nextActions;
  final double? freedomScore;

  WeeklyReview({
    required this.id,
    required this.weekStart,
    this.wins,
    this.misses,
    this.nextActions,
    this.freedomScore,
  });

  factory WeeklyReview.fromMap(Map<String, dynamic> m) => WeeklyReview(
        id: m['id'],
        weekStart: DateTime.parse(m['week_start']),
        wins: m['wins'],
        misses: m['misses'],
        nextActions: m['next_actions'],
        freedomScore: m['freedom_score'] == null ? null : _d(m['freedom_score']),
      );
}

class AirbnbTransaction {
  final String id;
  final DateTime date;
  final double nights;
  final double guestPayment; // 게스트결제금액
  final double payout; // 에어비앤비 정산금
  final double extraIncome; // 추가지급
  final double cleaningCost; // 청소비
  final double variableCost; // 변동비
  final double fixedCost; // 고정비
  final String? memo;

  AirbnbTransaction({
    required this.id,
    required this.date,
    required this.nights,
    required this.guestPayment,
    required this.payout,
    required this.extraIncome,
    required this.cleaningCost,
    required this.variableCost,
    required this.fixedCost,
    this.memo,
  });

  double get revenue => payout + extraIncome;
  double get cost => cleaningCost + variableCost + fixedCost;
  double get net => revenue - cost;

  factory AirbnbTransaction.fromMap(Map<String, dynamic> m) => AirbnbTransaction(
        id: m['id'],
        date: DateTime.parse(m['txn_date']),
        nights: _d(m['nights']),
        guestPayment: _d(m['guest_payment']),
        payout: _d(m['payout']),
        extraIncome: _d(m['extra_income']),
        cleaningCost: _d(m['cleaning_cost']),
        variableCost: _d(m['variable_cost']),
        fixedCost: _d(m['fixed_cost']),
        memo: m['memo'],
      );
}

class AirbnbMonthly {
  final DateTime month;
  final double revenue;
  final double totalCost;
  final double netProfit;
  final int bookings;
  final double nights;

  AirbnbMonthly({
    required this.month,
    required this.revenue,
    required this.totalCost,
    required this.netProfit,
    required this.bookings,
    required this.nights,
  });

  factory AirbnbMonthly.fromMap(Map<String, dynamic> m) => AirbnbMonthly(
        month: DateTime.parse(m['month']),
        revenue: _d(m['revenue']),
        totalCost: _d(m['total_cost']),
        netProfit: _d(m['net_profit']),
        bookings: _i(m['bookings']),
        nights: _d(m['nights']),
      );
}

class MonthlyEntry {
  final String id;
  final String category;
  final String? refId;
  final String? refName;
  final DateTime month;
  final double amount;

  /// 기록 당시 원화 총액(배당 = 주당 × 수량 × 환율). 옛 기록은 null.
  /// 종목을 지워도 지난 배당이 남게 하려고 같이 저장한다.
  final double? krw;

  MonthlyEntry({
    required this.id,
    required this.category,
    this.refId,
    this.refName,
    required this.month,
    required this.amount,
    this.krw,
  });

  factory MonthlyEntry.fromMap(Map<String, dynamic> m) => MonthlyEntry(
        id: m['id'],
        category: m['category'],
        refId: m['ref_id'],
        refName: m['ref_name'],
        month: DateTime.parse(m['month']),
        amount: _d(m['amount']),
        krw: m['krw'] == null ? null : _d(m['krw']),
      );
}

class MonthlyCashflow {
  final DateTime month;
  final double salary;
  final double airbnb;
  final double dividend;
  final double shorts;
  MonthlyCashflow({
    required this.month,
    required this.salary,
    required this.airbnb,
    required this.dividend,
    required this.shorts,
  });
  double get nonSalary => airbnb + dividend + shorts;
  double get total => nonSalary + salary;
}

class Allocation {
  final String id;
  final String pool; // salary | business
  final String label;
  final double monthlyAmount;

  Allocation({
    required this.id,
    required this.pool,
    required this.label,
    required this.monthlyAmount,
  });

  factory Allocation.fromMap(Map<String, dynamic> m) => Allocation(
        id: m['id'],
        pool: m['pool'],
        label: m['label'],
        monthlyAmount: _d(m['monthly_amount']),
      );
}

/// 자금 흐름 거래 장부 항목 (날짜별 유입/지출).
class FlowEntry {
  final String id;
  final DateTime date;
  final String direction; // 들어오는 돈 | 나가는 돈
  final String label;
  final double amount;
  final String? memo;

  /// 나가는 돈만 쓴다 — 실제로 입금(이체)했는지.
  final bool paid;
  final DateTime? paidAt;

  FlowEntry({
    required this.id,
    required this.date,
    required this.direction,
    required this.label,
    required this.amount,
    this.memo,
    this.paid = false,
    this.paidAt,
  });

  bool get isIn => direction == '들어오는 돈';
  double get signed => isIn ? amount : -amount;

  /// 아직 안 낸 지출. 들어오는 돈은 해당 없다.
  bool get unpaid => !isIn && !paid;

  factory FlowEntry.fromMap(Map<String, dynamic> m) => FlowEntry(
        id: m['id'],
        date: DateTime.parse(m['entry_date']),
        direction: m['direction'] ?? '들어오는 돈',
        label: m['label'] ?? '',
        amount: _d(m['amount']),
        memo: m['memo'],
        paid: m['paid'] == true,
        paidAt: m['paid_at'] == null ? null : DateTime.parse(m['paid_at']),
      );
}

/// 들어오는 돈(수입원) — 자금 흐름에서 직접 추가/수정.
class IncomeSource {
  final String id;
  final String label;
  final double monthlyAmount;

  IncomeSource({
    required this.id,
    required this.label,
    required this.monthlyAmount,
  });

  factory IncomeSource.fromMap(Map<String, dynamic> m) => IncomeSource(
        id: m['id'],
        label: m['label'],
        monthlyAmount: _d(m['monthly_amount']),
      );
}

class AiReport {
  final String id;
  final DateTime reportDate;
  final String? summary;
  final Map<String, dynamic> payload;

  AiReport({
    required this.id,
    required this.reportDate,
    this.summary,
    required this.payload,
  });

  factory AiReport.fromMap(Map<String, dynamic> m) => AiReport(
        id: m['id'],
        reportDate: DateTime.parse(m['report_date']),
        summary: m['summary'],
        payload: Map<String, dynamic>.from(m['payload'] ?? {}),
      );
}

// ── 재무 로드맵(Phase) ─────────────────────────────────────────
class PlanPhase {
  final String id;
  final int phaseNo;
  final String title;
  final String? summary;
  final DateTime? targetDate;
  final DateTime? achievedDate;
  final bool isCurrent;
  final int sortOrder;

  PlanPhase({
    required this.id,
    required this.phaseNo,
    required this.title,
    this.summary,
    this.targetDate,
    this.achievedDate,
    required this.isCurrent,
    required this.sortOrder,
  });

  factory PlanPhase.fromMap(Map<String, dynamic> m) => PlanPhase(
        id: m['id'],
        phaseNo: _i(m['phase_no']),
        title: m['title'],
        summary: m['summary'],
        targetDate: _date(m['target_date']),
        achievedDate: _date(m['achieved_date']),
        isCurrent: m['is_current'] == true,
        sortOrder: _i(m['sort_order']),
      );
}

class PlanAllocation {
  final String id;
  final int phaseNo;
  final String side; // 'out' | 'in'
  final String category;
  final String kind; // 'monthly' | 'percent' | 'target' | 'rule'
  final double? amount; // target: 누적 목표 · monthly: 월 계획
  final double? monthlyAmount; // target 항목의 '매달 넣을 계획' (선택)
  final double? heldAmount; // target 항목의 '이미 가진 돈(현재 보유액)' (선택)
  final double? percent;
  final String? note;
  final int sortOrder;

  PlanAllocation({
    required this.id,
    required this.phaseNo,
    required this.side,
    required this.category,
    required this.kind,
    this.amount,
    this.monthlyAmount,
    this.heldAmount,
    this.percent,
    this.note,
    required this.sortOrder,
  });

  bool get isIn => side == 'in';

  factory PlanAllocation.fromMap(Map<String, dynamic> m) => PlanAllocation(
        id: m['id'],
        phaseNo: _i(m['phase_no']),
        side: m['side'] ?? 'out',
        category: m['category'],
        kind: m['kind'],
        amount: m['amount'] == null ? null : _d(m['amount']),
        monthlyAmount:
            m['monthly_amount'] == null ? null : _d(m['monthly_amount']),
        heldAmount:
            m['held_amount'] == null ? null : _d(m['held_amount']),
        percent: m['percent'] == null ? null : _d(m['percent']),
        note: m['note'],
        sortOrder: _i(m['sort_order']),
      );
}

class PlanCondition {
  final String id;
  final int phaseNo;
  final String label;
  final String kind; // 'cashflow' | 'manual'
  final double? targetValue;
  final DateTime? targetDate;
  final DateTime? achievedDate;
  final bool done;
  final int sortOrder;

  PlanCondition({
    required this.id,
    required this.phaseNo,
    required this.label,
    required this.kind,
    this.targetValue,
    this.targetDate,
    this.achievedDate,
    required this.done,
    required this.sortOrder,
  });

  factory PlanCondition.fromMap(Map<String, dynamic> m) => PlanCondition(
        id: m['id'],
        phaseNo: _i(m['phase_no']),
        label: m['label'],
        kind: m['kind'] ?? 'manual',
        targetValue: m['target_value'] == null ? null : _d(m['target_value']),
        targetDate: _date(m['target_date']),
        achievedDate: _date(m['achieved_date']),
        done: m['done'] == true,
        sortOrder: _i(m['sort_order']),
      );
}

/// 부동산 지식 자료실 항목 (강의 Q&A · 칼럼 · 메모).
/// 자료실 항목에 첨부된 파일 하나. 본체는 Storage 'knowledge' 버킷에 있고
/// 여기에는 경로만 담는다. 열 때 서명 URL 을 만든다.
class KnowledgeFile {
  final String name;
  final String path;
  final int size;

  const KnowledgeFile(
      {required this.name, required this.path, this.size = 0});

  factory KnowledgeFile.fromMap(Map<String, dynamic> m) => KnowledgeFile(
        name: (m['name'] ?? '파일').toString(),
        path: (m['path'] ?? '').toString(),
        size: (m['size'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toMap() =>
      {'name': name, 'path': path, 'size': size};

  /// 3.2MB · 940KB 형태.
  String get sizeLabel {
    if (size <= 0) return '';
    if (size >= 1 << 20) return '${(size / (1 << 20)).toStringAsFixed(1)}MB';
    return '${(size / 1024).round()}KB';
  }

  bool get isPdf => name.toLowerCase().endsWith('.pdf');
}

class KnowledgeNote {
  final String id;
  final String kind; // qa|article|note|video
  final String title;
  final String? body;
  final List<String> tags;
  final String? source;
  final String? author;
  final String? asker;
  final String? url; // 원문 링크
  final DateTime? sourceDate;
  final bool starred;
  final List<KnowledgeFile> files; // 첨부 PDF 등

  KnowledgeNote({
    required this.id,
    required this.kind,
    required this.title,
    this.body,
    this.tags = const [],
    this.source,
    this.author,
    this.asker,
    this.url,
    this.sourceDate,
    this.starred = false,
    this.files = const [],
  });

  /// 검색 대상 문자열 (제목+본문+태그+출처).
  String get haystack =>
      '$title ${body ?? ''} ${tags.join(' ')} ${source ?? ''} ${author ?? ''}'
          .toLowerCase();

  factory KnowledgeNote.fromMap(Map<String, dynamic> m) => KnowledgeNote(
        id: m['id'],
        kind: m['kind'] ?? 'note',
        title: m['title'] ?? '',
        body: m['body'],
        tags: (m['tags'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        source: m['source'],
        author: m['author'],
        asker: m['asker'],
        url: m['url'],
        sourceDate: m['source_date'] == null
            ? null
            : DateTime.tryParse(m['source_date'].toString()),
        starred: m['starred'] == true,
        files: (m['files'] as List?)
                ?.map((e) =>
                    KnowledgeFile.fromMap(Map<String, dynamic>.from(e as Map)))
                .where((f) => f.path.isNotEmpty)
                .toList() ??
            const [],
      );
}

/// 강의 질문 하나에 대한 내 기록 — 물어봤는지 + 받은 답.
class LectureAnswer {
  final String id;
  final String qkey;

  /// 질문 원문. 내가 추가한 질문(qkey 가 'custom-')은 이 값이 곧 질문이다.
  final String question;
  final bool asked;
  final String answer;

  const LectureAnswer({
    required this.id,
    required this.qkey,
    this.question = '',
    this.asked = false,
    this.answer = '',
  });

  bool get isCustom => qkey.startsWith('custom-');

  bool get hasAnswer => answer.trim().isNotEmpty;

  factory LectureAnswer.fromMap(Map<String, dynamic> m) => LectureAnswer(
        id: m['id'],
        qkey: (m['qkey'] ?? '').toString(),
        question: (m['question'] ?? '').toString(),
        asked: m['asked'] == true,
        answer: (m['answer'] ?? '').toString(),
      );
}

/// 공모주 청약 한 건. 수익금·수익률은 저장하지 않고 계산한다.
class IpoSubscription {
  final String id;
  final String? broker;        // 증권사
  final String name;           // 종목
  final double offerPrice;     // 공모가 (주당)
  final double invested;       // 청약금(증거금)
  final double competitionRate; // 경쟁률
  final int shares;            // 배정 수량
  final DateTime? listingDate; // 상장일
  final double sellPrice;      // 매도가 (0 = 미매도)
  final DateTime? subStart;    // 청약 시작
  final DateTime? subEnd;      // 청약 마감 — 놓치면 끝
  final DateTime? refundDate;  // 환불일
  final double bandLow;        // 희망공모가 하단
  final double bandHigh;       // 희망공모가 상단
  final String? source;        // 어디서 찾았나
  final String? memo;

  IpoSubscription({
    required this.id,
    this.broker,
    required this.name,
    this.offerPrice = 0,
    this.invested = 0,
    this.competitionRate = 0,
    this.shares = 0,
    this.listingDate,
    this.sellPrice = 0,
    this.subStart,
    this.subEnd,
    this.refundDate,
    this.bandLow = 0,
    this.bandHigh = 0,
    this.source,
    this.memo,
  });

  /// 아직 청약하지 않은 «예정» 건인가 (배치가 넣어둔 것).
  bool get upcoming => shares == 0 && !sold && subEnd != null;

  /// 오늘 기준 상태. 날짜로 계산한다 — 저장하지 않는다.
  String get phase {
    final t = DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    bool before(DateTime? d) => d != null && today.isBefore(d);
    bool after(DateTime? d) => d != null && today.isAfter(d);
    if (before(subStart)) return '예정';
    if (subStart != null && subEnd != null && !before(subStart) && !after(subEnd)) {
      return '청약중';
    }
    if (after(subEnd) && before(listingDate)) return '배정·환불';
    if (listingDate != null && !before(listingDate)) return sold ? '매도' : '상장';
    return sold ? '매도' : '기록';
  }

  /// 청약 마감까지 남은 날. 지났으면 음수.
  int? get daysToSubEnd {
    if (subEnd == null) return null;
    final t = DateTime.now();
    return DateTime(subEnd!.year, subEnd!.month, subEnd!.day)
        .difference(DateTime(t.year, t.month, t.day))
        .inDays;
  }

  /// 희망공모가 밴드 표기.
  String get bandLabel => (bandLow <= 0 && bandHigh <= 0)
      ? ''
      : '${bandLow.round()}~${bandHigh.round()}원';

  /// 매도가가 없으면 아직 안 팔았다 — 손익 집계에서 뺀다.
  bool get sold => sellPrice > 0;

  /// 수익금 = (매도가 − 공모가) × 수량
  double get profit => sold ? (sellPrice - offerPrice) * shares : 0;

  /// 수익률 = (매도가 − 공모가) ÷ 공모가 (주당 기준)
  double get profitRate =>
      (!sold || offerPrice <= 0) ? 0 : (sellPrice - offerPrice) / offerPrice * 100;

  bool get isWin => sold && profit > 0;

  /// 배정 금액 = 공모가 × 배정수량 (실제로 받은 주식의 취득가)
  double get allocated => offerPrice * shares;

  factory IpoSubscription.fromMap(Map<String, dynamic> m) => IpoSubscription(
        id: m['id'],
        broker: m['broker'],
        name: m['name'] ?? '',
        offerPrice: _d(m['offer_price']),
        invested: _d(m['invested']),
        competitionRate: _d(m['competition_rate']),
        shares: _i(m['shares']),
        listingDate: _date(m['listing_date']),
        sellPrice: _d(m['sell_price']),
        subStart: _date(m['sub_start']),
        subEnd: _date(m['sub_end']),
        refundDate: _date(m['refund_date']),
        bandLow: _d(m['band_low']),
        bandHigh: _d(m['band_high']),
        source: m['source'],
        memo: m['memo'],
      );
}

// ── 부동산 작업대 ────────────────────────────────────────────
// 조사·임장은 «단지»에 붙는다. 매물(경매·급매)은 단지에서 시세를 상속받는다.

/// 구역 — 모아타운·신통기획 선정지.
class Zone {
  final String id;
  final String name;
  final String kind; // 모아타운|신통기획|일반
  final String? district;
  final double consentRate; // 조합설립 동의율 %
  final DateTime? unionExpected;

  /// 권리산정기준일. 이 날 다음날부터 분할·신축된 물건은 «현금청산» 대상.
  /// 서울도시공간포털이 구역마다 준다.
  final DateTime? rightsDate;

  /// 지금 단계에 «들어간 날». 오래됐으면 사업이 멈춰 있다는 뜻.
  final DateTime? propelDt;
  final String? memo;
  final bool starred;
  final int stage; // 0=미정, 1~7
  final String? stageSource; // 단계 근거·출처
  final DateTime? stageCheckedAt; // 단계 확인 시각
  final List<String> aliases; // 구역에 포함된 다른 번지들(대표번지 외)

  /// 입지 우선 체크리스트 — 항목 key → 체크 여부. 매수 단계보다 입지가 먼저다.
  final Map<String, bool> locChecks;

  /// 구역에 붙인 자료 — [{title, url, type: 'pdf'|'link'}]. 카드에서 열람.
  final List<Map<String, String>> docs;

  /// 세부구역 — [{code, status, rating}]. 한 구역이 A2-1·A3-1 등으로 쪼개져
  /// 각각 단계가 다르다. 타깃은 «조합설립 진행 중».
  final List<Map<String, String>> subs;

  /// 임장 «갈 곳»으로 찍었나. 139곳을 훑는 것만으로는 어디 갈지가 안 남는다.
  final bool visitPlan;
  final DateTime? visitOn;
  final String? visitMemo;

  /// 구역 대표 지번의 좌표(0062). 행크옥션 부동산지도를 여기로 연다.
  final double? lat;
  final double? lng;

  Zone({
    required this.id,
    required this.name,
    this.kind = '모아타운',
    this.district,
    this.consentRate = 0,
    this.unionExpected,
    this.rightsDate,
    this.propelDt,
    this.memo,
    this.starred = false,
    this.stage = 0,
    this.stageSource,
    this.stageCheckedAt,
    this.aliases = const [],
    this.locChecks = const {},
    this.docs = const [],
    this.subs = const [],
    this.portalListed,
    this.visitPlan = false,
    this.visitOn,
    this.visitMemo,
    this.lat,
    this.lng,
  });

  /// 조합설립 임박 여부 — 물건 고르는 기준 ②.
  /// 동의율 70% 이상이면 임박으로 본다(자료실 사례 기준 72~78%에서 거래 활발).
  bool get imminent => consentRate >= 70;

  /// 모아타운 진행 단계. 교안 「단계별 시세 그래프(모아타운)」의 x축 그대로.
  ///   동의서징구시작 → 동의서달성 → 신규 선정 → «관리계획 수립» →
  ///   통합심의 → 관리계획 승인고시 → «조합 동의서 징구» → 조합설립인가
  /// 그 뒤(건축심의~준공)는 그래프 밖이지만 진행 추적을 위해 이어 붙였다.
  static const stageLabels = <int, String>{
    0: '미정',
    1: '동의서 징구 시작',
    2: '동의서 달성',
    3: '후보지 선정',
    4: '관리계획 수립',
    5: '주민공람 14일',
    6: '통합심의',
    7: '관리계획 승인고시',
    8: '조합 동의서 징구',
    9: '조합설립인가',
    10: '건축심의·시공자선정',
    11: '사업시행인가',
    12: '관리처분인가',
    13: '이주·착공',
    14: '준공',
  };

  /// 신속통합기획 진행 단계. 교안 「단계별 시세 그래프(신속통합기획)」 x축 그대로.
  ///   동의서징구시작 → 동의서달성 → 신규선정 → 토허가 발효 → «기획 완료» →
  ///   정비구역 지정고시 → «동의서 징구» → 조합설립인가 → 사업시행인가
  /// 모아와 «골짜기 위치가 다르다» — 그래서 축을 따로 쓴다.
  static const sinStageLabels = <int, String>{
    0: '미정',
    1: '동의서 징구 시작',
    2: '동의서 달성',
    3: '신규 선정',
    4: '기획 중',
    5: '기획 완료',
    6: '정비구역 지정고시',
    7: '동의서 징구',
    8: '조합설립인가',
    9: '사업시행인가',
    10: '관리처분인가',
    11: '이주·착공',
    12: '준공',
  };

  /// 서울도시공간포털 «대상지 목록»에 이 구역이 있나.
  /// false 면 해제·오기 의심이다 — 자양2동 681 은 2026.07.16 해제됐는데
  /// 서울시 표에는 두 달 뒤까지 남아 있었다. null 은 아직 대조 전.
  final bool? portalListed;

  /// 포털 미등재 = «판단 보류». 지우지는 않지만 매수 후보로 세지 않는다.
  bool get portalMissing => portalListed == false;

  bool get isSin => kind == '신통기획';

  /// 축의 마지막 칸. 라벨 맵에서 바로 뽑는다 — 칸을 늘릴 때 여기를 고치는 걸
  /// 잊어 «준공»이 안 그려진 적이 있다(관리처분인가를 끼우기 전 12 로 굳어 있었다).
  static final int lastMoaStage = stageLabels.keys.reduce((a, b) => a > b ? a : b);
  static final int lastSinStage =
      sinStageLabels.keys.reduce((a, b) => a > b ? a : b);

  /// 이 구역 종류의 마지막 단계 번호.
  int get lastStage => isSin ? lastSinStage : lastMoaStage;

  /// 이 단계에 머문 «개월». 추진일이 없으면 null.
  int? get stalledMonths => propelDt == null
      ? null
      : DateTime.now().difference(propelDt!).inDays ~/ 30;

  /// 1년 넘게 같은 단계면 «멈춘» 것으로 본다.
  bool get isStalled => (stalledMonths ?? 0) >= 12;

  /// 이 구역 종류에 맞는 단계 라벨.
  String get stageLabel =>
      (isSin ? sinStageLabels[stage] : stageLabels[stage]) ?? '미정';

  factory Zone.fromMap(Map<String, dynamic> m) => Zone(
        id: m['id'],
        name: m['name'] ?? '',
        kind: m['kind'] ?? '모아타운',
        district: m['district'],
        consentRate: _d(m['consent_rate']),
        rightsDate: _date(m['rights_date']),
        propelDt: _date(m['propel_dt']),
        unionExpected: _date(m['union_expected']),
        memo: m['memo'],
        starred: m['starred'] == true,
        stage: (m['stage'] as num?)?.toInt() ?? 0,
        stageSource: m['stage_source'],
        stageCheckedAt: _date(m['stage_checked_at']),
        aliases: (m['aliases'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        locChecks: (m['loc_checks'] as Map?)?.map(
                (k, v) => MapEntry(k.toString(), v == true)) ??
            const {},
        docs: (m['docs'] as List?)
                ?.map((e) => (e as Map).map(
                    (k, v) => MapEntry(k.toString(), (v ?? '').toString())))
                .toList() ??
            const [],
        portalListed: m['portal_listed'] as bool?,
        subs: (m['subs'] as List?)
                ?.map((e) => (e as Map).map(
                    (k, v) => MapEntry(k.toString(), (v ?? '').toString())))
                .toList() ??
            const [],
        visitPlan: m['visit_plan'] == true,
        visitOn: _date(m['visit_on']),
        visitMemo: m['visit_memo'],
        lat: (m['lat'] as num?)?.toDouble(),
        lng: (m['lng'] as num?)?.toDouble(),
      );
}

/// 정비 뉴스·공시 한 건. 아침 트리거가 모으거나 직접 추가한다.
class NewsItem {
  final String id;
  final String url;
  final String title;
  final String? source; // 매체명 또는 '직접 추가'
  final String? topic; // 신통 | 모아타운 | 민간도심복합 | 공시 | 기타
  final DateTime? publishedOn;
  final DateTime? sentAt;

  NewsItem({
    required this.id,
    required this.url,
    required this.title,
    this.source,
    this.topic,
    this.publishedOn,
    this.sentAt,
  });

  factory NewsItem.fromMap(Map<String, dynamic> m) => NewsItem(
        id: m['id']?.toString() ?? '',
        url: m['url'] ?? '',
        title: m['title'] ?? '',
        source: m['source'],
        topic: m['topic'],
        publishedOn: _date(m['published_on']),
        sentAt: _date(m['sent_at']),
      );
}

/// 단지 — 조사·임장이 붙는 단위. 구역 밖이어도 된다(zoneId == null).
class Complex {
  final String id;
  final String? zoneId;
  final String name;
  final String? address;
  final String kind; // 빌라|다세대|연립|아파트|기타
  final String? district; // 자치구 — 구역이 없어도 지역을 안다
  final String? memo;

  Complex({
    required this.id,
    this.zoneId,
    required this.name,
    this.address,
    this.kind = '빌라',
    this.district,
    this.memo,
  });

  factory Complex.fromMap(Map<String, dynamic> m) => Complex(
        id: m['id'],
        zoneId: m['zone_id'],
        name: m['name'] ?? '',
        address: m['address'],
        kind: m['kind'] ?? '빌라',
        district: m['district'],
        memo: m['memo'],
      );
}

/// 시세조사의 한 출처. at: desk(책상 — 네이버·실거래·KB) | field(현장 — 부동산)
class PriceSource {
  final String label;
  final double sale;   // 매매
  final double jeonse; // 전세
  final String at;     // desk | field

  const PriceSource(
      {required this.label, this.sale = 0, this.jeonse = 0, this.at = 'desk'});

  bool get isField => at == 'field';
  bool get hasAny => sale > 0 || jeonse > 0;

  factory PriceSource.fromMap(Map<String, dynamic> m) => PriceSource(
        label: (m['label'] ?? '').toString(),
        sale: _d(m['sale']),
        jeonse: _d(m['jeonse']),
        at: (m['at'] ?? 'desk').toString(),
      );

  Map<String, dynamic> toMap() =>
      {'label': label, 'sale': sale, 'jeonse': jeonse, 'at': at};
}

/// 시세조사 — 단지당 여러 시점. 평균·전세비율은 계산으로 낸다.
/// 빈 칸은 평균에서 제외된다 → 다 못 채워도 결론이 나온다.
class PriceSurvey {
  final String id;
  final String complexId;
  final DateTime surveyedOn;
  final List<PriceSource> sources;
  final String? memo;

  PriceSurvey({
    required this.id,
    required this.complexId,
    required this.surveyedOn,
    this.sources = const [],
    this.memo,
  });

  static double _avg(Iterable<double> xs) {
    final v = xs.where((e) => e > 0).toList();
    return v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  }

  double get saleAvg => _avg(sources.map((s) => s.sale));
  double get jeonseAvg => _avg(sources.map((s) => s.jeonse));

  /// 전세/매매 — 플피 판단의 핵심 지표.
  double get jeonseRatio => saleAvg <= 0 ? 0 : jeonseAvg / saleAvg * 100;

  int get deskFilled => sources.where((s) => !s.isField && s.hasAny).length;
  int get fieldFilled => sources.where((s) => s.isField && s.hasAny).length;

  /// 며칠 전 조사인가. 오래되면 갱신을 권한다.
  int get ageDays {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .difference(DateTime(surveyedOn.year, surveyedOn.month, surveyedOn.day))
        .inDays;
  }

  bool get stale => ageDays > 60;

  factory PriceSurvey.fromMap(Map<String, dynamic> m) => PriceSurvey(
        id: m['id'],
        complexId: m['complex_id'],
        surveyedOn: DateTime.parse(m['surveyed_on']),
        sources: (m['sources'] as List?)
                ?.map((e) =>
                    PriceSource.fromMap(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        memo: m['memo'],
      );
}

/// 임장에서 들은 시세 (부동산 한 곳).
class HeardPrice {
  final String who;
  final double sale;
  final double jeonse;
  const HeardPrice({required this.who, this.sale = 0, this.jeonse = 0});

  factory HeardPrice.fromMap(Map<String, dynamic> m) => HeardPrice(
        who: (m['who'] ?? '').toString(),
        sale: _d(m['sale']),
        jeonse: _d(m['jeonse']),
      );
  Map<String, dynamic> toMap() => {'who': who, 'sale': sale, 'jeonse': jeonse};
}

/// 임장 한 줄 메모 — 현장에서 길게 쓰지 않는다.
class VisitMemo {
  final String at;   // 14:26
  final String text;
  const VisitMemo({required this.at, required this.text});

  factory VisitMemo.fromMap(Map<String, dynamic> m) => VisitMemo(
        at: (m['at'] ?? '').toString(),
        text: (m['text'] ?? '').toString(),
      );
  Map<String, dynamic> toMap() => {'at': at, 'text': text};
}

/// 임장 사진 — Storage 'knowledge' 버킷의 <uid>/visits/... 경로.
class VisitPhoto {
  final String path;
  final String name;
  final String tag; // 어느 체크 항목의 사진인가
  const VisitPhoto({required this.path, this.name = '', this.tag = ''});

  factory VisitPhoto.fromMap(Map<String, dynamic> m) => VisitPhoto(
        path: (m['path'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        tag: (m['tag'] ?? '').toString(),
      );
  Map<String, dynamic> toMap() => {'path': path, 'name': name, 'tag': tag};
}

/// 임장 — 단지에 붙는다. 매물이 없어도 간다(급매를 만날 수 있으니).
class Visit {
  final String id;
  final String complexId;
  final DateTime visitedAt;
  final Map<String, dynamic> checks;
  final List<VisitPhoto> photos;
  final List<VisitMemo> memos;
  final List<HeardPrice> heard;
  final bool done;
  final String? memo;

  Visit({
    required this.id,
    required this.complexId,
    required this.visitedAt,
    this.checks = const {},
    this.photos = const [],
    this.memos = const [],
    this.heard = const [],
    this.done = false,
    this.memo,
  });

  int get checkedCount => checks.values.where((v) => v == true).length;

  factory Visit.fromMap(Map<String, dynamic> m) => Visit(
        id: m['id'],
        complexId: m['complex_id'],
        visitedAt: DateTime.parse(m['visited_at']).toLocal(),
        checks: (m['checks'] as Map?)?.cast<String, dynamic>() ?? const {},
        photos: (m['photos'] as List?)
                ?.map((e) =>
                    VisitPhoto.fromMap(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        memos: (m['memos'] as List?)
                ?.map((e) =>
                    VisitMemo.fromMap(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        heard: (m['heard'] as List?)
                ?.map((e) =>
                    HeardPrice.fromMap(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        done: m['done'] == true,
        memo: m['memo'],
      );
}

/// 읽는 «순서»를 가진 책. 목록이 아니라 나무다 —
/// 뿌리(입문) → 줄기(분야) → 가지(개별 책).
/// 책을 한 번 읽은 기록(회독). 시작·끝 날짜는 모를 수도 있다 —
/// 예전에 읽은 책은 날짜 없이 «읽음»만 남는다(done).
class BookRead {
  final DateTime? start;
  final DateTime? end;
  final bool done;
  const BookRead({this.start, this.end, bool done = false})
      : done = done || end != null;

  bool get ongoing => !done;

  factory BookRead.fromMap(Map m) => BookRead(
        start: _date(m['start']),
        end: _date(m['end']),
        done: m['done'] == true,
      );

  Map<String, dynamic> toMap() => {
        'start': start?.toIso8601String().substring(0, 10),
        'end': end?.toIso8601String().substring(0, 10),
        'done': done,
      };

  BookRead copyWith({DateTime? start, DateTime? end, bool clearStart = false,
          bool clearEnd = false, bool? done}) =>
      BookRead(
        start: clearStart ? null : (start ?? this.start),
        end: clearEnd ? null : (end ?? this.end),
        done: done ?? (clearEnd ? false : this.done),
      );
}

class Book {
  final String id;
  final String category; // 부동산 …
  final String branch; // 입문 · 경매 · 아파트 · 수익형 · 토지 · 법인
  final int sortOrder; // 줄기 안에서 읽는 순서
  final String title;
  final String? author;
  final int level; // 난이도 1~5
  final List<String> tags;
  final String? cover; // 표지 base64 data URL
  final String? link;
  final String status; // todo | reading | done
  final DateTime? startedOn;
  final DateTime? readOn;
  final int? rating;
  final String? memo;
  final String? why; // 이 자리에 왜 있나

  /// 회독 기록, 오래된 것부터. 한 권을 여러 번 읽는다.
  /// status · started_on · read_on 은 «마지막 회독»을 따라간다.
  final List<BookRead> reads;

  Book({
    required this.id,
    required this.category,
    required this.branch,
    required this.sortOrder,
    required this.title,
    this.author,
    this.level = 1,
    this.tags = const [],
    this.cover,
    this.link,
    this.status = 'todo',
    this.startedOn,
    this.readOn,
    this.rating,
    this.memo,
    this.why,
    this.reads = const [],
  });

  bool get isDone => status == 'done';
  bool get isReading => status == 'reading';

  /// 다 읽은 횟수.
  int get timesRead => reads.where((r) => r.done).length;

  factory Book.fromMap(Map<String, dynamic> m) => Book(
        id: m['id'],
        category: m['category'] ?? '부동산',
        branch: m['branch'] ?? '입문',
        sortOrder: _i(m['sort_order']),
        title: m['title'] ?? '',
        author: m['author'],
        level: m['level'] == null ? 1 : _i(m['level']),
        tags: (m['tags'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        cover: m['cover'],
        link: m['link'],
        status: m['status'] ?? 'todo',
        startedOn: _date(m['started_on']),
        readOn: _date(m['read_on']),
        rating: m['rating'] == null ? null : _i(m['rating']),
        memo: m['memo'],
        why: m['why'],
        reads: _reads(m),
      );

  /// reads 가 비어 있으면(0059 마이그레이션 전 · 옛 책) 예전 칸에서 만든다.
  static List<BookRead> _reads(Map<String, dynamic> m) {
    final raw = m['reads'];
    if (raw is List && raw.isNotEmpty) {
      return [for (final r in raw) if (r is Map) BookRead.fromMap(r)];
    }
    final status = m['status'] ?? 'todo';
    if (status == 'todo') return const [];
    return [
      BookRead(
          start: _date(m['started_on']),
          end: _date(m['read_on']),
          done: status == 'done'),
    ];
  }

  /// 회독 목록 → 저장할 칸들. 상태·날짜는 마지막 회독을 따른다.
  static Map<String, dynamic> readsPatch(List<BookRead> reads) {
    final last = reads.isEmpty ? null : reads.last;
    return {
      'reads': [for (final r in reads) r.toMap()],
      'status': last == null ? 'todo' : (last.done ? 'done' : 'reading'),
      'started_on': last?.start?.toIso8601String().substring(0, 10),
      'read_on': last?.end?.toIso8601String().substring(0, 10),
    };
  }
}

// ══════════════════════════════════════════════════════════════
// 돈 관리 — 주머니마다 들어온 돈을 나누고(계획), 보낸 돈(실적)을 따로 둔다
// ══════════════════════════════════════════════════════════════

/// 돈 주머니(0107). 화면 탭이자 표의 pool 칸. 이름은 화면에 그대로 쓴다.
enum MoneyPool {
  me('내 월급'),
  couple('부부공동'),
  biz('사업');

  const MoneyPool(this.label);
  final String label;

  /// 모르는 값이면 내 월급(표의 기본값과 같다).
  static MoneyPool of(Object? key) =>
      values.where((p) => p.name == key).firstOrNull ?? me;

  /// 묶음 이름이 주머니 이름이면 그 주머니(«부부공동으로 보내는 돈»).
  static MoneyPool? byLabel(String label) =>
      values.where((p) => p.label == label).firstOrNull;
}

/// 나가는 돈의 갈래(2027-01-02 «고정비 변동비로 해서 나누어줘»).
///
/// 갈래는 묶음이 정한다 — 표에 칸을 따로 두지 않는다. 한 묶음이 두 갈래에 걸치지
/// 않아서 항목, 묶음, 갈래의 합이 늘 맞는다.
enum MoneyKind {
  fixed('고정비', ['월세', '보험', '교육', '고정비']),
  variable('변동비', ['생활비', '단기', '세금', '기타']),

  /// 쓴 돈이 아니라 내 것으로 남는 돈.
  saving('저축과 투자', ['비상금', '연금', '안전', '수익', '사업확장', '저축']);

  const MoneyKind(this.label, this.groups);
  final String label;

  /// 이 갈래의 묶음들. 맨 끝([rest])은 맞는 묶음이 없을 때 — 화면에는 «기타».
  final List<String> groups;
  String get rest => groups.last;

  /// 할부는 고정비, 모르는 묶음은 변동비.
  static MoneyKind ofGroup(String group) => group == '할부'
      ? fixed
      : values.where((k) => k.groups.contains(group)).firstOrNull ?? variable;

  /// 묶음을 화면에 쓸 이름.
  static String groupLabel(String group) =>
      values.any((k) => k.rest == group) ? '기타' : group;
}

/// 한 주머니의 한 달치 수입(내 월급이면 실수령액). 사업은 번 돈이 아니라 목표 금액이다.
class SalaryMonth {
  final String id;
  final MoneyPool pool;
  final DateTime month; // 해당 월 1일
  final double net;
  final double? gross;
  final DateTime? paidOn;
  final String? memo;

  SalaryMonth({
    required this.id,
    this.pool = MoneyPool.me,
    required this.month,
    required this.net,
    this.gross,
    this.paidOn,
    this.memo,
  });

  /// 통장에 실제로 들어왔나. 안 들어온 달은 「예정」으로 본다.
  bool get received => paidOn != null;

  factory SalaryMonth.fromMap(Map<String, dynamic> m) => SalaryMonth(
        id: m['id'],
        pool: MoneyPool.of(m['pool']),
        month: DateTime.parse(m['month']),
        net: _d(m['net']),
        gross: m['gross'] == null ? null : _d(m['gross']),
        paidOn: _date(m['paid_on']),
        memo: m['memo'],
      );
}

/// 나누기 «항목». 매달 반복되는 계획이라 월이 없다.
///
/// 할부도 여기 들어간다 — 할부는 «끝나는 날이 있는» 항목일 뿐이다.
/// [months] 가 있으면 할부, 없으면 계속 나가는 항목.
class BudgetItem {
  final String id;
  final MoneyPool pool;
  final String name;
  final String category; // 묶음 — 안전·수익·비상금… 주머니 이름이면 그리로 보내는 돈
  final double amount; // 매달 나누는 돈
  final int? payDay; // 며칠에 나가나
  final int sortOrder;
  final bool active;
  final String? memo;

  /// 어디로 보내나 — 계좌·통장 이름.
  final String? place;

  /// 들어온 돈의 몇 %. 있으면 [amount] 대신 쓴다([planned]).
  final double? percent;

  /// 첫 회차 달. 할부가 아니면 «이 달부터».
  final DateTime? startMonth;

  /// 총 회차. null = 무기한(끝나지 않는 항목).
  final int? months;

  /// 총액(원금+이자). 모르면 amount × months 로 대신 본다.
  final double? total;

  BudgetItem({
    required this.id,
    this.pool = MoneyPool.me,
    required this.name,
    required this.category,
    required this.amount,
    this.payDay,
    this.sortOrder = 0,
    this.active = true,
    this.memo,
    this.place,
    this.percent,
    this.startMonth,
    this.months,
    this.total,
  });

  /// 끝나는 날이 정해져 있나.
  bool get isInstallment => months != null && months! > 0 && startMonth != null;

  /// 화면에서 «실제로» 묶이는 이름. 개월 수를 넣었으면 그게 할부다 —
  /// 묶음을 따로 고르게 두면 안 골라서 다른 묶음에 섞인다.
  String get groupOf => isInstallment ? '할부' : category;

  /// 이 돈을 «다른 주머니로» 보내면 그 주머니. 종합에서 두 번 세지 않는다.
  MoneyPool? get movesTo {
    if (isInstallment) return null;
    final to = MoneyPool.byLabel(category);
    return to == pool ? null : to;
  }

  /// 고정비인가 변동비인가. 다른 주머니로 보내는 돈은 갈래가 없다 —
  /// 받는 주머니가 나눌 때 정해진다.
  MoneyKind? get kind => movesTo == null ? MoneyKind.ofGroup(groupOf) : null;

  /// [income] 이 들어온 달에 나눌 돈.
  double planned(double income) =>
      percent == null ? amount : (income * percent! / 100).roundToDouble();

  /// 마지막 회차 달. 12개월이면 시작월 + 11개월.
  DateTime? get endMonth => !isInstallment
      ? null
      : DateTime(startMonth!.year, startMonth!.month + months! - 1);

  /// [m] 이 시작월로부터 몇 번째 달인가 (0-based). 시작월이 없으면 null.
  int? _offset(DateTime m) => startMonth == null
      ? null
      : (m.year - startMonth!.year) * 12 + (m.month - startMonth!.month);

  /// 이 달에 실제로 돈이 나가나. 시작 전·끝난 뒤면 false —
  /// 그래야 그 달 합계가 부풀지 않는다.
  bool runsIn(DateTime m) {
    if (!active) return false;
    if (!isInstallment) {
      // 시작월만 있는 경우(끝 없는 항목)도 시작 전엔 안 나간다.
      final o = _offset(m);
      return o == null || o >= 0;
    }
    final o = _offset(m)!;
    return o >= 0 && o < months!;
  }

  /// 「3/12회」의 3. 시작 전이거나 끝난 달이면 null. 쉬게 한 할부도 지난 달의
  /// 회차는 그대로다 — 그 달에 «확인»한 줄이 남아 있어서.
  int? roundIn(DateTime m) {
    if (!isInstallment) return null;
    final o = _offset(m)!;
    return o >= 0 && o < months! ? o + 1 : null;
  }

  /// 이 달 «포함» 앞으로 남은 회차. 끝났으면 0.
  int remainingRounds(DateTime m) {
    if (!isInstallment) return 0;
    final o = _offset(m)!;
    if (o >= months!) return 0;
    return months! - (o < 0 ? 0 : o);
  }

  /// 이 달 «포함» 앞으로 더 낼 돈.
  double remainingAmount(DateTime m) => remainingRounds(m) * amount;

  /// 총액. 안 적었으면 월납 × 회차로 본다.
  double? get totalAmount =>
      total ?? (isInstallment ? amount * months! : null);

  factory BudgetItem.fromMap(Map<String, dynamic> m) => BudgetItem(
        id: m['id'],
        pool: MoneyPool.of(m['pool']),
        name: m['name'] ?? '',
        category: m['category'] ?? '고정비',
        amount: _d(m['amount']),
        payDay: m['pay_day'] == null ? null : _i(m['pay_day']),
        sortOrder: _i(m['sort_order']),
        active: m['active'] != false,
        memo: m['memo'],
        place: m['place'],
        percent: m['percent'] == null ? null : _d(m['percent']),
        startMonth: _date(m['start_month']),
        months: m['months'] == null ? null : _i(m['months']),
        total: m['total'] == null ? null : _d(m['total']),
      );
}

/// 「그 항목에서 그 달에 실제로 보낸(쓴) 돈」 — 시트의 «확인». 안 적은 달은 행이 없다(0).
class BudgetSpend {
  final String id;
  final String itemId;
  final DateTime month;
  final double spent;
  final String? memo;

  BudgetSpend({
    required this.id,
    required this.itemId,
    required this.month,
    required this.spent,
    this.memo,
  });

  /// [memo] 가 이 글자면 «보낸 돈 적기»로 직접 적은 금액이다. 아니면 «확인»만 누른 것 —
  /// 정한 돈을 그대로 보냈다는 뜻이라 금액을 고치면 같이 따라간다(money_edit.dart).
  static const byHandMemo = '직접 적음';
  bool get byHand => memo == byHandMemo;

  factory BudgetSpend.fromMap(Map<String, dynamic> m) => BudgetSpend(
        id: m['id'],
        itemId: m['item_id'],
        month: DateTime.parse(m['month']),
        spent: _d(m['spent']),
        memo: m['memo'],
      );
}

/// 서울 경매 «시장 전체» 한 줄 — 뷰 auction_market_v (0082·0083).
/// 행크옥션 목록 + 상세(임차인·등기) + 정비구역을 붙인 «고르는 용» 칸만 담는다.
/// 임차인 목록 같은 무거운 칸은 상세 시트에서 따로 읽는다(marketAuctionDetailProvider).
class MarketAuction {
  final int id;
  final String? caseNo, court, status, category, gu, dong, buildingName, address, special;
  final DateTime? bidDate;
  final num? appraisal, minPrice, minPct, officialPrice, minToOfficial, hankPrice;
  /// 같은 건물 실거래 시세(0088) — 비슷한 면적 최근 18개월 ㎡당 중앙값 × 이 호 전용. 거래 없으면 null.
  final num? marketEst, marketGap, marketLastAmount, marketLastSqm;
  final int marketN;
  final DateTime? marketLastDate;
  /// 공주가 — 해당 호가 없으면 같은 건물 최저 공주가(officialKnown=false).
  final num? officialEst;
  final bool officialKnown;
  /// 같은 건물(단지) 공주가 범위. 해당 호를 모를 때 이 안 어딘가다.
  final num? officialMin, officialMax;
  /// 부동산공주가격알리미 해당 호 코드(scripts/realty_price.py). 있으면 그 호 화면을 바로 연다.
  final int? rpAptCode, rpDongCode, rpHoCode;
  /// 알리미에서 해당 호를 못 찾은 이유. «알리미에 이 호 없음» = 공동주택가격이 공시되지 않는 호(상가·오피스텔 등).
  final String? rpError;
  final String? rpNoticeDate;
  final int failCount;
  final bool hugWaive, isShare, noLandRight, isIllegalBldg, hasSeniorRights, noSpecial;
  final int? opwrTenants;
  final num? assumeEst, totalCostEst;
  final bool hasRights; // 상세(임차인·등기)를 읽었는지
  final num? landPy, bldgPy, areaSucbPct, expectedSucb;
  final int? roomsAny, builtYear, hhldCnt, parkingCnt;
  final bool roomsKnown;
  final bool isMoa, isSintong, isRedev, isRebuild, isGaro, inZone;
  /// 지도(서울시 경계)로 잡힌 모아·신통. false 인데 isMoa 면 앱 구역 «근처»로만 잡힌 것.
  final bool mapMoa, mapSintong, mapInZone;
  final List<String> zoneNames;
  /// 앱 모아타운·신통기획 구역 중 300m 안(대표 번지까지 거리, 가까운 순).
  final List<String> appZoneNames, appZoneKinds;
  final List<int> appZoneDist;
  /// 앱 구역 단계 번호(모아 = Zone.stageLabels, 신통 = Zone.sinStageLabels). appZoneNames 와 같은 순서.
  final List<int> appZoneStages;
  /// 지도 정비구역 종류·단계 글(«조합설립인가», «사업시행인가»…). zoneNames 와 같은 순서.
  final List<String> zoneKinds, zoneStages;
  final String hankUrl;
  final String? courtUrl;

  const MarketAuction({
    required this.id, this.caseNo, this.court, this.status, this.category, this.gu, this.dong,
    this.buildingName, this.address, this.special, this.bidDate, this.appraisal, this.minPrice,
    this.minPct, this.officialPrice, this.minToOfficial, this.hankPrice, this.failCount = 0,
    this.marketEst, this.marketGap, this.marketLastAmount, this.marketLastSqm, this.marketN = 0,
    this.marketLastDate,
    this.officialEst, this.officialKnown = false, this.officialMin, this.officialMax,
    this.rpAptCode, this.rpDongCode, this.rpHoCode, this.rpNoticeDate, this.rpError, this.mapMoa = false, this.mapSintong = false, this.mapInZone = false,
    this.appZoneNames = const [], this.appZoneKinds = const [], this.appZoneDist = const [],
    this.appZoneStages = const [], this.zoneKinds = const [], this.zoneStages = const [],
    this.hugWaive = false, this.isShare = false, this.noLandRight = false, this.isIllegalBldg = false,
    this.hasSeniorRights = false, this.noSpecial = false, this.opwrTenants, this.assumeEst,
    this.totalCostEst, this.hasRights = false, this.landPy, this.bldgPy, this.areaSucbPct,
    this.expectedSucb, this.roomsAny, this.builtYear, this.hhldCnt, this.parkingCnt,
    this.roomsKnown = false, this.isMoa = false, this.isSintong = false, this.isRedev = false,
    this.isRebuild = false, this.isGaro = false, this.inZone = false, this.zoneNames = const [],
    required this.hankUrl, this.courtUrl,
  });

  /// 뷰가 가져오는 칸 — 목록 화면에 필요한 것만(4천 줄을 한 번에 받는다).
  static const columns = 'id,case_no,court,status,category,gu,dong,building_name,address,special,'
      'bid_date,appraisal,min_price,min_pct,official_price,min_to_official,hank_price,fail_count,'
      'hug_waive,is_share,no_land_right,is_illegal_bldg,has_senior_rights,no_special,opwr_tenants,'
      'assume_est,total_cost_est,rights_at,land_py,bldg_py,area_sucb_pct,expected_sucb,rooms_any,'
      'built_year,hhld_cnt,parking_cnt,rooms_known,is_moa,is_sintong,is_redev,is_rebuild,is_garo,'
      'in_zone,zone_names,hank_url,court_url,official_est,official_known,map_moa,map_sintong,'
      'app_zone_names,app_zone_kinds,app_zone_dist,map_in_zone,app_zone_stages,zone_kinds,zone_stages,official_min,official_max,'
      'rp_apt_code,rp_dong_code,rp_ho_code,rp_notice_date,rp_error,'
      'market_est,market_gap,market_n,market_last_date,market_last_amount,market_last_sqm';

  static num? _n(dynamic v) => v == null ? null : (v is num ? v : num.tryParse('$v'));
  static int? _i(dynamic v) => _n(v)?.toInt();
  static bool _b(dynamic v) => v == true;
  static List<String> _ls(dynamic v) => ((v as List?) ?? const []).map((e) => e == null ? '' : '$e').toList();

  factory MarketAuction.fromMap(Map<String, dynamic> m) => MarketAuction(
        id: _i(m['id'])!,
        caseNo: m['case_no'], court: m['court'], status: m['status'], category: m['category'],
        gu: m['gu'], dong: m['dong'], buildingName: m['building_name'], address: m['address'],
        special: m['special'],
        bidDate: m['bid_date'] == null ? null : DateTime.tryParse(m['bid_date']),
        appraisal: _n(m['appraisal']), minPrice: _n(m['min_price']), minPct: _n(m['min_pct']),
        officialPrice: _n(m['official_price']), minToOfficial: _n(m['min_to_official']),
        hankPrice: _n(m['hank_price']), failCount: _i(m['fail_count']) ?? 0,
        hugWaive: _b(m['hug_waive']), isShare: _b(m['is_share']), noLandRight: _b(m['no_land_right']),
        isIllegalBldg: _b(m['is_illegal_bldg']), hasSeniorRights: _b(m['has_senior_rights']),
        noSpecial: _b(m['no_special']), opwrTenants: _i(m['opwr_tenants']),
        assumeEst: _n(m['assume_est']), totalCostEst: _n(m['total_cost_est']),
        hasRights: m['rights_at'] != null,
        landPy: _n(m['land_py']), bldgPy: _n(m['bldg_py']), areaSucbPct: _n(m['area_sucb_pct']),
        expectedSucb: _n(m['expected_sucb']), roomsAny: _i(m['rooms_any']),
        builtYear: _i(m['built_year']), hhldCnt: _i(m['hhld_cnt']), parkingCnt: _i(m['parking_cnt']),
        roomsKnown: _b(m['rooms_known']),
        isMoa: _b(m['is_moa']), isSintong: _b(m['is_sintong']), isRedev: _b(m['is_redev']),
        isRebuild: _b(m['is_rebuild']), isGaro: _b(m['is_garo']), inZone: _b(m['in_zone']),
        zoneNames: _ls(m['zone_names']),
        // 공매(id = 행크 공매 id + 100억, scripts/sync_auction_market.py)는 행크 공매 검색으로 연다.
        hankUrl: _i(m['id'])! >= 10000000000
            ? 'https://www.hauction.co.kr/search/public-auction'
                '?unique_id=${Uri.encodeComponent('${m['case_no'] ?? ''}')}&status=%EC%A0%84%EC%B2%B4%EB%B3%B4%EA%B8%B0'
            : m['hank_url'] ?? '',
        courtUrl: m['court_url'],
        officialEst: _n(m['official_est']), officialKnown: _b(m['official_known']),
        officialMin: _n(m['official_min']), officialMax: _n(m['official_max']),
        rpAptCode: _i(m['rp_apt_code']), rpDongCode: _i(m['rp_dong_code']), rpHoCode: _i(m['rp_ho_code']), rpError: m['rp_error'] as String?,
        rpNoticeDate: m['rp_notice_date'],
        marketEst: _n(m['market_est']), marketGap: _n(m['market_gap']), marketN: _i(m['market_n']) ?? 0,
        marketLastAmount: _n(m['market_last_amount']), marketLastSqm: _n(m['market_last_sqm']),
        marketLastDate: m['market_last_date'] == null ? null : DateTime.tryParse(m['market_last_date']),
        mapMoa: _b(m['map_moa']), mapSintong: _b(m['map_sintong']), mapInZone: _b(m['map_in_zone']),
        appZoneNames: _ls(m['app_zone_names']), appZoneKinds: _ls(m['app_zone_kinds']),
        appZoneDist: ((m['app_zone_dist'] as List?) ?? const []).map((e) => _i(e) ?? 0).toList(),
        appZoneStages: ((m['app_zone_stages'] as List?) ?? const []).map((e) => _i(e) ?? 0).toList(),
        zoneKinds: _ls(m['zone_kinds']), zoneStages: _ls(m['zone_stages']),
      );

  /// 공주가 «상한» 조건에 쓰는 값 — 해당 호 공주가만 쓴다. 모르면 null(상한 조건에서 빠진다).
  /// 같은 건물 최저·최고로 갈음하지 않는다(2026-12-07 백련산파크타운 나동 203호가 최저로 잘못 걸렸고,
  /// 2026-12-08 사용자: «건물 최고값으로 거른다고? 제대로 해라 주소 다 나오는데»).
  num? get officialForCap => officialKnown ? officialPrice : null;

  /// 알리미에 이 호가 아예 없다(공동주택가격 미공시 — 상가·오피스텔·근생 등),
  /// 또는 단독·다가구인데 이 필지 개별주택가격이 없다(scripts/realty_price.py lookup_house).
  bool get officialNone => !officialKnown && officialNoneWhy != null;

  /// [officialNone] 의 까닭 — 화면에 그대로 쓴다.
  String? get officialNoneWhy {
    final e = rpError ?? '';
    if (e.startsWith('알리미에 이 호 없음')) return '알리미에 이 호가 없다(상가·오피스텔·근생 등 공동주택가격 미공시)';
    if (e.startsWith('알리미에 이 필지 개별주택가격 없음')) return '알리미에 이 필지 개별주택가격이 없다';
    return null;
  }

  /// 공주가격알리미 해당 호 화면 주소(web/gongsi.html 이 POST 로 대신 연다). 코드가 없으면 null.
  String? get gongsiPath => rpAptCode == null || rpDongCode == null || rpHoCode == null
      ? null
      : '/gongsi.html?d=${rpNoticeDate ?? ''}&a=$rpAptCode&g=$rpDongCode&h=$rpHoCode';

  /// 공주가 표시 글 — 해당 호를 모르면 범위.
  String? officialText(String Function(num) fmt) {
    if (officialKnown) return fmt(officialPrice!);
    if (officialNone) return '없음(알리미에 공시 안 됨)';
    if (officialMin == null && officialEst == null) return null;
    final lo = officialMin ?? officialEst!;
    final hi = officialMax;
    return hi == null || hi == lo ? '${fmt(lo)}?(같은 건물)' : '${fmt(lo)}~${fmt(hi)}?(같은 건물)';
  }

  /// [radius]m 안에서 가장 가까운 앱 구역 번호(kinds 가 비면 종류 무관). 없으면 -1.
  /// 물건이 실제로 속한 구역은 보통 가장 가까운 곳이라 단계 판정은 이 구역으로 한다.
  int nearestApp(int radius, [Set<String> kinds = const {}]) {
    for (var i = 0; i < appZoneNames.length; i++) {
      if (appZoneDist[i] > radius) break; // 가까운 순으로 온다
      if (kinds.isEmpty || kinds.contains(appZoneKinds[i])) return i;
    }
    return -1;
  }

  /// 앱 구역 i 의 단계 이름.
  String appStageLabel(int i) {
    final st = i < appZoneStages.length ? appZoneStages[i] : 0;
    return (appZoneKinds[i] == '신통기획' ? Zone.sinStageLabels[st] : Zone.stageLabels[st]) ?? '미정';
  }

  /// 앱 구역 i 가 조합설립인가 이후인지(모아 9+, 신통 8+).
  bool appUnionDone(int i) {
    final st = i < appZoneStages.length ? appZoneStages[i] : 0;
    return st >= (appZoneKinds[i] == '신통기획' ? 8 : 9);
  }

  /// 구역 이름 → «동(숫자 뺀)|본번». «독산4동 1022번지 일대»와 «독산동 1022 (행크)»가 같아진다. 번지가 없으면 null.
  static String? zoneNo(String name) {
    final m = RegExp(r'([가-힣]+?)\d*동\s*(\d+)').firstMatch(name);
    return m == null ? null : '${m.group(1)}|${m.group(2)}';
  }

  /// 비교용 구역 이름. 서울시 지도 «독산1구역재개발구역», 앱 «독산1구역», 행크 «독산1 (행크)»가 모두 «독산1»이 된다.
  static String zoneNorm(String name) => name
      .replaceAll(RegExp(r'\(행크\)|번지|일대|일원|\s'), '')
      .replaceAll(RegExp(r'(재개발|재건축|정비)구역$'), '')
      .replaceAll(RegExp(r'구역$'), '');

  /// 지도 구역 [mapName]과 이름이 같은 앱 구역 번호(종류 [kind]). 이름은 거리와 상관없이 맞춘다 — 큰 구역은
  /// 대표 번지가 300m 넘게 떨어져 있다. 이름에 번지가 없어 못 맞추면 300m 안 가장 가까운 것.
  /// 번지가 있는데 맞는 앱 구역이 없으면 -1 — 앱에 없는 다른 구역이다
  /// (2026-12-16 «개봉동 66-15» 후보지 안 공매가 266m 옆 «개봉동 49»(기획 완료) 단계로 잡혔다).
  /// 2026-12-22 롯데블르빌 403호(독산1구역재개발구역)가 185m 옆 «독산2구역»으로 잡혔다 — 이름 끝 «재개발구역»을 떼고 맞춘다.
  int appFor(String mapName, String kind) {
    final no = zoneNo(mapName), norm = zoneNorm(mapName);
    for (var i = 0; i < appZoneNames.length; i++) {
      if (appZoneKinds[i] != kind) continue;
      final n = appZoneNames[i];
      if (zoneNorm(n) == norm || (no != null && zoneNo(n) == no)) return i;
    }
    return no == null ? nearestApp(300, {kind}) : -1;
  }

  /// 지도 단계 글 → 신통 단계 번호(Zone.sinStageLabels). 모르는 글은 0.
  static int mapSinStage(String s) {
    if (s.contains('준공')) return 12;
    if (s.contains('이주') || s.contains('착공')) return 11;
    if (s.contains('관리처분')) return 10;
    if (s.contains('사업시행')) return 9;
    if (s == '조합설립인가') return 8;
    if (s.contains('추진위')) return 7;
    if (s.contains('구역지정')) return 6;
    if (s.contains('기획완료')) return 5;
    if (s.contains('대상지선정')) return 3;
    return 0;
  }

  /// 지도 경계 안 [kind](모아타운·신통기획) 구역의 (앱 구역 번호, 단계). 앱 구역이 없으면 번호는 -1. 해당 없으면 null.
  /// 신통은 지도 단계가 앱보다 나아갔으면 지도 단계로 올린다 — 신통 구역은 정비구역 지정 뒤 서울시 지도에
  /// «재개발 정비구역»으로 따로 잡히고 단계도 거기서 오른다. 앱 구역 단계는 손으로 고쳐야 해서 늦다
  /// (2026-12-22 독산2구역: 앱 «기획 완료», 지도 재개발 «조합설립인가» — 신통 단계 칩에 조합설립인가가 아예 안 생겼다).
  (int, int)? zoneStage(String kind) {
    final sin = kind == '신통기획';
    if (!(sin ? mapSintong : mapMoa)) return null;
    var i = -1;
    for (var z = 0; z < zoneNames.length && i < 0; z++) {
      final k = z < zoneKinds.length ? zoneKey(zoneKinds[z]) : null;
      if (k == (sin ? '신통' : '모아')) i = appFor(zoneNames[z], kind);
    }
    if (i < 0 && !zoneKinds.any((k) => zoneKey(k) == (sin ? '신통' : '모아'))) i = nearestApp(300, {kind});
    var st = i >= 0 && i < appZoneStages.length ? appZoneStages[i] : 0;
    if (sin) {
      for (var z = 0; z < zoneStages.length; z++) {
        final k = z < zoneKinds.length ? zoneKey(zoneKinds[z]) : null;
        if (k != '신통' && k != '재개발') continue;
        final m = mapSinStage(zoneStages[z]);
        if (m > st) st = m;
      }
    }
    return i < 0 && st == 0 ? null : (i, st);
  }

  /// 지도 구역 종류 글 → 화면 구역 칩 이름(모아·신통·재개발·재건축·가로). 도시재생·역세권·코드는 null.
  static String? zoneKey(String kind) {
    if (kind.contains('모아')) return '모아';
    if (kind.contains('신속통합')) return '신통';
    if (kind.contains('재개발') || kind.contains('재정비촉진')) return '재개발';
    if (kind.contains('재건축')) return '재건축';
    if (kind.contains('가로')) return '가로';
    return null;
  }

  /// 앱 구역 종류 → 화면 구역 칩 이름.
  static String appKey(String kind) => kind == '신통기획' ? '신통' : '모아';

  /// 지도 단계 글이 조합설립인가 이후인지(«조합설립인가 추진중»은 전).
  static bool stageTextUnionDone(String s) {
    const after = ['사업시행인가', '관리처분', '이주', '착공', '건축심의', '시공자'];
    return s == '조합설립인가' || after.any(s.contains);
  }

  /// 조합설립인가가 난 뒤 단계 — 지도 단계 글 또는 [radius] 안 가장 가까운 앱 구역.
  /// [keys](모아·신통·재개발…)를 주면 그 종류 구역만 본다 — 모아만 고르면 옆 신통 단계로 빠지지 않게.
  ///   지도에서 이 필지가 실제로 든 사업은 종류를 가리지 않고 본다. 모아타운 안 가로주택(A1·A2…)
  ///   조합이 실제 사업 단위라, «모아»만 골라도 그 가로주택이 조합설립인가면 승계 제한이다
  ///   (2026-12-17 대조동 호안빌 2026-50436: 모아 «관리지역고시» 안 가로주택 A2 «조합설립인가»가 걸러지지 않았다).
  ///   [radius] < 0(반경 안 씀)이면 지도 경계 안 모아·신통만, 그 앱 구역은 300m 안 같은 종류로 찾는다(_stageIdx 와 같은 규칙).
  bool unionDone(int radius, [Set<String> keys = const {}]) {
    if (mapUnionDone) return true;
    final kinds = {
      if ((keys.isEmpty || keys.contains('모아')) && (radius >= 0 || mapMoa)) '모아타운',
      if ((keys.isEmpty || keys.contains('신통')) && (radius >= 0 || mapSintong)) '신통기획',
    };
    if (kinds.isEmpty) return false;
    final i = nearestApp(radius >= 0 ? radius : 300, kinds);
    return i >= 0 && appUnionDone(i);
  }

  /// 지도에서 이 필지가 든 사업 중 하나라도 단계 글이 조합설립인가 이후인지. 종류는 안 가린다(모아 안 가로주택 등).
  bool get mapUnionDone {
    for (var i = 0; i < zoneStages.length; i++) {
      final k = i < zoneKinds.length ? zoneKey(zoneKinds[i]) : null;
      if (k != null && stageTextUnionDone(zoneStages[i])) return true;
    }
    return false;
  }

  /// 구역 칩 [key](모아·신통·재개발·재건축·가로)에 드는지 — 지도 경계 안이고, [stages](«신통기획|8»꼴)에서
  /// 그 종류 단계를 골랐으면 그 단계, [noUnion]이면 조합설립인가 전.
  /// 칩마다 따로 본다. 모아와 신통을 같이 고르면 «모아만» 결과와 «신통만» 결과를 합친 것과 같다
  /// (2026-12-22 사용자 «구역 모아 누를때랑 신통 하나 씩 누를 때랑 같이 누를때제대로 처리가 안되는데 그리고 하나 뺴면 또 다르게 보이고»).
  /// 전에는 두 경계 안 물건을 가까운 앱 구역 한 종류로만 쳐서, 신통 단계를 고르면 모아로 잡힌 물건이 빠졌다.
  bool zonePick(String key, Set<String> stages, {bool noUnion = false}) {
    final inside = switch (key) {
      '모아' => mapMoa,
      '신통' => mapSintong,
      '재개발' => isRedev,
      '재건축' => isRebuild,
      '가로' => isGaro,
      _ => false,
    };
    if (!inside || noUnion && mapUnionDone) return false;
    if (key != '모아' && key != '신통') return true;
    final kind = key == '신통' ? '신통기획' : '모아타운';
    final s = zoneStage(kind);
    if (noUnion && s != null && s.$2 >= (key == '신통' ? 8 : 9)) return false;
    if (!stages.any((k) => k.startsWith('$kind|'))) return true;
    return s != null && stages.contains('$kind|${s.$2}');
  }

  /// 앱 구역 중 [radius]m 안에 [kind](모아타운·신통기획, null = 둘 다)가 있는지.
  bool nearApp(int radius, [String? kind]) {
    for (var i = 0; i < appZoneNames.length; i++) {
      if (appZoneDist[i] <= radius && (kind == null || appZoneKinds[i] == kind)) return true;
    }
    return false;
  }

  /// 공매(온비드) — 행크 목록에 경매와 같이 온다. 사건번호가 «2026-02835-001»꼴이다.
  bool get isPublicSale => RegExp(r'^\d{4}-\d+-\d+$').hasMatch(caseNo ?? '');

  /// 지분·대지권 없음·위반건축물·선순위 권리 중 하나라도 있으면 true.
  bool get hasRedFlag => isShare || noLandRight || isIllegalBldg || hasSeniorRights;

  /// 경매 찾기 «면적» 칩 — 전용 평 구간. 방 수를 몰라도 면적으로 거를 수 있게(2026-12-28 사용자 «면적으로 필터치는것도 해줘»).
  /// 모아 신통 경계 안 빌라 기준으로 1룸은 대개 8평 아래, 2룸은 8~10평, 3룸은 10평 위다.
  static const areaBands = ['8평 미만', '8~10평', '10~15평', '15평 이상'];

  /// [areaBands] 번호. 전용 면적을 모르면 null.
  int? get areaBand {
    final p = bldgPy;
    if (p == null || p <= 0) return null;
    if (p < 8) return 0;
    if (p < 10) return 1;
    if (p < 15) return 2;
    return 3;
  }
}

/// 체험단 한 건 — 드라이브 «쇼츠/체험단_관리_리스트.xlsx» 사본(campaigns, 0090).
/// 원본은 엑셀이고 scripts/content_sync.py 가 맞춘다. 앱은 읽기만.
class Campaign {
  final int no;
  final String? platform;
  final String title;
  final String? offer;
  final double? amount;
  final String? kind;
  final String? channel;
  final DateTime? announcedOn;
  final String? receipt;
  final DateTime? receivedOn;
  final DateTime? dueOn;
  final String? review;
  final DateTime? uploadedOn;
  final String? memo;
  final String? url;
  final DateTime? syncedAt;

  Campaign({
    required this.no,
    this.platform,
    required this.title,
    this.offer,
    this.amount,
    this.kind,
    this.channel,
    this.announcedOn,
    this.receipt,
    this.receivedOn,
    this.dueOn,
    this.review,
    this.uploadedOn,
    this.memo,
    this.url,
    this.syncedAt,
  });

  bool get done => review == '업로드완료';

  /// 마감까지 남은 날. 마감일이 없으면 null.
  int? get daysLeft {
    if (dueOn == null) return null;
    final now = DateTime.now();
    final d = DateTime(dueOn!.year, dueOn!.month, dueOn!.day);
    return (d.difference(DateTime(now.year, now.month, now.day)).inHours / 24)
        .round();
  }

  /// 엑셀 «진행 상태(자동)» 수식과 같은 규칙. 엑셀에 저장된 값은 저장한 날 기준이라
  /// 오늘 날짜로 다시 계산한다.
  String get status {
    if (done) return '완료';
    final left = daysLeft;
    if (left != null && left < 0) return '마감지연';
    if ((receipt ?? '').endsWith('완료')) return '후기작성대기';
    return '수령/방문대기';
  }

  factory Campaign.fromMap(Map<String, dynamic> m) => Campaign(
        no: _i(m['no']),
        platform: m['platform'],
        title: m['title'] ?? '',
        offer: m['offer'],
        amount: m['amount'] == null ? null : _d(m['amount']),
        kind: m['kind'],
        channel: m['channel'],
        announcedOn: _date(m['announced_on']),
        receipt: m['receipt'],
        receivedOn: _date(m['received_on']),
        dueOn: _date(m['due_on']),
        review: m['review'],
        uploadedOn: _date(m['uploaded_on']),
        memo: m['memo'],
        url: m['url'],
        syncedAt: _date(m['synced_at']),
      );
}

/// 블로그 하루 한 줄(blog_stats, 0090). [visitors] 는 공개 방문자 그래프,
/// 나머지는 그날 읽은 값이라 지난날은 비어 있을 수 있다.
class BlogStat {
  final String blog;
  final DateTime day;
  final int? visitors;
  final int? totalVisitors;
  final int? neighbors;
  final int? posts;

  BlogStat({
    required this.blog,
    required this.day,
    this.visitors,
    this.totalVisitors,
    this.neighbors,
    this.posts,
  });

  factory BlogStat.fromMap(Map<String, dynamic> m) => BlogStat(
        blog: m['blog'],
        day: DateTime.parse(m['day']),
        visitors: (m['visitors'] as num?)?.toInt(),
        totalVisitors: (m['total_visitors'] as num?)?.toInt(),
        neighbors: (m['neighbors'] as num?)?.toInt(),
        posts: (m['posts'] as num?)?.toInt(),
      );
}

/// 블로그 수수료 하루 한 줄(blog_revenue, 0090) — 브랜드커넥트 쇼핑/여행 커넥트 실적.
/// [commission] 은 주문 기준 예상 수익이다(정산은 구매확정 뒤).
class BlogRevenue {
  final String blog;
  final DateTime day;
  final String source;
  final int clicks;
  final int orders;
  final double sales;
  final double commission;

  BlogRevenue({
    required this.blog,
    required this.day,
    required this.source,
    required this.clicks,
    required this.orders,
    required this.sales,
    required this.commission,
  });

  factory BlogRevenue.fromMap(Map<String, dynamic> m) => BlogRevenue(
        blog: m['blog'],
        day: DateTime.parse(m['day']),
        source: m['source'],
        clicks: _i(m['clicks']),
        orders: _i(m['orders']),
        sales: _d(m['sales']),
        commission: _d(m['commission']),
      );
}

/// 유튜브 채널 하루 한 줄(shorts_stats, 0090) — 구독자·유효 Shorts 조회수(90일).
class ShortsStat {
  final String channel;
  final DateTime day;
  final int subscribers;
  final int views;

  ShortsStat({
    required this.channel,
    required this.day,
    required this.subscribers,
    required this.views,
  });

  factory ShortsStat.fromMap(Map<String, dynamic> m) => ShortsStat(
        channel: m['channel'],
        day: DateTime.parse(m['day']),
        subscribers: _i(m['subscribers']),
        views: _i(m['views']),
      );
}

/// 채널 하나의 예약 현황 (upload_board 한 줄). 맥의 scripts/upload_board.py 가 새로고침·매일 08:00 에 올린다.
class UploadBoard {
  final String channelKey;
  final String channelName;
  final String plat;
  final int sort;
  final List<String> todayLines;
  final List<UploadItem> items;
  final DateTime? syncedAt;
  final String driveRoot; // 채널 드라이브 폴더 링크

  UploadBoard({
    this.driveRoot = '',
    required this.channelKey,
    required this.channelName,
    required this.plat,
    required this.sort,
    required this.todayLines,
    required this.items,
    this.syncedAt,
  });

  factory UploadBoard.fromMap(Map<String, dynamic> m) => UploadBoard(
        channelKey: m['channel_key'] as String,
        channelName: m['channel_name'] as String,
        plat: (m['plat'] as String?) ?? '',
        sort: (m['sort'] as num?)?.toInt() ?? 0,
        todayLines: ((m['today_lines'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        items: ((m['items'] as List?) ?? const [])
            .map((e) => UploadItem.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
        syncedAt: DateTime.tryParse((m['synced_at'] as String?) ?? '')?.toLocal(),
        driveRoot: (m['drive_root'] as String?) ?? '',
      );

  /// 아직 안 올라간 칸(지금 이후 · 대기 · 실패).
  List<UploadItem> upcoming(DateTime now) => items
      .where((i) => i.state != 'ok' || (i.at?.isAfter(now) ?? false))
      .toList();
}

class UploadItem {
  final String atText; // 'YYYY-MM-DD HH:MM' (한국 시각)
  final String platform; // youtube · instagram · threads
  final String title;
  final String state; // ok · pending · failed
  final String label; // 예약됨 · 공개 · 컨펌 대기 · 실패 …
  final String episode;
  final String video;
  final String url;
  final String deadline;
  final String auto;
  final String drive;
  final String driveName; // 맞춘 폴더 이름(비면 일정 파일에 적힌 링크)
  final bool driveGuess; // 날짜·제목으로 맞춘 폴더
  final String movedFrom;
  final String ref;
  final List<String> actions; // confirm · publish_now · move

  UploadItem({
    required this.atText,
    required this.platform,
    required this.title,
    required this.state,
    required this.label,
    required this.episode,
    required this.video,
    required this.url,
    required this.deadline,
    required this.auto,
    required this.drive,
    this.driveName = '',
    this.driveGuess = false,
    required this.movedFrom,
    required this.ref,
    required this.actions,
  });

  DateTime? get at => DateTime.tryParse(atText.replaceFirst(' ', 'T'));

  factory UploadItem.fromMap(Map<String, dynamic> m) {
    String s(String k) => (m[k] ?? '').toString();
    return UploadItem(
      atText: s('at'),
      platform: s('platform'),
      title: s('title'),
      state: s('state'),
      label: s('label'),
      episode: s('episode'),
      video: s('video'),
      url: s('url'),
      deadline: s('deadline'),
      auto: s('auto'),
      drive: s('drive'),
      driveName: s('drive_name'),
      driveGuess: m['drive_guess'] == true,
      movedFrom: s('moved_from'),
      ref: s('ref'),
      actions: ((m['actions'] as List?) ?? const []).map((e) => e.toString()).toList(),
    );
  }
}

/// 앱에서 누른 예약 조작 (upload_commands). 맥이 Realtime 으로 받아 실행하고 status·result 를 채운다.
class UploadCommand {
  final String id;
  final String channelKey;
  final String action;
  final String ref;
  final String? title;
  final String? oldSlot;
  final String? newSlot;
  final String status; // 대기 · 실행 중 · 완료 · 실패
  final String? result;
  final DateTime createdAt;

  UploadCommand({
    required this.id,
    required this.channelKey,
    required this.action,
    required this.ref,
    this.title,
    this.oldSlot,
    this.newSlot,
    required this.status,
    this.result,
    required this.createdAt,
  });

  bool get active => status == '대기' || status == '실행 중';

  factory UploadCommand.fromMap(Map<String, dynamic> m) => UploadCommand(
        id: m['id'] as String,
        channelKey: m['channel_key'] as String,
        action: m['action'] as String,
        ref: m['ref'] as String,
        title: m['title'] as String?,
        oldSlot: m['old_slot'] as String?,
        newSlot: m['new_slot'] as String?,
        status: m['status'] as String,
        result: m['result'] as String?,
        createdAt: DateTime.parse(m['created_at'] as String).toLocal(),
      );
}

/// 체험단 탐색에서 찾은 «지금 신청할 수 있는» 캠페인(trial_finds, 0094). 맥 scripts/trial_board.py 가 채운다.
class TrialFind {
  final String id;
  final String site;
  final String siteName;
  final String itemId;
  final String title;
  final String? url;
  final String? kind;
  final String? channel;
  final String? offer;
  final int? price;
  final DateTime? deadline;
  final String? region;
  final int? quota;
  final int? applicants;
  final String? note;
  final String? image;
  final String how; // auto · claude · iphone
  final String state; // 새로 · 신청 요청 · 신청 중 · 신청완료 · 멈춤 · 실패 · 건너뜀 · 숨김(앱에서 숨김, 실패였으면 숨김:실패)
  final String? result;
  final DateTime? scanAt;

  TrialFind({
    required this.id,
    required this.site,
    required this.siteName,
    required this.itemId,
    required this.title,
    this.url,
    this.kind,
    this.channel,
    this.offer,
    this.price,
    this.deadline,
    this.region,
    this.quota,
    this.applicants,
    this.note,
    this.image,
    required this.how,
    required this.state,
    this.result,
    this.scanAt,
  });

  /// 앱에서 골라 신청할 수 있는가(아이폰 앱 전용은 밤 10시 자동, 신청 중·끝난 건 안 됨).
  bool get selectable =>
      how != 'iphone' && const {'새로', '멈춤', '실패'}.contains(state);
  bool get busy => state == '신청 요청' || state == '신청 중';
  String get ref => '$site:$itemId';

  int? get daysLeft {
    if (deadline == null) return null;
    final now = DateTime.now();
    return DateTime(deadline!.year, deadline!.month, deadline!.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
  }

  factory TrialFind.fromMap(Map<String, dynamic> m) => TrialFind(
        id: m['id'],
        site: m['site'] ?? '',
        siteName: m['site_name'] ?? m['site'] ?? '',
        itemId: m['item_id'] ?? '',
        title: m['title'] ?? '',
        url: m['url'],
        kind: m['kind'],
        channel: m['channel'],
        offer: m['offer'],
        price: (m['price'] as num?)?.toInt(),
        deadline: _date(m['deadline']),
        region: m['region'],
        quota: (m['quota'] as num?)?.toInt(),
        applicants: (m['applicants'] as num?)?.toInt(),
        note: m['note'],
        image: m['image'],
        how: m['how'] ?? 'claude',
        state: m['state'] ?? '새로',
        result: m['result'],
        scanAt: _date(m['scan_at']),
      );
}

/// 단타 사례 한 줄(flip_cases, 0095) — 어느 단계에서 사서 어느 단계 직전에 팔았나.
class FlipCase {
  final String id;
  final String title;
  final String? who;
  final String? course;
  final String? source;
  final String? url;
  final String? zone;
  final String? zoneKind;
  final String? stageAtBuy;
  final String? exitPoint;
  final String? buyWay;
  final String? owner;
  final double officialPrice;
  final double buyPrice;
  final double sellPrice;
  final double profit;
  final double? holdMonths;
  final DateTime? boughtOn;
  final DateTime? soldOn;
  final String? lesson;
  final String? detail;
  final int sortOrder;

  FlipCase({
    required this.id,
    required this.title,
    this.who,
    this.course,
    this.source,
    this.url,
    this.zone,
    this.zoneKind,
    this.stageAtBuy,
    this.exitPoint,
    this.buyWay,
    this.owner,
    this.officialPrice = 0,
    this.buyPrice = 0,
    this.sellPrice = 0,
    this.profit = 0,
    this.holdMonths,
    this.boughtOn,
    this.soldOn,
    this.lesson,
    this.detail,
    required this.sortOrder,
  });

  factory FlipCase.fromMap(Map<String, dynamic> m) => FlipCase(
        id: m['id'],
        title: m['title'],
        who: m['who'],
        course: m['course'],
        source: m['source'],
        url: m['url'],
        zone: m['zone'],
        zoneKind: m['zone_kind'],
        stageAtBuy: m['stage_at_buy'],
        exitPoint: m['exit_point'],
        buyWay: m['buy_way'],
        owner: m['owner'],
        officialPrice: _d(m['official_price']),
        buyPrice: _d(m['buy_price']),
        sellPrice: _d(m['sell_price']),
        profit: _d(m['profit']),
        // numeric 은 글자로 올 수도 있다.
        holdMonths: double.tryParse('${m['hold_months'] ?? ''}'),
        boughtOn: _date(m['bought_on']),
        soldOn: _date(m['sold_on']),
        lesson: m['lesson'],
        detail: m['detail'],
        sortOrder: _i(m['sort_order']),
      );
}

/// 성공사례 한 줄(success_cases, 0106) — 카페·수업의 투자 성공 경험담을 분류별로.
class SuccessCase {
  final String id;
  final String category;
  final String title;
  final String? who;
  final String? url;
  final DateTime? postedOn;
  final String? region;
  final String? propertyType;
  final String? buyWay;
  final String? strategy;
  final double officialPrice;
  final double buyPrice;
  final double invest;
  final double sellPrice;
  final double monthlyCashflow;
  final double profit;
  final double? holdMonths;
  final String? summary;
  final String? lesson;
  final int sortOrder;

  SuccessCase({
    required this.id,
    required this.category,
    required this.title,
    this.who,
    this.url,
    this.postedOn,
    this.region,
    this.propertyType,
    this.buyWay,
    this.strategy,
    this.officialPrice = 0,
    this.buyPrice = 0,
    this.invest = 0,
    this.sellPrice = 0,
    this.monthlyCashflow = 0,
    this.profit = 0,
    this.holdMonths,
    this.summary,
    this.lesson,
    required this.sortOrder,
  });

  factory SuccessCase.fromMap(Map<String, dynamic> m) => SuccessCase(
        id: m['id'],
        category: m['category'] ?? '기타',
        title: m['title'],
        who: m['who'],
        url: m['url'],
        postedOn: _date(m['posted_on']),
        region: m['region'],
        propertyType: m['property_type'],
        buyWay: m['buy_way'],
        strategy: m['strategy'],
        officialPrice: _d(m['official_price']),
        buyPrice: _d(m['buy_price']),
        invest: _d(m['invest']),
        sellPrice: _d(m['sell_price']),
        monthlyCashflow: _d(m['monthly_cashflow']),
        profit: _d(m['profit']),
        holdMonths: double.tryParse('${m['hold_months'] ?? ''}'),
        summary: m['summary'],
        lesson: m['lesson'],
        sortOrder: _i(m['sort_order']),
      );
}

/// 신문 › 기사 한 줄(news_items, 0103). 제목·요약은 한국어로 옮긴 것.
class PaperItem {
  final String source;
  final int rank;
  final String title;
  final String? summary;

  /// 팝업용 자세한 요약(0104). 없으면 summary.
  final String? detail;
  final String? titleOrig;
  final String url;
  final DateTime? publishedAt;
  final DateTime fetchedAt;

  PaperItem({
    required this.source,
    required this.rank,
    required this.title,
    this.summary,
    this.detail,
    this.titleOrig,
    required this.url,
    this.publishedAt,
    required this.fetchedAt,
  });

  factory PaperItem.fromMap(Map<String, dynamic> m) => PaperItem(
        source: m['source'],
        rank: (m['rank'] as num?)?.toInt() ?? 0,
        title: m['title'] ?? '',
        summary: m['summary'],
        detail: m['detail'],
        titleOrig: m['title_orig'],
        url: m['url'] ?? '',
        publishedAt: m['published_at'] == null
            ? null
            : DateTime.tryParse(m['published_at'])?.toLocal(),
        fetchedAt: DateTime.parse(m['fetched_at']).toLocal(),
      );
}

/// 신문 › 매체(news_sources, 0103). ok=false 면 마지막 수집에서 못 가져온 것.
class NewsSource {
  final String source;
  final String section; // world | econ | indicator
  final String grp;
  final String name;
  final int sort;
  final bool ok;
  final int items;
  final String? note;
  final DateTime checkedAt;
  final DateTime? okAt;

  NewsSource({
    required this.source,
    required this.section,
    required this.grp,
    required this.name,
    required this.sort,
    required this.ok,
    required this.items,
    this.note,
    required this.checkedAt,
    this.okAt,
  });

  factory NewsSource.fromMap(Map<String, dynamic> m) => NewsSource(
        source: m['source'],
        section: m['section'] ?? '',
        grp: m['grp'] ?? '',
        name: m['name'] ?? '',
        sort: (m['sort'] as num?)?.toInt() ?? 0,
        ok: m['ok'] == true,
        items: (m['items'] as num?)?.toInt() ?? 0,
        note: m['note'],
        checkedAt: DateTime.parse(m['checked_at']).toLocal(),
        okAt: m['ok_at'] == null ? null : DateTime.parse(m['ok_at']).toLocal(),
      );
}

/// 신문 › 지표 하루 값(market_indicators, 0103) — fear_greed · dxy · brent.
class MarketPoint {
  final String key;
  final DateTime day;
  final double value;
  final String? note;

  MarketPoint({required this.key, required this.day, required this.value, this.note});

  factory MarketPoint.fromMap(Map<String, dynamic> m) => MarketPoint(
        key: m['key'],
        day: DateTime.parse(m['day']),
        value: (m['value'] as num).toDouble(),
        note: m['note'],
      );
}
