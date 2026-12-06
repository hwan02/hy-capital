// 경매 찾기 — 서울 진행 경매 «전체»(auction_market_v)에서 조건으로 고른다.
//
// 왜: 물건을 고를 때마다 행크옥션 목록과 정비구역 지도를 손으로 대조했다.
//     scripts/sync_auction_market.py 가 목록·공시가·임차인·등기·정비구역을 DB에 넣어 두고,
//     여기서는 그걸 받아 화면에서 바로 거른다(필터를 바꿔도 다시 받지 않는다).
//
// 판단 순서대로 칸을 놓는다: 어디(구·구역) → 얼마(최저가·공시가) → 떠안나(인수 보증금·권리) → 방·건물.
// 인수 보증금은 «최악»(대항력 임차인 보증금 전부)이다. 배당으로 줄 수 있다 — 상세 시트에서 분석 문구를 본다.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';

const _teal = Color(0xFF14B8A6);

Future<void> _open(String? url) async {
  final uri = url == null ? null : Uri.tryParse(url);
  if (uri == null) return;
  await launchUrl(uri, webOnlyWindowName: '_blank');
}

enum _Sort { bid, price, toOfficial }

class AuctionFinderView extends ConsumerStatefulWidget {
  const AuctionFinderView({super.key});

  @override
  ConsumerState<AuctionFinderView> createState() => _AuctionFinderViewState();
}

class _AuctionFinderViewState extends ConsumerState<AuctionFinderView> {
  String _cat = '다세대/빌라';
  String? _gu;
  final _zones = <String>{}; // 모아·신통·재개발·재건축·가로·구역 안
  int _rooms = 0; // 0 = 전체, 2 = 2룸 이상, 3 = 3룸 이상
  num? _maxMin; // 최저가 상한
  num? _maxOfficial; // 공시가 상한
  bool _noAssume = false; // 인수 보증금 0 만
  bool _noRedFlag = false; // 지분·대지권·위반·선순위 빼기
  _Sort _sort = _Sort.bid;
  int _show = 50;

  static const _cats = ['다세대/빌라', '아파트', '오피스텔', '전체'];
  static const _zoneKeys = ['모아', '신통', '재개발', '재건축', '가로', '구역 안'];

  bool _zoneOk(MarketAuction a) {
    if (_zones.isEmpty) return true;
    return _zones.any((z) => switch (z) {
          '모아' => a.isMoa,
          '신통' => a.isSintong,
          '재개발' => a.isRedev,
          '재건축' => a.isRebuild,
          '가로' => a.isGaro,
          _ => a.inZone,
        });
  }

  List<MarketAuction> _filter(List<MarketAuction> all) {
    final today = DateTime.now();
    final d0 = DateTime(today.year, today.month, today.day);
    final out = all.where((a) {
      if (a.bidDate != null && a.bidDate!.isBefore(d0)) return false;
      if (_cat != '전체' && a.category != _cat) return false;
      if (_gu != null && a.gu != _gu) return false;
      if (!_zoneOk(a)) return false;
      if (_rooms > 0 && (a.roomsAny ?? 0) < _rooms) return false;
      if (_maxMin != null && (a.minPrice ?? double.infinity) > _maxMin!) return false;
      if (_maxOfficial != null && (a.officialPrice ?? double.infinity) > _maxOfficial!) return false;
      if (_noAssume && a.assumeEst != 0) return false;
      if (_noRedFlag && a.hasRedFlag) return false;
      return true;
    }).toList();
    switch (_sort) {
      case _Sort.bid:
        break; // 받을 때 입찰일 순
      case _Sort.price:
        out.sort((a, b) => (a.minPrice ?? 0).compareTo(b.minPrice ?? 0));
      case _Sort.toOfficial:
        out.sort((a, b) => (a.minToOfficial ?? 99).compareTo(b.minToOfficial ?? 99));
    }
    return out;
  }

  Widget _chip(String label, bool on, VoidCallback tap, {Color color = _teal}) => ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: AppFont.label)),
        selected: on,
        selectedColor: color.withValues(alpha: 0.25),
        onSelected: (_) => setState(() {
          tap();
          _show = 50;
        }),
        visualDensity: VisualDensity.compact,
      );

  Widget _row(String title, List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 64,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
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
        final gus = {for (final a in all) if (a.gu != null) a.gu!}.toList()..sort();
        final list = _filter(all);
        final withRights = all.where((a) => a.hasRights).length;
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
              _row('공시가', [
                _chip('전체', _maxOfficial == null, () => _maxOfficial = null, color: AppColors.gold),
                for (final v in [1e8, 2e8, 3e8])
                  _chip('${Won.compact(v)} 이하', _maxOfficial == v, () => _maxOfficial = v,
                      color: AppColors.gold),
              ]),
              _row('권리', [
                _chip('인수 보증금 0만', _noAssume, () => _noAssume = !_noAssume, color: AppColors.primary),
                _chip('지분·대지권·위반·선순위 빼기', _noRedFlag, () => _noRedFlag = !_noRedFlag,
                    color: AppColors.primary),
              ]),
              _row('정렬', [
                _chip('입찰일', _sort == _Sort.bid, () => _sort = _Sort.bid, color: AppColors.sky),
                _chip('최저가', _sort == _Sort.price, () => _sort = _Sort.price, color: AppColors.sky),
                _chip('최저가÷공시가', _sort == _Sort.toOfficial, () => _sort = _Sort.toOfficial,
                    color: AppColors.sky),
              ]),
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
              Padding(padding: const EdgeInsets.only(bottom: 10), child: _Card(a)),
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

/// 떠안을 보증금 배지 — 0(안전)·금액(위험)·미상·상세 안 읽음.
Widget _assumePill(MarketAuction a) {
  if (!a.hasRights) return const Pill('권리 미확인', color: AppColors.textFaint);
  if (a.assumeEst == null) return const Pill('인수 보증금 미상', color: AppColors.gold);
  if (a.assumeEst == 0) {
    return Pill(a.hugWaive ? '인수 0 (HUG 면제)' : '인수 0', color: AppColors.primary);
  }
  return Pill('인수 최대 ${Won.compact(a.assumeEst!)}', color: AppColors.rose);
}

class _Card extends StatelessWidget {
  final MarketAuction a;
  const _Card(this.a);

  @override
  Widget build(BuildContext context) {
    final title = [a.buildingName, a.dong].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    final sub = [
      a.caseNo,
      a.gu,
      if (a.bidDate != null) '${a.bidDate!.month}/${a.bidDate!.day} ${Dates.dday(a.bidDate!)}',
      a.status,
      if (a.failCount > 0) '유찰 ${a.failCount}',
    ].whereType<String>().join(' · ');
    final meta = [
      if (a.officialPrice != null) '공시가 ${Won.compact(a.officialPrice!)}',
      if (a.minToOfficial != null) '공시가의 ${a.minToOfficial}배',
      if (a.roomsAny != null) '${a.roomsAny}룸${a.roomsKnown ? '' : '(추정)'}',
      if (a.bldgPy != null) '전용 ${a.bldgPy}평',
      if (a.landPy != null) '대지 ${a.landPy}평',
      if (a.builtYear != null) '${a.builtYear}년',
      if (a.hhldCnt != null) '${a.hhldCnt}세대',
      if (a.areaSucbPct != null) '지역 낙찰가율 ${a.areaSucbPct!.round()}%',
    ].join(' · ');
    return GlassCard(
      padding: const EdgeInsets.all(14),
      accent: a.assumeEst == 0 && !a.hasRedFlag ? AppColors.primary : null,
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
          _assumePill(a),
          if ((a.opwrTenants ?? 0) > 0 && a.assumeEst == 0 && !a.hugWaive)
            Pill('대항력 임차인 ${a.opwrTenants}', color: AppColors.gold),
          if (a.isShare) const Pill('지분', color: AppColors.rose),
          if (a.noLandRight) const Pill('대지권 없음', color: AppColors.rose),
          if (a.isIllegalBldg) const Pill('위반건축물', color: AppColors.rose),
          if (a.hasSeniorRights) const Pill('선순위 권리', color: AppColors.rose),
          if (a.isMoa) const Pill('모아', color: AppColors.violet),
          if (a.isSintong) const Pill('신통', color: AppColors.violet),
          if (a.isRedev) const Pill('재개발', color: AppColors.violet),
          if (a.isRebuild) const Pill('재건축', color: AppColors.violet),
          if (a.isGaro) const Pill('가로', color: AppColors.violet),
        ]),
        if (a.zoneNames.isNotEmpty) ...[
          const Gap(6),
          Text(a.zoneNames.take(2).join(' / '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textFaint)),
        ],
      ]),
    );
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
        ]),
        const Gap(16),
        const SectionHeader('가격'),
        const Gap(8),
        _kv('감정가', a.appraisal == null ? null : Won.plain(a.appraisal!)),
        _kv('최저가', a.minPrice == null ? null : '${Won.plain(a.minPrice!)} (${a.minPct}%)'),
        _kv('공시가', a.officialPrice == null ? null : Won.plain(a.officialPrice!)),
        _kv('행크 추정시세', a.hankPrice == null ? null : Won.plain(a.hankPrice!)),
        _kv('예상 낙찰가', a.expectedSucb == null ? null : '${Won.compact(a.expectedSucb!)} (지역 평균 ${a.areaSucbPct}%)'),
        _kv('최저가+인수', a.totalCostEst == null ? null : Won.plain(a.totalCostEst!)),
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
