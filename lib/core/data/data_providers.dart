import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/models.dart';
import '../../models/custom.dart';
import '../../features/auction/consultants_store.dart';
import '../../features/cooking/cook_plan.dart' show cookProvider;
import '../supabase/supabase_providers.dart';
import 'calendar_link.dart';
import 'fx_provider.dart';
import 'mark_status.dart';
import 'member_exempt.dart';
import 'same_owner.dart';

/// 각 테이블을 조회하는 FutureProvider 모음.
/// invalidate 로 새로고침 가능.

final profileProvider = FutureProvider<Profile?>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return null;
  final row =
      await sb.from('profiles').select().eq('id', uid).maybeSingle();
  return row == null ? null : Profile.fromMap(row);
});

final snapshotsProvider = FutureProvider<List<FinancialSnapshot>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('financial_snapshots')
      .select()
      .order('as_of', ascending: true);
  return rows.map<FinancialSnapshot>(FinancialSnapshot.fromMap).toList();
});

final cashFlowsProvider = FutureProvider<List<CashFlow>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('cash_flows')
      .select()
      .order('occurred_on', ascending: false);
  return rows.map<CashFlow>(CashFlow.fromMap).toList();
});

final airbnbProvider = FutureProvider<List<AirbnbUnit>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows =
      await sb.from('airbnb_units').select().order('sort_order');
  return rows.map<AirbnbUnit>(AirbnbUnit.fromMap).toList();
});

final shortsProvider = FutureProvider<List<ShortsChannel>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb.from('shorts_channels').select().order('revenue',
      ascending: false);
  return rows.map<ShortsChannel>(ShortsChannel.fromMap).toList();
});

/// 채널별 예약 현황 — 맥(scripts/upload_board.py)이 올린다.
final uploadBoardProvider = FutureProvider<List<UploadBoard>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb.from('upload_board').select().order('sort', ascending: true);
  return rows.map<UploadBoard>(UploadBoard.fromMap).toList();
});

/// 앱에서 누른 예약 조작 — 최근 30개.
final uploadCommandsProvider = FutureProvider<List<UploadCommand>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('upload_commands')
      .select()
      .order('created_at', ascending: false)
      .limit(30);
  return rows.map<UploadCommand>(UploadCommand.fromMap).toList();
});

final landProvider = FutureProvider<List<LandProject>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb.from('land_projects').select().order('created_at');
  return rows.map<LandProject>(LandProject.fromMap).toList();
});

/// 경매 물건. 테이블(0015)이 아직 없으면 빈 목록으로 안전하게 처리.
final auctionProvider = FutureProvider<List<AuctionProperty>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows =
        await sb.from('auction_properties').select().order('created_at');
    return rows.map<AuctionProperty>(AuctionProperty.fromMap).toList();
  } catch (_) {
    return const <AuctionProperty>[]; // 테이블 미생성 시
  }
});

/// 부동산 지식 자료실 — 강의 Q&A·칼럼·메모. 테이블(0018) 미생성이면 빈 목록.
/// 서울 경매 시장 전체(진행 중) — 뷰 auction_market_v. scripts/sync_auction_market.py 가 채운다.
/// PostgREST 가 한 번에 1000줄까지만 주므로 나눠 받는다. 거르기는 화면에서 한다(필터가 즉시 바뀌게).
final marketAuctionsProvider = FutureProvider<List<MarketAuction>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final out = <MarketAuction>[];
  for (var from = 0;; from += 1000) {
    final rows = await sb
        .from('auction_market_v')
        .select(MarketAuction.columns)
        .eq('is_live', true)
        .order('bid_date', ascending: true)
        .order('id', ascending: true)
        .range(from, from + 999);
    out.addAll(rows.map<MarketAuction>(MarketAuction.fromMap));
    if (rows.length < 1000) return out;
  }
});

/// 진행 중 경매의 조합원 승계 예외(member_exempt.dart) — 예외인 물건만 담는다.
/// 신청채권자는 뷰에 칸이 없어 표 auction_market 의 raw(행크 목록 원본)에서 이름만 꺼낸다(1,000줄 0.5초쯤).
final auctionExemptionsProvider = FutureProvider<Map<int, Exemption>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final out = <int, Exemption>{};
  for (var from = 0;; from += 1000) {
    final rows = await sb
        .from('auction_market')
        .select('id,procedure,creditor:raw->>creditor')
        .isFilter('gone_at', null)
        .eq('auction_type', '경매')
        .order('id', ascending: true)
        .range(from, from + 999);
    for (final r in rows) {
      final e = memberExemption(r['creditor'] as String?, r['procedure'] as String?);
      if (e != null) out[(r['id'] as num).toInt()] = e;
    }
    if (rows.length < 1000) return out;
  }
});

/// 다물권 의심(same_owner.dart) — 진행 중 물건 id → 같은 구역 같은 소유자의 다른 물건.
/// 소유자는 뷰에 칸이 없어 표 auction_market 의 raw 에서 꺼내고, 지난 사건(gone_at)까지 본다.
/// 이름이 두 번 이상 나오는 소유자의 필지만 parcel_zones 에서 구역을 받는다.
final auctionSameOwnerProvider = FutureProvider<Map<int, List<String>>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = <Map<String, dynamic>>[];
  for (var from = 0;; from += 1000) {
    final b = await sb
        .from('auction_market')
        .select('id,case_no,building_name,gone_at,pnu,owner:raw->>owner')
        .not('pnu', 'is', null)
        .order('id', ascending: true)
        .range(from, from + 999);
    rows.addAll(b.where((r) => isNamedOwner(r['owner'] as String?)));
    if (b.length < 1000) break;
  }
  final n = <String, int>{};
  for (final r in rows) {
    final o = (r['owner'] as String).trim();
    n[o] = (n[o] ?? 0) + 1;
  }
  rows.retainWhere((r) => n[(r['owner'] as String).trim()]! > 1);
  final pnus = {for (final r in rows) r['pnu'] as String}.toList();
  final zones = <String, Set<String>>{};
  for (var i = 0; i < pnus.length; i += 150) {
    final b = await sb
        .from('parcel_zones')
        .select('pnu,zone_names,zone_kinds,hank_zone_names,hank_zone_kinds')
        .inFilter('pnu', pnus.sublist(i, i + 150 > pnus.length ? pnus.length : i + 150));
    List<String> ls(Object? v) => [for (final x in (v as List?) ?? const []) '$x'];
    for (final z in b) {
      zones[z['pnu'] as String] = {
        ...projectZones(ls(z['zone_names']), ls(z['zone_kinds'])),
        ...projectZones(ls(z['hank_zone_names']), ls(z['hank_zone_kinds'])),
      };
    }
  }
  return sameOwnerCases([
    for (final r in rows)
      (
        id: (r['id'] as num).toInt(),
        caseNo: r['case_no'] as String?,
        building: r['building_name'] as String?,
        gone: r['gone_at'] != null,
        owner: r['owner'] as String,
        zones: zones[r['pnu']] ?? const <String>{},
      ),
  ]);
});

/// 경매 물건에 단 내 상태(kMarkStatuses — 달력과 같은 한 벌)와 메모 — 표 auction_marks(0085), 행크 id 로 잇는다.
/// 누르면 화면부터 바꾸고(낙관적) 뒤에서 저장한다. 실패하면 다시 읽는다.
typedef AuctionMark = ({String status, String? memo});

final auctionMarksProvider =
    AsyncNotifierProvider<AuctionMarks, Map<int, AuctionMark>>(AuctionMarks.new);

class AuctionMarks extends AsyncNotifier<Map<int, AuctionMark>> {
  static final statuses = kMarkStatuses.keys.toList();

  @override
  Future<Map<int, AuctionMark>> build() async {
    final sb = ref.watch(supabaseProvider);
    if (sb.auth.currentUser == null) return {};
    final rows = await sb.from('auction_marks').select('id,status,memo');
    return {
      for (final r in rows)
        (r['id'] as num).toInt(): (status: r['status'] as String, memo: r['memo'] as String?),
    };
  }

  /// 상태를 바꾼다. null 이면 표시(메모 포함)를 지운다.
  /// [calendar] = false 면 달력 칸은 건드리지 않는다(달력에서 바꿔 이리 넘어온 경우).
  Future<void> setStatus(int id, String? status, {bool calendar = true}) => _save(
      id, status == null ? null : (status: status, memo: state.value?[id]?.memo),
      calendar: calendar);

  /// 메모를 단다. 상태가 없던 물건은 «관심»으로 표시한다.
  Future<void> setMemo(int id, String memo) => _save(
      id, (status: state.value?[id]?.status ?? '관심', memo: memo.trim().isEmpty ? null : memo.trim()));

  Future<void> _save(int id, AuctionMark? mark, {bool calendar = true}) async {
    final sb = ref.read(supabaseProvider);
    final before = state.value?[id]?.status;
    final cur = {...(state.value ?? const <int, AuctionMark>{})};
    mark == null ? cur.remove(id) : cur[id] = mark;
    state = AsyncData(cur);
    try {
      if (mark == null) {
        await sb.from('auction_marks').delete().eq('id', id);
      } else {
        await sb.from('auction_marks').upsert({
          'id': id,
          'status': mark.status,
          'memo': mark.memo,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    } catch (_) {
      ref.invalidateSelf();
      rethrow;
    }
    if (calendar && mark?.status != before) _calendar = _calendar.then((_) => _linkCalendar(id, mark, before));
  }

  /// 달력 맞추기를 한 줄로 세운다 — 눌렀다 바로 또 누르면 앞 칸이 생기기 전에 뒤가 칸을 못 찾는다.
  Future<void> _calendar = Future.value();

  /// 경공매 달력의 이번 회차 칸도 같은 표시로(calendar_link.dart). 실패해도 표시는 그대로 두고,
  /// 빠진 회차는 매일 아침 동기화(scripts/sync_auction_market.py «calendar»)가 채운다.
  Future<void> _linkCalendar(int id, AuctionMark? mark, String? before) async {
    try {
      // 목록을 아직 안 불러왔어도 기다린다(.value 만 보면 놓친다 — 달력 쪽 _linkMark 와 같은 까닭).
      final a = (await ref.read(marketAuctionsProvider.future)).where((x) => x.id == id).firstOrNull;
      if (a == null) return;
      final items = await ref.read(saleItemsProvider.future);
      final changed = await linkMarkToCalendar(ref.read(supabaseProvider), items, a,
          status: mark?.status, before: before, memo: mark?.memo);
      if (changed) ref.invalidate(saleItemsProvider);
    } catch (e) {
      debugPrint('달력 연동 실패 — $e');
    }
  }
}

/// 경매 한 건의 무거운 칸(임차인·등기·건물·구역 단계) — 상세 시트를 열 때만 읽는다.
final marketAuctionDetailProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, id) async {
  final sb = ref.watch(supabaseProvider);
  return await sb
      .from('auction_market_v')
      .select('tenants,tenant_assume_amt,tenant_full_assume,base_right,assumed_regs,lease_note,'
          'elevator_cnt,floor_no,total_floors,floor_area_ratio,bldg_state,area_bidders,area_sucb_cnt,'
          'zone_kinds,zone_stages,nearby_projects,appraisal_pdf,kb_price,rights_at,fetched_at,'
          'bldg_py,land_py,built_year,procedure,same_tx')
      .eq('id', id)
      .single();
});

final knowledgeProvider = FutureProvider<List<KnowledgeNote>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb
        .from('knowledge_notes')
        .select()
        .order('source_date', ascending: false);
    return rows.map<KnowledgeNote>(KnowledgeNote.fromMap).toList();
  } catch (_) {
    return const <KnowledgeNote>[];
  }
});

/// 콘텐츠 메뉴(0090) — 추이 그래프는 최근 180일만 받는다(Supabase 한 번에 1000줄).
/// 날짜는 «오래된 → 최근» 순 — supabase order() 기본값은 내림차순이라 ascending 을 꼭 준다.
String _contentSince() => DateTime.now()
    .subtract(const Duration(days: 180))
    .toIso8601String()
    .substring(0, 10);

/// 콘텐츠 › 체험단 새로고침 → 맥에 «드라이브 엑셀 다시 읽기» 요청(upload_commands '체험단'·'sync', 0093).
/// 맥 scripts/upload_board.py 가 1분 안에 content_sync.py campaigns 를 돌린다. 반환값 = 요청 id(실패면 null).
/// 2026-12-09 사용자: «체험단 새로고침하면 드라이브 체험단 스프레드시트보고 수정좀 해라».
/// 2026-12-13 사용자: «매번 새롭게 하지말고 … 버튼 누르면 가져오게» — 열 때 자동으로 보내지 않는다.
/// 이 프로바이더는 이미 대기·실행 중인 요청만 찾고, 보내기는 [requestCampaignSync](탭의 새로고침 버튼).
final campaignSyncProvider = FutureProvider<String?>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final open = await sb
        .from('upload_commands')
        .select('id')
        .eq('channel_key', '체험단')
        .eq('action', 'sync')
        .inFilter('status', ['대기', '실행 중'])
        .limit(1);
    return open.isNotEmpty ? open.first['id'] as String : null;
  } catch (_) {
    return null;
  }
});

/// 체험단 «시트 다시 읽기» 요청을 보낸다(같은 요청이 돌고 있으면 그 id).
Future<String?> requestCampaignSync(SupabaseClient sb) async {
  try {
    final open = await sb
        .from('upload_commands')
        .select('id')
        .eq('channel_key', '체험단')
        .eq('action', 'sync')
        .inFilter('status', ['대기', '실행 중'])
        .limit(1);
    if (open.isNotEmpty) return open.first['id'] as String;
    final row = await sb
        .from('upload_commands')
        .insert({'channel_key': '체험단', 'action': 'sync', 'ref': 'campaigns'})
        .select('id')
        .single();
    return row['id'] as String;
  } catch (_) {
    return null;
  }
}

/// 콘텐츠 각 탭의 새로고침 버튼을 누르면 맥에 «원본 다시 읽기» 요청을 보낸다(12/13부터 열 때 자동으론 안 보냄)
/// (upload_commands '콘텐츠'·'sync'·'quick'). 맥 scripts/upload_board.py 가 몇 초 안에 업로드_일정.json 들과
/// 블로그 방문자를 다시 읽어 올린다. 반환값 = 요청 id(실패면 null).
/// invalidateAll 에는 넣지 않는다 — 데이터가 바뀌면 SWR 이 invalidateAll 을 부르므로 요청이 되풀이된다.
///
/// 2026-12-11 사용자: «새로고침하면 최신 정보 가져올 수 없어? 매번 배치를 기다려야 하는지».
/// 'quick'(예약·블로그 방문자, 몇 초) · 'deep:<항목>'(«실제 상태 확인» 한 항목 — Orca 로그인 프로필).
/// 항목 = [deepItems]. 'deep'(세 항목 한 번에)도 맥이 받지만 앱은 항목별로 따로 보낸다(12/13 «너무 오래 걸린다»).
/// 같은 종류가 이미 대기·실행 중이면 그 id 를 준다.
Future<String?> requestContentSync(SupabaseClient sb, String kind) async {
  try {
    final open = await sb
        .from('upload_commands')
        .select('id')
        .eq('channel_key', '콘텐츠')
        .eq('action', 'sync')
        .eq('ref', kind)
        .inFilter('status', ['대기', '실행 중'])
        .limit(1);
    if (open.isNotEmpty) return open.first['id'] as String;
    final row = await sb
        .from('upload_commands')
        .insert({'channel_key': '콘텐츠', 'action': 'sync', 'ref': kind})
        .select('id')
        .single();
    return row['id'] as String;
  } catch (_) {
    return null;
  }
}

/// «실제 상태 확인» 항목 (ref 'deep:<키>', 이름). 맥 scripts/upload_board.py DEEP_ITEMS 와 같게.
const deepItems = [
  ('coupang', '쿠팡 조회수'),
  ('pingpen', '핑펜 예약 목록'),
  ('revenue', '블로그 수익'),
];

/// 항목마다 가장 최근 «실제 상태 확인» 요청 한 줄(ref → {id,status,result,created_at,done_at}).
/// 화면을 다시 열어도 마지막 확인 시각·진행 중인 확인을 이어 보이게.
Future<Map<String, Map<String, dynamic>>> lastDeepChecks(SupabaseClient sb) async {
  try {
    final rows = await sb
        .from('upload_commands')
        .select('id,ref,status,result,created_at,done_at')
        .eq('channel_key', '콘텐츠')
        .eq('action', 'sync')
        .like('ref', 'deep:%')
        .order('created_at', ascending: false)
        .limit(30);
    final out = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      out.putIfAbsent(r['ref'] as String, () => r);
    }
    return out;
  } catch (_) {
    return const {};
  }
}

/// 콘텐츠 › 체험단. 표(0090) 미생성이면 빈 목록.
final campaignsProvider = FutureProvider<List<Campaign>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb.from('campaigns').select().order('no');
    return rows.map<Campaign>(Campaign.fromMap).toList();
  } catch (_) {
    return const <Campaign>[];
  }
});

/// 콘텐츠 › 체험단 › 체험단 탐색. 표(0094) 미생성이면 빈 목록.
/// 서버가 한 번에 1000줄까지만 줘서(2026-12-15 1,093줄) 나눠 읽는다.
final trialFindsProvider = FutureProvider<List<TrialFind>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = <Map<String, dynamic>>[];
    for (var from = 0;; from += 1000) {
      final page = await sb
          .from('trial_finds')
          .select()
          .order('deadline', ascending: true)
          .order('id')
          .range(from, from + 999);
      rows.addAll(page);
      if (page.length < 1000) break;
    }
    return rows.map<TrialFind>(TrialFind.fromMap).toList();
  } catch (_) {
    return const <TrialFind>[];
  }
});

/// 가장 최근 «탐색» 요청 한 줄(upload_commands). 없으면 null.
final trialScanProvider = FutureProvider<Map<String, dynamic>?>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb
        .from('upload_commands')
        .select('id,status,result,created_at,done_at')
        .eq('channel_key', '체험단')
        .eq('action', 'explore')
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  } catch (_) {
    return null;
  }
});

/// 신문 › 기사(0103). 매체마다 마지막으로 가져온 몇 건만 남아 있다.
final newsItemsProvider = FutureProvider<List<PaperItem>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb.from('news_items').select().order('rank', ascending: true);
    return rows.map<PaperItem>(PaperItem.fromMap).toList();
  } catch (_) {
    return const <PaperItem>[];
  }
});

/// 신문 › 매체별 수집 결과(0103).
final newsSourcesProvider = FutureProvider<List<NewsSource>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb.from('news_sources').select().order('sort', ascending: true);
    return rows.map<NewsSource>(NewsSource.fromMap).toList();
  } catch (_) {
    return const <NewsSource>[];
  }
});

/// 신문 › 지표 추이(0103) — 최근 200일.
final marketIndicatorsProvider = FutureProvider<List<MarketPoint>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final since = DateTime.now().subtract(const Duration(days: 200));
    final rows = await sb
        .from('market_indicators')
        .select()
        .gte('day', since.toIso8601String().substring(0, 10))
        .order('day', ascending: true);
    return rows.map<MarketPoint>(MarketPoint.fromMap).toList();
  } catch (_) {
    return const <MarketPoint>[];
  }
});

/// 콘텐츠 › 블로그 방문자·이웃. 표(0090) 미생성이면 빈 목록.
final blogStatsProvider = FutureProvider<List<BlogStat>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb
        .from('blog_stats')
        .select()
        .gte('day', _contentSince())
        .order('day', ascending: true);
    return rows.map<BlogStat>(BlogStat.fromMap).toList();
  } catch (_) {
    return const <BlogStat>[];
  }
});

/// 콘텐츠 › 블로그 수수료. 표(0090) 미생성이면 빈 목록.
final blogRevenueProvider = FutureProvider<List<BlogRevenue>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb
        .from('blog_revenue')
        .select()
        .gte('day', _contentSince())
        .order('day', ascending: true);
    return rows.map<BlogRevenue>(BlogRevenue.fromMap).toList();
  } catch (_) {
    return const <BlogRevenue>[];
  }
});

/// 콘텐츠 › Shorts 채널 추이. 표(0090) 미생성이면 빈 목록.
final shortsStatsProvider = FutureProvider<List<ShortsStat>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  try {
    final rows = await sb
        .from('shorts_stats')
        .select()
        .gte('day', _contentSince())
        .order('day', ascending: true);
    return rows.map<ShortsStat>(ShortsStat.fromMap).toList();
  } catch (_) {
    return const <ShortsStat>[];
  }
});

final dividendProvider = FutureProvider<List<DividendHolding>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('dividend_holdings')
      .select()
      .order('market_value', ascending: false);
  return rows.map<DividendHolding>(DividendHolding.fromMap).toList();
});

/// 배당 기록 한 줄의 «원화 금액».
///
/// 기록에는 주당 분배금(amount)만 있고 총액은 «× 보유 수량 × 환율»로 계산해
/// 왔다. 그래서 종목을 팔고 지우면 수량이 사라져 지난 배당까지 0 이 됐다
/// (2026-10-02 — 경매 자금 마련으로 전 종목 매도 후 삭제).
/// 이제 기록할 때 원화 총액(krw)을 같이 남기고, 있으면 그걸 쓴다.
/// 없을 때(옛 기록)만 지금 보유 종목으로 계산한다.
double dividendKrw(Map<String, dynamic> row,
    Map<String, DividendHolding> divById, double rate) {
  final krw = (row['krw'] as num?)?.toDouble();
  if (krw != null) return krw;
  final d = divById[row['ref_id']];
  final amt = (row['amount'] as num?)?.toDouble() ?? 0;
  return d == null ? 0 : d.krw(amt * d.shares, rate);
}

/// 자산 한눈에 — 0064 실행 전이면 표가 없다. 대시보드를 깨지 않게 빈 목록.
/// 경공매 달력 — 매각기일 순.
final saleItemsProvider = FutureProvider<List<SaleItem>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  // 같은 날 안에서는 구역·사건번호 순 — 태그를 바꿀 때마다 자리가 바뀌지 않게.
  final rows = await sb
      .from('sale_items')
      .select()
      .order('sale_date')
      .order('zone')
      .order('case_no');
  return rows.map<SaleItem>(SaleItem.fromMap).toList();
});

final assetsProvider = FutureProvider<List<Asset>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  try {
    final rows = await sb.from('assets').select();
    // 정렬은 여기서 — 처음 칸은 한 번에 들어가 created_at 이 같아서 서버 정렬이 섞였다.
    return rows.map<Asset>(Asset.fromMap).toList()
      ..sort((a, b) => a.sortOrder != b.sortOrder
          ? a.sortOrder.compareTo(b.sortOrder)
          : a.name.compareTo(b.name));
  } catch (_) {
    return const <Asset>[];
  }
});

/// 단타 사례 — 0095 실행 전이면 표가 없다. 화면을 깨지 않게 빈 목록.
final flipCasesProvider = FutureProvider<List<FlipCase>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  try {
    final rows = await sb
        .from('flip_cases')
        .select()
        .order('sort_order', ascending: true)
        .order('created_at', ascending: true);
    return rows.map<FlipCase>(FlipCase.fromMap).toList();
  } catch (_) {
    return const <FlipCase>[];
  }
});

/// 성공사례 — 0106 실행 전이면 표가 없다. 화면을 깨지 않게 빈 목록.
final successCasesProvider = FutureProvider<List<SuccessCase>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  try {
    final rows = await sb
        .from('success_cases')
        .select()
        .order('sort_order', ascending: true)
        .order('posted_on', ascending: false);
    return rows.map<SuccessCase>(SuccessCase.fromMap).toList();
  } catch (_) {
    return const <SuccessCase>[];
  }
});

/// 계획 — 0065 실행 전이면 표가 없다. 화면을 깨지 않게 빈 목록.
final planItemsProvider = FutureProvider<List<PlanItem>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  try {
    // order() 기본은 내림차순이다 — 1·2·3 순서로.
    final rows = await sb
        .from('plan_items')
        .select()
        .order('sort_order', ascending: true);
    return rows.map<PlanItem>(PlanItem.fromMap).toList();
  } catch (_) {
    return const <PlanItem>[];
  }
});

/// 여행 버킷리스트 — 0068 실행 전이면 표가 없다. 화면을 깨지 않게 빈 목록.
final travelPlacesProvider = FutureProvider<List<TravelPlace>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  try {
    final rows = await sb
        .from('travel_places')
        .select()
        .order('created_at', ascending: true);
    return rows.map<TravelPlace>(TravelPlace.fromMap).toList();
  } catch (_) {
    return const <TravelPlace>[];
  }
});

final goalsProvider = FutureProvider<List<Goal>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb.from('goals').select().order('sort_order');
  return rows.map<Goal>(Goal.fromMap).toList();
});

final tasksProvider = FutureProvider<List<TodoTask>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('tasks')
      .select()
      .order('done')
      .order('due_date', ascending: true);
  // 끌어 옮긴 순서가 먼저, 순서가 없는 것(새로 적은 것)은 기한 순으로 맨 아래.
  // 정렬은 여기서 — 0072 전엔 sort_order 칸이 없어 서버 정렬이 깨진다.
  final list = rows.map<TodoTask>(TodoTask.fromMap).toList();
  final ordered = list.where((t) => t.sortOrder != null).toList()
    ..sort((a, b) => a.sortOrder!.compareTo(b.sortOrder!));
  return [...ordered, ...list.where((t) => t.sortOrder == null)];
});

/// 「지난 완료」 — 체크해서 목록에서 사라진 할 일.
/// 최근 것부터. done_at 이 없는 옛 기록(백필 전)도 뒤에 붙는다.
final doneTasksProvider = FutureProvider<List<TodoTask>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('tasks')
      .select()
      .eq('done', true)
      .order('done_at', ascending: false, nullsFirst: false)
      .limit(300);
  return rows.map<TodoTask>(TodoTask.fromMap).toList();
});

/// 대시보드 빠른 메모. 고정한 것이 위로.
final memosProvider = FutureProvider<List<Memo>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('memos')
      .select()
      .order('pinned', ascending: false)
      .order('created_at', ascending: false);
  return rows.map<Memo>(Memo.fromMap).toList();
});

final weeklyReviewsProvider = FutureProvider<List<WeeklyReview>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('weekly_reviews')
      .select()
      .order('week_start', ascending: false);
  return rows.map<WeeklyReview>(WeeklyReview.fromMap).toList();
});

final aiReportsProvider = FutureProvider<List<AiReport>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('ai_reports')
      .select()
      .order('report_date', ascending: false);
  return rows.map<AiReport>(AiReport.fromMap).toList();
});

// ── 자금 흐름: 거래 장부 ─────────────────────────────────────
final flowEntriesProvider = FutureProvider<List<FlowEntry>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  // 같은 날짜가 많다. id 까지 정렬해야 매번 같은 순서로 온다 —
  // 그러지 않으면 체크 한 번에 목록이 뒤섞인다.
  final rows = await sb
      .from('flow_entries')
      .select()
      .order('entry_date', ascending: false)
      .order('id');
  return rows.map<FlowEntry>(FlowEntry.fromMap).toList();
});

// ── 자금 흐름: 들어오는 돈(수입원) ───────────────────────────
final incomeSourcesProvider = FutureProvider<List<IncomeSource>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  final rows = await sb.from('income_sources').select().order('sort_order');
  return rows.map<IncomeSource>(IncomeSource.fromMap).toList();
});

// ── 월별 추적 / 자금 분배 ────────────────────────────────────
final allocationsProvider = FutureProvider<List<Allocation>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('allocations')
      .select()
      .order('pool')
      .order('sort_order');
  return rows.map<Allocation>(Allocation.fromMap).toList();
});

final airbnbMonthlyProvider =
    FutureProvider.family<List<AirbnbMonthly>, String>((ref, unitId) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('airbnb_monthly')
      .select()
      .eq('unit_id', unitId)
      .order('month', ascending: true);
  return rows.map<AirbnbMonthly>(AirbnbMonthly.fromMap).toList();
});

/// 에어비앤비 전체(전 호점) 거래장부 기반 실적 요약.
class AirbnbSummary {
  final double totalNet; // 누적 순이익
  final double totalRevenue; // 누적 매출
  final double avgMonthlyNet; // 월평균 순이익(거래 있는 달 기준)
  final double currentMonthNet; // 이번 달 순이익
  final DateTime? latestMonth; // 거래가 있는 가장 최근 달
  final double latestMonthNet; // 그 달 순이익
  final int monthsCount; // 거래가 있는 달 수
  final int openCount; // 운영중 호점 수

  AirbnbSummary({
    required this.totalNet,
    required this.totalRevenue,
    required this.avgMonthlyNet,
    required this.currentMonthNet,
    required this.latestMonth,
    required this.latestMonthNet,
    required this.monthsCount,
    required this.openCount,
  });
}

final airbnbSummaryProvider = FutureProvider<AirbnbSummary>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final unitsF = ref.watch(airbnbProvider.future);
  final rows = await sb.from('airbnb_monthly').select('month,revenue,net_profit');
  final units = await unitsF;

  final netByMonth = <String, double>{};
  double totalNet = 0, totalRev = 0;
  for (final r in rows) {
    final mk = (r['month'] as String).substring(0, 7); // yyyy-MM
    final net = (r['net_profit'] as num?)?.toDouble() ?? 0;
    totalNet += net;
    totalRev += (r['revenue'] as num?)?.toDouble() ?? 0;
    netByMonth[mk] = (netByMonth[mk] ?? 0) + net;
  }
  final months = netByMonth.keys.toList()..sort();
  final now = DateTime.now();
  final curKey =
      '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
  final latestKey = months.isNotEmpty ? months.last : null;
  return AirbnbSummary(
    totalNet: totalNet,
    totalRevenue: totalRev,
    avgMonthlyNet: months.isEmpty ? 0 : totalNet / months.length,
    currentMonthNet: netByMonth[curKey] ?? 0,
    latestMonth: latestKey == null ? null : DateTime.parse('$latestKey-01'),
    latestMonthNet: latestKey == null ? 0 : netByMonth[latestKey]!,
    monthsCount: months.length,
    openCount: units.where((u) => u.status == 'open').length,
  );
});

/// 에어비앤비 호점의 거래 장부.
final airbnbTransactionsProvider =
    FutureProvider.family<List<AirbnbTransaction>, String>((ref, unitId) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('airbnb_transactions')
      .select()
      .eq('unit_id', unitId)
      .order('txn_date', ascending: false);
  return rows.map<AirbnbTransaction>(AirbnbTransaction.fromMap).toList();
});

/// 월별 현금흐름 추이 (에비+배당+숏폼+월급, 최근 순).
final monthlyCashflowProvider =
    FutureProvider<List<MonthlyCashflow>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  // 의존 조회 + 두 테이블 조회를 동시에 시작 후 대기 → 순차 왕복 제거.
  final rateF = ref.watch(usdKrwProvider.future);
  final dividendsF = ref.watch(dividendProvider.future);
  final snapsF = ref.watch(snapshotsProvider.future);
  // then 을 붙여야 지금 나간다(쿼리는 await 할 때 보내진다).
  final amF = sb.from('airbnb_monthly').select('month,net_profit').then((v) => v)
    ..ignore();
  final entF = sb
      .from('monthly_entries')
      .select()
      .inFilter('category', ['dividend', 'shorts'])
      .then((v) => v)
    ..ignore();

  final rate = await rateF;
  final dividends = await dividendsF;
  final snaps = await snapsF;
  final divById = {for (final d in dividends) d.id: d};

  String key(DateTime d) => DateTime(d.year, d.month).toIso8601String().substring(0, 10);
  final airbnbBy = <String, double>{};
  final divBy = <String, double>{};
  final shortsBy = <String, double>{};
  final salaryBy = <String, double>{};

  final am = await amF;
  for (final r in am) {
    final k = key(DateTime.parse(r['month']));
    airbnbBy[k] = (airbnbBy[k] ?? 0) + ((r['net_profit'] as num?)?.toDouble() ?? 0);
  }
  final ent = await entF;
  for (final r in ent) {
    final k = key(DateTime.parse(r['month']));
    final amt = (r['amount'] as num?)?.toDouble() ?? 0;
    if (r['category'] == 'shorts') {
      shortsBy[k] = (shortsBy[k] ?? 0) + amt;
    } else {
      divBy[k] = (divBy[k] ?? 0) + dividendKrw(r, divById, rate);
    }
  }
  for (final s in snaps) {
    salaryBy[key(s.asOf)] = s.salaryCashflow;
  }

  final keys = <String>{...airbnbBy.keys, ...divBy.keys, ...shortsBy.keys, ...salaryBy.keys}
      .toList()
    ..sort();
  return [
    for (final k in keys)
      MonthlyCashflow(
        month: DateTime.parse(k),
        salary: salaryBy[k] ?? 0,
        airbnb: airbnbBy[k] ?? 0,
        dividend: divBy[k] ?? 0,
        shorts: shortsBy[k] ?? 0,
      ),
  ];
});

/// 카테고리별(shorts/dividend) 월별 실적.
final monthlyEntriesProvider =
    FutureProvider.family<List<MonthlyEntry>, String>((ref, category) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('monthly_entries')
      .select()
      .eq('category', category)
      .order('month', ascending: true);
  return rows.map<MonthlyEntry>(MonthlyEntry.fromMap).toList();
});

// ── 사용자 정의 모듈 ─────────────────────────────────────────
final customModulesProvider = FutureProvider<List<CustomModule>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  final rows = await sb.from('custom_modules').select().order('sort_order');
  return rows.map<CustomModule>(CustomModule.fromMap).toList();
});

final customRecordsProvider =
    FutureProvider.family<List<CustomRecord>, String>((ref, moduleId) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('custom_records')
      .select()
      .eq('module_id', moduleId)
      .order('sort_order')
      .order('created_at');
  return rows.map<CustomRecord>(CustomRecord.fromMap).toList();
});

/// 대시보드 파생 지표.
class DashboardMetrics {
  final FinancialSnapshot? latest;
  final FinancialSnapshot? prev;
  final double freedomTarget; // 월 목표 현금흐름(기준선)
  final int openAirbnb;
  final double airbnbMonthly; // 평균(추정) 오픈 호점 월 순이익 합
  final double shortsProfit;
  final double monthlyDividend; // 평균(추정) 월 배당
  final int landCount;
  // 이번 달 실제
  final double airbnbThisMonth;
  final double dividendThisMonth;
  final double shortsThisMonth;

  DashboardMetrics({
    required this.latest,
    required this.prev,
    required this.freedomTarget,
    required this.openAirbnb,
    required this.airbnbMonthly,
    required this.shortsProfit,
    required this.monthlyDividend,
    required this.landCount,
    required this.airbnbThisMonth,
    required this.dividendThisMonth,
    required this.shortsThisMonth,
  });

  double get cash => latest?.cash ?? 0;

  /// 월급 제외 현금흐름(평균/추정) = 각 사업 엔진 월 실적의 합.
  double get nonSalaryCashflow => airbnbMonthly + shortsProfit + monthlyDividend;

  /// 이번 달 실제 현금흐름.
  double get thisMonthCashflow =>
      airbnbThisMonth + dividendThisMonth + shortsThisMonth;

  /// Freedom Score = 월급 제외 현금흐름(평균) / 월 목표 × 100.
  double get freedomScore =>
      freedomTarget <= 0 ? 0 : (nonSalaryCashflow / freedomTarget) * 100;

  /// 이번 달 기준 Freedom Score.
  double get thisMonthScore =>
      freedomTarget <= 0 ? 0 : (thisMonthCashflow / freedomTarget) * 100;
}

final dashboardMetricsProvider = FutureProvider<DashboardMetrics>((ref) async {
  // 의존 프로바이더 조회를 동시에 시작(병렬) 후 한꺼번에 대기 → 순차 왕복 제거.
  final snapsF = ref.watch(snapshotsProvider.future);
  final profileF = ref.watch(profileProvider.future);
  final airbnbF = ref.watch(airbnbProvider.future);
  final shortsF = ref.watch(shortsProvider.future);
  final dividendsF = ref.watch(dividendProvider.future);
  final landF = ref.watch(landProvider.future);
  final rateF = ref.watch(usdKrwProvider.future);

  // 이번 달 실제 실적 (airbnb_monthly + monthly_entries) 도 동시에 조회.
  final sb = ref.read(supabaseProvider);
  final now = DateTime.now();
  final m0 = DateTime(now.year, now.month).toIso8601String().substring(0, 10);
  // PostgREST 쿼리는 await(then) 해야 나간다 — 만들기만 하면 앞의 조회가
  // 끝난 뒤 하나씩 차례로 나가서 대시보드가 0.3~0.4초 늦었다. 여기서 바로 보낸다.
  // (ignore: 늦게 await 해도 «안 잡힌 오류»로 찍히지 않게 — 오류는 await 에서 그대로 받는다)
  final amF = sb
      .from('airbnb_monthly')
      .select('net_profit')
      .eq('month', m0)
      .then((v) => v)
    ..ignore();
  final entF = sb.from('monthly_entries').select().eq('month', m0).then((v) => v)
    ..ignore();

  final snaps = await snapsF;
  final profile = await profileF;
  final airbnb = await airbnbF;
  final shorts = await shortsF;
  final dividends = await dividendsF;
  final land = await landF;
  final rate = await rateF;

  double airbnbThisMonth = 0, dividendThisMonth = 0, shortsThisMonth = 0;
  try {
    final am = await amF;
    airbnbThisMonth =
        am.fold(0.0, (s, r) => s + ((r['net_profit'] as num?)?.toDouble() ?? 0));
    final ent = await entF;
    for (final r in ent) {
      final cat = r['category'];
      final amt = (r['amount'] as num?)?.toDouble() ?? 0;
      if (cat == 'shorts') {
        shortsThisMonth += amt;
      } else if (cat == 'dividend') {
        dividendThisMonth +=
            dividendKrw(r, {for (final d in dividends) d.id: d}, rate);
      }
    }
  } catch (_) {}

  return DashboardMetrics(
    latest: snaps.isNotEmpty ? snaps.last : null,
    prev: snaps.length >= 2 ? snaps[snaps.length - 2] : null,
    freedomTarget: profile?.freedomTarget ?? 10000000,
    openAirbnb: airbnb.where((a) => a.status == 'open').length,
    airbnbMonthly: airbnb
        .where((a) => a.status == 'open')
        .fold(0.0, (s, a) => s + a.monthlyProfit),
    shortsProfit: shorts.fold(0.0, (s, c) => s + c.netProfit),
    monthlyDividend:
        dividends.fold(0.0, (s, d) => s + d.krw(d.monthlyDividend, rate)),
    landCount: land.length,
    airbnbThisMonth: airbnbThisMonth,
    dividendThisMonth: dividendThisMonth,
    shortsThisMonth: shortsThisMonth,
  );
});

/// 자금 흐름 '들어온 돈' 자동 연동 — 각 사업 엔진 수익.
///
/// 월별 모듈 수익 — {'2026-09-01': {'에비': …, '배당': …, '숏폼': …, '토지': …}}.
///
/// 자금 흐름은 월 탭을 고를 수 있는데, 전에는 모듈 수익을 «달력상 이번 달»
/// 것만 가져왔다. 그래서 10/1 에 열면(10월은 아직 기록 전) 에어비앤비·배당이
/// 통째로 빠졌고, 9월 탭을 눌러도 9월 모듈 수익이 안 붙었다.
/// 모든 달을 한 번에 받아 두고 화면이 고른 달 것을 꺼내 쓴다.
final moduleIncomeByMonthProvider =
    FutureProvider<Map<String, Map<String, double>>>((ref) async {
  final sb = ref.watch(supabaseProvider);

  // 필요한 것만 병렬 조회 (대시보드 지표 체인에 의존하지 않음).
  final rateF = ref.watch(usdKrwProvider.future);
  final dividendsF = ref.watch(dividendProvider.future);
  // then 을 붙여야 지금 나간다(쿼리는 await 할 때 보내진다).
  final amF = sb.from('airbnb_monthly').select('month,net_profit').then((v) => v)
    ..ignore();
  final entF = sb
      .from('monthly_entries')
      .select()
      .inFilter('category', ['shorts', 'dividend', 'land'])
      .then((v) => v)
    ..ignore();

  final rate = await rateF;
  final dividends = await dividendsF;
  final divById = {for (final d in dividends) d.id: d};

  final out = <String, Map<String, double>>{};
  void add(Object? month, String label, double v) {
    if (month == null || v == 0) return;
    final k = '${month.toString().substring(0, 7)}-01';
    final m = out.putIfAbsent(
        k, () => {'에비': 0, '배당': 0, '숏폼': 0, '토지': 0});
    m[label] = (m[label] ?? 0) + v;
  }

  for (final r in await amF) {
    add(r['month'], '에비', (r['net_profit'] as num?)?.toDouble() ?? 0);
  }
  for (final r in await entF) {
    final amt = (r['amount'] as num?)?.toDouble() ?? 0;
    switch (r['category']) {
      case 'shorts':
        add(r['month'], '숏폼', amt);
      case 'dividend':
        add(r['month'], '배당', dividendKrw(r, divById, rate));
      case 'land':
        add(r['month'], '토지', amt);
    }
  }
  return out;
});

/// 이번 달 모듈 수익 — 위 월별 표에서 이번 달만.
final moduleIncomeThisMonthProvider =
    FutureProvider<Map<String, double>>((ref) async {
  final all = await ref.watch(moduleIncomeByMonthProvider.future);
  final now = DateTime.now();
  final m0 = DateTime(now.year, now.month).toIso8601String().substring(0, 10);
  return all[m0] ?? {'에비': 0, '배당': 0, '숏폼': 0, '토지': 0};
});

/// 에비에서 «투자한 돈»으로 따로 보여줄 지출 — 월별. {'2026-10-01': {'에비 부가세': …}}
///
/// 에비 거래 중 메모에 «부가세»가 들어간 줄의 변동비 → 「에비 부가세」.
/// 월세는 넣지 않는다 — 투자한 돈이 아니라 에비 고정비다(순수익에서 빠진다).
///
/// 부가세는 에비 순수익에서 이미 빠져 있다. 자금 흐름에서 «투자한 돈»에
/// 보여주는 만큼 «들어온 돈»의 에비에 다시 더해야 두 번 빠지지 않는다.
// 이름은 자금 흐름에 손으로 넣던 이름(「에비 부가세」)에 맞춘다 — 같은 달에
// 손으로도 넣으면 자동값 하나로 합쳐진다(이름이 다르면 두 번 잡혔다).
const kAirbnbVatLabel = '에비 부가세';
/// 이 달부터 자동으로 잡는다. 그 전 달은 손으로 넣은 기록 그대로.
const kAirbnbAutoFrom = '2026-10-01';
final airbnbOutflowByMonthProvider =
    FutureProvider<Map<String, Map<String, double>>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('airbnb_transactions')
      .select('txn_date,variable_cost,memo')
      .ilike('memo', '%부가세%');
  final out = <String, Map<String, double>>{};
  for (final r in rows) {
    final k = '${(r['txn_date'] as String).substring(0, 7)}-01';
    // 9월까지는 자금 흐름에 손으로 다 넣었다 — 그 달들은 건드리지 않는다.
    if (k.compareTo(kAirbnbAutoFrom) < 0) continue;
    final n = (r['variable_cost'] as num?)?.toDouble() ?? 0;
    if (n <= 0) continue;
    final m = out.putIfAbsent(k, () => {});
    m[kAirbnbVatLabel] = (m[kAirbnbVatLabel] ?? 0) + n;
  }
  return out;
});

/// 자금 흐름 자동 연동 라벨(이 라벨의 수동 입력은 자동값으로 대체).
// 화면 이름은 «에비»로 통일했다(2026-10-12). 예전에 손으로 «에어비앤비»라고
// 넣은 기록도 자동값으로 대체되도록 둘 다 둔다.
const kAutoIncomeLabels = {'에비', '에어비앤비', '배당', '숏폼', '토지'};

/// 월급 제외 현금흐름(이번 달) = 각 사업 엔진 이번 달 수익 합.
final nonSalaryCashflowThisMonthProvider = FutureProvider<double>((ref) async {
  final Map<String, double> m =
      await ref.watch(moduleIncomeThisMonthProvider.future);
  double total = 0;
  for (final v in m.values) {
    total += v;
  }
  return total;
});

// ── 재무 로드맵(Phase) ─────────────────────────────────────────
final planPhasesProvider = FutureProvider<List<PlanPhase>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  final rows = await sb.from('plan_phases').select().order('phase_no', ascending: true);
  return rows.map<PlanPhase>(PlanPhase.fromMap).toList();
});

final planAllocationsProvider = FutureProvider<List<PlanAllocation>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  final rows = await sb
      .from('plan_allocations')
      .select()
      .order('phase_no', ascending: true)
      .order('sort_order', ascending: true);
  return rows.map<PlanAllocation>(PlanAllocation.fromMap).toList();
});

final planConditionsProvider = FutureProvider<List<PlanCondition>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  final rows = await sb
      .from('plan_conditions')
      .select()
      .order('phase_no', ascending: true)
      .order('sort_order', ascending: true);
  return rows.map<PlanCondition>(PlanCondition.fromMap).toList();
});

/// 현재 단계 (is_current). 없으면 첫 단계.
final currentPhaseProvider = FutureProvider<PlanPhase?>((ref) async {
  final phases = await ref.watch(planPhasesProvider.future);
  if (phases.isEmpty) return null;
  return phases.firstWhere((p) => p.isCurrent, orElse: () => phases.first);
});

/// 모든 데이터 새로고침.
void invalidateAll(WidgetRef ref) {
  ref.invalidate(profileProvider);
  ref.invalidate(snapshotsProvider);
  ref.invalidate(cashFlowsProvider);
  ref.invalidate(airbnbProvider);
  ref.invalidate(shortsProvider);
  ref.invalidate(uploadBoardProvider);
  ref.invalidate(uploadCommandsProvider);
  ref.invalidate(landProvider);
  ref.invalidate(auctionProvider);
  ref.invalidate(marketAuctionsProvider);
  ref.invalidate(auctionExemptionsProvider);
  ref.invalidate(auctionMarksProvider);
  ref.invalidate(knowledgeProvider);
  ref.invalidate(campaignsProvider);
  ref.invalidate(campaignSyncProvider);
  ref.invalidate(trialFindsProvider);
  ref.invalidate(trialScanProvider);
  ref.invalidate(blogStatsProvider);
  ref.invalidate(newsItemsProvider);
  ref.invalidate(newsSourcesProvider);
  ref.invalidate(marketIndicatorsProvider);
  ref.invalidate(blogRevenueProvider);
  ref.invalidate(shortsStatsProvider);
  ref.invalidate(dividendProvider);
  ref.invalidate(goalsProvider);
  ref.invalidate(assetsProvider);
  ref.invalidate(saleItemsProvider);
  ref.invalidate(planItemsProvider);
  ref.invalidate(flipCasesProvider);
  ref.invalidate(successCasesProvider);
  ref.invalidate(consultantsProvider);
  ref.invalidate(travelPlacesProvider);
  ref.invalidate(cookProvider);
  ref.invalidate(tasksProvider);
  ref.invalidate(doneTasksProvider);
  ref.invalidate(memosProvider);
  ref.invalidate(weeklyReviewsProvider);
  ref.invalidate(aiReportsProvider);
  ref.invalidate(dashboardMetricsProvider);
  ref.invalidate(customModulesProvider);
  ref.invalidate(ipoProvider);
  ref.invalidate(zonesProvider);
  ref.invalidate(complexesProvider);
  ref.invalidate(latestSurveysProvider);
  ref.invalidate(visitsProvider);
  ref.invalidate(customRecordsProvider);
  ref.invalidate(allocationsProvider);
  ref.invalidate(incomeSourcesProvider);
  ref.invalidate(flowEntriesProvider);
  ref.invalidate(airbnbMonthlyProvider);
  ref.invalidate(airbnbTransactionsProvider);
  ref.invalidate(monthlyEntriesProvider);
  ref.invalidate(moduleIncomeByMonthProvider);
  ref.invalidate(airbnbOutflowByMonthProvider);
  ref.invalidate(moduleIncomeThisMonthProvider);
  ref.invalidate(nonSalaryCashflowThisMonthProvider);
  ref.invalidate(planPhasesProvider);
  ref.invalidate(planAllocationsProvider);
  ref.invalidate(booksProvider);
  ref.invalidate(planConditionsProvider);
  ref.invalidate(currentPhaseProvider);
  invalidateMoney(ref);
}

/// 강의 질문 기록 — qkey 로 바로 찾을 수 있게 Map 으로 준다.
final lectureAnswersProvider =
    FutureProvider<Map<String, LectureAnswer>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb.from('lecture_answers').select();
  final list = rows.map<LectureAnswer>(LectureAnswer.fromMap);
  return {for (final a in list) a.qkey: a};
});


/// 공모주 청약 기록 — 상장일 최신순.
final ipoProvider = FutureProvider<List<IpoSubscription>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('ipo_subscriptions')
      .select()
      .order('listing_date', ascending: false);
  return rows.map<IpoSubscription>(IpoSubscription.fromMap).toList();
});

// ── 부동산 작업대 ────────────────────────────────────────────

/// 구역 — 동의율 높은 순(조합설립 임박한 곳부터).
final zonesProvider = FutureProvider<List<Zone>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows =
      await sb.from('zones').select().order('consent_rate', ascending: false);
  return rows.map<Zone>(Zone.fromMap).toList();
});

/// 정비 뉴스·공시 다이제스트 — 트리거가 모으고, 직접 추가도 한다. 최신순.
final newsDigestProvider = FutureProvider<List<NewsItem>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows =
      await sb.from('news_digest').select().order('sent_at', ascending: false);
  return rows.map<NewsItem>(NewsItem.fromMap).toList();
});

final calcRecordsProvider = FutureProvider<List<CalcRecord>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows =
      await sb.from('calc_records').select().order('created_at', ascending: false);
  return rows.map<CalcRecord>(CalcRecord.fromMap).toList();
});

final taxEventsProvider = FutureProvider<List<TaxEvent>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb.from('tax_events').select().order('event_date');
  return rows.map<TaxEvent>(TaxEvent.fromMap).toList();
});

/// 단지.
final complexesProvider = FutureProvider<List<Complex>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb.from('complexes').select().order('name');
  return rows.map<Complex>(Complex.fromMap).toList();
});

/// 단지별 «최신» 시세조사. 추이는 남기지만 화면은 최신 것만 본다.
final latestSurveysProvider =
    FutureProvider<Map<String, PriceSurvey>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows = await sb
      .from('price_surveys')
      .select()
      .order('surveyed_on', ascending: false);
  final out = <String, PriceSurvey>{};
  for (final r in rows) {
    final s = PriceSurvey.fromMap(r);
    out.putIfAbsent(s.complexId, () => s); // 내림차순이라 첫 개가 최신
  }
  return out;
});

/// 단지별 임장 목록 (최신순).
final visitsProvider = FutureProvider<Map<String, List<Visit>>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final rows =
      await sb.from('visits').select().order('visited_at', ascending: false);
  final out = <String, List<Visit>>{};
  for (final r in rows) {
    final v = Visit.fromMap(r);
    out.putIfAbsent(v.complexId, () => []).add(v);
  }
  return out;
});

/// 책 트리. 테이블(0042) 미생성이면 빈 목록.
final booksProvider = FutureProvider<List<Book>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return [];
  try {
    final rows = await sb
        .from('books')
        .select()
        .order('branch')
        .order('sort_order');
    return rows.map<Book>(Book.fromMap).toList();
  } catch (_) {
    return const <Book>[];
  }
});

// ══════════════════════════════════════════════════════════════
// 돈 관리 (0047 월급 → 0107 주머니 셋)
//
// 다른 모듈처럼 통째로 삼키면 「테이블이 없다」와 「데이터가 없다」가
// 화면에서 똑같아 보인다. 그러면 항목을 넣어보고 저장이 실패해야만
// 원인을 안다. 그래서 «테이블 없음(42P01)» 만 그대로 던지고
// (화면이 마이그레이션 안내를 띄운다) 나머지는 조용히 넘긴다.
// ══════════════════════════════════════════════════════════════

/// 테이블(또는 칸) 자체가 없나. 이때만 사용자에게 알릴 값어치가 있다.
bool _missingTable(Object e) =>
    e is PostgrestException &&
    (e.code == '42P01' || e.code == 'PGRST205' ||
        e.message.contains('does not exist'));

/// 0107 을 돌렸나 — 부부공동·사업 주머니와 «어디로·%·빚 기한» 칸이 있나.
/// 돌리기 전에도 내 월급은 그대로 돌아야 해서, 새 칸을 보내도 되는지 여기서 가른다.
final moneyPoolsReadyProvider = FutureProvider<bool>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return true;
  try {
    await sb.from('budget_items').select('pool').limit(1);
    return true;
  } catch (e) {
    return !_missingTable(e); // 인터넷 문제면 «안 돌렸다»고 말하지 않는다
  }
});

/// 주머니마다 달마다 들어온 돈 — 최신 달이 먼저.
final salaryMonthsProvider = FutureProvider<List<SalaryMonth>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return const [];
  try {
    final rows =
        await sb.from('salary_months').select().order('month', ascending: false);
    return rows.map<SalaryMonth>(SalaryMonth.fromMap).toList();
  } catch (e) {
    if (_missingTable(e)) rethrow;
    return const <SalaryMonth>[];
  }
});

/// 나누기 항목 — 화면 순서대로. 같은 sort_order 끼리 순서가 흔들리지 않도록
/// 이름까지 내려가 못박는다. 정렬은 여기서 한다 — 서버 order() 는 적지 않으면
/// 내림차순이라 시트와 거꾸로 나왔다.
final budgetItemsProvider = FutureProvider<List<BudgetItem>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return const [];
  try {
    final rows = await sb.from('budget_items').select();
    return rows.map<BudgetItem>(BudgetItem.fromMap).toList()
      ..sort((a, b) => a.sortOrder != b.sortOrder
          ? a.sortOrder.compareTo(b.sortOrder)
          : a.name.compareTo(b.name));
  } catch (e) {
    if (_missingTable(e)) rethrow;
    return const <BudgetItem>[];
  }
});

/// 월별 «확인»(보낸 돈) 전부. 화면에서 (itemId, month) 로 찾아 쓴다.
final budgetSpendsProvider = FutureProvider<List<BudgetSpend>>((ref) async {
  final sb = ref.watch(supabaseProvider);
  if (sb.auth.currentUser == null) return const [];
  try {
    final rows = await sb.from('budget_spends').select();
    return rows.map<BudgetSpend>(BudgetSpend.fromMap).toList();
  } catch (e) {
    if (_missingTable(e)) rethrow;
    return const <BudgetSpend>[];
  }
});

/// 돈 관리 잠금 설정. `null` = 잠금 없음(테이블이 없거나 PIN 미설정).
final moneyLockProvider =
    FutureProvider<({String hash, String salt})?>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return null;
  try {
    final row = await sb
        .from('salary_lock')
        .select()
        .eq('user_id', uid)
        .maybeSingle();
    final h = row?['pin_hash'] as String?;
    final s = row?['salt'] as String?;
    if (h == null || s == null || h.isEmpty) return null;
    return (hash: h, salt: s);
  } catch (_) {
    return null;
  }
});

/// 켜고 끄는 값 하나. Riverpod 3 에서 StateProvider 가 legacy 로 빠져
/// 대신 쓴다.
class BoolFlag extends Notifier<bool> {
  BoolFlag(this._init);
  final bool _init;

  @override
  bool build() => _init;

  void set(bool v) => state = v;
  void toggle() => state = !state;
}

/// 이번 «세션»에 잠금을 풀었는지. 새로고침하면 false 로 돌아간다 —
/// 저장해두면 잠금이 아무 의미가 없다.
final moneyUnlockedProvider =
    NotifierProvider<BoolFlag, bool>(() => BoolFlag(false));

/// 돈 관리 금액을 가릴지. 기본은 «보임» — 어디에 얼마 갔나 보려고 여는 화면이고,
/// 옮겨 온 자산 카드·거래 내역도 늘 보이던 것이다. 눈 아이콘 하나로 전부 가린다.
final moneyMaskedProvider =
    NotifierProvider<BoolFlag, bool>(() => BoolFlag(false));

/// 넓은 화면 사이드바를 접었나. 기본은 «접힘»(아이콘만) — 본문을 넓게 쓴다.
/// 화면을 옮겨 다녀도 유지되고, 새로고침하면 다시 접힌다.
final sideNavCollapsedProvider =
    NotifierProvider<BoolFlag, bool>(() => BoolFlag(true));

void invalidateMoney(WidgetRef ref) {
  ref.invalidate(moneyPoolsReadyProvider);
  ref.invalidate(salaryMonthsProvider);
  ref.invalidate(budgetItemsProvider);
  ref.invalidate(budgetSpendsProvider);
}
