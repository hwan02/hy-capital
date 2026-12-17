// 경매 찾기·공주가 1억 이하의 표시 → 경공매 달력 칸.
//
// 왜 (2026-12-17 사용자: «경매찾기에서 찾은거 자동으로 경매 달력에 연동이 되고있어? 안되면 되게 만들어»,
//     «공주가1억이하에 나오는 매물도 입찰예정이런거 하면 연동되게해줘»)
//   찾기 표시는 auction_marks(행크 id), 달력은 sale_items(사건번호·주소·매각기일)라 따로 놀았다.
//   불광동 2026타경50314 는 찾기에서 «관심»인데 1/26 회차가 달력에 없었다.
// 표시를 누르면 그 회차 달력 칸의 태그를 같이 바꾸고, 칸이 없으면 만든다(AuctionMarks._save).
// 유찰·변경으로 매각기일이 바뀐 다음 회차는 scripts/sync_auction_market.py «calendar» 단계가 매일 넣는다
// — 칸을 고르는 기준은 거기 _same_auction 과 같아야 한다.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/models.dart';

/// 공매 줄의 id = 행크 공매 id + 100억(scripts/sync_auction_market.py ONBID_ID).
const kOnbidId = 10000000000;

bool _isOnbid(MarketAuction a) => a.id >= kOnbidId;

/// 행크 사건번호 → 달력 사건번호. 경매 «2025-11248(2)» → «2025타경11248(2)», 공매는 그대로.
String saleCaseNoOf(MarketAuction a) {
  final c = (a.caseNo ?? '').trim();
  return _isOnbid(a) ? c : c.replaceFirstMapped(RegExp(r'^(\d{4})-'), (m) => '${m[1]}타경');
}

/// 달력 주소 — 뒤에 붙은 도로명 «(서울 양천구 오목로15길 26)»을 뗀다(달력 칸 주소는 지번만).
String? saleAddressOf(MarketAuction a) =>
    a.address?.replaceFirst(RegExp(r'\s*\(서울[^()]*\)\s*$'), '').trim();

/// 달력 «구역» 칸 — 지도 정비구역 이름, 없으면 동.
String saleZoneOf(MarketAuction a) {
  for (final z in a.zoneNames) {
    final t = z.replaceAll('(행크)', '').trim();
    if (t.isNotEmpty) return t;
  }
  return a.dong ?? a.gu ?? '';
}

/// 달력 칸 링크 — 경매는 행크 물건 주소(id 가 들어 있어 칸을 찾는 열쇠도 된다). 공매는 비운다(사건번호 검색).
String? _linkUrl(MarketAuction a) => _isOnbid(a) || a.hankUrl.isEmpty ? null : a.hankUrl;

final _hankId = RegExp(r'/search/auction/(\d+)');
final _itemNo = RegExp(r'\(\d+\)$');

/// 달력 칸이 이 물건인가(회차 상관없이).
/// 행크 링크에 id 가 있으면 그것으로 가른다. 없으면 사건번호(물건번호 뗀 것)와 구가 같아야 한다 —
/// 사건번호는 법원마다 따로 매긴다. 물건번호가 붙은 사건(…(2))은 번호까지 같거나, 번호 없는 칸이면
/// 지번이 주소에 들어 있어야 한다(0067 엑셀 칸은 물건번호 없이 주소로만 갈랐다 — 0079 와 같은 기준).
bool isSameAuction(SaleItem it, MarketAuction a) {
  final id = _hankId.firstMatch(it.url ?? '')?.group(1);
  if (id != null) return int.parse(id) == a.id;
  final mine = saleCaseNoOf(a);
  if (it.caseNo.replaceFirst(_itemNo, '') != mine.replaceFirst(_itemNo, '')) return false;
  final parts = (it.address ?? '').split(RegExp(r'\s+'));
  if (a.gu != null && parts.length > 1 && parts[1] != a.gu) return false;
  if (!_itemNo.hasMatch(mine)) return true;
  if (_itemNo.hasMatch(it.caseNo)) return it.caseNo == mine;
  final p = (saleAddressOf(a) ?? '').split(RegExp(r'\s+'));
  return p.length < 4 || (it.address ?? '').contains('${p[2]} ${p[3]}');
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 이 물건의 «이번 회차»(매각기일이 같은) 달력 칸. 사건번호가 꼭 같은 칸이 먼저다.
SaleItem? calendarRowOf(Iterable<SaleItem> items, MarketAuction a) {
  final d = a.bidDate;
  if (d == null) return null;
  final hits = items.where((it) => _sameDay(it.saleDate, d) && isSameAuction(it, a)).toList();
  final mine = saleCaseNoOf(a);
  return hits.where((it) => it.caseNo == mine).firstOrNull ?? hits.firstOrNull;
}

/// 같은 물건의 앞 회차 중 가장 최근 칸.
SaleItem? previousRowOf(Iterable<SaleItem> items, MarketAuction a) {
  final d = a.bidDate;
  if (d == null) return null;
  SaleItem? best;
  for (final it in items) {
    if (!it.saleDate.isBefore(d) || _sameDay(it.saleDate, d) || !isSameAuction(it, a)) continue;
    if (best == null || it.saleDate.isAfter(best.saleDate)) best = it;
  }
  return best;
}

/// 이번 회차 새 칸. 앞 회차 칸이 있으면 구역·사건번호·주소·종류·링크를 그대로 잇는다(0075 와 같다).
/// 금액·유찰은 행크의 이번 회차 값.
Map<String, dynamic> newCalendarRow(MarketAuction a,
        {required String tag, String? memo, SaleItem? prev}) =>
    {
      'zone': prev?.zone ?? saleZoneOf(a),
      'case_no': prev?.caseNo ?? saleCaseNoOf(a),
      'source': _isOnbid(a) ? '공매' : '경매',
      'kind': prev?.kind ?? a.category,
      'appraisal': a.appraisal ?? 0,
      'min_price': a.minPrice ?? 0,
      'fails': a.failCount,
      'sale_date': a.bidDate!.toIso8601String().substring(0, 10),
      'address': prev?.address ?? saleAddressOf(a),
      'tag': tag,
      'memo': memo,
      'url': prev?.url ?? _linkUrl(a),
    };

/// 찾기에서 표시를 바꾼 뒤 이번 회차 달력 칸을 맞춘다. before = 바꾸기 전 표시. 바꿨으면 true.
///   관심·입찰예정·패스 → 칸 태그를 같은 걸로. 칸이 없으면 만든다(패스는 새로 만들지 않는다).
///   표시를 지움 → 칸 태그가 지운 표시와 같을 때만 태그를 지운다. 여기서 만든 빈 칸(행크 링크 그대로,
///   메모·오답노트 없음)은 칸째 지운다 — 잘못 누르고 바로 다시 눌렀을 때 달력에 빈 칸이 남지 않게.
Future<bool> linkMarkToCalendar(
  SupabaseClient sb,
  List<SaleItem> items,
  MarketAuction a, {
  required String? status,
  String? before,
  String? memo,
}) async {
  final row = calendarRowOf(items, a);
  if (status == null) {
    if (row == null || row.tag == null || row.tag != before) return false;
    final made = row.url != null && row.url == _linkUrl(a) && (row.memo ?? '').isEmpty && !row.hasNote;
    made
        ? await sb.from('sale_items').delete().eq('id', row.id)
        : await sb.from('sale_items').update({'tag': null}).eq('id', row.id);
    return true;
  }
  if (row != null) {
    if (row.tag == status) return false;
    await sb.from('sale_items').update({'tag': status}).eq('id', row.id);
    return true;
  }
  if (status == '패스' || a.bidDate == null) return false;
  await sb.from('sale_items').upsert(
    {
      ...newCalendarRow(a, tag: status, memo: memo, prev: previousRowOf(items, a)),
      'user_id': sb.auth.currentUser!.id,
    },
    onConflict: 'user_id,case_no,address,sale_date',
    ignoreDuplicates: true,
  );
  return true;
}

/// 조합설립인가 뒤 구역을 한 줄로. 지도에서 이 필지가 든 사업 중 인가 뒤 단계인 것
/// (모아타운 안 가로주택 A1·A2… 포함), 없으면 가까운 앱 구역. 예) «가로 봉천동 41-695(A4) 조합설립인가»
String unionDoneLabel(MarketAuction a) {
  for (var i = 0; i < a.zoneStages.length; i++) {
    if (!MarketAuction.stageTextUnionDone(a.zoneStages[i])) continue;
    final k = i < a.zoneKinds.length ? MarketAuction.zoneKey(a.zoneKinds[i]) : null;
    final name = i < a.zoneNames.length ? a.zoneNames[i].replaceAll('(행크)', '').trim() : '';
    return [?k, if (name.isNotEmpty) name, a.zoneStages[i]].join(' ');
  }
  return '조합설립인가 이후';
}
