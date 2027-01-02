import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';

import '../format/formatters.dart';
import '../theme/app_theme.dart';
import '../widgets/money_field.dart';
import 'field_spec.dart';
import 'form_draft.dart';
import 'plain_controller.dart';
import '../widgets/save_key.dart';

/// 정수를 천단위 콤마 문자열로.

/// 금액 필드 초기 텍스트(콤마 적용).
String _moneyInitText(dynamic v) {
  if (v == null) return '';
  final n = v is num ? v : num.tryParse(v.toString());
  return n == null ? v.toString() : moneyComma(n);
}


/// 필드 정의로부터 입력 폼(모달 시트)을 만들어 값을 편집한다.
/// 저장 시 { key: value } 맵을 반환, 취소 시 null.
Future<Map<String, dynamic>?> showRecordForm(
  BuildContext context, {
  required String title,
  required List<FieldSpec> fields,
  Map<String, dynamic> initial = const {},
  Color accent = AppColors.primary,
  String? draftKey,
}) {
  // 넓은 화면은 가운데 큰 모달(수정하기 쉬움), 좁은 화면은 하단 시트.
  final wide = MediaQuery.sizeOf(context).width >= 700;
  final form = _RecordForm(
    title: title,
    fields: fields,
    initial: initial,
    accent: accent,
    inDialog: wide,
    draftKey: draftKey,
  );
  if (wide) {
    return showDialog<Map<String, dynamic>>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: form,
        ),
      ),
    );
  }
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: form,
    ),
  );
}

/// 「임시저장된 내용을 불러왔습니다 · 버리기」
class _DraftBanner extends StatelessWidget {
  final DateTime savedAt;
  final Color accent;
  final VoidCallback onDiscard;
  const _DraftBanner(
      {required this.savedAt, required this.accent, required this.onDiscard});

  @override
  Widget build(BuildContext context) {
    final t = savedAt.toLocal();
    final hm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(children: [
        Icon(Icons.history_rounded, size: 16, color: accent),
        const Gap(8),
        Expanded(
          child: Text('임시저장된 내용을 불러왔습니다 (${Dates.md(t)} $hm)',
              style: const TextStyle(
                  fontSize: AppFont.label, color: AppColors.textSecondary)),
        ),
        TextButton(
          onPressed: onDiscard,
          style: TextButton.styleFrom(foregroundColor: AppColors.textFaint),
          child: const Text('버리기'),
        ),
      ]),
    );
  }
}

class _RecordForm extends StatefulWidget {
  final String title;
  final List<FieldSpec> fields;
  final Map<String, dynamic> initial;
  final Color accent;
  final bool inDialog;

  /// 있으면 입력 중인 글을 [FormDraft] 에 주기적으로 임시저장하고, 다시 열 때
  /// 채운다. 지우는 건 호출한 쪽이 DB 저장에 성공한 뒤([FormDraft.clear]).
  final String? draftKey;

  const _RecordForm({
    required this.title,
    required this.fields,
    required this.initial,
    required this.accent,
    this.inDialog = false,
    this.draftKey,
  });

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, dynamic> _values;
  final Map<String, TextEditingController> _controllers = {};

  // ── 임시저장 ──
  static const _draftEvery = Duration(seconds: 2);
  Timer? _draftTimer;
  late final Map<String, String> _initialText; // 열었을 때 칸마다 글
  String? _lastDraft; // 마지막으로 적어 둔 내용(같으면 다시 안 쓴다)
  DateTime? _restoredAt; // 임시저장을 불러왔으면 그 시각

  /// 「저장」으로 닫는 중. 이때는 더 적지 않는다 — 창이 실제로 사라지는(dispose)
  /// 건 닫힘 애니메이션 뒤라, 그때 적으면 호출한 쪽이 DB 저장 후 지운 것을
  /// 되살린다. 그러면 저장한 메모가 다음 「추가」에 또 채워진다.
  bool _submitting = false;

  Map<String, String> _texts() =>
      {for (final e in _controllers.entries) e.key: e.value.text};

  Future<void> _restoreDraft() async {
    final d = await FormDraft.load(widget.draftKey!);
    if (d == null || !mounted) return;
    // 불러오는 사이 이미 쓰기 시작했으면 덮지 않는다.
    final untouched = _controllers.entries
        .every((e) => e.value.text == _initialText[e.key]);
    final differs = d.fields.entries
        .any((e) => _controllers.containsKey(e.key) && e.value != _initialText[e.key]);
    if (!untouched || !differs) return;
    setState(() {
      d.fields.forEach((k, v) => _controllers[k]?.text = v);
      _restoredAt = d.savedAt;
    });
  }

  /// 타이머·닫힐 때 부른다. 바뀐 게 없으면 쓰지 않고, 처음과 같아졌으면 지운다.
  void _saveDraft() {
    final key = widget.draftKey;
    if (key == null || _submitting) return;
    final now = _texts();
    final snap = now.toString();
    if (snap == _lastDraft) return;
    _lastDraft = snap;
    final same = now.entries.every((e) => e.value == _initialText[e.key]);
    if (same) {
      FormDraft.clear(key);
    } else {
      FormDraft.save(key, now);
    }
  }

  void _discardDraft() {
    setState(() {
      _initialText.forEach((k, v) => _controllers[k]?.text = v);
      _restoredAt = null;
    });
    _lastDraft = null;
    FormDraft.clear(widget.draftKey!);
  }

  @override
  void initState() {
    super.initState();
    _values = {...widget.initial};
    for (final f in widget.fields) {
      if (f.type == FieldType.boolean || f.type == FieldType.date) continue;
      final v = _values[f.key];
      _controllers[f.key] = PlainController(
          text: f.type == FieldType.money
              ? _moneyInitText(v)
              : (v?.toString() ?? ''));
    }
    _initialText = _texts();
    if (widget.draftKey != null) {
      _lastDraft = _initialText.toString();
      _restoreDraft();
      _draftTimer = Timer.periodic(_draftEvery, (_) => _saveDraft());
    }
  }

  @override
  void dispose() {
    // 창이 닫힐 때(바깥 클릭·취소·저장) 마지막으로 한 번 더 적는다.
    // 저장이면 호출한 쪽이 DB 저장 성공 후 지운다.
    _draftTimer?.cancel();
    _saveDraft();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    // DB 저장이 실패해도 남도록 지금 내용을 적어 두고, 이후로는 적지 않는다.
    _saveDraft();
    _submitting = true;
    final out = <String, dynamic>{};
    for (final f in widget.fields) {
      switch (f.type) {
        case FieldType.boolean:
          out[f.key] = _values[f.key] ?? false;
          break;
        case FieldType.date:
        case FieldType.select:
          // 드롭다운/날짜 값은 컨트롤러가 아니라 _values 에 담긴다.
          out[f.key] = _values[f.key];
          break;
        case FieldType.money:
        case FieldType.number:
        case FieldType.percent:
          final raw = _controllers[f.key]!.text.replaceAll(',', '').trim();
          out[f.key] = raw.isEmpty ? null : num.tryParse(raw);
          break;
        default:
          final t = _controllers[f.key]!.text.trim();
          out[f.key] = t.isEmpty ? null : t;
      }
    }
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!widget.inDialog) ...[
              const Gap(12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 16, 8),
              child: Row(
                children: [
                  // 긴 제목(계획 할 일을 제목으로 쓸 때)은 줄을 바꾼다 — Spacer 면 넘쳤다.
                  Expanded(
                    child: Text(widget.title,
                        style: const TextStyle(
                            fontSize: AppFont.title, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
                child: Form(
                  key: _formKey,
                  child: Theme(
                  // 칸마다 글자 크기가 달랐다(입력 16 · 선택 16 · 날짜 14 · 라벨 12).
                  // 입력·선택·날짜·힌트는 본문(14), 라벨은 늘 위 테두리에(12.5).
                  data: _formTheme(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_restoredAt != null) ...[
                        _DraftBanner(
                            savedAt: _restoredAt!,
                            accent: widget.accent,
                            onDiscard: _discardDraft),
                        const Gap(14),
                      ],
                      // 짧은 칸(선택·날짜·예/아니오)은 둘씩 한 줄로 — 긴 글 칸이
                      // 넓게 보이고, 「완료」 스위치가 한 줄을 통째로 차지하지 않게.
                      for (final g in _groups()) ...[
                        if (g.length == 1)
                          _buildField(g.first)
                        else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < g.length; i++) ...[
                                if (i > 0) const Gap(12),
                                // 예/아니오는 좁게, 선택·날짜는 넓게.
                                Expanded(
                                    flex: g[i].type == FieldType.boolean ? 2 : 3,
                                    child: _buildField(g[i])),
                              ],
                            ],
                          ),
                        const Gap(18),
                      ],
                    ],
                  ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Row(
                children: [
                  // 취소·저장은 같은 너비·높이·글자 — 한쪽만 크면 어색했다.
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                        side: const BorderSide(color: AppColors.border),
                        minimumSize: const Size.fromHeight(48),
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(
                            fontSize: AppFont.body, fontWeight: FontWeight.w700),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('취소'),
                    ),
                  ),
                  const Gap(12),
                  Expanded(
                    child: SaveKey(child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: widget.accent,
                          minimumSize: const Size.fromHeight(48),
                          padding: EdgeInsets.zero,
                          textStyle: const TextStyle(
                              fontSize: AppFont.body,
                              fontWeight: FontWeight.w700)),
                      onPressed: _submit,
                      child: const Text('저장'),
                    )),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _short = {FieldType.select, FieldType.date, FieldType.boolean};

  ThemeData _formTheme(BuildContext context) {
    final t = Theme.of(context);
    TextStyle? body(TextStyle? s) => s?.copyWith(fontSize: AppFont.body);
    return t.copyWith(
      textTheme: t.textTheme.copyWith(
        bodyLarge: body(t.textTheme.bodyLarge), // TextField 입력 글자
        titleMedium: body(t.textTheme.titleMedium), // 드롭다운 선택 글자
      ),
      inputDecorationTheme: t.inputDecorationTheme.copyWith(
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: const TextStyle(
            fontSize: AppFont.label, color: AppColors.textSecondary),
        floatingLabelStyle: const TextStyle(
            fontSize: AppFont.label, color: AppColors.textSecondary),
        hintStyle:
            const TextStyle(fontSize: AppFont.body, color: AppColors.textFaint),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      ),
    );
  }

  /// 칸을 줄 단위로 묶는다 — 이웃한 짧은 칸은 한 줄(넓은 창은 셋, 시트는 둘),
  /// 나머지는 한 칸씩. 폰처럼 좁으면 드롭다운 둘도 빠듯해서 한 칸씩 둔다.
  List<List<FieldSpec>> _groups() {
    final w = MediaQuery.sizeOf(context).width;
    final perRow = widget.inDialog ? 3 : (w >= 420 ? 2 : 1);
    final out = <List<FieldSpec>>[];
    for (final f in widget.fields) {
      final last = out.isEmpty ? null : out.last;
      if (_short.contains(f.type) &&
          last != null &&
          last.length < perRow &&
          last.every((x) => _short.contains(x.type))) {
        last.add(f);
      } else {
        out.add([f]);
      }
    }
    return out;
  }

  Widget _buildField(FieldSpec f) {
    switch (f.type) {
      case FieldType.boolean:
        // 다른 칸과 같은 높이의 테두리 상자 — 한 줄짜리 스위치 대신.
        final on = _values[f.key] == true;
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _values[f.key] = !on),
          child: InputDecorator(
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            ),
            child: Row(
              children: [
                Checkbox(
                  value: on,
                  activeColor: widget.accent,
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6)),
                  onChanged: (v) => setState(() => _values[f.key] = v == true),
                ),
                Flexible(
                  child: Text(f.label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: AppFont.body)),
                ),
              ],
            ),
          ),
        );

      case FieldType.date:
        final cur = _values[f.key] == null
            ? null
            : DateTime.tryParse(_values[f.key].toString());
        return FormField<String>(
          validator: (_) =>
              f.required && _values[f.key] == null ? '필수 항목입니다' : null,
          builder: (field) => InkWell(
            onTap: () async {
              final picked = await pickDay(context, initial: cur);
              if (picked != null) {
                setState(() => _values[f.key] =
                    picked.toIso8601String().substring(0, 10));
              }
            },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: f.showLabel ? f.label : null,
                prefixIcon: Icon(f.icon, size: 20),
                errorText: cur == null ? field.errorText : null,
              ),
              child: Text(
                cur == null ? '날짜 선택' : Dates.ymd(cur),
                style: TextStyle(
                  fontSize: AppFont.body,
                  color: cur == null
                      ? AppColors.textFaint
                      : AppColors.textPrimary,
                ),
              ),
            ),
          ),
        );

      case FieldType.select:
        return DropdownButtonFormField<String>(
          // 반 칸에 놓여도 긴 선택지가 넘치지 않게.
          isExpanded: true,
          initialValue: _values[f.key]?.toString(),
          decoration: InputDecoration(
            labelText: f.showLabel ? f.label : null,
            prefixIcon: Icon(f.icon, size: 20),
          ),
          hint: const Text('선택',
              style: TextStyle(
                  fontSize: AppFont.body, color: AppColors.textFaint)),
          dropdownColor: AppColors.surfaceAlt,
          items: [
            for (final o in f.options)
              DropdownMenuItem(value: o, child: Text(f.optionLabel(o))),
          ],
          validator: (v) =>
              f.required && (v == null || v.isEmpty) ? '필수 항목입니다' : null,
          onChanged: (v) => _values[f.key] = v,
        );

      case FieldType.longtext:
        return TextFormField(
          controller: _controllers[f.key],
          // 긴 텍스트는 내용만큼 늘어난다 — 3줄로 못박으면 안에서
          // 스크롤되고 테두리가 글자와 안 맞는다.
          minLines: f.minLines ?? 2,
          maxLines: null,
          // 여러 줄 칸은 왼쪽 아이콘을 뺀다 — 세로 가운데에 떠서 글과 안 맞았다.
          decoration: InputDecoration(
            labelText: f.showLabel ? f.label : null,
            alignLabelWithHint: true,
          ),
          validator: (v) =>
              f.required && (v == null || v.trim().isEmpty) ? '필수 항목입니다' : null,
        );

      case FieldType.money:
        // 원화 금액: 콤마 자동 + 오른쪽에 실시간 '만원' 환산.
        final ctrl = _controllers[f.key]!;
        return ValueListenableBuilder<TextEditingValue>(
          valueListenable: ctrl,
          builder: (context, value, _) {
            final digits = value.text.replaceAll(RegExp(r'[^0-9]'), '');
            final n = digits.isEmpty ? 0 : (int.tryParse(digits) ?? 0);
            return TextFormField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: false),
              inputFormatters: const [MoneyInputFormatter()],
              decoration: InputDecoration(
                labelText: f.showLabel ? f.label : null,
                prefixIcon: Icon(f.icon, size: 20),
                suffixText: n > 0 ? '${Won.compact(n)}원' : '원',
                suffixStyle: n > 0
                    ? const TextStyle(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w800,
                        fontSize: AppFont.body)
                    : const TextStyle(color: AppColors.textFaint),
              ),
              validator: (v) => f.required && (v == null || v.trim().isEmpty)
                  ? '필수 항목입니다'
                  : null,
            );
          },
        );

      case FieldType.number:
      case FieldType.percent:
        return TextFormField(
          controller: _controllers[f.key],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]')),
          ],
          decoration: InputDecoration(
            labelText: f.showLabel ? f.label : null,
            prefixIcon: Icon(f.icon, size: 20),
            suffixText: f.type == FieldType.percent ? '%' : null,
          ),
          validator: (v) {
            if (f.required && (v == null || v.trim().isEmpty)) {
              return '필수 항목입니다';
            }
            if (v != null && v.trim().isNotEmpty) {
              final n = num.tryParse(v.replaceAll(',', '').trim());
              if (n == null) return '숫자를 입력하세요';
            }
            return null;
          },
        );

      case FieldType.text:
        return TextFormField(
          controller: _controllers[f.key],
          decoration: InputDecoration(
            labelText: f.showLabel ? f.label : null,
            prefixIcon: Icon(f.icon, size: 20),
          ),
          validator: (v) =>
              f.required && (v == null || v.trim().isEmpty) ? '필수 항목입니다' : null,
        );
    }
  }
}

/// 일(day) 선택 달력 — 한 번 탭하면 선택(하이라이트), 더블클릭하면 선택+닫기.
Future<DateTime?> pickDay(BuildContext context, {DateTime? initial}) {
  final base = initial ?? DateTime.now();
  var month = DateTime(base.year, base.month);
  DateTime? selected = initial;
  // 더블클릭은 «직접» 잰다. GestureDetector(onTap + onDoubleTap)는 웹에서
  // 마우스 더블클릭을 «탭 두 번»으로 받아 선택만 되고 안 닫혔다.
  // 같은 날을 0.4초 안에 두 번 누르면 더블클릭으로 본다.
  DateTime? lastTapDay;
  final tapClock = Stopwatch()..start();
  Duration lastTapAt = Duration.zero;
  bool same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final first = DateTime(month.year, month.month, 1);
        final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
        final leading = first.weekday % 7; // 일요일 시작
        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // « » = 1년, ‹ › = 1달. 몇 년 전 날짜(예전에 읽은 책)를 달 단위로만
              // 넘기면 수십 번 눌러야 한다.
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  tooltip: '1년 전',
                  icon: const Icon(Icons.keyboard_double_arrow_left_rounded),
                  onPressed: () => setState(
                      () => month = DateTime(month.year - 1, month.month)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  tooltip: '1달 전',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => setState(
                      () => month = DateTime(month.year, month.month - 1)),
                ),
              ]),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${month.year}년 ${month.month}월',
                      style: const TextStyle(
                          fontSize: AppFont.section, fontWeight: FontWeight.w800)),
                ),
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  tooltip: '1달 뒤',
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => setState(
                      () => month = DateTime(month.year, month.month + 1)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  tooltip: '1년 뒤',
                  icon: const Icon(Icons.keyboard_double_arrow_right_rounded),
                  onPressed: () => setState(
                      () => month = DateTime(month.year + 1, month.month)),
                ),
              ]),
            ],
          ),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    for (final w in ['일', '월', '화', '수', '목', '금', '토'])
                      Expanded(
                        child: Center(
                          child: Text(w,
                              style: const TextStyle(
                                  color: AppColors.textFaint,
                                  fontSize: AppFont.label,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ),
                  ],
                ),
                const Gap(6),
                GridView.count(
                  crossAxisCount: 7,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                  children: [
                    for (var i = 0; i < leading; i++) const SizedBox(),
                    for (var d = 1; d <= daysInMonth; d++)
                      Builder(builder: (_) {
                        final date = DateTime(month.year, month.month, d);
                        final isSel = selected != null && same(selected!, date);
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            final now = tapClock.elapsed;
                            final dbl = lastTapDay != null &&
                                same(lastTapDay!, date) &&
                                now - lastTapAt <
                                    const Duration(milliseconds: 400);
                            lastTapDay = date;
                            lastTapAt = now;
                            if (dbl) {
                              Navigator.pop(ctx, date);
                            } else {
                              setState(() => selected = date);
                            }
                          },
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSel
                                  ? AppColors.primary
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                            ),
                            child: Text('$d',
                                style: TextStyle(
                                    color: isSel
                                        ? const Color(0xFF04130A)
                                        : AppColors.textPrimary,
                                    fontWeight: isSel
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    fontSize: AppFont.body)),
                          ),
                        );
                      }),
                  ],
                ),
                const Gap(6),
                const Text('날짜를 더블클릭하면 바로 선택돼요',
                    style:
                        TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소')),
            SaveKey(child: FilledButton(
                onPressed:
                    selected == null ? null : () => Navigator.pop(ctx, selected),
                child: const Text('선택'))),
          ],
        );
      },
    ),
  );
}

/// 월 전용 선택기 (연도 이동 + 12개월 버튼). 일(day) 선택 없이 해당 월만.
Future<DateTime?> pickMonth(BuildContext context, {DateTime? initial}) {
  var year = (initial ?? DateTime.now()).year;
  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => setState(() => year--),
            ),
            Text('$year년',
                style: const TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.w800)),
            IconButton(
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => setState(() => year++),
            ),
          ],
        ),
        content: SizedBox(
          width: 320,
          child: GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.6,
            children: [
              for (var mth = 1; mth <= 12; mth++)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.surfaceAlt,
                    foregroundColor: AppColors.textPrimary,
                  ),
                  onPressed: () => Navigator.pop(ctx, DateTime(year, mth)),
                  child: Text('$mth월'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 연도 선택기 (연도만 고른다).
Future<int?> pickYear(BuildContext context, {int? initial}) {
  var year = initial ?? DateTime.now().year;
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('연도 선택'),
        content: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => setState(() => year--),
            ),
            Text('$year년',
                style: const TextStyle(fontSize: AppFont.display, fontWeight: FontWeight.w800)),
            IconButton(
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => setState(() => year++),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, year),
              child: const Text('확인')),
        ],
      ),
    ),
  );
}

/// 삭제 확인 다이얼로그. [note] 는 같이 지워지는 것처럼 미리 알아야 할 일.
Future<bool> confirmDelete(BuildContext context,
    {String? name, String? note}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('삭제할까요?'),
      content: Text([
        name == null ? '이 항목을 삭제합니다.' : '“$name” 을(를) 삭제합니다.',
        if (note != null) note,
      ].join('\n')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('취소'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.rose),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('삭제'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
