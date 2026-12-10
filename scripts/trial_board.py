#!/usr/bin/env python3
"""앱 «콘텐츠 › 체험단 › 체험단 탐색»의 버튼(탐색·신청)을 맥에서 실행한다.

2026-12-10 사용자: «체험단 탐색 누르면 할 수 있는거 뿌려주고 선택선택해서 하게 hy-capital에 만들어줘».
- upload_board.py(1분마다)가 upload_commands 의 '체험단' explore·apply 대기 줄을 보면 이 스크립트를 따로 띄운다
  (신청은 몇십 분 걸릴 수 있어 예약 현황 올리기를 막지 않게). 잠금 파일로 하나만 돈다.
- 탐색: ~/orca/projects/plus/tools/explore.py scan → .state/finds.json → trial_finds 를 맞춘다
  (새로 찾은 건 '새로', 신청 중·끝난 건 상태를 지킨다. 이번에 안 보인 '새로' 줄은 지운다).
- 신청: 대기 중인 apply 를 한꺼번에 explore.py apply <사이트:id> … 로 넘기고, RESULT 줄로 칸마다 상태를 바꾼다.
개인정보(이름·주소·전화번호)는 explore.py 쪽에서 가린다. 여기서는 목록·결과만 옮긴다.

    python3 scripts/trial_board.py          # 대기 중인 탐색·신청 처리
    python3 scripts/trial_board.py --scan   # 지금 탐색만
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


def push_finds(t, data):
    uid = yp.user_id(t)
    now = utc()
    rows = []
    for it in data.get('items', []):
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
    for c in cmds:
        site, _, cid = c['ref'].partition(':')
        patch(t, 'upload_commands', 'id=eq.' + q(c['id']), {'status': '실행 중'})
        patch(t, 'trial_finds', f'site=eq.{q(site)}&item_id=eq.{q(cid)}', {'state': '신청 중'})
        keys.append(c['ref'])
    print(f'{datetime.datetime.now():%m/%d %H:%M} 체험단 신청: {" ".join(keys)}', flush=True)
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
