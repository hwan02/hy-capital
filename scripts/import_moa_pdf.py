#!/usr/bin/env python3
"""서울시 «모아타운 추진현황» 표(PDF)를 zones 에 반영한다.

서울도시공간포털 API(sync_moa_zones.py)는 «주민제안» 구역을 거의 안 준다.
포털 107곳 ↔ 서울시 표 133곳 — 26곳이 앱에서 통째로 빠져 있었고,
그중 20곳이 「관리계획 수립 중」 = «매수 A(저점)» 구간이다.

그리고 «권리산정기준일»이 전부 틀려 있었다. 포털의 rfencDt 를 그대로
rights_date 에 넣어 왔는데, 107곳 중 73곳이 값이 똑같이 2025-11-30 이다 —
그건 갱신일자지 권리산정기준일이 아니다. 이 표에는 구역마다 «진짜» 기준일이
적혀 있다. 그 날짜는 「사용승인일 > 기준일 → 현금청산」 판정에 쓰므로
틀리면 살 수 있는 물건을 못 산다고 하거나 그 반대가 된다.

【단계는 «올리기만» 한다】
표(2026-09-08)와 포털이 29곳에서 어긋난다. 앱이 뒤처진 쪽(대상지선정인데
표는 수립 중)은 올린다. 반대로 앱이 «관리지역고시»인데 표가 「수립 중」인
15곳은 «내리지 않는다» — 내리면 이미 오른 구역이 저점(매수 A)으로 보인다.
대신 memo 에 «표와 다름 — 확인» 을 남긴다. 어느 쪽이 맞는지는 구청 고시로.
조합설립(8) 이상은 포털에 안 나오는 값이라 손대지 않는다.

    python3 scripts/import_moa_pdf.py --dry     # 화면에만
    HY_PASSWORD='...' python3 scripts/import_moa_pdf.py
"""
import json
import os
import re
import sys
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data", "moa_seoul_2026-09-08.json")
SRC_LABEL = "서울시 「모아타운 추진현황」 표 (2026-09-08)"

SB = "https://rbksmjnfaqglnzypgxqa.supabase.co"
ANON = ("eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6"
        "InJia3Ntam5mYXFnbG56eXBneHFhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODU3MzIzNTMs"
        "ImV4cCI6MjEwMTMwODM1M30.v7a-ZkdHr0neEwRuZBveCROrs6J80bVeBFd2jN4LGUI")

# 비고 → 앱 stage (교안 「단계별 시세 그래프」 축).
#   3 신규선정 · 4 관리계획수립(=매수 A) · 6 관리계획승인고시
DOING = {
    3: '대상지 선정 — 선정 발표로 오른 구간',
    4: '관리계획 수립 중 — «매수 A»(저점)',
    6: '관리계획 승인고시 완료 — 조합 동의서 걷기 시작',
}


def sb(path, method="GET", body=None, token=None):
    req = urllib.request.Request(
        SB + urllib.parse.quote(path, safe="/?&=.*,"), method=method)
    req.add_header("apikey", ANON)
    req.add_header("Content-Type", "application/json")
    req.add_header("Prefer", "return=representation")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    data = json.dumps(body).encode() if body is not None else None
    with urllib.request.urlopen(req, data) as r:
        raw = r.read()
        return json.loads(raw) if raw else None


# 서울시 표와 포털/앱이 «다른 이름»으로 부르는 같은 구역. 표 기준 → 앱 기준.
ALIAS = {
    ('강남구', '일원동', '619-641'): ('일원동', ''),        # 앱: 대청마을 북측구역
    ('강북구', '번동', '454-61'):   ('번동', '454'),        # 앱: 번동2지역
    ('강서구', '화곡동', '957'):    ('화곡동', '957-1'),
    ('금천구', '시흥동', '922-61'): ('시흥동', '922-16'),   # 표와 포털의 번지가 뒤집혀 있다
}

# «동 + 번지»만 뽑는다. 이름이 제각각이라(번동2지역(번동 454번지 일대) ·
# 화곡6동 957-1 일대 · 면목본동 63-1 · 목동 644-1번지 일대 모아타운 관리계획)
# 번지는 «번지/일대/끝»이 뒤따르는 숫자만 인정한다 — 안 그러면 「번동2지역」의
# 2 를 번지로 읽는다.
_RE = re.compile(
    r'([가-힣]{1,4})(?:\d+(?:[·,]\d+)*|본)?(동|가)(\d+가)?\s*'
    r'(\d+(?:-\d+)?)\s*(?:번지|일대|일원|$)')


def _parts(name):
    m = _RE.search(name)
    if m:
        d, l = m.group(1) + m.group(2) + (m.group(3) or ''), m.group(4)
    else:
        m = re.search(r'([가-힣]{1,4})(?:\d+(?:[·,]\d+)*|본)?(동|가)', name)
        d, l = (m.group(1) + m.group(2)) if m else name.strip(), ''
    # 「면목본동」의 본은 앞 글자를 그리디하게 먹고 남는다 → 여기서 턴다.
    return re.sub(r'본(?=(동|가)$)', '', d), l


def dong(name):
    return _parts(name)[0]


def lot(name):
    return _parts(name)[1]


def open_retry(req, timeout=90, tries=4, opener=None):
    """서울시 사이트는 «해외 러너»에서 자주 느리다 — 끊기면 다시 건다.

    GitHub Actions(미국)에서 urban.seoul.go.kr 조회가 간헐적으로 타임아웃
    나면서 배치가 통째로 실패했다. 내 맥에서는 같은 호출이 잘 된다.
    한 번 실패했다고 그날 동기화를 통째로 버릴 이유가 없다.
    """
    import time
    last = None
    for i in range(tries):
        try:
            with (opener.open if opener else urllib.request.urlopen)(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError:
            raise                      # 4xx·5xx 는 다시 걸어도 같다
        except Exception as ex:        # noqa: BLE001  타임아웃·연결 끊김
            last = ex
            if i < tries - 1:
                wait = 5 * (i + 1)
                print(f"  …조회 실패({ex}) — {wait}초 뒤 다시 ({i + 2}/{tries})",
                      file=sys.stderr)
                time.sleep(wait)
    raise last


def report(source, line):
    """동기화에서 «바뀐 것» 한 줄을 SYNC_REPORT 파일에 남긴다.

    매일 배치는 동기화 두 개(포털·정비몽땅)를 돌린 «뒤» 슬랙을 보낸다.
    슬랙이 「오늘 무엇이 바뀌었나」를 알려면 동기화가 바뀐 것을 어딘가
    남겨야 한다 — 화면에 찍고 끝이라 아무도 몰랐다.
    SYNC_REPORT 가 없으면(손으로 돌릴 때) 아무것도 안 한다.
    """
    path = os.environ.get("SYNC_REPORT")
    if not path:
        return
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps({"source": source, "line": line},
                           ensure_ascii=False) + "\n")


KEYCHAIN = "hy-capital-app"


def keychain_password():
    """macOS 키체인에서 앱 비밀번호를 꺼낸다. 없으면 빈 문자열.

    자료실 PDF 암호(unlock_pdf.py)와 같은 방식이다 — 한 번 넣어두면
    비밀번호가 «명령줄에도 셸 기록에도 대화에도» 남지 않는다.
    """
    try:
        import subprocess
        r = subprocess.run(
            ["security", "find-generic-password", "-s", KEYCHAIN, "-w"],
            capture_output=True, text=True, timeout=10)
        return r.stdout.strip() if r.returncode == 0 else ""
    except Exception:
        return ""


def app_password():
    """앱 비밀번호를 «키체인 → 환경변수» 순으로 찾는다. 없으면 빈 문자열.

    login() 과 --dry 게이트가 «같은» 기준을 봐야 한다. 예전엔 게이트만
    HY_PASSWORD 를 직접 봐서, 키체인에 넣어둔 사람은 --dry 로 구역 대조를
    아예 못 했다 — 「HY_PASSWORD 를 줘야 한다」는 안내가 뜨는데 정작
    로그인은 키체인으로 잘 되는 상태였다.
    """
    return (keychain_password()
            or os.environ.get("HY_PASSWORD")
            or os.environ.get("AUTO_PASSWORD", ""))


def login():
    """앱 계정으로 로그인해 (토큰, uid) 를 준다.

    비밀번호는 «키체인 → 환경변수» 순으로 찾는다.
    손으로 돌리는 스크립트라 «왜 안 되는지»가 한 줄로 보여야 한다 —
    예전엔 비밀번호가 틀리면 urllib 트레이스백만 20줄 떴다.
    """
    # 앱이 쓰는 계정과 «같은» 계정이다. Vercel·Actions 에 이미 AUTO_* 로
    # 들어 있으므로 그걸 그대로 받아쓴다 — 시크릿을 두 벌 관리하지 않는다.
    pw = app_password()
    if not pw:
        sys.exit(
            "앱 비밀번호를 못 찾았다. 둘 중 하나로 준다 —\n\n"
            "  ① 키체인에 «한 번만» 넣어두기 (권장 · 기록에 안 남는다)\n"
            f'     security add-generic-password -a "$USER" -s {KEYCHAIN} -w\n'
            "     (입력한 글자는 화면에 안 보인다. 그 뒤로는 그냥 돌리면 된다)\n\n"
            "  ② 이번 한 번만 환경변수로\n"
            f"     HY_PASSWORD='...' python3 {os.path.basename(sys.argv[0])}\n\n"
            "  (GitHub Actions 에서는 AUTO_EMAIL·AUTO_PASSWORD 를 그대로 쓴다)")
    email = (os.environ.get("HY_EMAIL")
             or os.environ.get("AUTO_EMAIL")
             or "demo@hycapital.app")
    try:
        tok = sb("/auth/v1/token?grant_type=password", "POST",
                 {"email": email, "password": pw})["access_token"]
    except urllib.error.HTTPError as e:
        # Supabase 가 «왜» 거절했는지는 본문에 있다(Invalid login credentials /
        # Email not confirmed …). 비밀번호는 안 들어 있으므로 찍어도 된다.
        try:
            detail = e.read().decode()[:200]
        except Exception:  # noqa: BLE001
            detail = ''
        print(f"  [auth {e.code}] {detail}", file=sys.stderr)
        # 값은 절대 찍지 않는다. «길이»와 «앞뒤 공백»만 본다 —
        # 시크릿에 줄바꿈·공백이 섞였는지, 아예 다른 값이 들어갔는지는
        # 이것만으로 갈린다(붙여넣기 사고가 제일 흔하다).
        print(f"  [확인] 이메일 {len(email)}자"
              f"{' ·앞뒤공백!' if email != email.strip() else ''}"
              f" · 비밀번호 {len(pw)}자"
              f"{' ·앞뒤공백!' if pw != pw.strip() else ''}", file=sys.stderr)
        if e.code == 400:
            where = ("키체인" if keychain_password()
                     else "HY_PASSWORD" if os.environ.get("HY_PASSWORD")
                     else "AUTO_PASSWORD")
            sys.exit(
                f"로그인 실패 — {email} / «{where}» 의 비밀번호가 맞지 않는다.\n"
                + (f"  키체인 값을 고치려면:\n"
                   f"    security delete-generic-password -s {KEYCHAIN}\n"
                   f'    security add-generic-password -a "$USER" -s {KEYCHAIN} -w'
                   if where == "키체인" else
                   "  GitHub Actions 라면 Settings → Secrets → Actions 에서 "
                   "AUTO_EMAIL·AUTO_PASSWORD 를 확인한다."))
        raise
    return tok, sb("/auth/v1/user", token=tok)["id"]


# 「서울특별시 성동구 응봉동 265-34 제지하층 제02호」 같은 «물건 주소»에서
# (자치구, 동, 번지)를 뽑는다.
#
# 구역 이름용 _parts() 를 그대로 쓰면 틀린다 — 「성동구」의 «동»을 동 이름으로
# 읽어 버린다(성동구·강동구·마포구…). 자치구를 먼저 떼고 나머지에서 찾아야 한다.
_ADDR_GU = re.compile(r'([가-힣]{2,5}구)(?:\s|$)')
# «가» 형태를 먼저 본다 — 「금호동1가 129」를 「금호동」+번지 1 로 읽지 않게.
_ADDR_DONG = re.compile(
    r'([가-힣]{1,5}동\d+가|[가-힣]{1,5}\d+가|[가-힣]{1,5}(?:\d+(?:[·,]\d+)*)?동)'
    r'\s*(\d+(?:-\d+)?)')


def parse_addr(addr):
    """물건 주소 → (자치구, 동, 번지). 못 읽으면 (None, None, None)."""
    if not addr:
        return (None, None, None)
    t = re.sub(r'^\s*서울(?:특별시|시)?\s*', '', addr.strip())
    g = _ADDR_GU.search(t)
    gu = g.group(1) if g else None
    rest = t[g.end():] if g else t
    d = _ADDR_DONG.search(rest)
    if not d:
        return (gu, None, None)
    dong = re.sub(r'[0-9·,]+(?=동)', '', d.group(1))
    dong = re.sub(r'본(?=동)', '', dong)
    return (gu, dong, d.group(2))


def bonbun(lot):
    """번지의 «본번». 「592-1」 → 「592」."""
    return (lot or '').split('-')[0]


def loose_match(district, name, portal_index):
    """느슨한 2차 매칭 — «같은 자치구 · 같은 본번 · 후보가 하나뿐»이면 같다고 본다.

    왜 필요한가. 같은 구역을 출처마다 다르게 부른다 —
      · 행정동 vs 법정동:  「봉천동 635」(앱) ↔ 「은천동 635-540」(포털)
        관악구 은천동은 «행정동», 봉천동은 «법정동»이다. 같은 땅이다.
      · 부번 유무:        「방화동 592」 ↔ 「방화2동 592-1」
    이걸 ALIAS 에 한 쌍씩 손으로 넣어 왔는데, 새 변형이 나올 때마다 또 넣어야
    해서 끝이 없다. 본번으로 한 번 더 보면 규칙으로 풀린다.

    «후보가 둘 이상이면 매칭하지 않는다» — 같은 자치구에 같은 본번이 여러 동에
    있을 수 있어서, 억지로 붙이면 엉뚱한 구역을 살아 있다고 말하게 된다.

    portal_index: {(자치구, 본번): [구역명…]}
    """
    _, lot = _parts(name)
    if not lot:
        return None
    hits = portal_index.get((district or '', bonbun(lot)))
    return hits[0] if hits and len(hits) == 1 else None


def portal_index(rows, gu_of, name_of, addr_of=None):
    """포털 목록 → {(자치구, 본번): [구역명…]}. loose_match 가 쓴다."""
    idx = {}
    for r in rows:
        _, lot = _parts(name_of(r))
        if not lot and addr_of:
            _, lot = _parts(addr_of(r) or '')
        if lot:
            idx.setdefault((gu_of(r), bonbun(lot)), []).append(name_of(r))
    return idx


def key(district, name):
    d, l = _parts(name)
    d, l = ALIAS.get((district or '', d, l), (d, l))
    return (district or '', d, l)


def main():
    dry = '--dry' in sys.argv
    doc = json.load(open(DATA, encoding='utf-8'))
    rows = doc['rows']
    print(f"{doc['출처']}\n  공모 {doc['집계']['자치구 공모']} · "
          f"주민제안 {doc['집계']['주민제안']} · 행 {len(rows)}\n")

    if dry and not app_password():
        for r in rows:
            if r['stage'] == 4:
                print(f"  매수 A  {r['자치구']:6} {r['대표지번']:18} "
                      f"{r['면적']:>9,.0f}㎡  권리산정 "
                      f"{'·'.join(r['권리산정기준일']) or '?'}")
        print("\n(로그인 없이 표만 보여준 것이다. 대조하려면 키체인이나 HY_PASSWORD 가 필요하다.)")
        return

    tok, uid = login()

    have = sb("/rest/v1/zones?select=id,name,kind,district,stage,stage_source,"
              "memo,rights_date&kind=eq.모아타운", token=tok)
    by = {}
    for z in have:
        by.setdefault(key(z['district'], z['name']), []).append(z)
        by.setdefault(('', dong(z['name']), lot(z['name'])), []).append(z)

    added = rights = raised = conflict = same = 0
    for r in rows:
        k = key(r['자치구'], r['대표지번'])
        hit = by.get(k) or by.get(('', k[1], k[2]))
        z = hit[0] if hit else None
        rd = r['권리산정기준일'][0] if r['권리산정기준일'] else None
        src = (f"{SRC_LABEL} · {r['구분']} · {r['자치구']} {r['대표지번']} · "
               f"{r['면적']:,.0f}㎡ · 권리산정기준일 "
               f"«{'·'.join(r['권리산정기준일']) or r.get('참고', '?')}» · {r['비고']}")

        if z is None:
            body = {
                'user_id': uid, 'name': f"{r['대표지번']} 일대", 'kind': '모아타운',
                'district': r['자치구'], 'stage': r['stage'], 'stage_source': src,
                'rights_date': rd,
                'memo': f"지금 진행 중 — {DOING[r['stage']]}"
                        + (f"\n{r['참고']}" if r.get('참고') else ''),
            }
            print(f"  ＋ [{r['stage']}] {r['자치구']:6} {r['대표지번']:18} "
                  f"{r['비고']}  권리산정 {rd or r.get('참고', '?')}")
            if not dry:
                sb("/rest/v1/zones", "POST", [body], token=tok)
            added += 1
            continue

        patch = {}
        if rd and z.get('rights_date') != rd:
            patch['rights_date'] = rd
            print(f"  ◔ 권리산정 {z['name'][:24]:26} "
                  f"{z.get('rights_date') or '없음'} → {rd}")
            rights += 1

        if r['stage'] > (z['stage'] or 0):
            patch['stage'] = r['stage']
            patch['stage_source'] = src
            print(f"  ↑ 단계 [{z['stage']}→{r['stage']}] {z['name'][:24]}")
            raised += 1
        elif r['stage'] < (z['stage'] or 0) and (z['stage'] or 0) < 7:
            # 내리지 않는다. 표와 앱이 다르다는 «사실»만 남긴다.
            # 7(조합 동의서 징구) 이상은 이 표가 모르는 구간이라 비교하지 않는다.
            note = (f"⚠ {SRC_LABEL} 은 «{r['비고']}» 라고 한다 "
                    f"(앱 단계 {z['stage']}). 구청 고시로 확인.")
            if note not in (z.get('memo') or ''):
                patch['memo'] = ((z.get('memo') or '') + '\n' + note).strip()
                print(f"  ⚠ 불일치 {z['name'][:24]:26} "
                      f"표 «{r['비고']}» ↔ 앱 단계 {z['stage']}")
                conflict += 1

        if patch:
            if not dry:
                sb(f"/rest/v1/zones?id=eq.{z['id']}", "PATCH", patch, token=tok)
        else:
            same += 1

    print(f"\n{'[--dry] ' if dry else ''}"
          f"추가 {added} · 권리산정기준일 교정 {rights} · 단계 상향 {raised} · "
          f"표와 불일치 {conflict} · 그대로 {same}")


if __name__ == "__main__":
    main()
