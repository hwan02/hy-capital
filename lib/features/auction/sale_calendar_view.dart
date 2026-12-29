// 경공매 달력 — 정비구역(모아·신통) 안에 뜬 경매·공매 물건을 «매각기일»에 꽂아 본다.
//
// 종이 달력에 「2025-51160 신통 OO마을 2.44/1.95」로 적던 것을 그대로 옮겼다.
// 칸(물건)을 누르면 행크옥션으로 가고, 오른쪽 작은 태그를 누르면
// 관심·임장·입찰예정·패스를 단다. 위 칩으로 태그별로 추린다.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/calendar_link.dart' show isSameAuction, saleCaseNoOf, unionDoneLabel;
import '../../core/data/data_providers.dart';
import '../../core/data/mark_status.dart';
import '../../core/edit/builtin_crud.dart' show AddButton;
import '../../core/edit/field_spec.dart';
import '../../core/edit/plain_controller.dart';
import '../../core/edit/record_form.dart' show showRecordForm, confirmDelete;
import '../../core/format/formatters.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/save_key.dart';
import '../../models/models.dart';
import 'rights/rights_analysis_view.dart' show openGongmaeAnalysis;
import 'sale_review.dart';

const _accent = AppColors.gold;

/// 태그 → 색. 경매 찾기·공주가 1억 이하와 같은 한 벌(mark_status.dart). 순서가 곧 칩 순서다.
const kSaleTags = kMarkStatuses;
const _kTrack = kTrackStatus;

/// 행크옥션(hauction.co.kr — hankauction.com 이 아니다) 사건번호 검색 주소.
/// 사이트 검색창에 넣었을 때 실제로 가는 주소를 그대로 쓴다(2026-11-05 확인).
///   경매 2025타경9749     → /search/auction?unique_year=2025&unique_number=9749
///   공매 2026-10740-004   → /search/public-auction?unique_id=2026-10740-004
/// 경매는 법원을 안 가려서 같은 번호가 다른 법원에 있으면 두어 건이 같이 뜬다.
String hankSearchUrl(String caseNo, {String source = '경매'}) {
  const status = '&status=%EC%A0%84%EC%B2%B4%EB%B3%B4%EA%B8%B0'; // 전체보기
  final c = caseNo.trim();
  final m = RegExp(r'^(\d{4})\s*타경\s*(\d+)').firstMatch(c);
  if (m != null) {
    return 'https://www.hauction.co.kr/search/auction'
        '?unique_year=${m.group(1)}&unique_number=${m.group(2)}$status';
  }
  if (source == '공매' || RegExp(r'^\d{4}-\d+-\d+$').hasMatch(c)) {
    return 'https://www.hauction.co.kr/search/public-auction'
        '?unique_id=${Uri.encodeComponent(c)}$status';
  }
  return 'https://www.hauction.co.kr/search/auction'
      '?unique_year=&unique_number=${Uri.encodeComponent(c)}$status';
}

/// 행크옥션 앱 검색창에 붙여넣을 사건번호.
///   경매 2025타경9749   → «9749» — 앱은 연도를 따로 고르는 칸이라 번호만 넣는다.
///   공매 2026-10740-004 → 그대로 전부.
({String text, String? year}) hankCopyOf(String caseNo) {
  final c = caseNo.trim();
  final m = RegExp(r'^(\d{4})\s*타경\s*(\d+)').firstMatch(c);
  if (m != null) return (text: m.group(2)!, year: m.group(1));
  return (text: c, year: null);
}

/// 물건의 행크옥션 주소 — 적어 둔 링크가 있으면 그것, 없으면 사건번호 검색.
String hankUrlOf(SaleItem it) {
  final u = it.url?.trim();
  return (u == null || u.isEmpty)
      ? hankSearchUrl(it.caseNo, source: it.source)
      : u;
}

/// 달력에 꽂는 날. 경매는 매각기일 하루, 공매는 3일 입찰이라 사흘.
/// sale_date 는 공매의 입찰 «마감»일(온비드는 월 14시 ~ 수 17시)이다 — 앞 이틀을 더한다.
List<DateTime> saleDaysOf(SaleItem it) {
  final d = DateTime(it.saleDate.year, it.saleDate.month, it.saleDate.day);
  if (it.source != '공매') return [d];
  return [for (var i = 2; i >= 0; i--) DateTime(d.year, d.month, d.day - i)];
}

/// 공매 입찰 기간 한 줄 — «입찰 12/21 14시 ~ 12/23 17시».
String? gongmaePeriodNote(SaleItem it) {
  if (it.source != '공매') return null;
  final ds = saleDaysOf(it);
  final s = ds.first, e = ds.last;
  return '입찰 ${s.month}/${s.day} 14시 ~ ${e.month}/${e.day} 17시';
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 달력 칸 머리(날짜) 높이 · 공매 막대 높이 — 막대를 칸 위에 정확히 얹으려 고정한다.
const _dayHeadH = 20.0;
const _barH = 70.0;

/// 필터 칸 — 태그 이름이 아닌 두 가지.
///   보는 중: 관심·임장·입찰예정·추적을 한 번에(달력의 첫 화면).
///   미표시: 아직 아무 표시도 안 한 물건.
const _fWatch = '보는 중';
const _fNone = '미표시';
const _watchTags = {'관심', '임장', '입찰예정', _kTrack};

bool _matchTag(String? tag, String? f) => switch (f) {
      null => true,
      _fWatch => _watchTags.contains(tag),
      _fNone => tag == null,
      _ => tag == f,
    };

/// 상세 창 버튼 — 모두 같은 높이(44)·같은 모서리.
final _sheetBtn = OutlinedButton.styleFrom(
  minimumSize: const Size.fromHeight(44),
  foregroundColor: AppColors.textPrimary,
  side: const BorderSide(color: AppColors.border),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  textStyle: const TextStyle(fontSize: AppFont.label, fontWeight: FontWeight.w700),
);

/// 「오답노트」·「분석」 — 2026-12-16 사용자가 숨겼다. 켜면 달력 위 전환 버튼과
/// 물건 창의 오답노트 버튼이 돌아온다.
const _kShowReview = false;

/// 감정가·최저가를 종이 달력처럼 «억» 두 자리로. 348000000 → 3.48
String _eok(double v) => (v / 100000000).toStringAsFixed(2);

final _hankIdRe = RegExp(r'/search/auction/(\d+)');
final _caseItemRe = RegExp(r'\(\d+\)$');

/// 달력 칸마다 행크 물건을 찾아 조합설립인가 뒤면 그 구역 글을 단다(승계 제한 경고).
/// 칸 × 물건을 다 맞대면 느려서 행크 id·사건번호로 먼저 추린다.
Map<String, String> _unionMap(List<SaleItem> items, List<MarketAuction> auctions) {
  final byId = <int, MarketAuction>{};
  final byCase = <String, List<MarketAuction>>{};
  for (final a in auctions) {
    if (!a.unionDone(-1)) continue;
    byId[a.id] = a;
    (byCase[saleCaseNoOf(a).replaceFirst(_caseItemRe, '')] ??= []).add(a);
  }
  if (byId.isEmpty) return const {};
  final out = <String, String>{};
  for (final it in items) {
    final hid = _hankIdRe.firstMatch(it.url ?? '')?.group(1);
    final a = hid != null
        ? byId[int.parse(hid)]
        : byCase[it.caseNo.replaceFirst(_caseItemRe, '')]?.where((x) => isSameAuction(it, x)).firstOrNull;
    if (a != null) out[it.id] = unionDoneLabel(a);
  }
  return out;
}

class SaleCalendarView extends ConsumerStatefulWidget {
  const SaleCalendarView({super.key});

  @override
  ConsumerState<SaleCalendarView> createState() => _SaleCalendarViewState();
}

class _SaleCalendarViewState extends ConsumerState<SaleCalendarView> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  // 들어오면 «보는 중»(관심·임장·입찰예정)부터 — 내가 표시해 둔 것만 한 번에.
  String? _tagF = _fWatch; // null = 전체
  int _mode = 0; // 0 달력 · 1 오답노트 · 2 분석

  /// «추적» 사건번호 → 처음 추적을 단 회차의 매각기일(build 에서 채운다).
  Map<String, DateTime> _tracked = const {};

  /// 칸 id → 조합설립인가 뒤 구역 글(build 에서 채운다). 달력 칸은 구역 이름만 있어
  /// 모아 «관리지역고시» 안 가로주택 조합설립인가가 안 보였다
  /// (2026-12-17 사용자 «2026타경101255 조합설립인가 났는데??» — 봉천동 41-695(A4) 가로주택).
  Map<String, String> _union = const {};

  /// 칸의 태그. 유찰되면 다음 회차는 태그 없는 새 칸으로 들어오니(0075처럼 유찰분 다음 회차를 넣는다),
  /// 같은 사건의 앞 회차에 «추적»을 달았으면 뒤 회차도 «추적»으로 본다. 직접 단 태그가 먼저다.
  String? _tagOf(SaleItem it) {
    if (it.tag != null) return it.tag;
    final since = _tracked[it.caseNo];
    return since != null && it.saleDate.isAfter(since) ? _kTrack : null;
  }

  // 글꼴이 늦게 오면(이모지 등) 글자 폭이 바뀐다. Flutter 가 그때 IntrinsicHeight 용
  // 높이 캐시를 안 지워서 주(週) 칸이 잘렸다 — 글꼴이 바뀌면 주 줄을 새로 만든다.
  int _fontEpoch = 0;
  void _onFonts() {
    if (mounted) setState(() => _fontEpoch++);
  }

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_onFonts);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_onFonts);
    super.dispose();
  }

  bool _inMonth(SaleItem it, DateTime m) =>
      saleDaysOf(it).any((d) => d.year == m.year && d.month == m.month);

  /// 달력 맨 위(첫 달 머리줄)의 스크롤 위치 — build 에서 채운다.
  double _calTop = 0;

  /// 달 넘기기 — [m]을 맨 위 달로. 밑으로 내려 다음 달을 보다 눌렀으면 달력 맨 위로 올린다.
  void _go(DateTime m) {
    setState(() => _month = DateTime(m.year, m.month));
    final pos = Scrollable.maybeOf(context)?.position;
    if (pos != null && pos.pixels > _calTop) pos.jumpTo(_calTop);
  }

  // ── 폰 목록: 들어오면 오늘 줄로 ──
  // 폰은 날짜별 목록이라 달 초부터 하나하나 내려야 오늘이 나왔다
  // (2026-12-29 사용자 «오늘날짜로 자동 스크롤 위치 지정이 안되고 하나하나 내려서 봐야»).
  // 오늘(없으면 다음 기일) 줄 앞에 높이 0 표시를 두고 그 자리로 내린다.
  // 목록은 보이는 줄만 만들어서 처음 잰 자리는 어림이다. 내린 뒤 다시 재서 맞을 때까지 몇 번 고친다.
  final _todayKey = GlobalKey();
  bool _wantToday = true;
  bool _todayQueued = false;
  int _todayTries = 0;

  void _queueToday() {
    if (!_wantToday || _todayQueued) return;
    _todayQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _todayQueued = false;
      _scrollToToday();
    });
  }

  void _scrollToToday() {
    if (!mounted || !_wantToday) return;
    final box = _todayKey.currentContext?.findRenderObject();
    final pos = Scrollable.maybeOf(context)?.position;
    final vp = box == null ? null : RenderAbstractViewport.maybeOf(box);
    if (box == null || pos == null || vp == null || !box.attached) {
      _wantToday = false;
      return;
    }
    // 달 머리줄이 위에 붙어 줄을 가리는 만큼은 SliverMainAxisGroup 이 이미 빼 준다.
    final to = vp
        .getOffsetToReveal(box, 0)
        .offset
        .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final off = (to - pos.pixels).abs() >= 1;
    if (off) pos.jumpTo(to);
    if (!off || ++_todayTries >= 6) {
      _wantToday = false;
      _todayTries = 0;
      return;
    }
    // 내리면서 그 사이 줄이 실제 높이로 그려졌다 — 다음 프레임에 다시 잰다.
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToToday());
  }

  Future<void> _patch(SaleItem it, Map<String, dynamic> patch) async {
    try {
      await ref
          .read(supabaseProvider)
          .from('sale_items')
          .update(patch)
          .eq('id', it.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('저장 실패 — $e'), backgroundColor: AppColors.rose),
      );
      return;
    }
    ref.invalidate(saleItemsProvider);
  }

  /// 행크옥션 열기 — 적어 둔 링크 또는 사건번호 검색 결과(웹).
  Future<void> _open(SaleItem it) async {
    final ok = await launchUrl(
      Uri.parse(hankUrlOf(it)),
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_blank',
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('링크를 열지 못했어요')));
    }
  }

  /// 사건번호 복사 — 행크옥션 앱은 바깥 링크를 안 받는다(com.hank.hankauction 에
  /// intent:// 로 지정해도 웹으로 떨어졌다, 2026-11-06 폴드에서 확인). 앱에서 붙여넣기.
  /// 경매는 연도를 빼고 번호만(앱이 연도를 따로 고른다), 공매는 전부.
  Future<void> _copyCase(SaleItem it) async {
    final c = hankCopyOf(it.caseNo);
    await Clipboard.setData(ClipboardData(text: c.text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(c.year == null
            ? '«${c.text}» 복사됨 — 행크옥션 앱 검색창에 붙여넣기'
            : '«${c.text}» 복사됨 — 행크옥션 앱에서 연도 ${c.year} 고르고 붙여넣기')));
  }

  /// 사건번호 전부 복사 — «2025타경12914(2)» 그대로(법원 사이트·메모·문자용).
  Future<void> _copyFull(SaleItem it) async {
    final t = it.caseNo.trim();
    await Clipboard.setData(ClipboardData(text: t));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('«$t» 복사됨')));
  }

  /// 물건 상세 — 정보·태그·메모·링크 한 창에서. 행크옥션 열기와 삭제도 여기서.
  Future<void> _editTag(SaleItem it) async {
    var tag = _tagOf(it);
    final memo = PlainController(text: it.memo ?? '');
    final url = PlainController(text: it.url ?? '');
    var copied = false;
    final r = await showDialog<String>(
      context: context,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setS) => AlertDialog(
          backgroundColor: AppColors.surface,
          // 폰에서 좌우 여백이 커서 창이 좁았다 — 16 만 남긴다.
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          // 제목 옆 복사 = 사건번호 «전부»(2025타경12914(2) 그대로). 아래 «사건번호 복사»는
          // 행크옥션 앱 검색칸용으로 번호만(12914) 넣는다.
          title: Row(children: [
            Expanded(
              child: Text(
                '${it.zone} · ${it.caseNo}',
                style: const TextStyle(fontSize: AppFont.section),
              ),
            ),
            // 스낵바는 창 뒤에 깔려 안 보인다 — 아이콘을 잠깐 체크로 바꿔 «됐다»를 보인다.
            IconButton(
              tooltip: '사건번호 전체 복사',
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                await _copyFull(it);
                setS(() => copied = true);
                await Future<void>.delayed(const Duration(milliseconds: 1500));
                if (dctx.mounted) setS(() => copied = false);
              },
              icon: Icon(
                copied ? Icons.check_rounded : Icons.copy_rounded,
                size: 18,
                color: copied ? AppColors.primary : null,
              ),
            ),
          ]),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_union[it.id] != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Pill('승계 제한: ${_union[it.id]}', color: AppColors.rose),
                  ),
                  const Gap(8),
                ],
                if ((it.address ?? '').isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      it.address!,
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                const Gap(6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${it.source == '공매' ? '입찰 ${Dates.md(saleDaysOf(it).first)} ~ ' : ''}'
                    '${Dates.ymd(it.saleDate)} ${Dates.dday(it.saleDate)} · '
                    '감정 ${Won.compact(it.appraisal)} / 최저 ${Won.compact(it.minPrice)}'
                    '${it.fails > 0 ? ' · 유찰 ${it.fails}' : ''}'
                    '${(it.kind ?? '').isNotEmpty ? ' · ${it.kind}' : ''} · ${it.source}',
                    style: const TextStyle(
                      fontSize: AppFont.label,
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Gap(10),
                // 버튼·태그는 한 줄씩, 칸마다 같은 높이·같은 폭(크기가 제각각이었다).
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: _sheetBtn,
                      onPressed: () => _copyCase(it),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('사건번호 복사'),
                    ),
                  ),
                  const Gap(8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: _sheetBtn,
                      onPressed: () => _open(it),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('웹으로 열기'),
                    ),
                  ),
                ]),
                // 공매는 명세서로 권리분석 — 지금 고친 태그·메모도 저장하고 공매분석 탭으로 간다.
                if (it.source == '공매') ...[
                  const Gap(8),
                  OutlinedButton.icon(
                    style: _sheetBtn.copyWith(
                      foregroundColor: const WidgetStatePropertyAll(AppColors.violet),
                      side: const WidgetStatePropertyAll(BorderSide(color: AppColors.violet)),
                    ),
                    onPressed: () => Navigator.pop(dctx, 'rights'),
                    icon: const Icon(Icons.policy_rounded, size: 18),
                    label: const Text('공매분석'),
                  ),
                ],
                // 오답노트 — 예상·결과·왜·다시 보기. 지금 고친 태그·메모도 같이 저장하고 연다.
                if (_kShowReview) ...[
                const Gap(8),
                OutlinedButton.icon(
                  style: _sheetBtn.copyWith(
                    foregroundColor: const WidgetStatePropertyAll(_accent),
                    side: const WidgetStatePropertyAll(BorderSide(color: _accent)),
                  ),
                  onPressed: () => Navigator.pop(dctx, 'note'),
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: Text(it.isSold
                      ? '오답노트 · 낙찰 ${Won.compact(it.soldPrice!)}'
                          '${it.soldRate != null ? ' (${(it.soldRate! * 100).toStringAsFixed(1)}%)' : ''}'
                      : it.hasNote
                          ? '오답노트 보기'
                          : '오답노트 쓰기 — 예상 낙찰가부터'),
                ),
                ],
                const Gap(14),
                Row(children: [
                  for (final e in kSaleTags.entries) ...[
                    if (e.key != kSaleTags.keys.first) const Gap(6),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () =>
                            setS(() => tag = tag == e.key ? null : e.key),
                        child: Container(
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: tag == e.key
                                ? e.value.withValues(alpha: 0.22)
                                : AppColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: tag == e.key ? e.value : AppColors.border),
                          ),
                          // 다섯 칸이라 폰 폭에서 «입찰예정»이 넘친다 — 넘치면 줄인다.
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(e.key,
                                style: TextStyle(
                                  fontSize: AppFont.label,
                                  fontWeight: FontWeight.w800,
                                  color: tag == e.key
                                      ? e.value
                                      : AppColors.textSecondary,
                                )),
                          ),
                        ),
                      ),
                    ),
                  ],
                ]),
                const Gap(14),
                TextField(
                  controller: memo,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '메모',
                    prefixIcon: Icon(Icons.notes_rounded, size: 20),
                  ),
                ),
                const Gap(10),
                TextField(
                  controller: url,
                  decoration: const InputDecoration(
                    labelText: '행크옥션 링크',
                    hintText: '비우면 사건번호로 검색',
                    prefixIcon: Icon(Icons.link_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ),
          // Spacer(Expanded)는 actions(OverflowBar) 안에서 못 쓴다 — 회색 깨진 창.
          // 아래 세 버튼도 같은 높이 한 줄로 — 삭제 · 취소 · 저장.
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          actions: [
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  style: _sheetBtn.copyWith(
                    foregroundColor:
                        const WidgetStatePropertyAll(AppColors.rose),
                  ),
                  onPressed: () => Navigator.pop(dctx, 'delete'),
                  child: const Text('삭제'),
                ),
              ),
              const Gap(8),
              Expanded(
                child: OutlinedButton(
                  style: _sheetBtn,
                  onPressed: () => Navigator.pop(dctx),
                  child: const Text('취소'),
                ),
              ),
              const Gap(8),
              Expanded(
                child: SaveKey(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      textStyle: const TextStyle(
                          fontSize: AppFont.label, fontWeight: FontWeight.w800),
                      backgroundColor: _accent,
                      foregroundColor: const Color(0xFF2A1D00),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.pop(dctx, 'save'),
                    child: const Text('저장'),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
    if (!mounted || r == null) return;
    if (r == 'delete') {
      if (!await confirmDelete(context, name: '${it.zone} ${it.caseNo}')) {
        return;
      }
      await ref
          .read(supabaseProvider)
          .from('sale_items')
          .delete()
          .eq('id', it.id);
      ref.invalidate(saleItemsProvider);
      return;
    }
    final m = memo.text.trim();
    final u = url.text.trim();
    final patch = {
      'tag': tag,
      'memo': m.isEmpty ? null : m,
      'url': u.isEmpty ? null : u,
    };
    final changed = tag != it.tag ||
        patch['memo'] != it.memo ||
        patch['url'] != it.url;
    if (changed) await _patch(it, patch);
    if (tag != it.tag) _linkMark(it, tag);
    if (r == 'note' && mounted) await openSaleReview(context, ref, it);
    if (r == 'rights' && mounted) await openGongmaeAnalysis(ref, caseNo: it.caseNo);
  }

  /// 달력에서 바꾼 태그 → 경매 찾기·공주가 1억 이하의 표시(auction_marks)도 같게.
  /// 반대 방향(찾기 → 달력)은 AuctionMarks._linkCalendar. 여기서 넘길 땐 달력을 다시 건드리지 않는다.
  /// 태그를 지웠으면 찾기 표시가 지운 태그와 같을 때만 지운다. 행크 목록에 없는 칸(직접 넣은 것)은 넘기지 않는다.
  /// 경매 목록·표시를 아직 안 불러왔으면 기다린다. 전에는 이미 불러온 것만 봐서, 달력만 열고 단 태그가
  /// 찾기에 안 넘어갔다(2026-12-17 사용자 «패스한곳인데 경매찾기에서는 또 나오고», 80건). 놓친 것은 매시
  /// 동기화 step_marks_from_calendar 가 메운다.
  Future<void> _linkMark(SaleItem it, String? tag) async {
    final List<MarketAuction> all;
    try {
      all = await ref.read(marketAuctionsProvider.future);
      await ref.read(auctionMarksProvider.future);
    } catch (e) {
      debugPrint('찾기 표시 연동 실패 — $e');
      return;
    }
    if (!mounted) return;
    final a = all.where((x) => isSameAuction(it, x)).firstOrNull;
    if (a == null) return;
    final marks = ref.read(auctionMarksProvider.notifier);
    final cur = ref.read(auctionMarksProvider).value?[a.id]?.status;
    if (tag == null && cur != it.tag) return;
    if (tag == cur) return;
    marks.setStatus(a.id, tag, calendar: false).catchError((Object e) => debugPrint('찾기 표시 연동 실패 — $e'));
  }

  static const _fields = [
    FieldSpec(key: 'zone', label: '구역', type: FieldType.text, required: true),
    FieldSpec(
      key: 'case_no',
      label: '사건·관리번호',
      type: FieldType.text,
      required: true,
    ),
    FieldSpec(
      key: 'source',
      label: '종류',
      type: FieldType.select,
      required: true,
      options: ['경매', '공매'],
    ),
    FieldSpec(
      key: 'sale_date',
      label: '매각기일·입찰마감',
      type: FieldType.date,
      required: true,
    ),
    FieldSpec(key: 'kind', label: '물건종류 (다세대·오피스텔 …)', type: FieldType.text),
    FieldSpec(key: 'appraisal', label: '감정가', type: FieldType.money),
    FieldSpec(key: 'min_price', label: '최저가', type: FieldType.money),
    FieldSpec(key: 'fails', label: '유찰 횟수', type: FieldType.number),
    FieldSpec(key: 'address', label: '주소', type: FieldType.text),
    FieldSpec(key: 'url', label: '행크옥션 링크', type: FieldType.text),
  ];

  Future<void> _add() async {
    final v = await showRecordForm(
      context,
      title: '경공매 물건 추가',
      fields: _fields,
      accent: _accent,
      initial: {
        'source': '경매',
        'sale_date': _month.toIso8601String().substring(0, 10),
      },
    );
    if (v == null || !mounted) return;
    final sb = ref.read(supabaseProvider);
    try {
      await sb.from('sale_items').insert({
        ...v,
        'appraisal': v['appraisal'] ?? 0,
        'min_price': v['min_price'] ?? 0,
        'fails': v['fails'] ?? 0,
        'user_id': sb.auth.currentUser!.id,
      });
    } catch (e) {
      if (!mounted) return;
      // 409 — 같은 사건·주소·매각기일 칸이 이미 있다(유일 조건 0075).
      // 날 에러 대신 무엇이 겹쳤는지 알려 준다. 다음 회차면 매각기일을 바꿔 넣는다.
      final dup = e is PostgrestException && e.code == '23505';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(dup
              ? '이미 있는 칸이에요 — ${v['case_no']} · ${v['sale_date']} (다음 회차면 매각기일을 바꿔서 넣어요)'
              : '추가 실패 — $e'),
          backgroundColor: AppColors.rose,
        ),
      );
      if (dup) ref.invalidate(saleItemsProvider);
      return;
    }
    ref.invalidate(saleItemsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(saleItemsProvider);
    // 이 화면은 sliver 다(ModulePage.slivers) — 한 달 200건을 한꺼번에 그리면
    // 폰에서 들어올 때마다 1초씩 멈췄다. 보이는 줄만 만든다(2026-11-11).
    return async.when(
      loading: () => SliverToBoxAdapter(child: AsyncStatus.loading()),
      error: (e, st) => SliverToBoxAdapter(child: AsyncStatus.error(e, st)),
      data: (all) {
        final tracked = <String, DateTime>{};
        for (final it in all) {
          if (it.tag != _kTrack) continue;
          final d = tracked[it.caseNo];
          if (d == null || it.saleDate.isBefore(d)) tracked[it.caseNo] = it.saleDate;
        }
        _tracked = tracked;
        _union = _unionMap(all, ref.watch(marketAuctionsProvider).value ?? const []);
        // 맨 위 달부터 물건이 있는 마지막 달까지 — 밑으로 내리면 다음 달이 이어진다.
        var lastMonth = _month;
        for (final it in all) {
          final d = saleDaysOf(it).last;
          final m = DateTime(d.year, d.month);
          if (m.isAfter(lastMonth)) lastMonth = m;
        }
        final months = [
          for (var m = _month;
              !m.isAfter(lastMonth) && m.difference(_month).inDays < 180;
              m = DateTime(m.year, m.month + 1))
            m,
        ];
        final rangeItems = all
            .where((it) => months.any((m) => _inMonth(it, m)))
            .toList();
        int cnt(String? t) =>
            rangeItems.where((it) => _matchTag(_tagOf(it), t)).length;
        final today = DateTime.now();
        final todo = all
            .where((it) => reviewStageOf(it, today)?.needsAction ?? false)
            .length;
        final toggle = Row(children: [
          _modeBtn('달력', Icons.calendar_month_rounded, _mode == 0,
              () => setState(() {
                    if (_mode != 0) _wantToday = true;
                    _mode = 0;
                  })),
          const Gap(6),
          _modeBtn(todo > 0 ? '오답노트 $todo' : '오답노트',
              Icons.edit_note_rounded, _mode == 1,
              () => setState(() => _mode = 1)),
          const Gap(6),
          _modeBtn('분석', Icons.insights_rounded, _mode == 2,
              () => setState(() => _mode = 2)),
        ]);
        if (_mode != 0) {
          return SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                toggle,
                const Gap(14),
                if (_mode == 1)
                  SaleReviewView(items: all)
                else
                  SaleAnalysisView(items: all),
              ],
            ),
          );
        }
        // ── 태그 필터 ── 아래 이어지는 달 전부에 건다.
        final chips = Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _chip(_fWatch, '$_fWatch ${cnt(_fWatch)}', _accent),
            _chip(null, '전체 ${cnt(null)}', _accent),
            for (final e in kSaleTags.entries)
              _chip(e.key, '${e.key} ${cnt(e.key)}', e.value),
            _chip(_fNone, '$_fNone ${cnt(_fNone)}', AppColors.textSecondary),
          ],
        );
        return SliverLayoutBuilder(
          builder: (context, c) {
            _calTop = c.precedingScrollExtent;
            final wide = c.crossAxisExtent >= 720;
            // 폰 목록에서 내려갈 줄 — 오늘, 오늘 물건이 없으면 다음 기일.
            // 첫 달 맨 첫 줄이면 이미 보이니 안 내린다.
            DateTime? target;
            if (!wide && _wantToday) {
              final t0 = DateTime(today.year, today.month, today.day);
              for (final m in months) {
                for (final it in all) {
                  if (!_inMonth(it, m) || !_matchTag(_tagOf(it), _tagF)) continue;
                  final k = _dayKey(it, m);
                  if (!k.isBefore(t0) && (target == null || k.isBefore(target))) {
                    target = k;
                  }
                }
                if (target != null) break;
              }
            }
            if (target == null) {
              _wantToday = false;
            } else {
              _queueToday();
            }
            return SliverMainAxisGroup(
              slivers: [
                if (_kShowReview)
                  SliverToBoxAdapter(
                    child: Column(children: [toggle, const Gap(12)]),
                  ),
                for (final m in months)
                  Builder(
                    builder: (_) {
                      final first = m == months.first;
                      final monthItems = all
                          .where((it) => _inMonth(it, m))
                          .toList();
                      final shown = monthItems
                          .where((it) => _matchTag(_tagOf(it), _tagF))
                          .toList();
                      return SliverMainAxisGroup(
                        slivers: [
                          // 달 머리줄은 그 달을 내리는 동안 위에 붙어 있다 — 어디서든 좌우를 누른다.
                          PinnedHeaderSliver(
                            child: _monthHead(
                              m,
                              monthItems.length,
                              first: first,
                            ),
                          ),
                          if (first)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: chips,
                              ),
                            ),
                          if (shown.isEmpty)
                            SliverToBoxAdapter(
                              child: first
                                  ? EmptyState(
                                      icon: Icons.calendar_month_rounded,
                                      message: monthItems.isEmpty
                                          ? '이 달엔 물건이 없어요 — 「물건 추가」로 넣거나 다른 달을 보세요'
                                          : _tagF == _fWatch
                                          ? '이 달엔 보는 중인 물건이 없어요 — 「전체」에서 물건을 눌러 관심·임장·입찰예정으로 표시하세요'
                                          : '이 달엔 「$_tagF」 물건이 없어요',
                                    )
                                  : Text(
                                      monthItems.isEmpty
                                          ? '이 달엔 물건이 없어요'
                                          : '이 달엔 「${_tagF ?? '전체'}」 물건이 없어요',
                                      style: const TextStyle(
                                        fontSize: AppFont.body,
                                        color: AppColors.textFaint,
                                      ),
                                    ),
                            )
                          else if (wide)
                            _monthGrid(shown, c.crossAxisExtent, m)
                          else
                            _dayList(shown, m, target: target, first: first),
                          if (m != months.last)
                            const SliverToBoxAdapter(child: Gap(28)),
                        ],
                      );
                    },
                  ),
              ],
            );
          },
        );
      },
    );
  }

  /// 달 머리줄 — ‹ 2027년 1월 › 건수. 폰 폭에서는 줄을 바꾼다(Wrap).
  Widget _monthHead(DateTime m, int n, {required bool first}) {
    return Container(
      color: AppColors.bg, // 붙어 있는 동안 밑으로 지나가는 칸을 가린다
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 2,
              children: [
                IconButton(
                  tooltip: '지난달',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => _go(DateTime(m.year, m.month - 1)),
                ),
                Text(
                  '${m.year}년 ${m.month}월',
                  style: const TextStyle(
                    fontSize: AppFont.title,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                IconButton(
                  tooltip: '다음 달',
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => _go(DateTime(m.year, m.month + 1)),
                ),
                Text(
                  '$n건',
                  style: const TextStyle(
                    fontSize: AppFont.section,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (first) AddButton(color: _accent, onTap: _add, label: '물건 추가'),
        ],
      ),
    );
  }

  /// 「달력 | 오답노트」 — 같은 폭 두 칸.
  Widget _modeBtn(String label, IconData icon, bool on, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? _accent.withValues(alpha: 0.18) : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? _accent : AppColors.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: on ? _accent : AppColors.textSecondary),
            const Gap(6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFont.label,
                  fontWeight: FontWeight.w800,
                  color: on ? _accent : AppColors.textSecondary,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _chip(String? v, String label, Color c) {
    final on = _tagF == v;
    return InkWell(
      // 칩은 맨 위에 있다 — 올라와서 바꿨으면 바뀐 목록에서도 오늘 줄로 다시 내린다.
      onTap: () => setState(() {
        _tagF = v;
        _wantToday = true;
      }),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: on ? c.withValues(alpha: 0.18) : Colors.transparent,
          border: Border.all(
            color: on ? c : AppColors.border,
            width: on ? 1.4 : 1,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: on ? c : AppColors.textSecondary,
            fontSize: AppFont.label,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  // ── 넓은 화면: 종이 달력처럼 주 단위 격자(월~금, 주말은 물건이 있을 때만) ──
  Widget _monthGrid(List<SaleItem> items, double width, DateTime m) {
    // 하루짜리(경매)는 칸 안에, 여러 날(공매 3일 입찰)은 주 위에 걸친 막대 하나로.
    final byDay = <int, List<SaleItem>>{};
    final spans = <SaleItem>[];
    var hasWeekend = false;
    for (final it in items) {
      final ds = saleDaysOf(it);
      if (ds.length > 1) spans.add(it);
      for (final d in ds) {
        if (d.year != m.year || d.month != m.month) continue;
        if (ds.length == 1) byDay.putIfAbsent(d.day, () => []).add(it);
        if (d.weekday >= 6) hasWeekend = true;
      }
    }
    final first = DateTime(m.year, m.month, 1);
    final daysInMonth = DateTime(m.year, m.month + 1, 0).day;
    final cols = hasWeekend ? 7 : 5;
    const gap = 6.0;
    final w = (width - gap * (cols - 1)) / cols;
    final today = DateTime.now();

    // 월요일 시작 주 단위로 자른다.
    final weeks = <List<DateTime?>>[];
    var cur = first.subtract(Duration(days: first.weekday - 1));
    while (!cur.isAfter(DateTime(m.year, m.month, daysInMonth))) {
      weeks.add([
        for (var i = 0; i < cols; i++)
          (() {
            final d = cur.add(Duration(days: i));
            return d.month == m.month ? d : null;
          })(),
      ]);
      cur = cur.add(const Duration(days: 7));
    }
    const names = ['월', '화', '수', '목', '금', '토', '일'];

    // 주(週)마다 한 줄 — 화면에 걸친 주만 만든다.
    return SliverList.list(
      children: [
        Row(
          children: [
            for (var i = 0; i < cols; i++)
              SizedBox(
                width: w + (i < cols - 1 ? gap : 0),
                child: Text(
                  names[i],
                  style: TextStyle(
                    fontSize: AppFont.label,
                    fontWeight: FontWeight.w700,
                    color: i >= 5 ? AppColors.rose : AppColors.textFaint,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (final week in weeks)
          if (week.any((d) => d != null))
            Builder(builder: (_) {
              // 이 주에 걸친 공매 막대 — 몇 번째 칸부터 몇 번째 칸까지.
              final bars = <(SaleItem, int, int)>[];
              for (final it in spans) {
                final on = [
                  for (var i = 0; i < cols; i++)
                    if (week[i] != null &&
                        saleDaysOf(it).any((d) => _sameDay(d, week[i]!)))
                      i,
                ];
                if (on.isNotEmpty) bars.add((it, on.first, on.last));
              }
              const lane = _barH + 5;
              return Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: Stack(
                  children: [
                    // 한 주의 칸 높이를 맞추려 stretch — 세로가 무한인 Column 안이라
                    // IntrinsicHeight 로 높이를 먼저 잰다(없으면 h=Infinity 로 터진다).
                    IntrinsicHeight(
                      key: ValueKey(_fontEpoch),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < cols; i++) ...[
                            SizedBox(
                              width: w,
                              child: week[i] == null
                                  ? const SizedBox.shrink()
                                  : _dayCell(
                                      week[i]!,
                                      byDay[week[i]!.day] ?? const [],
                                      isToday: _sameDay(week[i]!, today),
                                      // 막대가 지나가는 칸은 그 자리를 비워 둔다.
                                      reserve: bars.any(
                                        (b) => b.$2 <= i && i <= b.$3,
                                      )
                                          ? bars.length * lane
                                          : 0,
                                    ),
                            ),
                            if (i < cols - 1) const SizedBox(width: gap),
                          ],
                        ],
                      ),
                    ),
                    for (var k = 0; k < bars.length; k++)
                      Positioned(
                        left: bars[k].$2 * (w + gap) + 8,
                        width:
                            (bars[k].$3 - bars[k].$2 + 1) * (w + gap) - gap - 16,
                        top: 8 + _dayHeadH + 6 + k * lane,
                        height: _barH,
                        // 달이 바뀌는 주엔 막대가 한 칸뿐일 수 있다 — 넘치면 자른다.
                        child: Container(
                          clipBehavior: Clip.hardEdge,
                          // 막대 밑으로 칸 테두리가 비치지 않게 바탕을 깐다.
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: _itemChip(
                            bars[k].$1,
                            dim: saleDaysOf(bars[k].$1).last.isBefore(
                              DateTime(today.year, today.month, today.day),
                            ),
                            span: true,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }),
      ],
    );
  }

  /// [reserve] — 주 위에 걸친 공매 막대가 지나갈 자리(높이).
  Widget _dayCell(
    DateTime d,
    List<SaleItem> items, {
    required bool isToday,
    double reserve = 0,
  }) {
    final past = d.isBefore(
      DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day),
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: items.isEmpty
            ? AppColors.surface.withValues(alpha: 0.5)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isToday ? _accent : AppColors.border,
          width: isToday ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: _dayHeadH, // 막대를 칸 위에 맞춰 얹으려 머리 높이를 고정한다
            child: Row(
            children: [
              Text(
                '${d.day}',
                style: TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: FontWeight.w800,
                  color: isToday
                      ? _accent
                      : (past ? AppColors.textFaint : AppColors.textSecondary),
                ),
              ),
              if (items.isNotEmpty) ...[
                const Gap(6),
                Text(
                  '${items.length}',
                  style: const TextStyle(
                    fontSize: AppFont.caption,
                    color: AppColors.textFaint,
                  ),
                ),
              ],
            ],
            ),
          ),
          const Gap(6),
          if (reserve > 0) SizedBox(height: reserve),
          for (final it in items) ...[_itemChip(it, dim: past), const Gap(5)],
        ],
      ),
    );
  }

  // ── 좁은 화면(폰): 날짜별 목록 ──
  // 날짜 머리와 물건을 한 줄씩 펴서, 화면에 보이는 줄만 만든다.
  /// 폰 목록에서 물건이 들어가는 날 — 공매는 3일 입찰이지만 목록엔 한 번, 이 달 안의 첫날에
  /// (기간은 칸에 적는다).
  DateTime _dayKey(SaleItem it, DateTime m) => saleDaysOf(it).firstWhere(
        (d) => d.year == m.year && d.month == m.month,
        orElse: () => it.saleDate,
      );

  /// [target] — 들어오면 내려갈 날. 이 달에 있으면 그 날 줄 앞에 높이 0 표시(_todayKey)를 둔다.
  /// 첫 달 맨 첫 줄이면 이미 보이니 두지 않는다.
  Widget _dayList(List<SaleItem> items, DateTime m,
      {DateTime? target, bool first = false}) {
    final days = <DateTime, List<SaleItem>>{};
    for (final it in items) {
      days.putIfAbsent(_dayKey(it, m), () => []).add(it);
    }
    final keys = days.keys.toList()..sort();
    const names = ['월', '화', '수', '목', '금', '토', '일'];
    final rows = <Object>[
      for (final d in keys) ...[d, ...days[d]!],
    ];
    final cut = target == null ? -1 : rows.indexOf(target);
    if (cut > 0 || (cut == 0 && !first)) {
      return SliverMainAxisGroup(slivers: [
        SliverList.builder(itemCount: cut, itemBuilder: (_, i) => _dayRow(rows, days, names, i)),
        SliverToBoxAdapter(child: SizedBox(key: _todayKey, height: 0)),
        SliverList.builder(
          itemCount: rows.length - cut,
          itemBuilder: (_, i) => _dayRow(rows, days, names, cut + i),
        ),
      ]);
    }
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (_, i) => _dayRow(rows, days, names, i),
    );
  }

  Widget _dayRow(List<Object> rows, Map<DateTime, List<SaleItem>> days,
      List<String> names, int i) {
    final r = rows[i];
    if (r is SaleItem) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: _itemChip(r, span: true),
      );
    }
    final d = r as DateTime;
    return Padding(
      padding: EdgeInsets.only(top: i == 0 ? 0 : 10, bottom: 8),
      child: Row(
        children: [
          Text(
            '${d.month}.${d.day} (${names[d.weekday - 1]})',
            style: const TextStyle(
              fontSize: AppFont.section,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Gap(8),
          Text(
            Dates.dday(d),
            style: const TextStyle(
              fontSize: AppFont.label,
              color: AppColors.textSecondary,
            ),
          ),
          const Gap(8),
          Text(
            '${days[d]!.length}건',
            style: const TextStyle(
              fontSize: AppFont.label,
              color: AppColors.textFaint,
            ),
          ),
        ],
      ),
    );
  }

  /// 물건 한 칸. 누르면 상세·태그·메모 창(거기서 행크옥션·삭제).
  /// [span] — 공매 막대·목록: 입찰 기간을 한 줄 붙인다.
  Widget _itemChip(SaleItem it, {bool dim = false, bool span = false}) {
    final bidNote = span ? gongmaePeriodNote(it) : null;
    final tag = _tagOf(it);
    final tagColor = kSaleTags[tag];
    final c = tagColor ?? AppColors.border;
    final isPass = tag == '패스';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _editTag(it),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
          decoration: BoxDecoration(
            color: (tagColor ?? AppColors.surfaceAlt).withValues(
              alpha: tagColor == null ? 1 : 0.10,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border(left: BorderSide(color: c, width: 3)),
          ),
          child: Opacity(
            opacity: dim || isPass ? 0.55 : 1,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1줄: 사건번호 · 경/공 · 구역
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: it.caseNo,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            TextSpan(
                              text: '  ${it.source == '공매' ? '공' : '경'}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: it.source == '공매'
                                    ? AppColors.violet
                                    : AppColors.sky,
                              ),
                            ),
                            TextSpan(
                              text: '  ${it.zone}',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            if (_union[it.id] != null)
                              const TextSpan(
                                text: '  조합설립인가',
                                style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.rose),
                              ),
                          ],
                        ),
                        style: const TextStyle(fontSize: AppFont.caption),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Gap(2),
                      // 2줄: 감정/최저(억) · 유찰 — 종이 달력의 「2.44/1.95」
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '${_eok(it.appraisal)}/${_eok(it.minPrice)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            // 오답노트 결과 — 낙찰가율, 또는 유찰·변경.
                            if (it.soldRate != null)
                              TextSpan(
                                text:
                                    '  → ${(it.soldRate! * 100).toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _accent,
                                ),
                              )
                            else if (it.result != null && !it.isSold)
                              TextSpan(
                                text: '  ${it.result}됨',
                                style: const TextStyle(
                                  color: AppColors.textFaint,
                                ),
                              ),
                            if (it.fails > 0)
                              TextSpan(
                                text: '  유찰${it.fails}',
                                style: TextStyle(
                                  color: it.fails >= 3
                                      ? AppColors.rose
                                      : AppColors.textFaint,
                                ),
                              ),
                            if ((it.kind ?? '').isNotEmpty)
                              TextSpan(
                                text: '  ${it.kind}',
                                style: const TextStyle(
                                  color: AppColors.textFaint,
                                ),
                              ),
                          ],
                        ),
                        style: const TextStyle(fontSize: AppFont.caption),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (bidNote != null) ...[
                        const Gap(2),
                        Text(
                          bidNote,
                          style: const TextStyle(
                            fontSize: AppFont.micro,
                            color: AppColors.violet,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      if ((it.memo ?? '').isNotEmpty) ...[
                        const Gap(2),
                        Text(
                          it.memo!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.micro,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Gap(4),
                // 태그 표시 — 바꾸는 건 칸을 눌러 뜨는 창에서.
                if (tag != null) Pill(tag, color: c),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
