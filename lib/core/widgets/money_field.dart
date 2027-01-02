// 금액 입력 공통 위젯.
//
// 이 앱은 금액을 다루는 화면이 많아서(경매·배당·자금흐름·목표) 입력 방식이
// 화면마다 다르면 매번 헷갈린다. 규칙은 하나다:
//   · 타이핑하면 천단위 콤마가 자동으로 붙는다
//   · 오른쪽에 «1,000만원» 처럼 한글 단위로 실시간 환산해 보여준다
//
// 새 금액 입력을 만들 때 TextField 를 직접 쓰지 말고 이 위젯을 쓴다.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format/formatters.dart';
import '../theme/app_theme.dart';
import '../edit/plain_controller.dart';

/// 천단위 콤마 자동 삽입 (정수만).
///
/// 커서는 고치던 숫자 옆에 그대로 둔다(2027-01-02 «맨 앞에 두고 지우고 입력했더니
/// 맨 뒤에꺼가 바뀌는데»). 콤마가 늘거나 줄어도 «앞에 있는 숫자 개수»는 같다.
class MoneyInputFormatter extends TextInputFormatter {
  const MoneyInputFormatter();

  static final _notDigit = RegExp(r'[^\d]');
  static String _digits(String s) => s.replaceAll(_notDigit, '');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    final sel = newValue.selection;
    // 커서 앞 숫자 개수. 커서를 모르면 맨 뒤.
    int before(int offset) =>
        _digits(offset < 0 ? text : text.substring(0, offset)).length;
    var digits = _digits(text);
    var base = before(sel.baseOffset), extent = before(sel.extentOffset);

    // 콤마만 지운 것이면 그 옆 숫자를 지운다 — 안 그러면 콤마가 바로 다시 붙어서
    // 아무리 눌러도 안 지워진다. 커서가 왼쪽으로 갔으면 백스페이스, 그대로면 Delete.
    final was = oldValue.selection;
    if (was.isValid &&
        was.isCollapsed &&
        sel.isCollapsed &&
        text.length < oldValue.text.length &&
        digits == _digits(oldValue.text)) {
      final at = sel.baseOffset < was.baseOffset ? base - 1 : base;
      if (at >= 0 && at < digits.length) {
        digits = digits.replaceRange(at, at + 1, '');
        base = extent = at;
      }
    }

    final formatted = moneyComma(digits);
    // 숫자 [n]개 바로 뒤 자리.
    int after(int n) {
      var i = 0;
      for (var left = n; left > 0; i++) {
        if (formatted[i] != ',') left--;
      }
      return i;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection(
          baseOffset: after(base), extentOffset: after(extent)),
    );
  }
}

/// 숫자 문자열/값에 천단위 콤마를 붙인다.
String moneyComma(Object v) {
  final s = v is num ? v.round().toString() : v.toString();
  return s.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
}

/// 콤마가 섞인 입력값을 숫자로. 못 읽으면 0.
double moneyValue(String text) =>
    double.tryParse(text.replaceAll(RegExp(r'[^\d]'), '')) ?? 0;

/// 금액 입력칸. 콤마 자동 + 오른쪽에 한글 단위 환산.
class MoneyField extends StatefulWidget {
  final String label;
  final double initial;
  final ValueChanged<double> onChanged;

  /// 환산 표시 색. 화면 강조색에 맞춘다.
  final Color accent;

  /// 여러 칸을 촘촘히 놓을 때(경매 계산기) 작게.
  final bool dense;
  final bool autofocus;
  final String? hint;
  final void Function(double)? onSubmitted;

  const MoneyField({
    super.key,
    required this.label,
    required this.initial,
    required this.onChanged,
    this.accent = AppColors.primary,
    this.dense = false,
    this.autofocus = false,
    this.hint,
    this.onSubmitted,
  });

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final TextEditingController _c;

  @override
  void initState() {
    super.initState();
    _c = PlainController(
        text: widget.initial > 0 ? moneyComma(widget.initial) : '');
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = moneyValue(_c.text);
    return TextField(
      controller: _c,
      autofocus: widget.autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: false),
      inputFormatters: const [MoneyInputFormatter()],
      onChanged: (v) {
        widget.onChanged(moneyValue(v));
        setState(() {}); // 오른쪽 환산 표시 갱신
      },
      onSubmitted:
          widget.onSubmitted == null ? null : (v) => widget.onSubmitted!(moneyValue(v)),
      style: TextStyle(fontSize: widget.dense ? AppFont.body : AppFont.section),
      decoration: InputDecoration(
        // 빈 라벨이면 칸 위에 이름을 따로 다는 화면(공매분석)이다.
        labelText: widget.label.isEmpty ? null : widget.label,
        hintText: widget.hint,
        labelStyle: TextStyle(
            fontSize: widget.dense ? AppFont.caption : AppFont.label),
        // 라벨을 «항상» 위에 띄운다. 기본값이면 빈 칸은 라벨이 가운데,
        // 값이 있는 칸은 위로 떠서 «같은 줄인데 높이가 다르게» 보인다.
        floatingLabelBehavior: FloatingLabelBehavior.always,
        isDense: widget.dense,
        contentPadding: widget.dense
            ? const EdgeInsets.fromLTRB(10, 12, 8, 8)
            : null,
        // 환산 표시는 «폭도 글자크기도 고정»이다. 예전엔 값이 들어가면
        // 글자가 커지고(12.5→14) 폭이 늘어 칸 높이와 입력 영역이 같이
        // 흔들렸다 — 타이핑할 때마다 줄이 밀려 보였다.
        suffix: SizedBox(
          width: widget.dense ? 62 : 76,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                n > 0 ? '${Won.compact(n)}원' : '원',
                maxLines: 1,
                style: TextStyle(
                  color: n > 0 ? widget.accent : AppColors.textFaint,
                  fontWeight: FontWeight.w800,
                  fontSize: widget.dense ? AppFont.caption : AppFont.label,
                ),
              ),
            ),
          ),
        ),
        filled: true,
        fillColor: AppColors.surfaceAlt,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(widget.dense ? 9 : 12),
            borderSide: BorderSide.none),
      ),
    );
  }
}
