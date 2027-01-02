// 금액 칸 — 콤마가 저절로 붙고, 커서는 고치던 자리에 남는다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/widgets/money_field.dart';

/// «3|50,000» — 막대가 커서.
TextEditingValue v(String s) => TextEditingValue(
    text: s.replaceAll('|', ''),
    selection: TextSelection.collapsed(offset: s.indexOf('|')));
String show(TextEditingValue x) =>
    x.text.replaceRange(x.selection.baseOffset, x.selection.baseOffset, '|');

void main() {
  const f = MoneyInputFormatter();

  test('커서는 고치던 숫자 옆에 남는다', () {
    for (final (what, from, typed, want) in [
      ('맨 앞 숫자를 백스페이스로', '3|50,000', '|50,000', '|50,000'),
      ('맨 앞 숫자를 Delete 로', '|350,000', '|50,000', '|50,000'),
      ('이어서 맨 앞에 새 숫자', '|50,000', '4|50,000', '4|50,000'),
      ('앞에 붙이면 콤마가 하나 는다', '4|50,000', '45|50,000', '4,5|50,000'),
      ('가운데를 지우면 콤마가 준다', '1,2|34', '1,|34', '1|34'),
      ('가운데에 넣기', '1,2|34', '1,29|34', '12,9|34'),
      ('맨 뒤에 넣기', '1,234|', '1,2345|', '12,345|'),
      ('맨 뒤를 지우기', '12,345|', '12,34|', '1,234|'),
      ('0 만 남아도 자리는 그대로 — 100만의 1 을 지우고 2 를 넣는 중',
          '1|,000,000', '|,000,000', '|000,000'),
      ('그다음 2', '|000,000', '2|000,000', '2|,000,000'),
      ('콤마 뒤에서 백스페이스는 앞 숫자를', '1,|234', '1|234', '|234'),
      ('콤마 앞에서 Delete 는 뒤 숫자를', '1|,234', '1|234', '1|34'),
      ('붙여 넣기', '|', '3,500,000원|', '3,500,000|'),
      ('다 지우기', '3|', '|', '|'),
      ('숫자가 아닌 글자는 안 들어간다', '1,2|34', '1,2ㄱ|34', '1,2|34'),
    ]) {
      expect(show(f.formatEditUpdate(v(from), v(typed))), want, reason: what);
    }
  });

  test('골라 지우기, 커서를 모를 때', () {
    // «1,[234],567» 을 골라 지우면 그 자리에.
    final cut = f.formatEditUpdate(
        const TextEditingValue(
            text: '1,234,567',
            selection: TextSelection(baseOffset: 2, extentOffset: 5)),
        v('1,|,567'));
    expect(show(cut), '1|,567');
    // 콤마만 골라 지우면 숫자는 그대로.
    final comma = f.formatEditUpdate(
        const TextEditingValue(
            text: '1,234',
            selection: TextSelection(baseOffset: 1, extentOffset: 2)),
        v('1|234'));
    expect(show(comma), '1|,234');
    expect(
        show(f.formatEditUpdate(
            TextEditingValue.empty, const TextEditingValue(text: '5000'))),
        '5,000|');
  });

  testWidgets('금액 칸 — 맨 앞을 지우고 치면 맨 앞이 바뀐다', (t) async {
    double? got;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MoneyField(
                label: '금액', initial: 350000, onChanged: (x) => got = x))));
    await t.showKeyboard(find.byType(TextField));
    final c = t.widget<TextField>(find.byType(TextField)).controller!;
    expect(c.text, '350,000');

    c.selection = const TextSelection.collapsed(offset: 1);
    await t.pump();
    t.testTextInput.updateEditingValue(v('|50,000'));
    await t.pump();
    expect(show(c.value), '|50,000');
    t.testTextInput.updateEditingValue(v('4|50,000'));
    await t.pump();
    expect(show(c.value), '4|50,000');
    expect(got, 450000);
  });
}
