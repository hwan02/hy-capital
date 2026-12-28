// 경매 찾기 — 서울 진행 경매 «전체»(auction_market_v)에서 조건으로 고른다.
//
// 왜: 물건을 고를 때마다 행크옥션 목록과 정비구역 지도를 손으로 대조했다.
//     scripts/sync_auction_market.py 가 목록·공주가·임차인·등기·정비구역을 DB에 넣어 두고,
//     여기서는 그걸 받아 화면에서 바로 거른다(필터를 바꿔도 다시 받지 않는다).
//
// 판단 순서대로 칸을 놓는다: 어디(구·구역) → 얼마(최저가·공주가) → 떠안나(인수 보증금·권리) → 방·건물.
// 인수 보증금은 «최악»(대항력 임차인 보증금 전부)이다. 배당으로 줄 수 있다 — 상세 시트에서 분석 문구를 본다.
// 맨 위 «즐겨찾기»·«최근»은 조건 묶음을 한 번에 되돌린다(finder_presets.dart, 폰·PC 같이 보임).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/data/mark_status.dart';
import '../../core/data/member_exempt.dart';
import '../../core/data/same_owner.dart';
import '../../core/edit/record_form.dart' show confirmDelete;
import '../../core/format/formatters.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import 'finder_presets.dart';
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

/// 상태 색은 달력과 같은 한 벌(mark_status.dart).
Color _markColor(String s) => markColor(s);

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
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: small ? AppFont.caption : AppFont.label,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? ink : AppColors.textSecondary,
                  )),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 즐겨찾기 칩 — 누르면 그 조건으로 바꾸고, ×는 지운다.
class _PresetChip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const _PresetChip(this.label, this.on, this.onTap, this.onDelete);

  @override
  Widget build(BuildContext context) {
    const color = AppColors.gold;
    final ink = color.computeLuminance() > 0.3 ? AppColors.bg : Colors.white;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
          decoration: BoxDecoration(
            color: on ? color : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? color : AppColors.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.star_rounded, size: 14, color: on ? ink : color),
            const Gap(4),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppFont.label,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? ink : AppColors.textPrimary,
                  )),
            ),
            const Gap(2),
            InkWell(
              customBorder: const CircleBorder(),
              onTap: onDelete,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.close_rounded, size: 14, color: on ? ink : AppColors.textFaint),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 상태 칩(관심·임장·입찰예정·추적·패스, 달력과 같다) — 같은 걸 다시 누르면 표시를 지운다.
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
  // 종류·구·방·상태는 여러 개 고른다(2026-12-18 사용자 «경매찾기 왜 중복 안되 빌라랑 아파트 같이 보고 싶을 수도있잖아 딴것도 그렇고»).
  // 비어 있으면 전체. 최저가·공주가는 «N 이하» 상한이라 하나만 고른다.
  final _catSet = <String>{'다세대/빌라'};
  final _gus = <String>{};
  final _roomSet = <int>{}; // 1룸, 2룸, 3(= 3룸 이상)
  final _areaSet = <int>{}; // 전용 면적 구간(MarketAuction.areaBands 번호)
  final _markSet = <String>{}; // 고른 상태만 본다. 비면 _mark(체크 안 한 것, 패스 빼고, 전체)
  // 모아·신통·재개발·재건축·가로 — 서울시 지도 경계 안만. 앱 구역 대표 번지에서 잰 «반경»은 뺐다
  // (2026-12-17 사용자 «반경이 모아 신통 반경 500m야? 역이 아니고 … 그럼 반경이 필요가 없지»).
  // 비어 있으면(«전체») 보이는 구역 칩 전부다. 경계 밖 물건은 어떤 조건에서도 안 나온다(2026-12-28 사용자 «구역밖포함 필요없어»).
  final _zones = <String>{};
  final _stages = <String>{}; // 세부 단계 '모아타운|4' — 경계 안 물건이 속한 앱 구역의 단계
  bool _noUnion = false; // 조합설립인가 이후(승계 제한) 빼기
  bool _keepExempt = true; // 그래도 국가·지자체·금융기관 경매(승계 예외, member_exempt.dart)는 남기기
  Map<int, Exemption> _exempt = const {};
  bool _noMulti = false; // 다물권 의심(같은 구역 같은 소유자 경매가 또 있음, same_owner.dart) 빼기
  Map<int, List<String>> _sameOwner = const {};
  num? _maxMin; // 최저가 상한
  num? _maxApsl; // 감정가 상한
  num? _maxOfficial; // 공주가 상한
  bool _noAssume = false; // 인수 보증금 0 만
  bool _noRedFlag = false; // 지분·대지권·위반·선순위 빼기
  bool _gap1 = false; // 같은 건물 시세가 감정가보다 1억 이상 높은 것만
  _Sort _sort = _Sort.bid;
  String _mark = '패스 빼고'; // 상태를 안 골랐을 때: 체크 안 한 것, 패스 빼고, 전체
  int _show = 50;

  // 즐겨찾기·최근 조건 (2026-12-17 사용자 «경매찾기 최근검색이랑 즐겨찾기 이런거좀 만들어줘»)
  late final SupabaseClient _sb;
  late final String _defaultKey; // 처음 연 조건 — 최근에 넣지 않는다
  FinderPresets _presets = FinderPresets.empty;
  Timer? _recentTimer, _saveTimer;

  @override
  void initState() {
    super.initState();
    _sb = ref.read(supabaseProvider);
    _defaultKey = FinderPresets.key(_snap());
    FinderPresets.load(_sb).then((p) {
      // 예전 꼴로 저장된 것도 지금 꼴로 — 최근에서 같은 조건이 두 번 보이지 않게.
      final canon = FinderPresets(
        [for (final s in p.saved) FinderPreset(s.name, _canon(s.f))],
        [for (final r in p.recent) _canon(r)],
      );
      if (mounted) setState(() => _presets = canon);
    });
  }

  @override
  void dispose() {
    _recentTimer?.cancel();
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _presets.save(_sb).ignore();
    }
    super.dispose();
  }

  /// 지금 조건. 같은 조건이 같은 글이 되게 늘 [_canon]을 거친다.
  Map<String, dynamic> _snap() => _canon({
        'cats': [..._catSet],
        'gus': [..._gus],
        'zones': [..._zones],
        'stages': [..._stages],
        'noUnion': _noUnion,
        'keepExempt': _keepExempt,
        if (_noMulti) 'noMulti': true,
        'rooms': [..._roomSet],
        if (_areaSet.isNotEmpty) 'areas': [..._areaSet],
        'maxMin': _maxMin,
        if (_maxApsl != null) 'maxApsl': _maxApsl,
        'maxOfficial': _maxOfficial,
        'noAssume': _noAssume,
        'noRedFlag': _noRedFlag,
        'gap1': _gap1,
        'sort': _sort.name,
        'mark': _mark,
        'marks': [..._markSet],
      });

  /// 조건 맵을 늘 같은 꼴·순서로. 하나씩 고르던 때 저장한 즐겨찾기·최근
  /// ('cat'·'gu' 글 하나, 'rooms' 2 = 2룸 이상, 'mark' 상태 하나)도 이 꼴로 바꿔 읽는다.
  static Map<String, dynamic> _canon(Map<String, dynamic> f) {
    List<String> strs(Object? v) => [for (final x in v as List? ?? const []) '$x'];
    final cats = f['cats'] is List
        ? strs(f['cats'])
        : switch (f['cat']) {
            null => ['다세대/빌라'],
            '전체' => <String>[],
            final c => ['$c'],
          };
    final rooms = f['rooms'] is List
        ? [for (final r in f['rooms'] as List) (r as num).toInt()]
        : switch ((f['rooms'] as num?)?.toInt() ?? 0) {
            2 => [2, 3],
            3 => [3],
            _ => <int>[],
          };
    final mark = f['mark'] as String? ?? '패스 빼고';
    final areas = [
      for (final a in f['areas'] as List? ?? const [])
        if ((a as num).toInt() >= 0 && a.toInt() < MarketAuction.areaBands.length) a.toInt(),
    ]..sort();
    final zones = [for (final z in strs(f['zones'])) if (_zoneKeys.contains(z)) z]..sort();
    return {
      'cats': cats..sort(),
      'gus': (f['gus'] is List ? strs(f['gus']) : [if (f['gu'] != null) '${f['gu']}'])..sort(),
      'zones': zones,
      // 고른 구역 종류의 단계만 — 구역을 빼면 그 단계도 빠진다.
      'stages': [
        for (final s in strs(f['stages']))
          if (zones.any((z) => s.startsWith('${_stageKindOf[z]}|'))) s,
      ]..sort(),
      'noUnion': f['noUnion'] == true,
      'keepExempt': f['keepExempt'] != false,
      // 켰을 때만 넣는다 — 전에 저장한 즐겨찾기(이 칸 없음)가 지금 조건과 같은 글이 되게.
      if (f['noMulti'] == true) 'noMulti': true,
      'rooms': rooms..sort(),
      // 골랐을 때만 넣는다 — 면적 칩 전에 저장한 즐겨찾기와 같은 글이 되게.
      if (areas.isNotEmpty) 'areas': areas,
      'maxMin': f['maxMin'] as num?,
      if (f['maxApsl'] != null) 'maxApsl': f['maxApsl'] as num,
      'maxOfficial': f['maxOfficial'] as num?,
      'noAssume': f['noAssume'] == true,
      'noRedFlag': f['noRedFlag'] == true,
      'gap1': f['gap1'] == true,
      'sort': _Sort.values.firstWhere((s) => s.name == f['sort'], orElse: () => _Sort.bid).name,
      'mark': _markModes.contains(mark) ? mark : '패스 빼고',
      'marks': (f['marks'] is List ? strs(f['marks']) : [if (AuctionMarks.statuses.contains(mark)) mark])..sort(),
    };
  }

  void _apply(Map<String, dynamic> raw) {
    final f = _canon(raw);
    setState(() {
      _catSet
        ..clear()
        ..addAll(f['cats'] as List<String>);
      _gus
        ..clear()
        ..addAll(f['gus'] as List<String>);
      _zones
        ..clear()
        ..addAll(f['zones'] as List<String>);
      _stages
        ..clear()
        ..addAll(f['stages'] as List<String>);
      _noUnion = f['noUnion'] as bool;
      _keepExempt = f['keepExempt'] as bool;
      _roomSet
        ..clear()
        ..addAll(f['rooms'] as List<int>);
      _areaSet
        ..clear()
        ..addAll(f['areas'] as List<int>? ?? const []);
      _noMulti = f['noMulti'] == true;
      _maxMin = f['maxMin'] as num?;
      _maxApsl = f['maxApsl'] as num?;
      _maxOfficial = f['maxOfficial'] as num?;
      _noAssume = f['noAssume'] as bool;
      _noRedFlag = f['noRedFlag'] as bool;
      _gap1 = f['gap1'] as bool;
      _sort = _Sort.values.byName(f['sort'] as String);
      _mark = f['mark'] as String;
      _markSet
        ..clear()
        ..addAll(f['marks'] as List<String>);
      _show = 50;
    });
    _touch();
  }

  /// 조건을 바꾸고 2초 동안 더 안 바꾸면 최근에 넣는다 — 칩을 연달아 누르는 중간 조건은 안 남긴다.
  void _touch() {
    _recentTimer?.cancel();
    _recentTimer = Timer(const Duration(seconds: 2), () {
      final f = _snap();
      if (!mounted || FinderPresets.key(f) == _defaultKey) return;
      setState(() => _presets = _presets.pushRecent(f));
      _saveSoon();
    });
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), () => _presets.save(_sb).ignore());
  }

  Future<void> _savePreset() async {
    final f = _snap();
    final ctl = TextEditingController(text: _summary(f));
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('즐겨찾기 이름'),
        content: TextField(controller: ctl, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('저장')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _presets = _presets.addSaved(FinderPreset(name.trim(), f)));
    _saveTimer?.cancel();
    try {
      await _presets.save(_sb);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('즐겨찾기를 저장하지 못했어요: $e')));
      }
    }
  }

  Future<void> _deletePreset(FinderPreset p) async {
    if (!await confirmDelete(context, name: p.name) || !mounted) return;
    setState(() => _presets = _presets.removeSaved(p));
    _saveSoon();
  }

  static String _stageText(String s) {
    final p = s.split('|');
    final st = int.tryParse(p.last) ?? 0;
    final sin = p.first == '신통기획';
    return '${sin ? '신통' : '모아'} ${(sin ? Zone.sinStageLabels[st] : Zone.stageLabels[st]) ?? ''}'.trim();
  }

  /// 조건을 짧은 글로 — 최근 칩과 즐겨찾기 이름 기본값.
  String _summary(Map<String, dynamic> raw) {
    final f = _canon(raw);
    String won(Object? v) => Won.compact(v as num);
    const sorts = {'price': '최저가순', 'toOfficial': '공주가 대비순', 'gap': '시세차순'};
    final marks = f['marks'] as List<String>;
    final parts = [
      for (final c in f['cats'] as List<String>) c == '다세대/빌라' ? '빌라' : c,
      ...f['gus'] as List<String>,
      ...f['zones'] as List<String>,
      for (final s in f['stages'] as List<String>) _stageText(s),
      if (f['noUnion'] == true) '조합설립 뒤 빼기',
      if (f['noMulti'] == true) '다물권 빼기',
      for (final r in f['rooms'] as List<int>) _roomText(r),
      for (final a in f['areas'] as List<int>? ?? const <int>[]) MarketAuction.areaBands[a],
      if (f['maxMin'] != null) '최저 ${won(f['maxMin'])} 이하',
      if (f['maxApsl'] != null) '감정가 ${won(f['maxApsl'])} 이하',
      if (f['maxOfficial'] != null) '공주가 ${won(f['maxOfficial'])} 이하',
      if (f['gap1'] == true) '시세 1억+',
      if (f['noAssume'] == true) '인수 0',
      if (f['noRedFlag'] == true) '하자 빼기',
      if (sorts[f['sort']] != null) sorts[f['sort']]!,
      ...marks,
      if (marks.isEmpty && f['mark'] == '전체') '패스 포함',
      if (marks.isEmpty && f['mark'] == _unmarked) '체크 안 한 것만',
    ];
    return parts.isEmpty ? '기본 조건' : parts.join(', ');
  }

  static String _roomText(int r) => r >= 3 ? '3룸+' : '$r룸';

  // 상태(내 체크)를 안 골랐을 때 보는 방식. 체크 안 한 것 = 관심, 임장, 입찰예정, 추적, 패스 어느 것도 안 단 물건
  // (2026-12-28 사용자 «상태 체크 안된것들만 보는것도 필요하겠다»).
  static const _unmarked = '체크 안 한 것';
  static const _markModes = [_unmarked, '패스 빼고', '전체'];

  static const _cats = ['다세대/빌라', '아파트', '오피스텔', '다가구'];
  // 지금은 모아·신통만 — 재개발·재건축·가로는 숨김(2026-12-17 사용자 «모아 신통만 하면되 지금은 나머지는 다 숨김처리해»).
  // 되살리려면 _shownZones 에 다시 넣는다. «공주가 1억 이하» 탭 카드는 그대로 전부 보인다.
  static const _zoneKeys = _shownZones;

  /// 구역 칩 → 세부 단계 칸 종류(앱 구역 종류).
  static const _stageKindOf = {'모아': '모아타운', '신통': '신통기획'};

  /// 조합설립인가 이후를 뺄 물건인지(국가·지자체·금융기관 경매를 남기면 그건 빼지 않는다).
  bool _dropUnion(MarketAuction a) => _noUnion && !(_keepExempt && _exempt.containsKey(a.id));

  /// 구역·세부 단계·조합설립 뒤 빼기. 고른 구역 칩마다 따로 보고(MarketAuction.zonePick) 하나라도 맞으면 남긴다.
  /// 구역을 하나도 안 고르면(«전체») 보이는 구역 칩을 다 고른 것과 같다.
  bool _zoneOk(MarketAuction a) {
    final drop = _dropUnion(a);
    return (_zones.isEmpty ? _zoneKeys : _zones).any((z) => a.zonePick(z, _stages, noUnion: drop));
  }

  List<MarketAuction> _filter(List<MarketAuction> all, Map<int, AuctionMark> marks, {bool skipZone = false}) {
    final today = DateTime.now();
    final d0 = DateTime(today.year, today.month, today.day);
    // 입찰예정·관심·패스로 볼 때는 내가 단 표시만 본다(다른 조건은 안 건다). 여러 개 고르면 그중 하나인 것.
    if (_markSet.isNotEmpty) {
      return all.where((a) => _markSet.contains(marks[a.id]?.status)).toList();
    }
    final out = all.where((a) {
      if (a.bidDate != null && a.bidDate!.isBefore(d0)) return false;
      final st = marks[a.id]?.status;
      if (_mark == '패스 빼고' && st == '패스') return false;
      if (_mark == _unmarked && st != null) return false;
      // 지분 물건은 늘 뺀다(2026-12-17 사용자 «지분 물건은 빼줘»). 상태(입찰예정·관심·패스)로 볼 때는 위에서 이미 돌아갔다.
      if (a.isShare) return false;
      if (_catSet.isNotEmpty && !_catSet.contains(a.category)) return false;
      if (_gus.isNotEmpty && !_gus.contains(a.gu)) return false;
      if (!skipZone && !_zoneOk(a)) return false;
      if (_noMulti && (_sameOwner[a.id]?.isNotEmpty ?? false)) return false;
      // 방 수를 모르는 물건은 방을 고르면 빠진다(전과 같다). 4룸 이상은 «3룸+»에 든다.
      final rooms = a.roomsAny ?? 0;
      if (_roomSet.isNotEmpty && !_roomSet.contains(rooms >= 3 ? 3 : rooms)) return false;
      // 전용 면적을 모르는 물건은 면적을 고르면 빠진다.
      if (_areaSet.isNotEmpty && !_areaSet.contains(a.areaBand)) return false;
      if (_maxMin != null && (a.minPrice ?? double.infinity) > _maxMin!) return false;
      // 감정가를 모르는(0) 물건은 감정가 상한을 고르면 빠진다.
      if (_maxApsl != null && !((a.appraisal ?? 0) > 0 && a.appraisal! <= _maxApsl!)) return false;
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
      _Opt(label, on, () {
        setState(() {
          tap();
          _show = 50;
        });
        _touch();
      }, color: color, small: small);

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
        final sameOwnerAsync = ref.watch(auctionSameOwnerProvider);
        _sameOwner = sameOwnerAsync.value ?? const {};
        final gus = {for (final a in all) if (a.gu != null) a.gu!}.toList()..sort();
        final marks = ref.watch(auctionMarksProvider).value ?? const <int, AuctionMark>{};
        final liveIds = {for (final a in all) a.id};
        int cnt(String s) => marks.entries.where((e) => e.value.status == s && liveIds.contains(e.key)).length;
        final byMark = _markSet.isNotEmpty;
        final list = _filter(all, marks);
        final withRights = all.where((a) => a.hasRights).length;
        // 세부 단계 칩: 경계 안 물건이 속한 앱 구역의 (종류, 단계)별 물건 수. (키, 글, 수, 조합설립 이후?)
        final stageCnt = <String, int>{};
        final stageInfo = <String, (String, bool, int)>{};
        // 단계 칩 숫자는 다른 조건(종류·구·가격·조합설립 뒤 빼기…)을 건 뒤, 그 구역만 고르고 그 칩만 눌렀을 때의 수다.
        // 모아·신통 경계 둘 다 안인 물건은 두 줄에 다 센다.
        for (final a in byMark ? const <MarketAuction>[] : _filter(all, marks, skipZone: true)) {
          for (final z in _zones) {
            final kind = _stageKindOf[z];
            if (kind == null || !a.zonePick(z, const {}, noUnion: _dropUnion(a))) continue;
            final s = a.zoneStage(kind);
            if (s == null) continue;
            final k = '$kind|${s.$2}';
            stageCnt[k] = (stageCnt[k] ?? 0) + 1;
            stageInfo[k] ??= (_stageName(kind, s.$2), _stageUnion(kind, s.$2), s.$2);
          }
        }
        // 고른 칩은 숫자가 0이 돼도 남긴다(안 보이면 풀 수가 없다).
        for (final k in _stages) {
          if (stageInfo.containsKey(k)) continue;
          final kind = k.split('|').first;
          final st = int.tryParse(k.split('|').last) ?? 0;
          stageCnt[k] = 0;
          stageInfo[k] = (_stageName(kind, st), _stageUnion(kind, st), st);
        }
        final stageKeys = [
          for (final k in stageCnt.keys) (k, stageInfo[k]!.$1, stageCnt[k]!, stageInfo[k]!.$2),
        ]..sort((x, y) => stageInfo[x.$1]!.$3.compareTo(stageInfo[y.$1]!.$3));
        // 모아·신통을 같이 고르면 칩이 한 줄에 섞여 보였다 — 종류마다 줄을 나눈다(2026-12-17 사용자).
        final stageRows = {
          for (final kind in const ['모아타운', '신통기획'])
            kind: [for (final s in stageKeys) if (s.$1.startsWith('$kind|')) s],
        };
        final curKey = FinderPresets.key(_snap());
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GlassCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _row('즐겨찾기', [
                for (final p in _presets.saved)
                  _PresetChip(p.name, FinderPresets.key(_canon(p.f)) == curKey, () => _apply(p.f), () => _deletePreset(p)),
                _Opt('+ 지금 조건 저장', false, _savePreset, color: AppColors.gold),
              ]),
              if (_presets.recent.isNotEmpty)
                _row('최근', [
                  for (final r in _presets.recent)
                    _Opt(_summary(r), FinderPresets.key(_canon(r)) == curKey, () => _apply(r),
                        color: AppColors.sky, small: true),
                ]),
              const Divider(height: 16, color: AppColors.border),
              _row('종류', [
                _chip('전체', _catSet.isEmpty, _catSet.clear),
                for (final c in _cats)
                  _chip(c == '다세대/빌라' ? '빌라' : c, _catSet.contains(c),
                      () => _catSet.contains(c) ? _catSet.remove(c) : _catSet.add(c)),
              ]),
              // 구는 25개라 칩으로 다 펼치면 너무 길다 — 고른 구만 칩(누르면 빠짐), 더할 구는 목록에서.
              _row('구', [
                _chip('서울 전체', _gus.isEmpty, _gus.clear),
                for (final g in [..._gus]..sort()) _chip(g, true, () => _gus.remove(g)),
                DropdownButton<String>(
                  value: null,
                  isDense: true,
                  hint: const Text('+ 구 추가', style: TextStyle(fontSize: AppFont.label)),
                  style: const TextStyle(fontSize: AppFont.label, color: AppColors.textPrimary),
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final g in gus)
                      if (!_gus.contains(g)) DropdownMenuItem(value: g, child: Text(g)),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _gus.add(v);
                      _show = 50;
                    });
                    _touch();
                  },
                ),
              ]),
              // «전체» = 모아 신통 경계 안 전부. 경계 밖은 안 나온다(2026-12-23 «신통모아 아닌데 왜 넣어놨어?»,
              // 12-28 «구역밖포함 필요없어»).
              _row('구역', [
                _chip('전체', _zones.isEmpty, () {
                  _zones.clear();
                  _stages.clear();
                }, color: AppColors.violet),
                for (final z in _zoneKeys)
                  _chip(z, _zones.contains(z), () {
                    if (_zones.remove(z)) {
                      _stages.removeWhere((k) => k.startsWith('${_stageKindOf[z]}|'));
                    } else {
                      _zones.add(z);
                    }
                  }, color: AppColors.violet),
              ]),
              for (final e in stageRows.entries)
                if (e.value.isNotEmpty)
                  _row(e.key == '모아타운' ? '모아 단계' : '신통 단계', [
                    for (final k in e.value)
                      _chip('${k.$2} ${k.$3}', _stages.contains(k.$1),
                          () => _stages.contains(k.$1) ? _stages.remove(k.$1) : _stages.add(k.$1),
                          color: k.$4 ? AppColors.rose : AppColors.violet, small: true),
                  ]),
              _row('방', [
                _chip('전체', _roomSet.isEmpty, _roomSet.clear),
                for (final r in const [1, 2, 3])
                  _chip(_roomText(r), _roomSet.contains(r),
                      () => _roomSet.contains(r) ? _roomSet.remove(r) : _roomSet.add(r)),
              ]),
              _row('면적', [
                _chip('전체', _areaSet.isEmpty, _areaSet.clear),
                for (var i = 0; i < MarketAuction.areaBands.length; i++)
                  _chip(MarketAuction.areaBands[i], _areaSet.contains(i),
                      () => _areaSet.contains(i) ? _areaSet.remove(i) : _areaSet.add(i)),
              ]),
              _row('최저가', [
                _chip('전체', _maxMin == null, () => _maxMin = null, color: AppColors.gold),
                for (final v in [1e8, 2e8, 3e8, 5e8])
                  _chip('${Won.compact(v)} 이하', _maxMin == v, () => _maxMin = v, color: AppColors.gold),
              ]),
              _row('감정가', [
                _chip('전체', _maxApsl == null, () => _maxApsl = null, color: AppColors.gold),
                for (final v in [1e8, 2e8, 3e8, 5e8])
                  _chip('${Won.compact(v)} 이하', _maxApsl == v, () => _maxApsl = v, color: AppColors.gold),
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
              // 조합설립인가 이후 빼기, 다물권 빼기는 단계 고르기가 아니라 입주권(조합원 자격) 거르기라 권리 줄에 둔다.
              // 전에는 «단계» 줄에 있어 모아 단계, 신통 단계 줄과 겹쳐 보였다(2026-12-28 사용자 «단계가 왜 있는거야??»).
              _row('권리', [
                _chip('인수 보증금 0만', _noAssume, () => _noAssume = !_noAssume, color: AppColors.primary),
                _chip('대지권 위반 선순위 빼기', _noRedFlag, () => _noRedFlag = !_noRedFlag,
                    color: AppColors.primary),
                _chip('조합설립인가 이후 빼기', _noUnion, () => _noUnion = !_noUnion, color: AppColors.rose),
                if (_noUnion)
                  _chip('국가 지자체 금융기관 경매는 남기기', _keepExempt, () => _keepExempt = !_keepExempt,
                      color: AppColors.primary),
                _chip('다물권 빼기', _noMulti, () => _noMulti = !_noMulti, color: AppColors.rose),
              ]),
              _row('정렬', [
                _chip('입찰일', _sort == _Sort.bid, () => _sort = _Sort.bid, color: AppColors.sky),
                _chip('최저가', _sort == _Sort.price, () => _sort = _Sort.price, color: AppColors.sky),
                _chip('최저가÷공주가', _sort == _Sort.toOfficial, () => _sort = _Sort.toOfficial,
                    color: AppColors.sky),
                _chip('시세−감정가', _sort == _Sort.gap, () => _sort = _Sort.gap, color: AppColors.sky),
              ]),
              const Divider(height: 16, color: AppColors.border),
              // 위 조건을 건 채로 볼 범위와, 내가 체크한 것만 따로 보는 줄을 나눴다(2026-12-28 사용자 «정리좀 해줘»).
              _row('상태', [
                for (final (m, label) in const [(_unmarked, '체크 안 한 것만'), ('패스 빼고', '패스 빼고'), ('전체', '전체')])
                  _chip(label, !byMark && _mark == m, () {
                    _markSet.clear();
                    _mark = m;
                  }, color: AppColors.sky),
              ]),
              _row('내 체크', [
                for (final s in AuctionMarks.statuses)
                  _chip('$s ${cnt(s)}', _markSet.contains(s),
                      () => _markSet.contains(s) ? _markSet.remove(s) : _markSet.add(s),
                      color: _markColor(s)),
              ]),
              if (byMark)
                const Padding(
                  padding: EdgeInsets.only(left: 64, bottom: 8),
                  child: Text('내 체크로 볼 때는 위 조건을 안 겁니다.',
                      style: TextStyle(fontSize: AppFont.caption, color: AppColors.textFaint)),
                ),
            ]),
          ),
          const Gap(12),
          Text(
            '${list.length}건 · 진행 중 ${all.length}건 중 · 임차인·등기 읽은 것 $withRights건',
            style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textSecondary),
          ),
          if (_noMulti && sameOwnerAsync.isLoading)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('소유자를 맞춰 보는 중이라 다물권은 아직 안 걸렀어요.',
                  style: TextStyle(fontSize: AppFont.caption, color: AppColors.gold)),
            ),
          if (_noAssume && withRights < all.length)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '«인수 보증금 0»은 행크에서 임차인·등기를 읽은 물건만 남습니다. '
                '아직 못 읽은 ${all.length - withRights}건은 인수액을 몰라 빠집니다.',
                style: const TextStyle(fontSize: AppFont.caption, color: AppColors.gold),
              ),
            ),
          const Gap(10),
          if (list.isEmpty)
            const EmptyState(icon: Icons.search_off_rounded, message: '조건에 맞는 물건이 없어요.')
          else ...[
            for (final a in list.take(_show))
              Padding(padding: const EdgeInsets.only(bottom: 10), child: _Card(a, _zones)),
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

/// 기준 단계 구역 안이면 «정비구역으로 지정됐나», 아니면 null.
/// 정비구역으로 지정·고시된 곳은 공주가 1억 이하여도 취득세 중과 예외가 안 된다(지방세법 시행령 28조의2 1호 단서).
bool? _pickZone(MarketAuction a) {
  if (a.unionDone(-1)) return null;
  for (var i = 0; i < a.zoneNames.length; i++) {
    final k = i < a.zoneKinds.length ? MarketAuction.zoneKey(a.zoneKinds[i]) : null;
    if (k == null || k == '가로') continue;
    if (k == '모아' || k == '신통') {
      // 앱 구역 단계가 지도 글보다 새롭다 — 맞는 앱 구역이 있으면 그 단계로만 본다.
      final j = a.appFor(a.zoneNames[i], k == '모아' ? '모아타운' : '신통기획');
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
          if (a.isShare) continue; // 지분 물건은 뺀다(2026-12-17 사용자)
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
              child: _Card(e.$1, const {}, shown: _allZones, extra: [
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
  // 공매는 행크 상세를 읽지 않는다(step_detail 은 경매만) — 권리는 공매재산명세서로 본다(2026-12-17).
  if (!a.hasRights) {
    return Pill(a.isPublicSale ? '공매: 명세서로 확인' : '권리 미확인', color: AppColors.textFaint);
  }
  if (a.assumeEst == null) return const Pill('인수 보증금 미상', color: AppColors.gold);
  if (a.assumeEst == 0) {
    return Pill(a.hugWaive ? '인수 0 (HUG 면제)' : '인수 0', color: AppColors.primary);
  }
  return Pill('인수 최대 ${Won.compact(a.assumeEst!)}', color: AppColors.rose);
}

/// 앱 구역 종류(모아타운·신통기획)의 단계 이름.
String _stageName(String kind, int st) =>
    (kind == '신통기획' ? Zone.sinStageLabels[st] : Zone.stageLabels[st]) ?? '미정';

/// 조합설립인가 이후 단계인지(모아 9+, 신통 8+).
bool _stageUnion(String kind, int st) => st >= (kind == '신통기획' ? 8 : 9);

/// 경매 찾기에 보이는 구역 종류. 재개발·재건축·가로는 지금 숨긴다.
const _shownZones = ['모아', '신통'];
const _allZones = ['모아', '신통', '재개발', '재건축', '가로'];

/// 카드에 붙일 구역 표시 (글, 조합설립인가 이후?). 고른 구역 종류([keys], 비면 모아·신통 전부)만.
///   지도 경계 안 → «모아 · 구역명 · 단계». 모아·신통 단계는 같은 종류 앱 구역이 가까이 있으면 그 단계.
///   경계 밖 물건에는 «근처» 구역을 붙이지 않는다(2026-12-17 반경 뺌).
List<(String, bool)> _zoneTags(MarketAuction a, Set<String> keys, List<String> shown) {
  bool want(String k) => shown.contains(k) && (keys.isEmpty || keys.contains(k));
  final out = <(String, bool)>[];
  final done = <String>{};
  for (var i = 0; i < a.zoneNames.length; i++) {
    final k = i < a.zoneKinds.length ? MarketAuction.zoneKey(a.zoneKinds[i]) : null;
    if (k == null || done.contains('$k|${a.zoneNames[i]}')) continue;
    var stage = i < a.zoneStages.length ? a.zoneStages[i] : '';
    var blocked = MarketAuction.stageTextUnionDone(stage);
    // 숨긴 종류(가로·재개발·재건축)도 조합설립인가 뒤면 보인다 — 모아타운 안 가로주택 조합이 실제 사업이라,
    // 숨기면 «모아 · 관리계획 승인»만 보이고 승계 제한이 가려진다(2026-12-17 대조동 호안빌).
    if (!want(k) && !blocked) continue;
    done.add('$k|${a.zoneNames[i]}');
    if (k == '모아' || k == '신통') {
      // 신통은 지도 재개발 단계가 앱보다 나아갔으면 그 단계(MarketAuction.zoneStage) — 경매 찾기 단계 칩과 같은 값.
      final s = a.zoneStage(k == '모아' ? '모아타운' : '신통기획');
      if (s != null) {
        stage = _stageName(k == '모아' ? '모아타운' : '신통기획', s.$2);
        blocked = _stageUnion(k == '모아' ? '모아타운' : '신통기획', s.$2);
      }
      done.add('$k|app');
    }
    if (RegExp(r'^PP\d+$').hasMatch(stage)) stage = '';
    out.add(([k, a.zoneNames[i], if (stage.isNotEmpty) stage].join(' · '), blocked));
  }
  return out;
}

class _Card extends ConsumerWidget {
  final MarketAuction a;
  /// 구역 칩에서 고른 것(모아·신통…). 비면 전부 보인다. 고른 종류의 구역만 카드에 보인다.
  final Set<String> keys;
  /// 배지 줄 맨 앞에 더 붙일 것(«공주가 1억 이하» 탭의 공매·중과 표시).
  final List<Widget> extra;
  /// 카드에 보일 구역 종류 — 경매 찾기는 모아·신통만, «공주가 1억 이하» 탭은 전부.
  final List<String> shown;
  const _Card(this.a, this.keys, {this.extra = const [], this.shown = _shownZones});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mark = ref.watch(auctionMarksProvider).value?[a.id];
    // 조합설립인가 뒤 물건만 — 그 전이면 승계 제한이 없어 따질 일이 없다.
    final exempt = a.unionDone(-1, keys) ? (ref.watch(auctionExemptionsProvider).value ?? const {})[a.id] : null;
    final same = ref.watch(auctionSameOwnerProvider).value?[a.id] ?? const <String>[];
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
          for (final z in _zoneTags(a, keys, shown))
            Pill(z.$1, color: z.$2 ? AppColors.rose : AppColors.violet),
          if (exempt != null)
            Pill(exemptionLabel(exempt),
                color: exempt.kind == MemberExempt.check ? AppColors.gold : AppColors.primary),
          if (same.isNotEmpty) Pill(sameOwnerLabel(same), color: AppColors.rose),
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
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    a.isPublicSale
                        ? '공매는 행크 상세를 읽지 않습니다. 온비드 공매재산명세서를 «공매분석 →»(권리분석 탭)에 올려 확인하세요.'
                        : '임차인·등기 상세를 아직 안 읽었습니다. 행크옥션에서 직접 보세요.',
                    style: const TextStyle(fontSize: AppFont.label, color: AppColors.gold)),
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
