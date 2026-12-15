// 부동산 › 권리분석 탭 — 공매 권리분석 연습지.
//
// 온비드 «공매재산명세서» PDF를 올리면 등기 권리·임차인·세금을 채우고,
// 날짜순으로 줄 세워 말소기준권리와 낙찰자 인수 금액을 신호등으로 보여준다.
// 저장하지 않는다(연습지). 탭을 옮겨 다녀도 이 브라우저 창 안에서는 내용이 남는다.
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:web/web.dart' as web;

import '../../../core/edit/plain_controller.dart';
import '../../../core/format/formatters.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/money_field.dart';
import 'pdf_lines.dart';
import 'rights_sheet.dart';

const _accent = Color(0xFF14B8A6);

/// 탭을 옮겨도 남게 화면 밖에 둔다.
final RightsSheet _sheet = RightsSheet();
String _fileMsg = '';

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
        _fileMsg = '$head · 글자가 없는 PDF(스캔·이미지)라 자동 추출 불가 · 직접 입력';
      } else {
        final r = parseGongmaeSpec(t.lines);
        if (r.rights.isEmpty && r.tenants.isEmpty && r.taxes.isEmpty) {
          _fileMsg = '$head · 명세서 표를 찾지 못함 · 온비드 «공매재산명세서» PDF인지 확인';
        } else {
          _replace(() {
            _sheet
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
          });
          _fileMsg = '$head · 자동 추출: 권리 ${r.rights.length}건 · 임차인 '
              '${r.tenants.length}건 · 세금 ${r.taxes.length}건 → 원문과 꼭 대조하기';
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

    final input = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _headerCard(),
      const Gap(Insets.gap),
      _pdfCard(),
      const Gap(Insets.gap),
      _rightsCard(),
      const Gap(Insets.gap),
      _tenantsCard(),
      if (_sheet.taxes.isNotEmpty) ...[
        const Gap(Insets.gap),
        _taxesCard(),
      ],
    ]);
    final result = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _verdictCard(v),
      const Gap(Insets.gap),
      _timelineCard(v),
      if (_sheet.warnings.isNotEmpty) ...[
        const Gap(Insets.gap),
        _warningsCard(),
      ],
    ]);

    if (!wide) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        input,
        const Gap(Insets.gap),
        result,
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(flex: 6, child: input),
      const Gap(Insets.gap),
      Expanded(flex: 5, child: result),
    ]);
  }

  // ───────────── 입력 ─────────────

  Widget _headerCard() => GlassCard(
        key: ValueKey('head$_gen'),
        accent: _accent,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionHeader('공매 권리분석 연습지',
              subtitle: '공매재산명세서의 날짜·권리를 옮기면 날짜순으로 줄 세우고, 낙찰자가 인수할 금액이 있는지 보여줌'),
          const Gap(14),
          Wrap(spacing: 10, runSpacing: 10, children: [
            SizedBox(
              width: 200,
              child: _Text(
                  label: '공매 물건번호',
                  initial: _sheet.no,
                  onChanged: (s) => _sheet.no = s),
            ),
          ]),
          const Gap(10),
          _Text(
              label: '물건지 주소',
              initial: _sheet.addr,
              onChanged: (s) => _sheet.addr = s),
          if ([_sheet.agency, _sheet.use, _sheet.noticeDate, _sheet.claimDeadline]
              .any((s) => s.isNotEmpty)) ...[
            const Gap(10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (_sheet.use.isNotEmpty) Pill(_sheet.use, color: _accent),
              if (_sheet.agency.isNotEmpty) Pill('처분청 ${_sheet.agency}', color: AppColors.sky),
              if (_sheet.noticeDate.isNotEmpty)
                Pill('공고 ${_sheet.noticeDate}', color: AppColors.textSecondary),
              if (_sheet.claimDeadline.isNotEmpty)
                Pill('배분요구 종기 ${_sheet.claimDeadline} ${Dates.dday(DateTime.parse(_sheet.claimDeadline))}',
                    color: AppColors.gold),
            ]),
          ],
          const Gap(12),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('예시',
                style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.label)),
            ChoicePill(
                label: '① 전입이 기준보다 늦음',
                selected: false,
                color: _accent,
                onTap: () => _loadExample(1)),
            ChoicePill(
                label: '② 보증금이 큰 선순위',
                selected: false,
                color: _accent,
                onTap: () => _loadExample(2)),
            ChoicePill(
                label: '③ 배분요구 없는 선순위',
                selected: false,
                color: _accent,
                onTap: () => _loadExample(3)),
            ChoicePill(
                label: '④ 임차권등기 · 빈 근저당',
                selected: false,
                color: _accent,
                onTap: () => _loadExample(4)),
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
        ]),
      );

  Widget _pdfCard() => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('1. 명세서 PDF 올리기'),
          const Gap(10),
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.icon(
              onPressed: _busy ? null : _upload,
              style: FilledButton.styleFrom(backgroundColor: _accent),
              icon: _busy
                  ? const SizedBox(
                      width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.picture_as_pdf_rounded, size: 18),
              label: const Text('PDF 선택', style: TextStyle(fontSize: AppFont.label)),
            ),
            const Text('온비드 공매재산명세서 PDF → 권리·임차인·세금 자동 채움 (화면에 끌어놓아도 됨)',
                style: TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption)),
          ]),
          if (_fileMsg.isNotEmpty) ...[
            const Gap(10),
            Text(_fileMsg,
                style: const TextStyle(color: _accent, fontSize: AppFont.label, fontWeight: FontWeight.w600)),
          ],
          const Gap(8),
          const Text(
              '파일은 이 브라우저 안에서만 읽고 어디에도 올리지 않음 · 자동 추출은 참고용이라 이름·날짜가 어긋날 수 있으니 원문과 대조 (2~4글자 이름은 ○로 가림)',
              style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
        ]),
      );

  Widget _rightsCard() => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Title('2. 등기부 권리 (갑구·을구)',
              trailing: _AddRow(
                  label: '권리',
                  onTap: () => setState(() => _sheet.rights.add(RightRow())))),
          const Gap(10),
          if (_sheet.rights.isEmpty)
            const _Faint('권리 없음 · PDF를 올리거나 «+ 권리»로 추가'),
          for (final r in _sheet.rights)
            Padding(
              key: ObjectKey(r),
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(
                    width: 150,
                    child: _DateField(
                        label: '접수일',
                        initial: r.date,
                        onChanged: (s) => setState(() => r.date = s))),
                SizedBox(
                  width: 130,
                  child: DropdownButtonFormField<String>(
                    initialValue: kRightTypes.contains(r.type) ? r.type : '기타',
                    isDense: true,
                    decoration: _deco('종류'),
                    style: const TextStyle(fontSize: AppFont.body, color: AppColors.textPrimary),
                    items: [
                      for (final t in kRightTypes) DropdownMenuItem(value: t, child: Text(t)),
                    ],
                    onChanged: (t) => setState(() => r.type = t ?? r.type),
                  ),
                ),
                SizedBox(
                    width: 260,
                    child: _Text(
                        label: '권리자 / 금액',
                        initial: r.who,
                        onChanged: (s) => setState(() => r.who = s))),
                _Del(onTap: () => setState(() => _sheet.rights.remove(r))),
              ]),
            ),
          const Gap(4),
          const _Faint('말소기준권리 후보: 근저당·(가)압류·압류·담보가등기·경매(공매)개시결정 중 가장 빠른 것'),
        ]),
      );

  Widget _tenantsCard() => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Title('3. 임차인 (점유관계·임차인 현황)',
              trailing: _AddRow(
                  label: '임차인',
                  onTap: () => setState(() => _sheet.tenants.add(TenantRow())))),
          const Gap(10),
          if (_sheet.tenants.isEmpty) const _Faint('임차인 없음 · 전입세대 열람 후 «+ 임차인»으로 추가'),
          for (final t in _sheet.tenants)
            Container(
              key: ObjectKey(t),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Wrap(spacing: 8, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(
                    width: 110,
                    child: _Text(
                        label: '임차인',
                        initial: t.name,
                        onChanged: (s) => setState(() => t.name = s))),
                SizedBox(
                    width: 150,
                    child: _DateField(
                        label: '전입일',
                        initial: t.move,
                        onChanged: (s) => setState(() => t.move = s))),
                SizedBox(
                    width: 150,
                    child: _DateField(
                        label: '확정일자',
                        initial: t.fix,
                        onChanged: (s) => setState(() => t.fix = s))),
                SizedBox(
                    width: 190,
                    child: MoneyField(
                        label: '보증금',
                        dense: true,
                        accent: _accent,
                        hint: '미상이면 비움',
                        initial: t.deposit,
                        onChanged: (n) => setState(() => t.deposit = n))),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Text('배분요구 ',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label)),
                  ChoicePill(
                      label: '했음',
                      selected: t.requested,
                      color: AppColors.primary,
                      onTap: () => setState(() => t.requested = true)),
                  const Gap(4),
                  ChoicePill(
                      label: '안 함',
                      selected: !t.requested,
                      color: AppColors.rose,
                      onTap: () => setState(() => t.requested = false)),
                ]),
                SizedBox(
                    width: 190,
                    child: MoneyField(
                        label: '예상 배분액',
                        dense: true,
                        accent: _accent,
                        initial: t.pay,
                        onChanged: (n) => setState(() => t.pay = n))),
                if (t.leaseReg.isNotEmpty) Pill('임차권등기 ${t.leaseReg}', color: AppColors.gold),
                _Del(onTap: () => setState(() => _sheet.tenants.remove(t))),
              ]),
            ),
          const _Faint('예상 배분액을 비우면 0으로 계산 · 확정일자가 말소기준보다 늦거나 세금 법정기일이 앞서면 배분이 줄 수 있음'),
        ]),
      );

  Widget _taxesCard() => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('세금 법정기일 (명세서 «배분요구 및 채권신고»)'),
          const Gap(8),
          for (final x in _sheet.taxes)
            Padding(
              key: ObjectKey(x),
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                SizedBox(
                    width: 96,
                    child: Text(x.end.isEmpty || x.end == x.date ? x.date : '${x.date} ~\n${x.end}',
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label))),
                Expanded(child: Text(x.who, style: const TextStyle(fontSize: AppFont.body))),
                _Del(onTap: () => setState(() => _sheet.taxes.remove(x))),
              ]),
            ),
          const _Faint('당해세(재산세 등)는 법정기일과 상관없이 먼저 배분 — 임차인 배분이 줄 수 있음'),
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
          Icon(icon, color: color, size: 22),
          const Gap(8),
          Expanded(
              child: Text(v.headline,
                  style: TextStyle(color: color, fontSize: AppFont.section, fontWeight: FontWeight.w800))),
        ]),
        if (v.total > 0) ...[
          const Gap(10),
          Text('인수 가능 ${Won.compact(v.total)}원',
              style: const TextStyle(fontSize: AppFont.display, fontWeight: FontWeight.w800)),
          const Text('최저가에 더해 실투자금 계산',
              style: TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption)),
        ],
        if (v.base != null) ...[
          const Gap(10),
          Text('말소기준권리  ${v.base!.date} · ${v.base!.type} ${v.base!.who}',
              style: const TextStyle(color: AppColors.sky, fontSize: AppFont.label, fontWeight: FontWeight.w700)),
        ],
        const Gap(8),
        for (final n in v.notes)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('· $n', style: const TextStyle(fontSize: AppFont.body, height: 1.4)),
          ),
        const Gap(10),
        const _Faint('연습용 계산 · 실제 입찰 전에는 명세서 원문과 담당자 확인 필수'),
      ]),
    );
  }

  Widget _timelineCard(RightsVerdict v) => GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('4. 날짜순 정렬 결과'),
          const Gap(10),
          if (v.timeline.isEmpty) const _Faint('입력한 내용이 날짜순으로 여기에 정렬됨'),
          for (final e in v.timeline)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: e.isBase ? AppColors.sky.withValues(alpha: 0.1) : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: e.isBase ? AppColors.sky : AppColors.border),
              ),
              child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(e.date,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppFont.label,
                        fontFeatures: [FontFeature.tabularFigures()])),
                Text(e.text,
                    style: TextStyle(
                        fontSize: AppFont.body,
                        fontWeight: e.isBase ? FontWeight.w800 : FontWeight.w500)),
                if (e.tag.isNotEmpty) Pill(e.tag, color: _toneColor(e.tone)),
              ]),
            ),
        ]),
      );

  Widget _warningsCard() => GlassCard(
        accent: AppColors.gold,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _Title('명세서 «기타 유의 사항»'),
          const Gap(8),
          for (final w in _sheet.warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('· $w', style: const TextStyle(fontSize: AppFont.body, height: 1.4)),
            ),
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

InputDecoration _deco(String label, {Widget? suffix}) => InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: AppFont.caption),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      isDense: true,
      contentPadding: const EdgeInsets.fromLTRB(10, 12, 8, 8),
      suffixIcon: suffix,
      suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      filled: true,
      fillColor: AppColors.surfaceAlt,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9), borderSide: BorderSide.none),
    );

class _Title extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const _Title(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Text(text,
                style: const TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w700))),
        ?trailing,
      ]);
}

class _Faint extends StatelessWidget {
  final String text;
  const _Faint(this.text);

  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption, height: 1.4));
}

class _AddRow extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _AddRow({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.add_rounded, size: 16, color: _accent),
        label: Text(label, style: const TextStyle(color: _accent, fontSize: AppFont.label)),
      );
}

class _Del extends StatelessWidget {
  final VoidCallback onTap;
  const _Del({required this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: '삭제',
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textFaint),
      );
}

class _Text extends StatefulWidget {
  final String label;
  final String initial;
  final ValueChanged<String> onChanged;
  const _Text({required this.label, required this.initial, required this.onChanged});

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
        decoration: _deco(widget.label),
      );
}

/// 날짜 칸 — «2020.10.19»·«20201019»도 받는다. 달력 버튼으로 골라도 된다.
class _DateField extends StatefulWidget {
  final String label;
  final String initial;
  final ValueChanged<String> onChanged;
  const _DateField({required this.label, required this.initial, required this.onChanged});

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
        style: const TextStyle(fontSize: AppFont.body),
        decoration: _deco(widget.label,
            suffix: IconButton(
              tooltip: '달력',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              onPressed: _pick,
              icon: const Icon(Icons.calendar_month_rounded, size: 16, color: AppColors.textFaint),
            )).copyWith(
            hintText: 'YYYY-MM-DD',
            hintStyle: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.body)),
      );
}
