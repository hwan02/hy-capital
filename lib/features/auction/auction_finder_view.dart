// 경매 찾기 — 서울 진행 경매 «전체»(auction_market_v)에서 조건으로 고른다.
//
// 왜: 물건을 고를 때마다 행크옥션 목록과 정비구역 지도를 손으로 대조했다.
//     scripts/sync_auction_market.py 가 목록·공주가·임차인·등기·정비구역을 DB에 넣어 두고,
//     여기서는 그걸 받아 화면에서 바로 거른다(필터를 바꿔도 다시 받지 않는다).
//
// 판단 순서대로 칸을 놓는다: 어디(구·구역) → 얼마(최저가·공주가) → 떠안나(인수 보증금·권리) → 방·건물.
// 인수 보증금은 «최악»(대항력 임차인 보증금 전부)이다. 배당으로 줄 수 있다 — 상세 시트에서 분석 문구를 본다.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/data/member_exempt.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import 'rights/rights_analysis_view.dart' show openGongmaeAnalysis;

const _teal = Color(0xFF14B8A6);

/// 부동산공주가격알리미 공동주택가격 조회. 주소로 바로 여는 링크는 없다(단지·동·호를 고르고
/// 마지막에 보안문자) — 페이지를 열고 «지번» 탭에 시·구·동, 번지를 넣는다.
const kOfficialPriceUrl = 'https://www.realtyprice.kr/notice/town/nfSiteLink.htm';

/// 단독·다가구는 호가 없다 — 알리미 개별단독주택가격 검색(지번 탭에 시·구·동, 번지).
const _kHousePriceUrl = 'https://www.realtyprice.kr/notice/hpindividual/search.htm';

/// 공주가 버튼 주소 — 해당 호 코드가 있으면 그 호 화면, 없으면 알리미 검색 화면.
String _gongsiUrl(MarketAuction a) => a.gongsiPath != null
    ? Uri.base.resolve(a.gongsiPath!).toString()
    : const {'주택', '다가구'}.contains(a.category)
        ? _kHousePriceUrl
        : kOfficialPriceUrl;

Future<void> _open(String? url) async {
  final uri = url == null ? null : Uri.tryParse(url);
  if (uri == null) return;
  await launchUrl(uri, webOnlyWindowName: '_blank');
}

enum _Sort { bid, price, toOfficial, gap }

Color _markColor(String s) => switch (s) {
      '입찰예정' => AppColors.rose,
      '관심' => AppColors.gold,
      _ => AppColors.textSecondary,
    };

/// 거르기 칩. 안 고른 칩은 테두리만 있는 흐린 글씨, 고른 칩은 색을 채우고 ✓ 를 붙인다.
/// (기본 ChoiceChip 은 안 고른 칩도 흰 굵은 글씨라 이미 고른 것처럼 보였다 — 2026-12-07 사용자)
class _Opt extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Color color;
  final bool small;
  const _Opt(this.label, this.on, this.onTap, {this.color = _teal, this.small = false});

  @override
  Widget build(BuildContext context) {
    // 고른 칩 = 색을 꽉 채운다(밝은 색엔 검은 글씨, 진한 색엔 흰 글씨).
    // 안 고른 칩 = 카드보다 살짝 밝은 바탕 + 회색 글씨. (반투명 칠은 칙칙하다고 했다 — 2026-12-07)
    final ink = color.computeLuminance() > 0.3 ? AppColors.bg : Colors.white;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.symmetric(horizontal: small ? 10 : 12, vertical: small ? 4 : 6),
          decoration: BoxDecoration(
            color: on ? color : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? color : AppColors.border),
            boxShadow: on ? [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 8)] : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (on) ...[
              Icon(Icons.check_rounded, size: small ? 12 : 14, color: ink),
              const Gap(3),
            ],
            Text(label,
                style: TextStyle(
                  fontSize: small ? AppFont.caption : AppFont.label,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on ? ink : AppColors.textSecondary,
                )),
          ]),
        ),
      ),
    );
  }
}

/// 입찰예정·관심·패스 칩 — 같은 걸 다시 누르면 표시를 지운다.
class _MarkChips extends ConsumerWidget {
  final int id;
  const _MarkChips(this.id);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cur = ref.watch(auctionMarksProvider).value?[id]?.status;
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final s in AuctionMarks.statuses)
        _Opt(s, cur == s, () => ref.read(auctionMarksProvider.notifier).setStatus(id, cur == s ? null : s),
            color: _markColor(s), small: true),
    ]);
  }
}

class AuctionFinderView extends ConsumerStatefulWidget {
  const AuctionFinderView({super.key});

  @override
  ConsumerState<AuctionFinderView> createState() => _AuctionFinderViewState();
}

class _AuctionFinderViewState extends ConsumerState<AuctionFinderView> {
  String _cat = '다세대/빌라';
  String? _gu;
  final _zones = <String>{}; // 모아·신통·재개발·재건축·가로·구역 안
  int _radius = -1; // 앱 구역 대표 번지까지 거리(m) — 경계가 아니라 «근처». -1 = 안 씀(지도 경계만, 기본)
  final _stages = <String>{}; // 세부 단계 '모아타운|4' — 반경 안 가장 가까운 앱 구역의 단계
  bool _noUnion = false; // 조합설립인가 이후(승계 제한) 빼기
  bool _keepExempt = true; // 그래도 국가·지자체·금융기관 경매(승계 예외, member_exempt.dart)는 남기기
  Map<int, Exemption> _exempt = const {};
  int _rooms = 0; // 0 = 전체, 2 = 2룸 이상, 3 = 3룸 이상
  num? _maxMin; // 최저가 상한
  num? _maxOfficial; // 공주가 상한
  bool _noAssume = false; // 인수 보증금 0 만
  bool _noRedFlag = false; // 지분·대지권·위반·선순위 빼기
  bool _gap1 = false; // 같은 건물 시세가 감정가보다 1억 이상 높은 것만
  _Sort _sort = _Sort.bid;
  String _mark = '패스 빼고'; // 패스 빼고 · 입찰예정 · 관심 · 패스 · 전체
  int _show = 50;

  static const _cats = ['다세대/빌라', '아파트', '오피스텔', '전체'];
  static const _zoneKeys = ['모아', '신통', '재개발', '재건축', '가로'];

  /// 지금 보는 세부 단계 칸 종류 — 구역에서 모아·신통을 골랐으면 그것만, 아니면 둘 다.
  Set<String> get _stageKinds => {
        if (_zones.contains('모아')) '모아타운',
        if (_zones.contains('신통')) '신통기획',
      };

  /// 세부 단계를 잴 앱 구역 번호. 반경을 고르면 그 안 가장 가까운 앱 구역.
  /// 반경 안 씀(지도 경계만)이면 경계 안 물건만, 단계는 300m 안 같은 종류 앱 구역 — 카드 구역 표시(_zoneTags)와 같은 규칙.
  int _stageIdx(MarketAuction a) {
    if (_radius >= 0) return a.nearestApp(_radius, _stageKinds);
    final kinds = {
      if (a.mapMoa && _stageKinds.contains('모아타운')) '모아타운',
      if (a.mapSintong && _stageKinds.contains('신통기획')) '신통기획',
    };
    return kinds.isEmpty ? -1 : a.nearestApp(300, kinds);
  }

  bool _stageOk(MarketAuction a) {
    if (_noUnion && a.unionDone(_radius, _zones) && !(_keepExempt && _exempt.containsKey(a.id))) return false;
    if (_stages.isEmpty) return true;
    final i = _stageIdx(a);
    return i >= 0 && _stages.contains('${a.appZoneKinds[i]}|${a.appZoneStages[i]}');
  }

  bool _zoneOk(MarketAuction a) {
    if (_zones.isEmpty) return true;
    return _zones.any((z) => switch (z) {
          '모아' => a.mapMoa || a.nearApp(_radius, '모아타운'),
          '신통' => a.mapSintong || a.nearApp(_radius, '신통기획'),
          '재개발' => a.isRedev,
          '재건축' => a.isRebuild,
          '가로' => a.isGaro,
          _ => false,
        });
  }

  List<MarketAuction> _filter(List<MarketAuction> all, Map<int, AuctionMark> marks, {bool skipStage = false}) {
    final today = DateTime.now();
    final d0 = DateTime(today.year, today.month, today.day);
    // 입찰예정·관심·패스로 볼 때는 내가 단 표시만 본다(다른 조건은 안 건다).
    if (AuctionMarks.statuses.contains(_mark)) {
      return all.where((a) => marks[a.id]?.status == _mark).toList();
    }
    final out = all.where((a) {
      if (a.bidDate != null && a.bidDate!.isBefore(d0)) return false;
      if (_mark == '패스 빼고' && marks[a.id]?.status == '패스') return false;
      if (_cat != '전체' && a.category != _cat) return false;
      if (_gu != null && a.gu != _gu) return false;
      if (!_zoneOk(a)) return false;
      if (!skipStage && !_stageOk(a)) return false;
      if (_rooms > 0 && (a.roomsAny ?? 0) < _rooms) return false;
      if (_maxMin != null && (a.minPrice ?? double.infinity) > _maxMin!) return false;
      // 해당 호 공주가로만 거른다. 해당 호를 모르는 물건은 공주가 상한을 고르면 빠진다.
      if (_maxOfficial != null && (a.officialForCap ?? double.infinity) > _maxOfficial!) return false;
      if (_noAssume && a.assumeEst != 0) return false;
      if (_noRedFlag && a.hasRedFlag) return false;
      if (_gap1 && (a.marketGap ?? 0) < 1e8) return false;
      return true;
    }).toList();
    switch (_sort) {
      case _Sort.bid:
        break; // 받을 때 입찰일 순
      case _Sort.price:
        out.sort((a, b) => (a.minPrice ?? 0).compareTo(b.minPrice ?? 0));
      case _Sort.toOfficial:
        out.sort((a, b) => (a.minToOfficial ?? 99).compareTo(b.minToOfficial ?? 99));
      case _Sort.gap: // 시세 − 감정가 큰 순, 시세 모르는 건 뒤로
        out.sort((a, b) => (b.marketGap ?? -1e12).compareTo(a.marketGap ?? -1e12));
    }
    return out;
  }

  Widget _chip(String label, bool on, VoidCallback tap, {Color color = _teal, bool small = false}) =>
      _Opt(label, on, () => setState(() {
            tap();
            _show = 50;
          }), color: color, small: small);

  Widget _row(String title, List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 64,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(title,
                  style: const TextStyle(fontSize: AppFont.label, color: AppColors.textSecondary)),
            ),
          ),
          Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: chips)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(marketAuctionsProvider);
    return async.when(
      loading: AsyncStatus.loading,
      error: AsyncStatus.error,
      data: (all) {
        if (all.isEmpty) {
          return const EmptyState(
            icon: Icons.search_rounded,
            message: '경매 DB가 비어 있어요.\nscripts/sync_auction_market.py 로 채워 주세요.',
          );
        }
        _exempt = ref.watch(auctionExemptionsProvider).value ?? const {};
        final gus = {for (final a in all) if (a.gu != null) a.gu!}.toList()..sort();
        final marks = ref.watch(auctionMarksProvider).value ?? const <int, AuctionMark>{};
        final liveIds = {for (final a in all) a.id};
        int cnt(String s) => marks.entries.where((e) => e.value.status == s && liveIds.contains(e.key)).length;
        final byMark = AuctionMarks.statuses.contains(_mark);
        final list = _filter(all, marks);
        final withRights = all.where((a) => a.hasRights).length;
        // 세부 단계 칩: 반경 안 가장 가까운 앱 구역의 (종류, 단계)별 물건 수. (키, 글, 수, 조합설립 이후?)
        final stageCnt = <String, int>{};
        final stageInfo = <String, (String, bool, int)>{};
        // 단계 칩 숫자는 다른 조건(종류·구·가격…)을 건 뒤의 수다.
        for (final a in byMark ? const <MarketAuction>[] : _filter(all, marks, skipStage: true)) {
          final i = _stageIdx(a);
          if (i < 0) continue;
          final k = '${a.appZoneKinds[i]}|${a.appZoneStages[i]}';
          stageCnt[k] = (stageCnt[k] ?? 0) + 1;
          stageInfo[k] ??= (
            '${a.appZoneKinds[i] == '모아타운' ? '모아' : '신통'}·${a.appStageLabel(i)}',
            a.appUnionDone(i),
            a.appZoneKinds[i] == '모아타운' ? a.appZoneStages[i] : 100 + a.appZoneStages[i],
          );
        }
        // 고른 칩은 숫자가 0이 돼도 남긴다(안 보이면 풀 수가 없다).
        for (final k in _stages) {
          if (stageInfo.containsKey(k)) continue;
          final kind = k.split('|').first;
          final st = int.tryParse(k.split('|').last) ?? 0;
          final sin = kind == '신통기획';
          stageCnt[k] = 0;
          stageInfo[k] = (
            '${sin ? '신통' : '모아'}·${(sin ? Zone.sinStageLabels[st] : Zone.stageLabels[st]) ?? '미정'}',
            st >= (sin ? 8 : 9),
            sin ? 100 + st : st,
          );
        }
        final stageKeys = [
          for (final k in stageCnt.keys) (k, stageInfo[k]!.$1, stageCnt[k]!, stageInfo[k]!.$2),
        ]..sort((x, y) => stageInfo[x.$1]!.$3.compareTo(stageInfo[y.$1]!.$3));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GlassCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _row('종류', [
                for (final c in _cats) _chip(c == '다세대/빌라' ? '빌라' : c, _cat == c, () => _cat = c),
              ]),
              _row('구', [
                DropdownButton<String?>(
                  value: _gu,
                  isDense: true,
                  hint: const Text('서울 전체', style: TextStyle(fontSize: AppFont.label)),
                  style: const TextStyle(fontSize: AppFont.label, color: AppColors.textPrimary),
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('서울 전체')),
                    for (final g in gus) DropdownMenuItem(value: g, child: Text(g)),
                  ],
                  onChanged: (v) => setState(() {
                    _gu = v;
                    _show = 50;
                  }),
                ),
              ]),
              _row('구역', [
                for (final z in _zoneKeys)
                  _chip(z, _zones.contains(z), () => _zones.contains(z) ? _zones.remove(z) : _zones.add(z),
                      color: AppColors.violet),
              ]),
              _row('반경', [
                // -1 = 반경 안 씀: 서울시 지도 경계 안에 든 물건만 구역으로 본다.
                _chip('안 씀', _radius < 0, () => _radius = -1, color: AppColors.violet),
                for (final r in [300, 500, 1000])
                  _chip(r == 1000 ? '1km' : '${r}m', _radius == r, () => _radius = r, color: AppColors.violet),
              ]),
              _row('단계', [
                _chip('조합설립인가 이후 빼기', _noUnion, () => _noUnion = !_noUnion, color: AppColors.rose),
                if (_noUnion)
                  _chip('국가 지자체 금융기관 경매는 남기기', _keepExempt, () => _keepExempt = !_keepExempt,
                      color: AppColors.primary),
              ]),
              if (stageKeys.isNotEmpty)
                _row('', [
                  for (final k in stageKeys)
                    _chip('${k.$2} ${k.$3}', _stages.contains(k.$1),
                        () => _stages.contains(k.$1) ? _stages.remove(k.$1) : _stages.add(k.$1),
                        color: k.$4 ? AppColors.rose : AppColors.violet, small: true),
                ]),
              _row('방', [
                _chip('전체', _rooms == 0, () => _rooms = 0),
                _chip('2룸+', _rooms == 2, () => _rooms = 2),
                _chip('3룸+', _rooms == 3, () => _rooms = 3),
              ]),
              _row('최저가', [
                _chip('전체', _maxMin == null, () => _maxMin = null, color: AppColors.gold),
                for (final v in [1e8, 2e8, 3e8, 5e8])
                  _chip('${Won.compact(v)} 이하', _maxMin == v, () => _maxMin = v, color: AppColors.gold),
              ]),
              _row('공주가', [
                _chip('전체', _maxOfficial == null, () => _maxOfficial = null, color: AppColors.gold),
                for (final v in [1e8, 2e8, 3e8])
                  _chip('${Won.compact(v)} 이하', _maxOfficial == v, () => _maxOfficial = v,
                      color: AppColors.gold),
              ]),
              _row('시세', [
                // 같은 건물 실거래(행크, 몇 달 늦음) 기준. 감정 뒤 구역 기대로 뛴 물건 — 구의동 지음스토리 같은 것
                _chip('감정가보다 1억+ 높음', _gap1, () => _gap1 = !_gap1, color: AppColors.gold),
              ]),
              _row('권리', [
                _chip('인수 보증금 0만', _noAssume, () => _noAssume = !_noAssume, color: AppColors.primary),
                _chip('지분·대지권·위반·선순위 빼기', _noRedFlag, () => _noRedFlag = !_noRedFlag,
                    color: AppColors.primary),
              ]),
              _row('정렬', [
                _chip('입찰일', _sort == _Sort.bid, () => _sort = _Sort.bid, color: AppColors.sky),
                _chip('최저가', _sort == _Sort.price, () => _sort = _Sort.price, color: AppColors.sky),
                _chip('최저가÷공주가', _sort == _Sort.toOfficial, () => _sort = _Sort.toOfficial,
                    color: AppColors.sky),
                _chip('시세−감정가', _sort == _Sort.gap, () => _sort = _Sort.gap, color: AppColors.sky),
              ]),
              const Divider(height: 16, color: AppColors.border),
              _row('상태', [
                _chip('패스 빼고', _mark == '패스 빼고', () => _mark = '패스 빼고', color: AppColors.sky),
                for (final s in AuctionMarks.statuses)
                  _chip('$s ${cnt(s)}', _mark == s, () => _mark = s, color: _markColor(s)),
                _chip('전체', _mark == '전체', () => _mark = '전체', color: AppColors.sky),
              ]),
              if (byMark)
                const Padding(
                  padding: EdgeInsets.only(left: 64, bottom: 8),
                  child: Text('상태로 볼 때는 위 조건을 안 겁니다.',
                      style: TextStyle(fontSize: AppFont.caption, color: AppColors.textFaint)),
                ),
            ]),
          ),
          const Gap(12),
          Text(
            '${list.length}건 · 진행 중 ${all.length}건 중 · 권리 상세 읽은 것 $withRights건',
            style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textSecondary),
          ),
          if (_noAssume && withRights < all.length)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                '«인수 보증금 0»은 권리 상세를 읽은 물건만 남습니다. 나머지는 다음 동기화 때 채워집니다.',
                style: TextStyle(fontSize: AppFont.caption, color: AppColors.gold),
              ),
            ),
          const Gap(10),
          if (list.isEmpty)
            const EmptyState(icon: Icons.search_off_rounded, message: '조건에 맞는 물건이 없어요.')
          else ...[
            for (final a in list.take(_show))
              Padding(padding: const EdgeInsets.only(bottom: 10), child: _Card(a, _radius, _zones)),
            if (list.length > _show)
              TextButton(
                onPressed: () => setState(() => _show += 50),
                child: Text('더 보기 (${list.length - _show}건 남음)'),
              ),
          ],
        ]);
      },
    );
  }
}

/// «공주가 1억 이하»(처음 이름 «기준 물건») — 2026-12-16 사용자: «공주가 1억 이하로 하고 단계가 통합심의 예정지 또는 막 심의가 된 곳,
/// 조합설립인가 진행 중인 것들로만 해서 경공매 보자. 이거만 볼 수 있는 탭».
///   공주가: 해당 호 1억 이하. 해당 호를 모르면 같은 건물 공주가가 전부 1억 이하일 때만.
///   단계: 모아 = 주민공람·통합심의·승인고시·조합 동의서 징구(5~8),
///         신통 = 신규 선정·기획 중·기획 완료·정비구역 지정고시·동의서 징구(3~7).
///         신통은 선정되면 기획이 확정되니 선정~확정 사이도 넣는다(2026-12-16 사용자).
///          지도 경계 안 물건만, 단계는 300m 안 같은 종류 앱 구역(경매 찾기 카드와 같은 규칙).
///          앱 구역이 없으면 서울시 지도 단계 글(모아 위원회심의·관리지역고시, 신통 대상지선정·기획완료,
///          재개발·재건축 구역지정·추진위구성). 신통 «연번부여»는 선정이 아니라 신청이라 뺀다.
///   지도 단계 글로 조합설립인가가 난 곳(가로주택 조합 등)은 뺀다.
/// 목록은 scripts/sync_auction_market.py 가 매일 새로 받는다(이 맥 launchd «com.ssh.hycapital.auction»).
const _pickMoa = {5, 6, 7, 8};
const _pickSin = {3, 4, 5, 6, 7};
const _pickMapStages = {
  '모아': {'위원회심의', '관리지역고시'},
  '신통': {'대상지선정', '기획완료'},
  '재개발': {'구역지정', '추진위구성'},
  '재건축': {'구역지정', '추진위구성'},
};
const _pickHousing = {'다세대/빌라', '아파트', '도시형생활주택', '주거용 기타', '다가구', '주택'};

/// 구역 이름 → «동(숫자 뺀)|본번». «독산4동 1022번지 일대»와 «독산동 1022 (행크)»가 같아진다. 번지가 없으면 null.
String? _zoneNo(String name) {
  final m = RegExp(r'([가-힣]+?)\d*동\s*(\d+)').firstMatch(name);
  return m == null ? null : '${m.group(1)}|${m.group(2)}';
}

String _zoneNorm(String name) => name.replaceAll(RegExp(r'\(행크\)|번지|일대|일원|\s'), '');

/// 지도 구역 [mapName]과 이름이 같은 앱 구역 번호(종류 [kind]). 이름은 거리와 상관없이 맞춘다 — 큰 구역은
/// 대표 번지가 300m 넘게 떨어져 있다. 이름에 번지가 없어 못 맞추면 300m 안 가장 가까운 것.
/// 번지가 있는데 맞는 앱 구역이 없으면 -1 — 앱에 없는 다른 구역이다
/// (2026-12-16 «개봉동 66-15» 후보지 안 공매가 266m 옆 «개봉동 49»(기획 완료) 단계로 잡혔다).
int _appFor(MarketAuction a, String mapName, String kind) {
  final no = _zoneNo(mapName), norm = _zoneNorm(mapName);
  for (var i = 0; i < a.appZoneNames.length; i++) {
    if (a.appZoneKinds[i] != kind) continue;
    final n = a.appZoneNames[i];
    if (_zoneNorm(n) == norm || (no != null && _zoneNo(n) == no)) return i;
  }
  return no == null ? a.nearestApp(300, {kind}) : -1;
}

/// 기준 단계 구역 안이면 «정비구역으로 지정됐나», 아니면 null.
/// 정비구역으로 지정·고시된 곳은 공주가 1억 이하여도 취득세 중과 예외가 안 된다(지방세법 시행령 28조의2 1호 단서).
bool? _pickZone(MarketAuction a) {
  if (a.unionDone(-1)) return null;
  for (var i = 0; i < a.zoneNames.length; i++) {
    final k = i < a.zoneKinds.length ? MarketAuction.zoneKey(a.zoneKinds[i]) : null;
    if (k == null || k == '가로') continue;
    if (k == '모아' || k == '신통') {
      // 앱 구역 단계가 지도 글보다 새롭다 — 맞는 앱 구역이 있으면 그 단계로만 본다.
      final j = _appFor(a, a.zoneNames[i], k == '모아' ? '모아타운' : '신통기획');
      if (j >= 0) {
        final st = a.appZoneStages[j];
        if ((k == '모아' ? _pickMoa : _pickSin).contains(st)) return k == '신통' && st >= 6;
        continue;
      }
    }
    final st = i < a.zoneStages.length ? a.zoneStages[i] : '';
    if (_pickMapStages[k]?.contains(st) ?? false) return k == '재개발' || k == '재건축';
  }
  return null;
}

bool _pickPrice(MarketAuction a) =>
    a.officialKnown ? a.officialPrice! <= 1e8 : (a.officialMax != null && a.officialMax! <= 1e8);

/// 공주가를 아직 몰라 1억 이하일 수도 있는 주거용. 공주가 1억 집이 최저가 3억을 넘는 일은 드물어 3억에서 자른다.
bool _pickMaybe(MarketAuction a) =>
    !a.officialKnown &&
    !a.officialNone &&
    _pickHousing.contains(a.category) &&
    (a.officialMin == null || a.officialMin! <= 1e8) &&
    (a.minPrice ?? double.infinity) <= 3e8;

class AuctionPickView extends ConsumerWidget {
  const AuctionPickView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(marketAuctionsProvider);
    return async.when(
      loading: AsyncStatus.loading,
      error: AsyncStatus.error,
      data: (all) {
        final marks = ref.watch(auctionMarksProvider).value ?? const <int, AuctionMark>{};
        final now = DateTime.now();
        final d0 = DateTime(now.year, now.month, now.day);
        final hit = <(MarketAuction, bool)>[];
        final maybe = <(MarketAuction, bool)>[];
        for (final a in all) {
          if (a.bidDate != null && a.bidDate!.isBefore(d0)) continue;
          if (marks[a.id]?.status == '패스') continue;
          final designated = _pickZone(a);
          if (designated == null) continue;
          if (_pickPrice(a)) {
            hit.add((a, designated));
          } else if (_pickMaybe(a)) {
            maybe.add((a, designated));
          }
        }
        Widget card((MarketAuction, bool) e) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _Card(e.$1, -1, const {}, extra: [
                if (e.$1.isPublicSale) const Pill('공매', color: AppColors.gold),
                if (e.$2) const Pill('정비구역 지정됨: 1억 중과 예외 없음', color: AppColors.rose),
              ]),
            );
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Wrap(spacing: 6, runSpacing: 6, children: [
            Pill('공주가 1억 이하', color: AppColors.gold),
            Pill('모아 주민공람 ~ 조합 동의서', color: AppColors.violet),
            Pill('신통 선정 ~ 동의서 징구', color: AppColors.violet),
            Pill('조합설립인가 전', color: AppColors.rose),
          ]),
          const Gap(16),
          SectionHeader('공주가 1억 이하 ${hit.length}건'),
          const Gap(10),
          if (hit.isEmpty)
            const EmptyState(icon: Icons.search_off_rounded, message: '지금은 기준에 맞는 물건이 없어요.')
          else
            for (final e in hit) card(e),
          if (maybe.isNotEmpty) ...[
            const Gap(8),
            SectionHeader('공주가 확인 필요 ${maybe.length}건'),
            const Gap(10),
            for (final e in maybe) card(e),
          ],
        ]);
      },
    );
  }
}

/// 떠안을 보증금 배지 — 0(안전)·금액(위험)·미상·상세 안 읽음.
Widget _assumePill(MarketAuction a) {
  if (!a.hasRights) return const Pill('권리 미확인', color: AppColors.textFaint);
  if (a.assumeEst == null) return const Pill('인수 보증금 미상', color: AppColors.gold);
  if (a.assumeEst == 0) {
    return Pill(a.hugWaive ? '인수 0 (HUG 면제)' : '인수 0', color: AppColors.primary);
  }
  return Pill('인수 최대 ${Won.compact(a.assumeEst!)}', color: AppColors.rose);
}

/// 카드에 붙일 구역 표시 (글, 조합설립인가 이후?). 고른 구역 종류([keys], 비면 전부)만.
///   지도 경계 안 → «모아 · 구역명 · 단계»(거리 없음). 모아·신통 단계는 같은 종류 앱 구역이 가까이 있으면 그 단계.
///   경계 밖, 앱 구역 반경 안 → «모아 근처 154m · 구역명 · 단계».
List<(String, bool)> _zoneTags(MarketAuction a, int radius, Set<String> keys) {
  bool want(String k) => keys.isEmpty || keys.contains(k);
  final out = <(String, bool)>[];
  final done = <String>{};
  for (var i = 0; i < a.zoneNames.length; i++) {
    final k = i < a.zoneKinds.length ? MarketAuction.zoneKey(a.zoneKinds[i]) : null;
    if (k == null || !want(k) || done.contains('$k|${a.zoneNames[i]}')) continue;
    done.add('$k|${a.zoneNames[i]}');
    var stage = i < a.zoneStages.length ? a.zoneStages[i] : '';
    var blocked = MarketAuction.stageTextUnionDone(stage);
    if (k == '모아' || k == '신통') {
      final j = _appFor(a, a.zoneNames[i], k == '모아' ? '모아타운' : '신통기획');
      if (j >= 0) {
        stage = a.appStageLabel(j);
        blocked = a.appUnionDone(j);
      }
      done.add('$k|app');
    }
    if (RegExp(r'^PP\d+$').hasMatch(stage)) stage = '';
    out.add(([k, a.zoneNames[i], if (stage.isNotEmpty) stage].join(' · '), blocked));
  }
  for (final k in ['모아', '신통']) {
    if (!want(k) || done.contains('$k|app')) continue;
    final j = a.nearestApp(radius, {k == '모아' ? '모아타운' : '신통기획'});
    if (j < 0) continue;
    out.add(('$k 근처 ${a.appZoneDist[j]}m · ${a.appZoneNames[j]} · ${a.appStageLabel(j)}', a.appUnionDone(j)));
  }
  return out;
}

class _Card extends ConsumerWidget {
  final MarketAuction a;
  final int radius;
  /// 구역 칩에서 고른 것(모아·신통…). 비면 전부 보인다. 고른 종류의 구역만 카드에 보인다.
  final Set<String> keys;
  /// 배지 줄 맨 앞에 더 붙일 것(«공주가 1억 이하» 탭의 공매·중과 표시).
  final List<Widget> extra;
  const _Card(this.a, this.radius, this.keys, {this.extra = const []});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mark = ref.watch(auctionMarksProvider).value?[a.id];
    // 조합설립인가 뒤 물건만 — 그 전이면 승계 제한이 없어 따질 일이 없다.
    final exempt = a.unionDone(radius, keys) ? (ref.watch(auctionExemptionsProvider).value ?? const {})[a.id] : null;
    final title = [a.buildingName, a.dong].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    final sub = [
      a.caseNo,
      a.gu,
      if (a.bidDate != null) '${a.bidDate!.month}/${a.bidDate!.day} ${Dates.dday(a.bidDate!)}',
      a.status,
      if (a.failCount > 0) '유찰 ${a.failCount}',
    ].whereType<String>().join(' · ');
    final meta = [
      if (a.officialText(Won.compact) != null) '공주가 ${a.officialText(Won.compact)}',
      if (a.minToOfficial != null && a.officialKnown) '공주가의 ${a.minToOfficial}배',
      if (a.roomsAny != null) '${a.roomsAny}룸${a.roomsKnown ? '' : '(추정)'}',
      if (a.bldgPy != null) '전용 ${a.bldgPy}평',
      if (a.landPy != null) '대지 ${a.landPy}평',
      if (a.builtYear != null) '${a.builtYear}년',
      if (a.hhldCnt != null) '${a.hhldCnt}세대',
      if (a.areaSucbPct != null) '지역 낙찰가율 ${a.areaSucbPct!.round()}%',
      if (a.marketEst != null) '같은 건물 시세 ${Won.compact(a.marketEst!)}',
    ].join(' · ');
    return GlassCard(
      padding: const EdgeInsets.all(14),
      accent: mark != null
          ? _markColor(mark.status)
          : (a.assumeEst == 0 && !a.hasRedFlag ? AppColors.primary : null),
      onTap: () => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        builder: (_) => _DetailSheet(a),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title.isEmpty ? (a.address ?? '') : title,
                  style: const TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w700)),
              const Gap(2),
              Text(sub, style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textSecondary)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(a.minPrice == null ? '-' : Won.compact(a.minPrice!),
                style: const TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.w800, color: _teal)),
            if (a.minPct != null)
              Text('감정가의 ${a.minPct}%',
                  style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textSecondary)),
          ]),
        ]),
        const Gap(8),
        Text(meta, style: const TextStyle(fontSize: AppFont.label, color: AppColors.textSecondary)),
        const Gap(8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ...extra,
          _assumePill(a),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _open(_gongsiUrl(a)),
            // 단독은 호 코드가 없어도 알리미에서 값을 받았다(공주가를 알거나 «없음»을 확인).
            child: Pill(
                a.gongsiPath != null || a.officialKnown || a.officialNone
                    ? '공주가격알리미 ↗'
                    : '공주가 미확인 · 알리미에서 찾기 ↗',
                color: a.gongsiPath != null || a.officialKnown || a.officialNone
                    ? AppColors.sky
                    : AppColors.gold),
          ),
          // 공매는 명세서로 권리분석 — 누르면 그 물건으로 공매분석 탭을 채운다.
          if (a.isPublicSale)
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => openGongmaeAnalysis(ref, id: a.id),
              child: const Pill('공매분석 →', color: _teal),
            ),
          if ((a.marketGap ?? 0) >= 1e8)
            Pill('시세가 감정가 +${Won.compact(a.marketGap!)}', color: AppColors.gold),
          if ((a.opwrTenants ?? 0) > 0 && a.assumeEst == 0 && !a.hugWaive)
            Pill('대항력 임차인 ${a.opwrTenants}', color: AppColors.gold),
          if (a.isShare) const Pill('지분', color: AppColors.rose),
          if (a.noLandRight) const Pill('대지권 없음', color: AppColors.rose),
          if (a.isIllegalBldg) const Pill('위반건축물', color: AppColors.rose),
          if (a.hasSeniorRights) const Pill('선순위 권리', color: AppColors.rose),
          for (final z in _zoneTags(a, radius, keys))
            Pill(z.$1, color: z.$2 ? AppColors.rose : AppColors.violet),
          if (exempt != null)
            Pill(exemptionLabel(exempt),
                color: exempt.kind == MemberExempt.check ? AppColors.gold : AppColors.primary),
        ]),
        if (mark?.memo != null) ...[
          const Gap(6),
          Text('메모: ${mark!.memo}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: AppFont.caption, color: _markColor(mark.status))),
        ],
        const Gap(8),
        _MarkChips(a.id),
      ]),
    );
  }
}

/// 상세 시트의 상태·메모 칸.
class _MarkEditor extends ConsumerStatefulWidget {
  final int id;
  const _MarkEditor(this.id);

  @override
  ConsumerState<_MarkEditor> createState() => _MarkEditorState();
}

class _MarkEditorState extends ConsumerState<_MarkEditor> {
  late final _ctl = TextEditingController(text: ref.read(auctionMarksProvider).value?[widget.id]?.memo ?? '');
  bool _saved = true;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await ref.read(auctionMarksProvider.notifier).setMemo(widget.id, _ctl.text);
    if (mounted) setState(() => _saved = true);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _MarkChips(widget.id),
      const Gap(8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _ctl,
            minLines: 1,
            maxLines: 3,
            style: const TextStyle(fontSize: AppFont.label),
            decoration: const InputDecoration(isDense: true, hintText: '메모 (상태가 없으면 «관심»으로 저장)'),
            onChanged: (_) => setState(() => _saved = false),
            onSubmitted: (_) => _save(),
          ),
        ),
        const Gap(8),
        FilledButton.tonal(onPressed: _saved ? null : _save, child: Text(_saved ? '저장됨' : '메모 저장')),
      ]),
    ]);
  }
}

class _DetailSheet extends ConsumerWidget {
  final MarketAuction a;
  const _DetailSheet(this.a);

  Widget _kv(String k, String? v) => v == null || v.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 96,
                child: Text(k,
                    style: const TextStyle(fontSize: AppFont.label, color: AppColors.textSecondary))),
            Expanded(child: Text(v, style: const TextStyle(fontSize: AppFont.label))),
          ]),
        );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final det = ref.watch(marketAuctionDetailProvider(a.id));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.all(20), children: [
        Text([a.buildingName, a.dong].whereType<String>().join(' · '),
            style: const TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.w800)),
        const Gap(4),
        Text(a.address ?? '', style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textSecondary)),
        const Gap(12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonal(onPressed: () => _open(a.hankUrl), child: const Text('행크옥션')),
          if (a.courtUrl != null)
            FilledButton.tonal(onPressed: () => _open(a.courtUrl), child: const Text('법원경매')),
          FilledButton.tonal(
              onPressed: () => _open(_gongsiUrl(a)),
              child: Text(a.gongsiPath != null ? '공주가격알리미 (이 호)' : '공주가격알리미 (직접 찾기)')),
        ]),
        const Gap(16),
        _MarkEditor(a.id),
        const Gap(16),
        const SectionHeader('가격'),
        const Gap(8),
        _kv('감정가', a.appraisal == null ? null : Won.plain(a.appraisal!)),
        _kv('최저가', a.minPrice == null ? null : '${Won.plain(a.minPrice!)} (${a.minPct}%)'),
        _kv('공주가', a.officialKnown
            ? Won.plain(a.officialPrice!)
            : a.officialNone
            ? '없음 — ${a.officialNoneWhy}'
            : a.officialText(Won.plain) == null
                ? '모름 — 아래 «공주가 확인»에서 찾기'
                : '${a.officialText(Won.plain)} — 해당 호는 모름, «공주가 확인»에서 찾기'),
        _kv('같은 건물 시세', a.marketEst == null
            ? null
            : '${Won.compact(a.marketEst!)} (감정가 ${a.marketGap! >= 0 ? '+' : ''}${Won.compact(a.marketGap!)}) — '
                '비슷한 면적 최근 거래 ${a.marketN}건 기준'),
        _kv('행크 추정시세', a.hankPrice == null ? null : Won.plain(a.hankPrice!)),
        _kv('예상 낙찰가', a.expectedSucb == null ? null : '${Won.compact(a.expectedSucb!)} (지역 평균 ${a.areaSucbPct}%)'),
        _kv('최저가+인수', a.totalCostEst == null ? null : Won.plain(a.totalCostEst!)),
        // 같은 건물 실거래(행크, 3년) — 최근 거래는 몇 달 늦게 들어온다
        det.maybeWhen(
          data: (d) {
            final tx = ((d['same_tx'] as List?) ?? const []).cast<Map<String, dynamic>>();
            if (tx.isEmpty) return const SizedBox.shrink();
            return _kv('같은 건물 거래', [
              for (final t in tx.take(8))
                '${t['d']} · ${t['sqm']}㎡ ${t['fl']}층 · ${Won.compact(t['amt'] as num)}',
            ].join('\n'));
          },
          orElse: () => const SizedBox.shrink(),
        ),
        const Gap(12),
        const SectionHeader('권리'),
        const Gap(8),
        _kv('특이사항', a.special ?? '없음'),
        det.when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (d) {
            if (d['rights_at'] == null) {
              return const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('임차인·등기 상세를 아직 안 읽었습니다. 행크옥션에서 직접 보세요.',
                    style: TextStyle(fontSize: AppFont.label, color: AppColors.gold)),
              );
            }
            final tenants = ((d['tenants'] as List?) ?? const []).cast<Map<String, dynamic>>();
            final regs = ((d['assumed_regs'] as List?) ?? const []).map((e) => '$e').toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _kv('말소기준', d['base_right']),
              _kv('인수 등기', regs.isEmpty ? '없음' : regs.join('\n')),
              _kv('인수 보증금', switch (a.assumeEst) {
                null => '미상 — 대항력 임차인 보증금을 모름',
                0 => a.hugWaive ? '0 (HUG 인수조건변경)' : '0',
                final v => '최대 ${Won.plain(v)} (배당으로 줄 수 있음)',
              }),
              const Gap(6),
              for (final t in tenants)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: t['opwr'] == '있음'
                            ? AppColors.rose.withValues(alpha: 0.4)
                            : AppColors.border),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      '${t['name'] ?? '임차인'} · 대항력 ${t['opwr'] ?? '미상'} · '
                      '보증금 ${t['deposit'] == null ? '미상' : Won.compact(t['deposit'])}'
                      '${t['monthly'] == null ? '' : ' / 월 ${Won.compact(t['monthly'])}'}',
                      style: const TextStyle(fontSize: AppFont.label, fontWeight: FontWeight.w700),
                    ),
                    if (t['move_in'] != null || t['dividend'] != null)
                      Text('전입 ${t['move_in'] ?? '-'} · 확정 ${t['fixed'] ?? '-'} · 배당요구 ${t['dividend'] ?? '-'}',
                          style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textSecondary)),
                    if (t['analy'] != null)
                      Text('${t['analy']}', style: const TextStyle(fontSize: AppFont.caption)),
                    if (t['note'] != null)
                      Text('${t['note']}',
                          style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textFaint)),
                  ]),
                ),
              _kv('현황조사', d['lease_note']),
              const Gap(12),
              const SectionHeader('건물'),
              const Gap(8),
              _kv('층', [d['floor_no'], if (d['total_floors'] != null) '/ ${d['total_floors']}층'].whereType<String>().join(' ')),
              _kv('세대·주차', [
                if (a.hhldCnt != null) '${a.hhldCnt}세대',
                if (a.parkingCnt != null) '주차 ${a.parkingCnt}대',
                if (d['elevator_cnt'] != null) '승강기 ${d['elevator_cnt']}',
              ].join(' · ')),
              _kv('용적률', d['floor_area_ratio'] == null ? null : '${d['floor_area_ratio']}%'),
              _kv('방', a.roomsAny == null ? null : '${a.roomsAny}${a.roomsKnown ? '' : ' (전용면적으로 추정)'}'),
              _kv('건물현황', d['bldg_state']),
              if (a.appZoneNames.isNotEmpty) ...[
                const Gap(12),
                const SectionHeader('근처 모아·신통 구역 (대표 번지까지 거리)'),
                const Gap(8),
                for (var i = 0; i < a.appZoneNames.length; i++)
                  _kv('${a.appZoneKinds[i]} ${a.appZoneDist[i]}m', '${a.appZoneNames[i]} — ${a.appStageLabel(i)}'),
              ],
              if (a.zoneNames.isNotEmpty) ...[
                const Gap(12),
                const SectionHeader('정비구역'),
                const Gap(8),
                for (var i = 0; i < a.zoneNames.length; i++)
                  _kv(
                      ((d['zone_kinds'] as List?) ?? const []).length > i ? '${d['zone_kinds'][i]}' : '구역',
                      '${a.zoneNames[i]}'
                      '${((d['zone_stages'] as List?) ?? const []).length > i && d['zone_stages'][i] != null && '${d['zone_stages'][i]}'.isNotEmpty ? ' — ${d['zone_stages'][i]}' : ''}'),
              ],
              const Gap(12),
              const Text(
                '입찰 전 따로 확인: 최신 등기부, 배당표(실제 인수액), 관리비 체납, 실거래가, 권리산정기준일·분담금.',
                style: TextStyle(fontSize: AppFont.caption, color: AppColors.textFaint),
              ),
            ]);
          },
        ),
      ]),
    );
  }
}
