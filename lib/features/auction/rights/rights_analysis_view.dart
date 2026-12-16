// 부동산 › 공매분석 탭 — 공매 권리분석 연습지.
//
// 온비드 «공매재산명세서» PDF를 올리면 등기 권리·임차인·세금을 채우고,
// 날짜순으로 줄 세워 말소기준권리와 낙찰자 인수 금액을 신호등으로 보여준다.
// 저장하지 않는다(연습지). 탭을 옮겨 다녀도 이 브라우저 창 안에서는 내용이 남는다.
//
// 글자 크기는 네 가지뿐 — 카드 제목 section · 인수 금액 display · 값·내용 body ·
// 칸 이름·판정·버튼 label. 칸 이름은 칸 위에 따로 단다(떠 있는 라벨은 0.75배로
// 줄어 9px 가까이 작아진다). Pill(caption)은 쓰지 않는다.
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:web/web.dart' as web;

import '../../../core/edit/plain_controller.dart';
import '../../../core/format/formatters.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/money_field.dart';
import 'pdf_lines.dart';
import 'rights_sheet.dart';

const _accent = Color(0xFF14B8A6);

/// 탭을 옮겨도 남게 화면 밖에 둔다.
final RightsSheet _sheet = RightsSheet();
String _fileMsg = '';

/// 다음에 열릴 때 맨 위로 — 긴 목록 아래쪽에서 «공매분석»을 눌러 오면 화면 중간이 보였다.
bool _toTop = false;

void _fill(RightsSheet r) => _sheet
  ..clear()
  ..no = r.no
  ..addr = r.addr
  ..agency = r.agency
  ..noticeDate = r.noticeDate
  ..claimDeadline = r.claimDeadline
  ..use = r.use
  ..rights = r.rights
  ..tenants = r.tenants
  ..taxes = r.taxes
  ..warnings = r.warnings;

/// 부동산 화면에 «이 탭으로 바꿔 달라»(auction_screen.dart 가 듣는다).
final auctionTabRequest = ValueNotifier<int?>(null);

/// 공매 물건 하나로 연습지를 채우고 공매분석 탭(16)으로 간다(2026-12-16 사용자).
/// 경매 찾기 카드는 [id], 경공매 달력은 [caseNo](관리번호)로 찾는다.
/// 명세서 내용은 이 맥의 매일 동기화가 행크 공매 상세에서 받아 앱 파일 저장소에 둔다
/// (knowledge 버킷 «사용자 id/onbid/auction_market id.json» — scripts/sync_auction_market.py «onbid»).
/// 아직 없으면 관리번호·주소만 넣고 «명세서 PDF»로 채우게 둔다.
Future<void> openGongmaeAnalysis(WidgetRef ref, {int? id, String? caseNo}) async {
  final sb = ref.read(supabaseProvider);
  Map<String, dynamic>? row, spec;
  try {
    var q = sb.from('auction_market').select('id,case_no,address,category');
    q = id != null ? q.eq('id', id) : q.eq('case_no', caseNo ?? '').eq('auction_type', '공매');
    row = (await q.order('bid_at', ascending: false).limit(1)).firstOrNull;
    final uid = sb.auth.currentUser?.id;
    if (row != null && uid != null) {
      final bytes = await sb.storage.from('knowledge').download('$uid/onbid/${row['id']}.json');
      spec = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    }
  } catch (_) {/* 파일이 없으면(지난 회차 등) 아래에서 관리번호만 */}
  if (spec != null) {
    final r = sheetFromHankOnbid(spec);
    _fill(r);
    final at = (spec['fetched'] as String? ?? '').split('T').first;
    _fileMsg = '행크 공매 상세 $at · 권리 ${r.rights.length}건 · 임차인 ${r.tenants.length}건 · '
        '세금 ${r.taxes.length}건 · 원문과 대조하기';
  } else {
    _fill(RightsSheet()
      ..no = row?['case_no'] as String? ?? caseNo ?? ''
      ..addr = row?['address'] as String? ?? ''
      ..use = row?['category'] as String? ?? '');
    _fileMsg = '이 물건 명세서는 아직 못 받음 · 명세서 PDF로 채우기';
  }
  _toTop = true;
  auctionTabRequest.value = 16;
}

const _examples = [
  (1, '① 전입이 기준보다 늦음'),
  (2, '② 보증금이 큰 선순위'),
  (3, '③ 배분요구 없는 선순위'),
  (4, '④ 임차권등기 · 빈 근저당'),
];

class RightsAnalysisView extends StatefulWidget {
  const RightsAnalysisView({super.key});

  @override
  State<RightsAnalysisView> createState() => _RightsAnalysisViewState();
}

class _RightsAnalysisViewState extends State<RightsAnalysisView> {
  /// 예시·PDF로 통째로 바뀌면 올려 입력칸을 새로 만든다.
  int _gen = 0;
  bool _busy = false;

  void _replace(void Function() f) => setState(() {
        f();
        _gen++;
      });

  // PDF 끌어놓기 — 이 탭이 열려 있는 동안만 창 전체에서 받는다(다른 탭에선 브라우저 기본 동작).
  late final web.EventListener _onDragOver = ((web.Event e) => e.preventDefault()).toJS;
  late final web.EventListener _onDrop = ((web.DragEvent e) {
    e.preventDefault();
    final f = e.dataTransfer?.files.item(0);
    if (f == null || _busy) return;
    if (f.type == 'application/pdf' || f.name.toLowerCase().endsWith('.pdf')) {
      _read(f);
    } else {
      setState(() => _fileMsg = '${f.name} · PDF만 읽을 수 있음');
    }
  }).toJS;

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('dragover', _onDragOver);
    web.window.addEventListener('drop', _onDrop);
    if (_toTop) {
      _toTop = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Scrollable.maybeOf(context)?.position.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    web.window.removeEventListener('dragover', _onDragOver);
    web.window.removeEventListener('drop', _onDrop);
    super.dispose();
  }

  Future<void> _upload() async {
    final f = await pickPdfFile();
    if (f != null) await _read(f);
  }

  Future<void> _read(web.File f) async {
    setState(() {
      _busy = true;
      _fileMsg = '${f.name} 읽는 중…';
    });
    try {
      final t = await readPdfLines(f);
      final head = '${t.name} · ${t.pages}쪽';
      if (t.lines.join().replaceAll(RegExp(r'\s'), '').length < 50) {
        _fileMsg = '$head · 글자 없는 PDF(스캔)라 자동 추출 안 됨 · 직접 입력';
      } else {
        final r = parseGongmaeSpec(t.lines);
        if (r.rights.isEmpty && r.tenants.isEmpty && r.taxes.isEmpty) {
          _fileMsg = '$head · 명세서 표를 못 찾음 · 온비드 «공매재산명세서»인지 확인';
        } else {
          _replace(() => _fill(r));
          _fileMsg = '$head · 권리 ${r.rights.length}건 · 임차인 ${r.tenants.length}건 · '
              '세금 ${r.taxes.length}건 읽음 · 원문과 대조하기';
        }
      }
    } catch (e) {
      _fileMsg = 'PDF를 열지 못했음 · 다른 PDF로 다시 시도 ($e)';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _loadExample(int k) => _replace(() {
        _sheet.clear();
        _fileMsg = '';
        switch (k) {
          case 1:
            _sheet
              ..no = '예시 ① 신월동'
              ..addr = '서울 양천구 신월동 (예시)'
              ..rights = [
                RightRow(date: '2003-08-20', type: '가압류', who: '○○잉크 31,453,375원'),
                RightRow(date: '2006-10-16', type: '압류', who: '국민건강보험공단'),
                RightRow(date: '2007-06-12', type: '가압류', who: '서○○ 11,594,521원'),
                RightRow(date: '2008-07-28', type: '압류', who: '양천구청'),
                RightRow(date: '2024-05-14', type: '압류', who: '국(양천세무서)'),
              ]
              ..tenants = [
                TenantRow(name: '양○○', move: '2015-02-17', fix: '2010-10-22', deposit: 20000000),
              ];
          case 2:
            _sheet
              ..no = '예시 ② 오류동'
              ..addr = '서울 구로구 오류동 (예시)'
              ..rights = [
                RightRow(date: '2025-07-14', type: '압류', who: '국(속초세무서)'),
                RightRow(date: '2026-01-02', type: '가압류', who: '○○저축은행'),
                RightRow(date: '2026-03-12', type: '가압류', who: '○○공영 426,000,000원'),
              ]
              ..tenants = [
                TenantRow(name: '신○○', move: '2023-03-24', fix: '2023-03-08', deposit: 170000000),
              ];
          case 3:
            _sheet
              ..no = '예시 ③ 번동'
              ..addr = '서울 강북구 번동 (예시)'
              ..rights = [
                RightRow(date: '2022-03-30', type: '압류', who: '국민건강보험공단'),
                RightRow(date: '2026-03-20', type: '근저당', who: '서울특별시 (을구)'),
              ]
              ..tenants = [
                TenantRow(name: '이○○', move: '2020-02-27', deposit: 60000000, requested: false),
              ];
          case 4:
            _sheet
              ..no = '예시 ④ 불광동'
              ..addr = '서울 은평구 불광동 (예시)'
              ..agency = '서울특별시'
              ..rights = [
                RightRow(date: '1998-01-05', type: '근저당', who: '(주)국민은행 36,000,000원', claim: 0),
                RightRow(date: '1999-03-12', type: '가압류', who: '신용보증기금 40,000,000원'),
                RightRow(date: '2000-11-23', type: '압류', who: '서부수도사업소'),
                RightRow(date: '2001-03-22', type: '압류', who: '서울특별시'),
                RightRow(date: '2002-11-13', type: '압류', who: '이천세무서'),
                RightRow(date: '2005-05-27', type: '임차권', who: '강○○ 20,000,000원'),
                RightRow(date: '2007-05-11', type: '압류', who: '은평구청'),
              ]
              ..tenants = [
                TenantRow(
                    name: '강○○',
                    move: '1995-05-15',
                    fix: '1999-10-29',
                    deposit: 20000000,
                    leaseReg: '2005-05-27'),
              ]
              ..taxes = [
                TaxRow('1999-06-10', '은평구청 283,350원', end: '2005-09-10'),
                TaxRow('2001-04-10', '서울특별시 30,063,180원', end: '2001-12-10'),
                TaxRow('2002-01-05', '이천세무서 17,044,290원'),
              ]
              ..warnings = [
                '압류에 우선하는 가등기(가처분)가 등재되어 있으나, 대금 완납 후 소유권이전등기 시 권리자가 가등기말소 협조 약속한 사항임.',
                '말소여부를 확인할 수 없는 임차권이 등재되어 있으므로, 사전 조사후 입찰바람.',
              ];
        }
      });

  @override
  Widget build(BuildContext context) {
    final v = analyzeRights(_sheet);
    final wide = MediaQuery.sizeOf(context).width >= 1000;

    final inputs = [
      _rightsCard(),
      _tenantsCard(),
      if (_sheet.taxes.isNotEmpty) _taxesCard(),
    ];
    final results = [
      _verdictCard(v),
      if (_sheet.warnings.isNotEmpty) _warningsCard(),
      _timelineCard(v),
    ];

    // 폰은 결론부터 — 물건 → 판정 → 날짜순 → 입력칸.
    if (!wide) return _stack([_headerCard(), ...results, ...inputs]);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: _stack([_headerCard(), ...inputs])),
      const Gap(Insets.gap),
      Expanded(child: _stack(results)),
    ]);
  }

  Widget _stack(List<Widget> cards) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const Gap(Insets.gap),
          cards[i],
        ],
      ]);

  // ───────────── 입력 ─────────────

  Widget _headerCard() => GlassCard(
        key: ValueKey('head$_gen'),
        accent: _accent,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('물건'),
          const Gap(12),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.icon(
              onPressed: _busy ? null : _upload,
              style: FilledButton.styleFrom(
                backgroundColor: _accent,
                // 옆 칩(예시·비우기)과 높이·모양을 맞춘다.
                shape: const StadiumBorder(),
                visualDensity: VisualDensity.standard,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: _busy
                  ? const SizedBox(
                      width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.picture_as_pdf_rounded, size: 16),
              label: const Text('명세서 PDF',
                  style: TextStyle(fontSize: AppFont.label, fontWeight: FontWeight.w700)),
            ),
            MenuAnchor(
              style: const MenuStyle(
                  backgroundColor: WidgetStatePropertyAll(AppColors.surfaceAlt)),
              menuChildren: [
                for (final (k, s) in _examples)
                  MenuItemButton(
                      onPressed: () => _loadExample(k),
                      child: Text(s, style: const TextStyle(fontSize: AppFont.body))),
              ],
              builder: (context, menu, _) => ChoicePill(
                  label: '예시',
                  icon: Icons.list_alt_rounded,
                  selected: false,
                  color: _accent,
                  onTap: () => menu.isOpen ? menu.close() : menu.open()),
            ),
            ChoicePill(
                label: '비우기',
                icon: Icons.clear_rounded,
                selected: false,
                color: AppColors.rose,
                onTap: () => _replace(() {
                      _sheet.clear();
                      _fileMsg = '';
                    })),
          ]),
          if (_fileMsg.isNotEmpty) ...[
            const Gap(10),
            Text(_fileMsg,
                style: const TextStyle(
                    color: _accent, fontSize: AppFont.label, fontWeight: FontWeight.w600, height: 1.4)),
          ],
          const Gap(16),
          LayoutBuilder(builder: (context, box) {
            final no = _Labeled('물건번호',
                _Text(initial: _sheet.no, onChanged: (s) => _sheet.no = s));
            final addr = _Labeled('주소',
                _Text(initial: _sheet.addr, onChanged: (s) => _sheet.addr = s));
            if (box.maxWidth < 480) {
              return Column(children: [no, const Gap(12), addr]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 170, child: no),
              const Gap(10),
              Expanded(child: addr),
            ]);
          }),
          if ([_sheet.agency, _sheet.use, _sheet.noticeDate, _sheet.claimDeadline]
              .any((s) => s.isNotEmpty)) ...[
            const Gap(14),
            Wrap(spacing: 24, runSpacing: 12, children: [
              if (_sheet.use.isNotEmpty) _Labeled('용도', _Value(_sheet.use)),
              if (_sheet.agency.isNotEmpty) _Labeled('처분청', _Value(_sheet.agency)),
              if (_sheet.noticeDate.isNotEmpty) _Labeled('공고', _Value(_sheet.noticeDate)),
              if (_sheet.claimDeadline.isNotEmpty)
                _Labeled(
                    '배분요구 종기',
                    _Value(
                        '${_sheet.claimDeadline}  ${Dates.dday(DateTime.parse(_sheet.claimDeadline))}',
                        color: AppColors.gold)),
            ]),
          ],
        ]),
      );

  Widget _rightsCard() => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Title('등기 권리',
              trailing: _AddRow(
                  label: '권리',
                  onTap: () => setState(() => _sheet.rights.add(RightRow())))),
          const Gap(12),
          if (_sheet.rights.isEmpty)
            const _Faint('아직 없음')
          else
            LayoutBuilder(builder: (context, box) {
              // 넓으면 한 줄 표(머리줄 한 번), 좁으면 권리마다 두 줄.
              final table = box.maxWidth >= 500;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (table)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      SizedBox(width: 140, child: Text('접수일', style: _labelStyle)),
                      Gap(8),
                      SizedBox(width: 110, child: Text('종류', style: _labelStyle)),
                      Gap(8),
                      Expanded(child: Text('권리자 / 금액', style: _labelStyle)),
                      SizedBox(width: 40),
                    ]),
                  ),
                for (final (i, r) in _sheet.rights.indexed)
                  KeyedSubtree(
                    key: ObjectKey(r),
                    child: table
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(children: [
                              SizedBox(width: 140, child: _rightDate(r)),
                              const Gap(8),
                              SizedBox(width: 110, child: _rightType(r)),
                              const Gap(8),
                              Expanded(child: _rightWho(r)),
                              _Del(onTap: () => setState(() => _sheet.rights.remove(r))),
                            ]),
                          )
                        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            if (i > 0) const Divider(height: 24, color: AppColors.border),
                            Row(children: [
                              Expanded(child: _rightDate(r)),
                              const Gap(8),
                              Expanded(child: _rightType(r)),
                              _Del(onTap: () => setState(() => _sheet.rights.remove(r))),
                            ]),
                            const Gap(8),
                            Padding(
                                padding: const EdgeInsets.only(right: 40),
                                child: _rightWho(r)),
                          ]),
                  ),
              ]);
            }),
        ]),
      );

  Widget _rightDate(RightRow r) => _DateField(
      hint: '접수일', initial: r.date, onChanged: (s) => setState(() => r.date = s));

  Widget _rightType(RightRow r) => DropdownButtonFormField<String>(
        initialValue: kRightTypes.contains(r.type) ? r.type : '기타',
        isDense: true,
        isExpanded: true,
        // 드롭다운은 화살표 때문에 날짜 칸보다 조금 높아 위아래를 덜어 맞춘다.
        decoration: _deco().copyWith(
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
        style: const TextStyle(fontSize: AppFont.body, color: AppColors.textPrimary),
        items: [
          for (final t in kRightTypes) DropdownMenuItem(value: t, child: Text(t)),
        ],
        onChanged: (t) => setState(() => r.type = t ?? r.type),
      );

  Widget _rightWho(RightRow r) => _Text(
      hint: '권리자 / 금액', initial: r.who, onChanged: (s) => setState(() => r.who = s));

  Widget _tenantsCard() => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Title('임차인',
              trailing: _AddRow(
                  label: '임차인',
                  onTap: () => setState(() => _sheet.tenants.add(TenantRow())))),
          const Gap(12),
          if (_sheet.tenants.isEmpty) const _Faint('아직 없음'),
          for (final (i, t) in _sheet.tenants.indexed)
            Column(key: ObjectKey(t), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (i > 0) const Divider(height: 28, color: AppColors.border),
              Row(children: [
                Expanded(
                    child: Text('임차인 ${i + 1}',
                        style: _labelStyle.copyWith(fontWeight: FontWeight.w700))),
                _Del(onTap: () => setState(() => _sheet.tenants.remove(t))),
              ]),
              const Gap(2),
              _Grid(cols: 4, minWidth: 120, children: [
                _Labeled('이름',
                    _Text(initial: t.name, onChanged: (s) => setState(() => t.name = s))),
                _Labeled('전입일',
                    _DateField(initial: t.move, onChanged: (s) => setState(() => t.move = s))),
                _Labeled('확정일자',
                    _DateField(initial: t.fix, onChanged: (s) => setState(() => t.fix = s))),
                _Labeled(
                    '배분요구',
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      ChoicePill(
                          label: '했음',
                          selected: t.requested,
                          color: AppColors.primary,
                          onTap: () => setState(() => t.requested = true)),
                      const Gap(6),
                      ChoicePill(
                          label: '안 함',
                          selected: !t.requested,
                          color: AppColors.rose,
                          onTap: () => setState(() => t.requested = false)),
                    ])),
              ]),
              const Gap(12),
              _Grid(cols: t.leaseReg.isEmpty ? 2 : 3, minWidth: 170, children: [
                _Labeled(
                    '보증금',
                    MoneyField(
                        label: '',
                        dense: true,
                        accent: _accent,
                        hint: '모르면 비움',
                        initial: t.deposit,
                        onChanged: (n) => setState(() => t.deposit = n))),
                _Labeled(
                    '예상 배분액',
                    MoneyField(
                        label: '',
                        dense: true,
                        accent: _accent,
                        initial: t.pay,
                        onChanged: (n) => setState(() => t.pay = n))),
                if (t.leaseReg.isNotEmpty)
                  _Labeled(
                      '임차권등기',
                      // 입력칸과 같은 틀이라 옆 칸과 높이가 같다.
                      InputDecorator(
                        decoration: _deco().copyWith(
                            fillColor: AppColors.gold.withValues(alpha: 0.12)),
                        child: Text(t.leaseReg,
                            style: const TextStyle(
                                color: AppColors.gold,
                                fontSize: AppFont.body,
                                fontWeight: FontWeight.w600,
                                fontFeatures: _tabular)),
                      )),
              ]),
            ]),
        ]),
      );

  Widget _taxesCard() => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('세금 법정기일'),
          const Gap(8),
          for (final (i, x) in _sheet.taxes.indexed) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.border),
            Padding(
              key: ObjectKey(x),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                _DateCol(x.date, end: x.end),
                Expanded(child: Text(x.who, style: const TextStyle(fontSize: AppFont.body))),
                _Del(onTap: () => setState(() => _sheet.taxes.remove(x))),
              ]),
            ),
          ],
        ]),
      );

  // ───────────── 결과 ─────────────

  Widget _verdictCard(RightsVerdict v) {
    final color = switch (v.level) {
      0 => AppColors.primary,
      1 => AppColors.gold,
      2 => AppColors.rose,
      _ => AppColors.textFaint,
    };
    final icon = switch (v.level) {
      0 => Icons.check_circle_rounded,
      1 => Icons.phone_in_talk_rounded,
      2 => Icons.do_not_disturb_on_rounded,
      _ => Icons.hourglass_empty_rounded,
    };
    return GlassCard(
      accent: color,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 20),
          const Gap(8),
          Expanded(
              child: Text(v.headline,
                  style: TextStyle(color: color, fontSize: AppFont.section, fontWeight: FontWeight.w800))),
        ]),
        if (v.total > 0) ...[
          const Gap(16),
          _Labeled(
              '인수 가능',
              Text('${Won.compact(v.total)}원',
                  style: const TextStyle(fontSize: AppFont.display, fontWeight: FontWeight.w800))),
        ],
        if (v.base != null) ...[
          const Gap(14),
          _Labeled(
              '말소기준권리',
              Text('${v.base!.date}  ${v.base!.type} ${v.base!.who}',
                  style: const TextStyle(
                      color: AppColors.sky, fontSize: AppFont.body, fontWeight: FontWeight.w600))),
        ],
        if (v.notes.isNotEmpty) ...[
          const Gap(16),
          const Divider(height: 1, color: AppColors.border),
          const Gap(14),
          for (final n in v.notes) _Bullet(n),
        ],
      ]),
    );
  }

  Widget _warningsCard() => GlassCard(
        accent: AppColors.gold,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('명세서 유의 사항'),
          const Gap(12),
          for (final w in _sheet.warnings) _Bullet(w),
        ]),
      );

  Widget _timelineCard(RightsVerdict v) => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('날짜순'),
          const Gap(8),
          if (v.timeline.isEmpty) const _Faint('아직 없음'),
          for (final (i, e) in v.timeline.indexed) ...[
            if (i > 0 && !e.isBase && !v.timeline[i - 1].isBase)
              const Divider(height: 1, color: AppColors.border),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: e.isBase
                  ? BoxDecoration(
                      color: AppColors.sky.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.sky.withValues(alpha: 0.6)),
                    )
                  : null,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _DateCol(e.date),
                Padding(
                  padding: const EdgeInsets.only(top: 7, right: 10),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: _toneColor(e.tone), shape: BoxShape.circle),
                  ),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.text,
                        style: TextStyle(
                            fontSize: AppFont.body,
                            height: 1.45,
                            fontWeight: e.isBase ? FontWeight.w700 : FontWeight.w500)),
                    if (e.tag.isNotEmpty) ...[
                      const Gap(2),
                      Text(e.tag,
                          style: TextStyle(
                              color: _toneColor(e.tone),
                              fontSize: AppFont.label,
                              height: 1.4,
                              fontWeight: FontWeight.w600)),
                    ],
                  ]),
                ),
              ]),
            ),
          ],
        ]),
      );
}

Color _toneColor(Tone t) => switch (t) {
      Tone.go => AppColors.primary,
      Tone.warn => AppColors.gold,
      Tone.stop => AppColors.rose,
      Tone.base => AppColors.sky,
      Tone.none => AppColors.textFaint,
    };

const _tabular = [FontFeature.tabularFigures()];

/// 칸 이름·표 머리줄.
const _labelStyle =
    TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label, fontWeight: FontWeight.w500);

InputDecoration _deco({String? hint, Widget? suffix}) => InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.body),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      suffixIcon: suffix,
      suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      filled: true,
      fillColor: AppColors.surfaceAlt,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9), borderSide: BorderSide.none),
    );

/// 카드 제목 — 이 화면의 모든 카드가 같은 크기(section).
class _Title extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const _Title(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 32,
        child: Row(children: [
          Expanded(
              child: Text(text,
                  style: const TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w700))),
          ?trailing,
        ]),
      );
}

/// 칸 위에 이름을 단다.
class _Labeled extends StatelessWidget {
  final String label;
  final Widget child;
  const _Labeled(this.label, this.child);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [Text(label, style: _labelStyle), const Gap(6), child],
      );
}

/// 읽기만 하는 값(용도·처분청 등).
class _Value extends StatelessWidget {
  final String text;
  final Color color;
  const _Value(this.text, {this.color = AppColors.textPrimary});

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(
          color: color, fontSize: AppFont.body, fontWeight: FontWeight.w600, fontFeatures: _tabular));
}

/// 칸을 한 줄에 [cols]개씩 같은 폭으로. 칸이 [minWidth]보다 좁아지면 한 줄 칸 수를 줄인다.
class _Grid extends StatelessWidget {
  final int cols;
  final double minWidth;
  final List<Widget> children;
  const _Grid({required this.cols, required this.minWidth, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 10.0;
        var n = cols;
        while (n > 1 && (box.maxWidth - gap * (n - 1)) / n < minWidth) {
          n--;
        }
        final w = ((box.maxWidth - gap * (n - 1)) / n).floorToDouble();
        return Wrap(spacing: gap, runSpacing: 14, children: [
          for (final c in children) SizedBox(width: w, child: c),
        ]);
      });
}

/// 날짜 칸(날짜순·세금) — 폭을 맞춰 줄이 세로로 가지런하게. 본문과 같은 크기라 첫 줄이 맞는다.
class _DateCol extends StatelessWidget {
  final String date;
  final String end;
  const _DateCol(this.date, {this.end = ''});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 92,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(date,
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppFont.body,
                  height: 1.45,
                  fontFeatures: _tabular)),
          if (end.isNotEmpty && end != date)
            Text('~ $end',
                style: const TextStyle(
                    color: AppColors.textFaint, fontSize: AppFont.label, fontFeatures: _tabular)),
        ]),
      );
}

/// 판정·유의 사항 한 줄. «이름: 내용»이면 이름을 굵게.
class _Bullet extends StatelessWidget {
  final String text;
  const _Bullet(this.text);

  @override
  Widget build(BuildContext context) {
    final i = text.indexOf(': ');
    final head = i > 0 && i < 40 ? text.substring(0, i) : '';
    final body = head.isEmpty ? text : text.substring(i + 2);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, right: 10),
          child: Container(
            width: 5,
            height: 5,
            decoration: const BoxDecoration(color: AppColors.textFaint, shape: BoxShape.circle),
          ),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              if (head.isNotEmpty)
                TextSpan(text: '$head  ', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: body),
            ]),
            style: const TextStyle(fontSize: AppFont.body, height: 1.5),
          ),
        ),
      ]),
    );
  }
}

class _Faint extends StatelessWidget {
  final String text;
  const _Faint(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.body));
}

class _AddRow extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _AddRow({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.add_rounded, size: 16, color: _accent),
        label: Text(label,
            style: const TextStyle(
                color: _accent, fontSize: AppFont.label, fontWeight: FontWeight.w700)),
      );
}

class _Del extends StatelessWidget {
  final VoidCallback onTap;
  const _Del({required this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 40,
        child: IconButton(
          tooltip: '삭제',
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textFaint),
        ),
      );
}

class _Text extends StatefulWidget {
  final String hint;
  final String initial;
  final ValueChanged<String> onChanged;
  const _Text({this.hint = '', required this.initial, required this.onChanged});

  @override
  State<_Text> createState() => _TextState();
}

class _TextState extends State<_Text> {
  late final _c = PlainController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        onChanged: widget.onChanged,
        style: const TextStyle(fontSize: AppFont.body),
        decoration: _deco(hint: widget.hint.isEmpty ? null : widget.hint),
      );
}

/// 날짜 칸 — «2020.10.19»·«20201019»도 받는다. 달력 버튼으로 골라도 된다.
class _DateField extends StatefulWidget {
  final String hint;
  final String initial;
  final ValueChanged<String> onChanged;
  const _DateField({this.hint = 'YYYY-MM-DD', required this.initial, required this.onChanged});

  @override
  State<_DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<_DateField> {
  late final _c = PlainController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _emit(String raw) {
    final d = normalizeDate(raw);
    widget.onChanged(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d) ? d : '');
  }

  Future<void> _pick() async {
    final init = DateTime.tryParse(normalizeDate(_c.text)) ?? DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(1980),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    final s = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    _c.text = s;
    _emit(s);
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        onChanged: _emit,
        onEditingComplete: () {
          final d = normalizeDate(_c.text);
          if (d != _c.text) _c.text = d;
          FocusScope.of(context).unfocus();
        },
        style: const TextStyle(fontSize: AppFont.body, fontFeatures: _tabular),
        decoration: _deco(
            hint: widget.hint,
            suffix: IconButton(
              tooltip: '달력',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              onPressed: _pick,
              icon: const Icon(Icons.calendar_month_rounded, size: 16, color: AppColors.textFaint),
            )),
      );
}
