#!/usr/bin/env python3
"""앱 «콘텐츠 › 체험단 › 체험단 탐색»의 버튼(탐색·신청)을 맥에서 실행한다.

2026-12-10 사용자: «체험단 탐색 누르면 할 수 있는거 뿌려주고 선택선택해서 하게 hy-capital에 만들어줘».
- upload_board.py(요청이 들어올 때만)가 upload_commands 의 '체험단' explore·apply 대기 줄을 보면 이 스크립트를 따로 띄운다
  (신청은 몇십 분 걸릴 수 있어 예약 현황 올리기를 막지 않게). 잠금 파일로 하나만 돈다.
- 탐색: ~/orca/projects/plus/tools/explore.py scan → .state/finds.json → trial_finds 를 맞춘다
  (새로 찾은 건 '새로', 신청 중·끝난 건 상태를 지킨다. 이번에 안 보인 '새로' 줄은 지운다).
- 신청: 대기 중인 apply 를 한꺼번에 explore.py apply <사이트:id> … 로 넘기고, RESULT 줄로 칸마다 상태를 바꾼다.
- 정리(tidy, 탐색·신청 뒤마다): plus log/applied.jsonl 에 신청완료가 있으면 신청완료로(이전 멈춤·실패 기록은 덮음),
  건너뜀·제외·뺄 사유(예약금·얼굴·아이)는 건너뜀으로, 아예_빼기·버린 사이트·마감 지난 줄은 지운다.
개인정보(이름·주소·전화번호)는 explore.py 쪽에서 가린다. 여기서는 목록·결과만 옮긴다.

    python3 scripts/trial_board.py          # 대기 중인 탐색·신청 처리
    python3 scripts/trial_board.py --scan   # 지금 탐색만
    python3 scripts/trial_board.py --tidy   # 앱 목록 정리만(이미 신청함·뺀 것·마감 지남)
"""
import datetime
import fcntl
import json
import os
import re
import subprocess
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ypp_shorts as yp  # noqa: E402

PLUS = os.path.expanduser('~/orca/projects/plus')
EXPLORE = os.path.join(PLUS, 'tools', 'explore.py')
FINDS = os.path.join(PLUS, '.state', 'finds.json')
LOCK = os.path.expanduser('~/.cache/hy-capital/trial_board.lock')
PY = '/opt/homebrew/bin/python3'
ENV = {**os.environ, 'PATH': '/Applications/Orca.app/Contents/Resources/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin',
       'LANG': 'ko_KR.UTF-8', 'PYTHONUNBUFFERED': '1'}
COLS = ('site', 'site_name', 'title', 'url', 'kind', 'channel', 'offer', 'price', 'deadline', 'region', 'quota',
        'applicants', 'note', 'image', 'how')
BUSY = ('신청 요청', '신청 중')
KAKAO_CACHE = os.path.expanduser('~/.cache/hy-capital/trial_kakao.json')
APPLIED = os.path.join(PLUS, 'log', 'applied.jsonl')
# 2026-12-15 주인: 티퀸즈(택배의여왕)는 버린다(사이트가 안 뜸) → 앱 목록에 아예 안 올린다(plus settings.json 탐색_제외_사이트도 같이 본다)
DROP_SITES = {'tqueens'}
# plus log/applied.jsonl 에서 «이미 신청함»으로 보는 결과
DONE_RESULTS = {'신청완료', '당첨', '미당첨', '후기완료', '후기등록', '링크', '신청'}
# 멈춤·실패 사유가 이러면 다시 할 일이 아니라 뺀 것(2026-12-18 주인: 아이·얼굴 노출 필수·예약금 있는 것 등은 앱에 안 뜨게)
SKIP_WHY = re.compile(r'예약금|얼굴|자녀|초상권|키즈|유아|어린이|임산부|임신')

# 방문형은 서울만, 술집은 뺀다 — 2026-12-16 사용자 «방문형에 술집 그리고 서울 제외 다 빼줘».
# 서울오빠는 지역을 «강남», «왕십리/성수»처럼 동네 이름으로만 준다(«양평»·«광명»·«하남/미사»는 서울 밖).
SEOUL_AREAS = set(
    '강남 역삼 선릉 선정릉 삼성 청담 신사 압구정 논현 대치 도곡 개포 서초 교대 방배 반포 양재 사당 이수 당산 영등포 '
    '여의도 문래 목동 신도림 구로 가산 대림 신림 봉천 서울대입구 낙성대 노량진 동작 흑석 상도 용산 이태원 한남 해방촌 '
    '삼각지 마포 공덕 망원 합정 상수 홍대 연남 신촌 이대 서대문 연희 은평 불광 연신내 종로 광화문 익선 서촌 북촌 혜화 '
    '대학로 을지로 명동 충무로 동대문 DDP 황학동 신당 왕십리 성동 성수 한양대 건대 광진 구의 자양 군자 중랑 상봉 면목 '
    '회기 청량리 성북 성신여대 안암 수유 미아 강북 도봉 창동 노원 공릉 상계 잠실 잠실새내 송파 방이 문정 가락 석촌 강동 '
    '천호 길동 둔촌 고덕 암사 마곡 발산 강서 화곡 등촌 금천 독산 관악'.split())
OTHER_PROVINCES = tuple('경기 인천 부산 대구 대전 광주 울산 세종 강원 충북 충남 충청 전북 전남 전라 경북 경남 경상 제주'.split())
# 제목·제공 내역에 이런 말이 있거나, 카카오 지도 업종이 «음식점 > 술집»이면 술집(«보타닉 청담»은 제공 내역 «칵테일 2잔»으로만 잡힌다)
BAR_WORDS = re.compile(r'술집|주점|포차|호프|이자카야|혼술|와인|맥주|펍|하이볼|칵테일|위스키|사케|쏘주|노가리|막걸리|전통주'
                       r'|야시장|오뎅바|\b(?:bar|pub)\b', re.I)


def plus_settings():
    try:
        return json.load(open(os.path.join(PLUS, 'settings.json'), encoding='utf-8'))
    except (OSError, ValueError):
        return {}


def drop_sites():
    v = plus_settings().get('탐색_제외_사이트') or {}
    return DROP_SITES | set((v.get('사이트') or []) if isinstance(v, dict) else v)


def banned_res():
    """plus settings.json 아예_빼기(2026-12-15 주인: 아이 관련·얼굴 노출 필수) 정규식"""
    out = []
    for p in (plus_settings().get('아예_빼기') or {}).get('패턴') or []:
        try:
            out.append(re.compile(p))
        except re.error:
            pass
    return out


def log_marks():
    """plus log/applied.jsonl → {(사이트, id): ('신청완료'|'건너뜀', 사유)}.
    한 번이라도 신청완료(당첨 등)가 있으면 그 전후 멈춤·실패와 상관없이 신청완료(2026-12-18 주인: 불스원 카매트).
    신청완료 없이 마지막 결과가 건너뜀·제외면 건너뜀."""
    done, last = {}, {}
    try:
        f = open(APPLIED, encoding='utf-8')
    except OSError:
        return {}
    with f:
        for line in f:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            key = (str(d.get('site') or ''), str(d.get('id') or ''))
            res = d.get('result')
            if res in DONE_RESULTS:
                done.setdefault(key, str(d.get('time') or '')[:10])
            elif res:
                last[key] = (res, d.get('note') or '')
    out = {k: ('건너뜀', v[1] or v[0]) for k, v in last.items() if v[0] in ('건너뜀', '제외')}
    out.update({k: ('신청완료', f'이미 신청함({day} 기록)' if day else '이미 신청함') for k, day in done.items()})
    return out


def tidy(t):
    """앱 목록 정리(2026-12-18 주인 «이미 신청한 것과 빼기로 한 것이 계속 뜬다»).
    - 신청 기록(applied.jsonl)에 신청완료가 있으면 → 신청완료(이전 멈춤·실패는 덮는다)
    - 기록이 건너뜀·제외이거나, 멈춤·실패 사유가 예약금·얼굴·아이 같은 뺄 사유면 → 건너뜀
    - 아예_빼기(아이·얼굴) 제목이거나 버린 사이트면 → 지움
    - 마감이 지난 새로·멈춤·실패 → 지움(이제 신청할 수 없다)
    신청 요청·신청 중 줄은 건드리지 않는다."""
    rows = []
    for off in range(0, 50000, 1000):
        page = yp.call('GET', '/rest/v1/trial_finds?select=id,site,item_id,title,offer,note,state,result,deadline'
                       f'&order=id&offset={off}&limit=1000', t) or []
        rows += page
        if len(page) < 1000:
            break
    marks, pats, drop = log_marks(), banned_res(), drop_sites()
    today = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=9))).date().isoformat()
    gone, moved = [], {}
    for r in rows:
        st = r.get('state') or ''
        if st in BUSY:
            continue
        base = st[3:] if st.startswith('숨김:') else st
        text = ' '.join(str(r.get(k) or '') for k in ('title', 'offer', 'note'))
        mark = marks.get((r['site'], str(r['item_id'])))
        if r['site'] in drop or any(p.search(text) for p in pats):
            gone.append(r['id'])
        elif mark and mark[0] == '신청완료':
            if base != '신청완료':
                moved[r['id']] = ('신청완료', mark[1])
        elif base in ('멈춤', '실패', '새로') and r.get('deadline') and r['deadline'] < today:
            gone.append(r['id'])
        elif mark and base in ('새로', '멈춤', '실패'):
            moved[r['id']] = mark
        elif base in ('멈춤', '실패') and SKIP_WHY.search(r.get('result') or ''):
            moved[r['id']] = ('건너뜀', r.get('result') or '')
    for k in range(0, len(gone), 100):
        yp.call('DELETE', '/rest/v1/trial_finds?id=in.(' + ','.join(q(i) for i in gone[k:k + 100]) + ')', t)
    for rid, (st, why) in moved.items():
        patch(t, 'trial_finds', 'id=eq.' + q(rid), {'state': st, 'result': why[:500]})
    print(f'체험단 목록 정리: 지움 {len(gone)} · 신청완료 {sum(v[0] == "신청완료" for v in moved.values())}'
          f' · 건너뜀 {sum(v[0] == "건너뜀" for v in moved.values())}', flush=True)


def utc():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def token():
    os.environ.setdefault('AUTO_EMAIL', 'demo@hycapital.app')
    t = yp.login()
    if not t:
        sys.exit('앱 로그인 실패 — 키체인 hy-capital-app 비밀번호를 확인')
    return t


def q(s):
    return urllib.parse.quote(str(s))


def patch(t, table, where, body):
    yp.call('PATCH', f'/rest/v1/{table}?{where}', t, body)


def pending(t):
    return yp.call('GET', '/rest/v1/upload_commands?channel_key=eq.' + q('체험단') + '&status=eq.' + q('대기')
                   + '&action=in.(explore,apply)&order=created_at.asc&select=*', t)


def int_or_none(v):
    try:
        return int(v) if v not in (None, '') else None
    except (TypeError, ValueError):
        return None


def in_seoul(region):
    r = (region or '').strip()
    if r.startswith('서울'):
        return True
    if r.startswith(OTHER_PROVINCES):  # «부산 가락»처럼 동네 이름이 겹쳐도 서울 밖
        return False
    return any(w in SEOUL_AREAS for w in re.split(r'[\s/]+', r) if w)


def kakao_key():
    k = os.environ.get('KAKAO_REST_KEY', '')
    path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'env.local.json')
    if not k and os.path.exists(path):
        with open(path) as f:
            k = json.load(f).get('KAKAO_REST_KEY', '')
    return k.strip()


def kakao_category(region, title, key):
    """가게 이름(제목에서 [지역][클립] 꼬리표를 뺀 것)으로 카카오 지도를 찾아 업종. 못 찾으면 ''."""
    name = re.sub(r'\s+', ' ', re.sub(r'_?클립\s*$', '', re.sub(r'\[[^\]]*\]', ' ', title))).strip()
    if not name or not key:
        return ''
    r = (region or '').strip()
    area = ' '.join(r.split()[:2]) if r.startswith('서울') else '서울 ' + re.split(r'[\s/]+', r)[0]
    norm = lambda s: re.sub(r'[\s()·&,.\-]', '', s).lower()  # noqa: E731
    head = norm(name.split()[0])[:4]
    for query in (f'{area} {name}', name):
        url = 'https://dapi.kakao.com/v2/local/search/keyword.json?' + urllib.parse.urlencode({'query': query, 'size': 5})
        req = yp.u.Request(url, headers={'Authorization': 'KakaoAK ' + key})
        for d in json.load(yp.u.urlopen(req, timeout=15))['documents']:
            if d['address_name'].startswith('서울') and head and head in norm(d['place_name']):
                return d['category_name']
    return ''


def keep_visit(items):
    """방문형 중 서울 밖과 술집을 뺀다. 카카오 업종은 사이트:id 로 캐시해 두고 다시 찾지 않는다."""
    try:
        cache = json.load(open(KAKAO_CACHE, encoding='utf-8'))
    except (OSError, ValueError):
        cache = {}
    key = kakao_key()
    out = []
    for it in items:
        if it.get('kind') == '방문형':
            if not in_seoul(it.get('region')) or BAR_WORDS.search(f"{it.get('title') or ''} {it.get('offer') or ''}"):
                continue
            ck = f"{it.get('site')}:{it.get('id')}"
            if ck not in cache:
                try:
                    cache[ck] = kakao_category(it.get('region'), it.get('title') or '', key)
                except Exception:  # noqa: BLE001 — 카카오가 안 되면 제목으로만 거른다
                    pass
            if '술집' in cache.get(ck, ''):
                continue
        out.append(it)
    os.makedirs(os.path.dirname(KAKAO_CACHE), exist_ok=True)
    json.dump(cache, open(KAKAO_CACHE, 'w', encoding='utf-8'), ensure_ascii=False)
    return out


def push_finds(t, data):
    uid = yp.user_id(t)
    now = utc()
    rows = []
    drop = drop_sites()
    for it in keep_visit([it for it in data.get('items', []) if it.get('site') not in drop]):
        r = {k: it.get(k) for k in COLS}
        r['price'], r['quota'], r['applicants'] = (int_or_none(it.get(k)) for k in ('price', 'quota', 'applicants'))
        r['deadline'] = it.get('deadline') if re.fullmatch(r'\d{4}-\d{2}-\d{2}', str(it.get('deadline') or '')) else None
        r.update(user_id=uid, item_id=str(it['id']), title=(it.get('title') or '(제목 없음)')[:300], scan_at=now)
        rows.append(r)
    for k in range(0, len(rows), 200):
        req = yp.u.Request(yp.URL + '/rest/v1/trial_finds?on_conflict=user_id,site,item_id', method='POST',
                           data=json.dumps(rows[k:k + 200], ensure_ascii=False).encode(),
                           headers={'apikey': yp.ANON, 'Authorization': f'Bearer {t}', 'Content-Type': 'application/json',
                                    'Prefer': 'resolution=merge-duplicates,return=minimal'})
        yp.u.urlopen(req, timeout=60).read()
    # 이번에 안 보인 '새로' 줄(마감·신청함·사라짐)은 지운다. 신청한 줄은 사흘 지나면 지운다
    yp.call('DELETE', '/rest/v1/trial_finds?state=eq.' + q('새로') + '&or=(scan_at.lt.' + q(now) + ',scan_at.is.null)', t)
    old = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=3)).isoformat()
    yp.call('DELETE', '/rest/v1/trial_finds?state=not.in.(' + q('새로,신청 요청,신청 중') + ')&scan_at=lt.' + q(old), t)
    tidy(t)


def run_scan(t, cmds):
    for c in cmds:
        patch(t, 'upload_commands', 'id=eq.' + q(c['id']), {'status': '실행 중'})
    print(f'{datetime.datetime.now():%m/%d %H:%M} 체험단 탐색', flush=True)
    try:
        r = subprocess.run([PY, EXPLORE, 'scan'], cwd=PLUS, env=ENV, capture_output=True, text=True, timeout=1500)
        out, ok = r.stdout.strip(), r.returncode == 0
        print(r.stderr[-1500:], flush=True)
    except subprocess.TimeoutExpired:
        out, ok = '25분이 지나도 안 끝나 멈췄어요', False
    t = token()
    summary = out.splitlines()[-1] if out else ''
    if ok:
        data = json.load(open(FINDS, encoding='utf-8'))
        push_finds(t, data)
        counts = ' · '.join(f'{k} {v}' for k, v in sorted(data['counts'].items(), key=lambda kv: -kv[1]))
        res = f"{len(data['items'])}건 ({counts})" + (('\n못 읽음: ' + ' / '.join(data['errors'])) if data['errors'] else '')
    else:
        res = summary or '탐색 실패'
    for c in cmds:
        patch(t, 'upload_commands', 'id=eq.' + q(c['id']),
              {'status': '완료' if ok else '실패', 'result': res[:1500], 'done_at': utc()})
    return t


def run_apply(t, cmds):
    keys = []
    marks = log_marks()
    for c in cmds:
        site, _, cid = c['ref'].partition(':')
        mark = marks.get((site, cid))
        if mark and mark[0] == '신청완료':  # 이미 신청한 캠페인은 다시 신청하지 않는다
            patch(t, 'trial_finds', f'site=eq.{q(site)}&item_id=eq.{q(cid)}', {'state': '신청완료', 'result': mark[1]})
            patch(t, 'upload_commands', 'id=eq.' + q(c['id']),
                  {'status': '완료', 'result': '신청완료 · ' + mark[1], 'done_at': utc()})
            continue
        patch(t, 'upload_commands', 'id=eq.' + q(c['id']), {'status': '실행 중'})
        patch(t, 'trial_finds', f'site=eq.{q(site)}&item_id=eq.{q(cid)}', {'state': '신청 중'})
        keys.append(c['ref'])
    print(f'{datetime.datetime.now():%m/%d %H:%M} 체험단 신청: {" ".join(keys)}', flush=True)
    cmds = [c for c in cmds if c['ref'] in keys]
    if not keys:
        return t
    try:
        r = subprocess.run([PY, EXPLORE, 'apply', *keys], cwd=PLUS, env=ENV, capture_output=True, text=True,
                           timeout=60 * (15 + 6 * len(keys)))
        out = r.stdout + '\n' + r.stderr
    except subprocess.TimeoutExpired as ex:
        out = (ex.stdout or b'').decode() if isinstance(ex.stdout, bytes) else (ex.stdout or '')
    print(out[-3000:], flush=True)
    got = {}
    for m in re.finditer(r'^RESULT (\S+) (\S+) (\S+) ?(.*)$', out, re.M):
        got[f'{m.group(1)}:{m.group(2)}'] = (m.group(3), m.group(4).strip())
    t = token()
    for c in cmds:
        res, why = got.get(c['ref'], ('실패', '결과를 못 받음'))
        site, _, cid = c['ref'].partition(':')
        patch(t, 'trial_finds', f'site=eq.{q(site)}&item_id=eq.{q(cid)}', {'state': res, 'result': why[:500]})
        patch(t, 'upload_commands', 'id=eq.' + q(c['id']),
              {'status': '완료' if res in ('신청완료', '건너뜀') else '실패', 'result': (res + (' · ' + why if why else ''))[:800],
               'done_at': utc()})
    tidy(t)  # 신청 기록이 늘었으니 이미 신청한 것·뺀 것을 다시 정리
    return t


def main():
    os.makedirs(os.path.dirname(LOCK), exist_ok=True)
    lock = open(LOCK, 'w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print('이미 도는 중', flush=True)
        return
    t = token()
    if '--scan' in sys.argv:
        return run_scan(t, [])
    if '--tidy' in sys.argv:
        return tidy(t)
    for _ in range(10):  # 도는 사이 새로 누른 것도 이어서
        todo = pending(t)
        if not todo:
            break
        scans = [c for c in todo if c['action'] == 'explore']
        applies = [c for c in todo if c['action'] == 'apply']
        if applies:  # 신청을 먼저(탐색 목록이 바뀌기 전에)
            t = run_apply(t, applies)
        if scans:
            t = run_scan(t, scans)


if __name__ == '__main__':
    main()
