// 공매 권리분석 — PDF 글자를 «줄» 단위로 뽑는다 (lib/features/auction/rights/pdf_lines.dart 가 부른다).
// pdf.js 는 처음 쓸 때만 받는다. 파일은 브라우저 안에서만 읽고 어디에도 보내지 않는다.
(function () {
  var V = '3.11.174';
  var BASE = 'https://cdnjs.cloudflare.com/ajax/libs/pdf.js/' + V + '/';
  var ready = null;

  function load(src) {
    return new Promise(function (ok, no) {
      var s = document.createElement('script');
      s.src = src;
      s.onload = ok;
      s.onerror = function () { no(new Error('load ' + src)); };
      document.head.appendChild(s);
    });
  }

  function need() {
    if (!ready) {
      ready = load(BASE + 'pdf.min.js').then(function () {
        window.pdfjsLib.GlobalWorkerOptions.workerSrc = BASE + 'pdf.worker.min.js';
      });
    }
    return ready;
  }

  // 같은 높이(y 3pt 안)의 글자 조각을 왼쪽→오른쪽으로 이어 한 줄로 만든다.
  function pageLines(pg) {
    return pg.getTextContent().then(function (tc) {
      var its = tc.items
        .filter(function (i) { return i.str && i.str.trim(); })
        .map(function (i) {
          return { s: i.str, x: i.transform[4], y: i.transform[5], w: i.width || 0,
            h: Math.abs(i.transform[3]) || Math.abs(i.transform[0]) || 8 };
        });
      its.sort(function (a, b) { return b.y - a.y || a.x - b.x; });
      var ls = [], cur = null;
      its.forEach(function (i) {
        if (cur && Math.abs(cur.y - i.y) <= 3) cur.p.push(i);
        else { cur = { y: i.y, p: [i] }; ls.push(cur); }
      });
      return ls.map(function (l) {
        l.p.sort(function (a, b) { return a.x - b.x; });
        // 온비드 명세서는 글자 하나하나가 따로 나온다 — 조각마다 띄우면 날짜가
        // «2 0 2 6 - …» 이 된다. 실제로 벌어진 틈(글자 높이의 1/4 넘게)에만 띄운다.
        var out = '', prev = null;
        l.p.forEach(function (i) {
          if (prev && i.x - (prev.x + prev.w) > Math.max(prev.h, i.h) * 0.25) out += ' ';
          out += i.s;
          prev = i;
        });
        return out.replace(/\s+/g, ' ').trim();
      });
    });
  }

  // bytes: Uint8Array → Promise<{pages, lines: string[]}>
  window.hyPdfLines = function (bytes) {
    return need()
      .then(function () { return window.pdfjsLib.getDocument({ data: bytes }).promise; })
      .then(function (doc) {
        var all = [], ch = Promise.resolve(), n = Math.min(doc.numPages, 20);
        for (var p = 1; p <= n; p++) (function (p) {
          ch = ch.then(function () { return doc.getPage(p); })
            .then(pageLines)
            .then(function (l) { all = all.concat(l); });
        })(p);
        return ch.then(function () { return { pages: doc.numPages, lines: all }; });
      });
  };
})();
