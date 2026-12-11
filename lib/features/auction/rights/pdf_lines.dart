// PDF 고르기 → 글자를 줄 단위로 뽑기 (web/pdf_lines.js 의 hyPdfLines).
// 파일은 브라우저 안에서만 읽는다 — 서버·Storage 에 올리지 않는다.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

extension type _PdfResult._(JSObject _) implements JSObject {
  external int get pages;
  external JSArray<JSString> get lines;
}

@JS('hyPdfLines')
external JSPromise<_PdfResult> _hyPdfLines(JSUint8Array bytes);

class PdfText {
  final String name;
  final int pages;
  final List<String> lines;
  const PdfText(this.name, this.pages, this.lines);
}

Future<void>? _loading;

Future<void> _ensureScript() => _loading ??= () {
      if (globalContext.has('hyPdfLines')) return Future<void>.value();
      final c = Completer<void>();
      final s = web.HTMLScriptElement()..src = 'pdf_lines.js';
      s.onload = ((web.Event _) => c.complete()).toJS;
      s.onerror = ((web.Event _) {
        _loading = null;
        c.completeError('pdf_lines.js');
      }).toJS;
      web.document.head!.appendChild(s);
      return c.future;
    }();

/// 파일 선택창을 띄운다. 취소하면 null.
Future<web.File?> pickPdfFile() {
  final c = Completer<web.File?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.pdf,application/pdf';
  input.onchange = ((web.Event _) {
    if (!c.isCompleted) c.complete(input.files?.item(0));
  }).toJS;
  input.addEventListener(
      'cancel',
      ((web.Event _) {
        if (!c.isCompleted) c.complete(null);
      }).toJS);
  input.click();
  return c.future;
}

Future<PdfText> readPdfLines(web.File f) async {
  await _ensureScript();
  final buf = await f.arrayBuffer().toDart;
  final bytes = buf.toDart.asUint8List();
  final r = await _hyPdfLines(Uint8List.fromList(bytes).toJS).toDart;
  return PdfText(f.name, r.pages, r.lines.toDart.map((s) => s.toDart).toList());
}
