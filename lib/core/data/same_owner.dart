// 다물권 의심 — 같은 정비구역에 같은 소유자(실명) 경매가 또 있나.
//
// 왜 (2026-12-22 사용자: «신통에서 조합설립인가 이후 다물권자 아닌거 찾아야하는데 못찾잖아 필터좀 수정좀해줘봐봐»)
//   투기과열지구(서울 전역)에서 조합설립인가(신탁 방식은 사업시행자 지정) 뒤에는 다물권자 집을 사도
//   조합원 지위가 안 넘어온다(도정법 39조①3호). 경매 DB(auction_market.raw.owner)에 지난 사건까지 실명이
//   있어서, 같은 구역 안 같은 이름을 묶는다. 이미 팔린 집도 시행자 지정이나 조합설립 때 같이 갖고 있었으면 다물권이다.
//   독산1구역 사형택(골드클래스 202호 26.12.15 낙찰), 독산3구역 고완석 3채를 이걸로 찾았다.
// 못 잡는 것: 예정 물건(소유자가 «박OO»로 가려짐), 경매에 안 나온 집, 이름이 같은 다른 사람. 확정은 등기.

import '../../models/models.dart';

/// 이름이 가려지지 않은 소유자인지(«박OO», «○○○», «김**»는 못 맞춘다).
bool isNamedOwner(String? s) {
  final t = s?.trim() ?? '';
  return t.length >= 2 && !RegExp(r'[O○*]').hasMatch(t);
}

/// 필지 구역 이름·종류(서울시 지도 + 행크 지도) → 정비사업 구역의 비교용 이름 모음.
/// 도시재생·역세권처럼 정비사업이 아닌 것은 뺀다.
Set<String> projectZones(List<String> names, List<String> kinds) => {
      for (var i = 0; i < names.length && i < kinds.length; i++)
        if (MarketAuction.zoneKey(kinds[i]) != null) MarketAuction.zoneNorm(names[i]),
    }..remove('');

typedef OwnerCase = ({int id, String? caseNo, String? building, bool gone, String owner, Set<String> zones});

/// 진행 중 물건 id → 같은 구역 같은 소유자의 다른 물건(«2026-3739 골드클래스 지난 사건»).
Map<int, List<String>> sameOwnerCases(Iterable<OwnerCase> cases) {
  final byOwner = <String, List<OwnerCase>>{};
  for (final c in cases) {
    if (c.zones.isEmpty) continue;
    byOwner.putIfAbsent(c.owner.trim(), () => []).add(c);
  }
  final out = <int, List<String>>{};
  for (final g in byOwner.values) {
    if (g.length < 2) continue;
    for (final a in g) {
      if (a.gone) continue;
      final others = [
        for (final b in g)
          if (b.id != a.id && b.zones.any(a.zones.contains))
            [b.caseNo ?? '', b.building ?? '', if (b.gone) '지난 사건'].where((s) => s.isNotEmpty).join(' '),
      ];
      if (others.isNotEmpty) out[a.id] = others;
    }
  }
  return out;
}

/// 카드 배지 글 — 셋까지 적고 나머지는 수만.
String sameOwnerLabel(List<String> others) {
  final shown = others.take(3).join(', ');
  return '다물권 의심: 같은 구역 같은 소유자 $shown${others.length > 3 ? ' 외 ${others.length - 3}건' : ''}';
}
