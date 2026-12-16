// 공매 권리분석 연습지 — 데이터·명세서 파싱·판정.
//
// 온비드 «공매재산명세서»를 PDF로 올리면 [parseGongmaeSpec]이 등기 권리·임차인·
// 세금(법정기일)을 뽑고, [analyzeRights]가 날짜순으로 줄 세워 말소기준권리와
// 낙찰자 인수 금액을 판정한다. 화면은 rights_analysis_view.dart.
//
// 화면에 의존하지 않는 순수 Dart — test/gongmae_rights_test.dart 가 실제 명세서
// 줄로 돌려 본다.

/// 말소기준권리가 될 수 있는 종류.
const kBaseRightTypes = ['근저당', '가압류', '압류', '담보가등기', '경매개시결정'];

/// 등기 권리 종류 고르기.
const kRightTypes = [
  '근저당', '가압류', '압류', '담보가등기', '경매개시결정', '전세권', '임차권', '소유권이전', '기타',
];

class RightRow {
  String date; // yyyy-MM-dd, 비면 정렬에서 빠진다
  String type;
  String who; // 권리자 / 금액
  double? claim; // 명세서 «배분요구 채권액» (모르면 null)
  RightRow({this.date = '', this.type = '근저당', this.who = '', this.claim});
}

class TenantRow {
  String name;
  String move; // 전입일
  String fix; // 확정일자
  double deposit; // 보증금 (0 = 모름)
  bool requested; // 배분요구 했음 (공매공고 전 임차권등기도 배분 대상이라 '했음')
  double pay; // 예상 배분액
  String leaseReg; // 임차권등기 접수일 (없으면 '')
  TenantRow({
    this.name = '',
    this.move = '',
    this.fix = '',
    this.deposit = 0,
    this.requested = true,
    this.pay = 0,
    this.leaseReg = '',
  });
}

class TaxRow {
  String date; // 법정기일 — 납부기한 범위의 첫날
  String end; // 범위의 끝날 (한 날이면 date 와 같다)
  String who;
  TaxRow(this.date, this.who, {String? end}) : end = end ?? date;
}

/// 한 물건의 연습지 전체.
class RightsSheet {
  String no = ''; // 공매 물건번호(관리번호)
  String addr = '';
  String agency = ''; // 처분청
  String noticeDate = ''; // 공매공고일
  String claimDeadline = ''; // 배분요구 종기
  String use = ''; // 용도(다세대 등)
  List<RightRow> rights = [];
  List<TenantRow> tenants = [];
  List<TaxRow> taxes = [];
  List<String> warnings = []; // 명세서 «기타 유의 사항» 등

  void clear() {
    no = addr = agency = noticeDate = claimDeadline = use = '';
    rights = [];
    tenants = [];
    taxes = [];
    warnings = [];
  }
}

// ───────────────────────── 파싱 ─────────────────────────

/// 사람 이름은 가리지 않는다 — 소유자·등기부 이름과 맞춰 봐야 한다(2026-12-16 사용자 «이름 알 수 있으면 좋은 거 아냐»).
/// 원문이 가린 이름(«김**»)만 ○로 바꾸고, «강민호 (개명전:강용)» → «강민호(개명전 강용)».
String _person(String raw) => raw
    .trim()
    .replaceAllMapped(RegExp(r'\s*(\*+)'), (m) => '○' * m[1]!.length)
    .replaceAllMapped(RegExp(r'\s*\(\s*개명전\s*:\s*'), (_) => '(개명전 ');

class _Tok {
  final String t; // d 날짜, a 금액, ~ 범위
  final String v;
  final double n;
  final int i;
  const _Tok(this.t, this.i, {this.v = '', this.n = 0});
}

final _tokRe =
    RegExp(r'(\d{4}-\d{2}-\d{2})|(\d{1,3}(?:,\d{3})+)|(?:^|[^\d,])(0)(?![\d,])|(~)');

List<_Tok> _toks(String rest) {
  final out = <_Tok>[];
  for (final m in _tokRe.allMatches(rest)) {
    if (m[1] != null) {
      out.add(_Tok('d', m.start, v: m[1]!));
    } else if (m[2] != null) {
      out.add(_Tok('a', m.start, n: double.parse(m[2]!.replaceAll(',', ''))));
    } else if (m[3] != null) {
      out.add(_Tok('a', m.start + m[0]!.indexOf('0'), n: 0));
    } else {
      out.add(_Tok('~', m.start));
    }
  }
  return out;
}

const _rightKeys = [
  '근저당권', '저당권', '가압류', '압류', '임차권', '전세권', '담보가등기', '가등기',
  '가처분', '경매개시결정', '교부청구', '위임기관', '물건지지방자치단체', '단체',
  '임차인', '지상권', '기타',
];

const _keyType = {
  '근저당권': '근저당',
  '저당권': '근저당',
  '가압류': '가압류',
  '압류': '압류',
  '담보가등기': '담보가등기',
  '전세권': '전세권',
  '임차권': '임차권',
  '경매개시결정': '경매개시결정',
};

String _won(double n) =>
    '${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}원';

/// PDF에서 뽑은 줄들 → 연습지. 표를 하나도 못 찾으면 rights·tenants 가 빈다.
RightsSheet parseGongmaeSpec(List<String> rawLines) {
  final out = RightsSheet();
  final lines = rawLines
      .map((l) => l
          .replaceAll(RegExp(r'\(\s+'), '(')
          .replaceAll(RegExp(r'\s+\)'), ')')
          .replaceAllMapped(RegExp(r'제\s+(\d+)'), (m) => '제${m[1]}')
          .replaceAllMapped(RegExp(r'(\d+)\s+층'), (m) => '${m[1]}층'))
      .toList();
  final all = lines.join('\n');

  final no = RegExp(r'관리번호\s*(\d{4}-\d{3,6}-\d{3})').firstMatch(all) ??
      RegExp(r'(\d{4}-\d{5}-\d{3})').firstMatch(all);
  if (no != null) out.no = no[1]!;
  out.agency =
      RegExp(r'처\s*분\s*청\s+(\S+)').firstMatch(all)?[1] ?? '';
  out.noticeDate =
      RegExp(r'공매공고일\s*(\d{4}-\d{2}-\d{2})').firstMatch(all)?[1] ?? '';
  out.claimDeadline =
      RegExp(r'종기일자?\s*(\d{4}-\d{2}-\d{2})').firstMatch(all)?[1] ?? '';

  final ad = RegExp(
      r'^(서울|경기|인천|부산|대구|대전|광주|울산|세종|강원|충청|충북|충남|전북|전남|경북|경남|제주)\S*\s+\S+[구시군]\s');
  for (var i = 0; i < lines.length; i++) {
    final r = lines[i].replaceFirst(RegExp(r'.*공매재산의\s*표시\s*'), '').trim();
    if (out.use.isEmpty &&
        lines[i].contains('공매재산의 표시') &&
        RegExp(r'^[가-힣]{2,6}$').hasMatch(r)) {
      out.use = r;
    }
    if (out.addr.isEmpty && ad.hasMatch('$r ') && RegExp(r'\d').hasMatch(r)) {
      final next = i + 1 < lines.length ? lines[i + 1].trim() : '';
      out.addr = r + (RegExp(r'^(호|제?\d+호)$').hasMatch(next) ? ' $next' : '');
    }
  }

  var iOcc = -1, iTen = -1, iRt = -1, iEnd = lines.length, iNote = -1;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (iOcc < 0 && RegExp(r'이용\s*및\s*점유현황').hasMatch(l)) {
      iOcc = i;
    } else if (iTen < 0 && RegExp(r'임차인\s*배분\s*요구\s*및\s*채권신고').hasMatch(l)) {
      iTen = i;
    } else if (iRt < 0 &&
        RegExp(r'배분\s*요구\s*및\s*채권신고\s*현황').hasMatch(l) &&
        !l.contains('임차인')) {
      iRt = i;
    } else if (iRt >= 0 &&
        i > iRt &&
        iEnd == lines.length &&
        RegExp(r'공매재산에\s*대하여|^\*\s*채권신고').hasMatch(l)) {
      iEnd = i;
    }
    if (iNote < 0 && RegExp(r'기타\s*유의\s*사항').hasMatch(l)) iNote = i;
  }

  // 등기 권리 + 세금(법정기일). 임차권등기는 아래에서 임차인과 합친다.
  final leases = <(String, double, String)>[];
  if (iRt >= 0) {
    for (var i = iRt + 1; i < iEnd; i++) {
      final mm = RegExp(r'^\s*(\d{1,3})\s+(\S+)\s*(.*)$').firstMatch(lines[i]);
      if (mm == null) continue;
      var key = mm[2]!, rest = mm[3]!;
      if (!_rightKeys.contains(key)) {
        if (!RegExp(r'\d{4}-\d{2}-\d{2}').hasMatch(rest)) continue;
        rest = '$key $rest';
        key = '단체';
      }
      if (key == '임차인') continue;
      final tk = _toks(rest);
      var nm = rest.substring(0, tk.isEmpty ? rest.length : tk.first.i)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final pre = <String>[], amts = <double>[];
      var seenA = false;
      List<String>? rng;
      for (var k = 0; k < tk.length; k++) {
        final t = tk[k];
        if (t.t == 'a') {
          seenA = true;
          amts.add(t.n);
        } else if (t.t == 'd') {
          if (k + 2 < tk.length && tk[k + 1].t == '~' && tk[k + 2].t == 'd') {
            rng = [t.v, tk[k + 2].v];
            k += 2;
          } else if (!seenA) {
            pre.add(t.v);
          }
        }
      }
      final reg = pre.isEmpty ? '' : pre.first;
      // 칸이 좁아 다음 줄로 넘어간 괄호(«강**(개명전 :» …)는 떼어 낸다.
      nm = _person(nm.replaceFirst(RegExp(r'\s*\([^)]*$'), ''));
      if (nm.isEmpty) nm = '(권리자 원문 확인)';
      final isPublic =
          RegExp(r'^(교부청구|위임기관|단체|물건지지방자치단체)$').hasMatch(key);
      final sa = amts.isNotEmpty ? amts[0] : 0.0;
      final ca = amts.length > 1 ? amts[1] : 0.0;
      var typ = _keyType[key];
      if (typ == null && reg.isNotEmpty) typ = isPublic ? '압류' : '기타';
      if (reg.isNotEmpty && typ != null) {
        out.rights.add(RightRow(
          date: reg,
          type: typ,
          who: nm +
              (sa > 0 ? ' ${_won(sa)}' : '') +
              (typ == '기타' ? ' ($key)' : ''),
          claim: amts.length > 1 ? ca : null,
        ));
        if (typ == '임차권') leases.add((nm, sa, reg));
      }
      if (rng != null) {
        out.taxes.add(TaxRow(rng[0], nm + (ca > 0 ? ' ${_won(ca)}' : ''), end: rng[1]));
      }
    }
  }

  // 임차인 — «임차인 배분요구» 표가 먼저, 비어 있으면 «점유현황» 표
  void scan(int a, int b, String src) {
    for (var i = a; i < b; i++) {
      final l = lines[i];
      if (RegExp(r'성명|계약일자|전입신고일자|확정일자').hasMatch(l) &&
          !RegExp(r'\d{4}-\d{2}-\d{2}').hasMatch(l)) {
        continue;
      }
      final tk = _toks(l);
      if (!tk.any((t) => t.t == 'd')) continue;
      if (src == 'occ' && RegExp(r'^\s*\d{1,3}\s').hasMatch(l)) continue;
      final pre = <String>[], post = <String>[], amts = <double>[];
      var seenA = false;
      for (final t in tk) {
        if (t.t == 'a') {
          seenA = true;
          amts.add(t.n);
        } else if (t.t == 'd') {
          (seenA ? post : pre).add(t.v);
        }
      }
      var head = l.substring(0, tk.first.i).trim();
      while (true) {
        final h2 = head.replaceFirst(
            RegExp(r'^(주거|주택|상가|점유|임차인|점유자|소유자|기타|임대차|전입세대주|전입세)\s+'),
            '');
        if (h2 == head) break;
        head = h2;
      }
      // «미상» 칸(계약일자 등)은 이름이 아니다.
      head = head.replaceAll(RegExp(r'\s*미상\s*'), ' ').trim();
      final nm = _person(head.split(RegExp(r'\s+')).first);
      if (nm.isEmpty) continue;
      var move = '', fix = '';
      if (pre.length >= 3) {
        move = pre[1];
        fix = pre[2];
      } else if (pre.length == 2) {
        move = pre[0];
        fix = pre[1];
      } else if (pre.length == 1) {
        move = pre[0];
      }
      if (src == 'occ' &&
          out.tenants.any((t) => t.move.isNotEmpty && t.move == move && t.name[0] == nm[0])) {
        continue;
      }
      out.tenants.add(TenantRow(
        name: nm,
        move: move,
        fix: fix,
        deposit: amts.isNotEmpty ? amts[0] : 0,
        requested: post.isNotEmpty,
      ));
    }
  }

  if (iTen >= 0) scan(iTen + 1, iRt >= 0 ? iRt : lines.length, 'ten');
  if (iOcc >= 0) {
    scan(iOcc + 1, iTen >= 0 ? iTen : (iRt >= 0 ? iRt : lines.length), 'occ');
  }

  _mergeLeases(out, leases);

  if (iNote >= 0) {
    final buf = <String>[];
    for (var i = iNote + 1; i < lines.length; i++) {
      final l = lines[i].trim();
      if (l.startsWith('▣') || RegExp(r'^\d{4}\.\d{2}\.\d{2}$').hasMatch(l)) break;
      if (l.startsWith('-')) {
        buf.add(l.substring(1).trim());
      } else if (buf.isNotEmpty) {
        buf[buf.length - 1] = '${buf.last}$l';
      }
    }
    out.warnings = buf;
  }

  out.rights.sort((a, b) => a.date.compareTo(b.date));
  out.taxes.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

/// 임차권등기 — 공매공고 전에 등기됐으면 배분요구가 없어도 등기된 보증금으로 배분
/// 대상이다(국세징수법 제76조⑤⑥). 임차인 표에 없으면 임차인으로 넣는다 — 전입일·
/// 확정일자는 명세서에 없어 등기부(임차권 칸)에서 채운다.
void _mergeLeases(RightsSheet out, List<(String, double, String)> leases) {
  for (final (nm, amt, reg) in leases) {
    final name = _person(nm.split(RegExp(r'[\s(]')).first);
    TenantRow? t;
    for (final x in out.tenants) {
      if (x.name.isNotEmpty &&
          name.isNotEmpty &&
          x.name[0] == name[0] &&
          (x.deposit <= 0 || amt <= 0 || x.deposit == amt)) {
        t = x;
        break;
      }
    }
    if (t == null) {
      out.tenants.add(TenantRow(name: name, deposit: amt, leaseReg: reg));
    } else {
      t
        ..leaseReg = reg
        ..requested = true;
      if (t.deposit <= 0) t.deposit = amt;
    }
  }
}

// ───────────────────── 행크 공매 상세 ─────────────────────

/// 등기부 권리 이름(«근저당권설정»·«주택임차권») → 연습지 종류. 소유권·공매공고처럼 판정에 안 쓰는 건 null.
String? _rgType(String n) {
  if (n.contains('저당')) return '근저당';
  if (n.contains('가압류')) return '가압류';
  if (n.endsWith('압류')) return '압류';
  if (n.contains('담보가등기')) return '담보가등기';
  if (n.contains('전세권')) return '전세권';
  if (n.contains('임차권')) return '임차권';
  if (RegExp('경매개시|임의경매|강제경매').hasMatch(n)) return '경매개시결정';
  if (RegExp('가처분|가등기|지상권').hasMatch(n)) return '기타';
  return null;
}

/// 행크 «물건 상세»의 점유 설명 → 유의 사항 줄. 칸이 좁아 넘어간 줄(«탐\n문됨»)은 앞 줄에 잇는다.
List<String> _notes(String s) {
  final out = <String>[];
  for (var l in s.replaceAll('\r', '').split('\n')) {
    l = l.trim();
    // «1.본건 개요 및 현황» 같은 제목, «2026/11/09» 같은 날짜 줄은 뺀다.
    if (l.isEmpty || RegExp(r'^\d+\.|^\d{4}/\d{2}/\d{2}$').hasMatch(l)) continue;
    if (l.startsWith('-') || out.isEmpty || RegExp(r'[.다됨함람음요]$').hasMatch(out.last)) {
      out.add(l.replaceFirst(RegExp(r'^-\s*'), ''));
    } else {
      out[out.length - 1] = '${out.last}$l';
    }
  }
  return out;
}

/// 행크 공매 상세(이 맥의 매일 동기화가 받아 앱 파일 저장소에 둔다 — knowledge 버킷 «사용자 id/onbid/물건 id.json») → 연습지.
/// 명세서 PDF와 같은 표라 [parseGongmaeSpec]과 같은 규칙으로 채운다.
///   dstb 배분요구 및 채권신고 → 등기 권리 + 세금(법정기일)
///   leas 임대차 → 임차인, ocpy 전입세대 중 임대차에 없는 사람도 임차인(보증금 모름)
///   rg 등기부에만 있는 권리(배분요구 안 한 근저당·가처분 등)는 날짜·종류가 겹치지 않을 때 더한다.
RightsSheet sheetFromHankOnbid(Map<String, dynamic> spec) {
  final out = RightsSheet();
  List<Map> items(String k) => [for (final x in (spec[k] as List? ?? const [])) if (x is Map) x];
  String s(Object? v) => (v ?? '').toString().trim();
  double n(Object? v) => v is num ? v.toDouble() : double.tryParse(s(v).replaceAll(',', '')) ?? 0;
  final b = spec['base'] is Map ? spec['base'] as Map : const {};
  final dstb = items('dstb');
  // 처분청 = 공매를 맡긴 기관(압류재산이면 세무서·구청). 행크 dlgtOrg 가 비면 «위임기관» 줄.
  final dlgt = s(b['dlgtOrg']).isNotEmpty
      ? s(b['dlgtOrg'])
      : s(dstb.firstWhere((x) => s(x['dvsnNm']) == '위임기관', orElse: () => const {})['irpsNm']);
  out
    ..no = s(b['mgmtNo'])
    ..addr = s(b['cltrNm'])
    ..agency = dlgt.isNotEmpty ? dlgt : s(b['orgNm'])
    ..claimDeadline = s(b['dstbEndDt'])
    ..use = s(b['ctgrNm'])
    ..warnings = _notes(s(b['etcDtl']));

  final leases = <(String, double, String)>[];
  for (final x in dstb) {
    final key = s(x['dvsnNm']);
    if (key == '임차인') continue;
    final reg = s(x['rgstDt']);
    var nm = _person(s(x['irpsNm']));
    if (nm.isEmpty) nm = '(권리자 원문 확인)';
    final sa = n(x['stupAmt']), ca = n(x['rqrAmt']);
    final isPublic = RegExp(r'^(교부청구|위임기관|단체|물건지지방자치단체)$').hasMatch(key);
    var typ = _keyType[key];
    if (typ == null && reg.isNotEmpty) typ = isPublic ? '압류' : '기타';
    if (reg.isNotEmpty && typ != null) {
      out.rights.add(RightRow(
        date: reg,
        type: typ,
        who: nm + (sa > 0 ? ' ${_won(sa)}' : '') + (typ == '기타' ? ' ($key)' : ''),
        claim: ca,
      ));
      if (typ == '임차권') leases.add((nm, sa, reg));
    }
    final lgl = RegExp(r'\d{4}-\d{2}-\d{2}').allMatches(s(x['lglDt'])).map((m) => m[0]!).toList();
    if (lgl.isNotEmpty) {
      out.taxes.add(TaxRow(lgl.first, nm + (ca > 0 ? ' ${_won(ca)}' : ''), end: lgl.last));
    }
  }
  for (final x in items('rg')) {
    final rgNm = s(x['rgNm']), reg = s(x['rcDt']);
    final typ = _rgType(rgNm);
    if (typ == null || reg.isEmpty || out.rights.any((r) => r.date == reg && r.type == typ)) continue;
    final amt = n(x['cAmt']);
    final nm = _person(s(x['prsn']));
    out.rights.add(RightRow(
      date: reg,
      type: typ,
      who: '$nm${amt > 0 ? ' ${_won(amt)}' : ''}${typ == '기타' ? ' ($rgNm)' : ''} · 등기부',
    ));
    if (typ == '임차권') leases.add((nm, amt, reg));
  }

  for (final x in items('leas')) {
    out.tenants.add(TenantRow(
      name: _person(s(x['irpsNm'])),
      move: s(x['mvnDt']),
      fix: s(x['fixDt']),
      deposit: n(x['tdpsAmt']),
      requested: s(x['rqrDt']).isNotEmpty,
    ));
  }
  // 지금 소유자 = 등기부 마지막 소유권(가등기 빼고). 전입세대 이름은 온비드부터 «김**»라 성만 맞춰 본다.
  final own = [
    for (final x in items('rg'))
      if (s(x['rgNm']).contains('소유권') && !s(x['rgNm']).contains('가등기')) x
  ]..sort((a, b) => s(a['rcDt']).compareTo(s(b['rcDt'])));
  final owner = own.isEmpty ? '' : s(own.last['prsn']).replaceFirst(RegExp(r'\s*외\s*\d+명$'), '');
  final ownerIsPerson = RegExp(r'^[가-힣]{2,4}$').hasMatch(owner);
  for (final x in items('ocpy')) {
    // «note 전입세대주 · rltnNm 이름 · ctrtDt 계약일 · tdpsAmt 보증금»으로 오는 물건도 있다.
    var nm = _person(s(x['nm']));
    if (nm.isEmpty && s(x['note']).isNotEmpty) nm = _person(s(x['rltnNm']));
    final move = s(x['mvnDt']), ctrt = s(x['ctrtDt']);
    if (nm.isEmpty) continue;
    if (out.tenants.any((t) => t.move.isNotEmpty && t.move == move && t.name.isNotEmpty && t.name[0] == nm[0])) {
      continue;
    }
    if (ownerIsPerson && nm[0] == owner[0]) {
      out.warnings.add('전입세대 $nm: 소유자($owner)와 성이 같음 → 소유자 본인·가족이면 임차인 아님 (전입세대 열람으로 확인)');
    }
    out.tenants.add(TenantRow(
      name: ctrt.isEmpty ? nm : '$nm · 계약 $ctrt',
      move: move,
      deposit: n(x['tdpsAmt']),
      requested: false,
    ));
  }
  _mergeLeases(out, leases);

  out.rights.sort((a, b) => a.date.compareTo(b.date));
  out.taxes.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

// ───────────────────────── 판정 ─────────────────────────

enum EvKind { right, move, fix, tax }

enum Tone { go, warn, stop, base, none }

class TimelineEvent {
  final String date;
  final String text;
  final EvKind kind;
  final String tag;
  final Tone tone;
  final bool isBase;
  const TimelineEvent(this.date, this.text, this.kind, this.tag, this.tone,
      {this.isBase = false});
}

class RightsVerdict {
  /// 0 입찰 검토 · 1 전화 확인 · 2 PASS 검토. 말소기준이 없으면 null.
  final int? level;
  final String headline;
  final double total; // 인수 가능 금액 합계
  final List<String> notes;
  final RightRow? base;
  final List<TimelineEvent> timeline;
  const RightsVerdict(
      this.level, this.headline, this.total, this.notes, this.base, this.timeline);
}

RightsVerdict analyzeRights(RightsSheet s) {
  final rs = s.rights.where((r) => r.date.isNotEmpty).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  RightRow? base;
  for (final r in rs) {
    if (kBaseRightTypes.contains(r.type)) {
      base = r;
      break;
    }
  }
  final bd = base?.date;

  // 세금 법정기일과 비교할 임차인 기준일 — 전입·확정 중 늦은 날, 그중 가장 빠른 임차인.
  final refs = s.tenants
      .where((t) => t.move.isNotEmpty)
      .map((t) => t.fix.isNotEmpty && t.fix.compareTo(t.move) > 0 ? t.fix : t.move)
      .toList()
    ..sort();
  final ref = refs.isEmpty ? null : refs.first;

  final ev = <TimelineEvent>[];
  for (final r in rs) {
    final text = '${r.type}${r.who.isNotEmpty ? ' · ${r.who}' : ''}';
    if (bd == null) {
      ev.add(TimelineEvent(r.date, text, EvKind.right, '', Tone.none));
    } else if (identical(r, base)) {
      ev.add(TimelineEvent(r.date, text, EvKind.right, '말소기준권리', Tone.base, isBase: true));
    } else if (r.type == '임차권' && r.date.compareTo(bd) >= 0) {
      // 등기는 기준보다 늦어도 대항력은 전입일로 정해진다.
      final mv = s.tenants
          .firstWhere((t) => t.leaseReg == r.date, orElse: TenantRow.new)
          .move;
      ev.add(mv.isEmpty
          ? TimelineEvent(r.date, text, EvKind.right, '전입일 확인 · 기준보다 빠르면 대항력 (임차인 칸)', Tone.warn)
          : mv.compareTo(bd) < 0
              ? TimelineEvent(r.date, text, EvKind.right, '대항력 있음 (전입이 기준보다 빠름) · 인수 확인', Tone.stop)
              : TimelineEvent(r.date, text, EvKind.right, '소멸 (전입도 기준 뒤)', Tone.go));
    } else if (r.date.compareTo(bd) >= 0) {
      ev.add(TimelineEvent(r.date, text, EvKind.right, '소멸 (인수 없음)', Tone.go));
    } else {
      ev.add(TimelineEvent(r.date, text, EvKind.right, '말소기준보다 빠름 · 인수 확인', Tone.stop));
    }
  }
  for (final t in s.tenants) {
    final nm = t.name.isEmpty ? '임차인' : t.name;
    if (t.move.isNotEmpty) {
      ev.add(bd == null
          ? TimelineEvent(t.move, '전입 · $nm', EvKind.move, '', Tone.none)
          : t.move.compareTo(bd) < 0
              ? TimelineEvent(t.move, '전입 · $nm', EvKind.move, '대항력 있음 (기준보다 빠름)', Tone.stop)
              : TimelineEvent(t.move, '전입 · $nm', EvKind.move, '대항력 없음 (기준과 같거나 늦음)', Tone.go));
    }
    if (t.fix.isNotEmpty) {
      ev.add(bd == null
          ? TimelineEvent(t.fix, '확정일자 · $nm', EvKind.fix, '', Tone.none)
          : t.fix.compareTo(bd) < 0
              ? TimelineEvent(t.fix, '확정일자 · $nm', EvKind.fix, '우선변제 앞섬', Tone.warn)
              : TimelineEvent(t.fix, '확정일자 · $nm', EvKind.fix, '우선변제 늦음 (기준 뒤)', Tone.warn));
    }
  }
  for (final x in s.taxes) {
    if (x.date.isEmpty) continue;
    final span = x.end.isNotEmpty && x.end != x.date;
    // 시작일은 날짜 칸에 있으니 끝날만 붙인다.
    final text = '세금 법정기일${span ? ' ~ ${x.end}' : ''} · ${x.who}';
    ev.add(ref == null
        ? TimelineEvent(x.date, text, EvKind.tax, '', Tone.none)
        : x.date.compareTo(ref) >= 0
            ? TimelineEvent(x.date, text, EvKind.tax,
                '최초 법정기일도 임차인보다 늦음 · 임차인 우선 (당해세 여부만 확인)', Tone.go)
            : span && x.end.compareTo(ref) >= 0
                ? TimelineEvent(x.date, text, EvKind.tax,
                    '일부 건만 임차인보다 빠를 수 있음 · 건별 법정기일 · 당해세 확인', Tone.warn)
                : TimelineEvent(x.date, text, EvKind.tax, '임차인보다 빠름 · 당해세 여부 확인', Tone.warn));
  }
  // 날짜가 같으면 권리 → 전입 → 확정 → 세금 순 (입력 순서와 상관없이 고정)
  ev.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.kind.index.compareTo(b.kind.index);
  });

  if (base == null) {
    return RightsVerdict(null, '입력 대기', 0, ['말소기준권리(근저당·가압류·압류 등) 날짜를 먼저 입력'],
        null, ev);
  }

  var total = 0.0, worst = 0;
  final notes = <String>[];
  for (final t in s.tenants) {
    final nm = t.name.isEmpty ? '임차인' : t.name;
    if (t.move.isEmpty) {
      notes.add(t.leaseReg.isNotEmpty
          ? '$nm: 임차권등기(${t.leaseReg}) → 전입일·확정일자를 등기부 임차권 칸에서 확인해 입력 (전입이 말소기준보다 빠르면 대항력)'
          : '$nm: 전입일 없음 → 전입세대 열람 내용과 비교 필요 (전화 확인)');
      if (worst < 1) worst = 1;
      continue;
    }
    if (t.move.compareTo(bd!) >= 0) {
      notes.add('$nm: 전입이 말소기준보다 늦음 → 대항력 없음, 인수 없음');
      continue;
    }
    if (t.leaseReg.isNotEmpty && t.requested) {
      notes.add('$nm: 임차권등기(${t.leaseReg}) → 배분요구가 없어도 등기된 보증금으로 배분 대상 '
          '(국세징수법 제76조⑥) · 배분에 넣는지 담당자 확인');
    }
    if (t.deposit <= 0) {
      worst = 2;
      notes.add('$nm: 대항력 있음 + 보증금 미상 → 전액 인수될 수 있음 (보증금부터 확인)');
      continue;
    }
    if (!t.requested) {
      total += t.deposit;
      worst = 2;
      notes.add('$nm: 대항력 있음 + 배분요구 안 함 → 보증금 ${_won(t.deposit)} 전액 인수 위험');
      continue;
    }
    if (t.fix.isNotEmpty && t.fix.compareTo(bd) >= 0) {
      notes.add('$nm: 확정일자가 말소기준보다 늦음 → 세금·선순위 채권보다 뒤, 배분 부족 가능');
    }
    final gap = t.deposit - t.pay;
    if (t.pay > 0 && gap <= 0) {
      if (worst < 1) worst = 1;
      notes.add('$nm: 대항력 있음 + 배분요구 함 → 예상 배분이 보증금 이상 · 담당자에게 확인');
    } else if (t.pay > 0) {
      total += gap;
      worst = 2;
      notes.add('$nm: 보증금 ${_won(t.deposit)} 중 예상 배분 ${_won(t.pay)} → 부족분 ${_won(gap)} 인수 위험');
    } else {
      total += t.deposit;
      worst = 2;
      notes.add('$nm: 대항력 있음 + 배분요구 함 · 예상 배분액 미입력 → 최악이면 ${_won(t.deposit)} 인수 (배분표 예상해 입력)');
    }
  }
  // 말소기준 근저당의 신고 채권이 0 — 이미 갚은 빈 근저당이면 매각 전에 말소될 수 있다.
  if (base.type == '근저당' && base.claim == 0) {
    if (worst < 1) worst = 1;
    notes.add('말소기준 근저당 ${base.who}: 신고 채권 0 → 빈 근저당이면 매각 전에 말소될 수 있음 · '
        '그러면 다음 권리가 말소기준이 되어 그 사이 권리(가등기 등)·전입이 인수될 수 있음 (등기부·담당자 확인)');
  }
  if (s.tenants.isEmpty) {
    notes.add('임차인 정보 없음 → 전입세대 열람·점유관계 확인 후 입력');
    return RightsVerdict(1, '전화 확인 · 임차인 정보 없음', total, notes, base, ev);
  }
  // 말소기준보다 앞선 등기 권리(전세권·가처분 등)는 낙찰자가 떠안는다.
  final senior = rs
      .where((r) => r.date.compareTo(bd!) < 0 && r.type != '소유권이전')
      .toList();
  for (final r in senior) {
    if (worst < 1) worst = 1;
    notes.add('${r.type} ${r.who}: 말소기준보다 빠름 → 인수 여부 등기부 원문 확인');
  }
  const heads = ['입찰 검토 · 인수 대상 없음', '전화 확인 · 배분 여부 확인', 'PASS 검토 · 인수 금액 발생 가능'];
  return RightsVerdict(worst, heads[worst], total, notes, base, ev);
}

/// 날짜 입력 정리 — «2020.10.19», «20201019», «2020-1-9» → «2020-10-19». 못 읽으면 그대로.
String normalizeDate(String s) {
  final t = s.trim();
  final m = RegExp(r'^(\d{4})[.\-/ ]?\s*(\d{1,2})[.\-/ ]?\s*(\d{1,2})\.?$').firstMatch(t);
  if (m == null) return t;
  final mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return t;
  return '${m[1]}-${mo.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}
