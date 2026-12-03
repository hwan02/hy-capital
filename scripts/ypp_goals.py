#!/usr/bin/env python3
"""유튜브 채널 수익화(YPP) 진행상황을 Goals 목표 값으로 적는다.

채널 하나에 목표 두 줄 — «<채널> · 구독자»(unit subs, 목표 1,000명)와
«<채널> · Shorts 조회수(90일)»(unit views, 목표 1,000만회). Goals 화면과
Shorts «내 채널» 탭의 수익화 카드가 같은 줄을 읽는다.

  python3 scripts/ypp_goals.py show
  python3 scripts/ypp_goals.py set "생명의순간 1219 170000; 요정다이어리 51 100000"
  python3 scripts/ypp_goals.py set "정치실검 648 39000" --date 2026-11-27

값은 «채널 구독자 유효Shorts조회수(90일)»를 «;»로 잇는다. 유튜브 스튜디오
«수익 창출» 화면에서 읽는 법은 .claude/skills/hy-ypp/SKILL.md.
--date 는 목표를 «처음 만들 때»만 갱신 날짜로 쓴다(그 뒤로는 DB 트리거가
고친 시각을 찍는다).

로그인은 «키체인 hy-capital-app → AUTO_PASSWORD → env.local.json» 순.
이 맥에서 로그인이 안 되면(비밀번호가 바뀌어 400) GitHub Actions
«수익화 목표 갱신»(ypp.yml)을 같은 값으로 돌리고 끝날 때까지 기다린다 —
거기엔 배치가 쓰는 맞는 시크릿이 있다.
"""
import argparse
import base64
import calendar
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request as u

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from daily_slack import ANON, URL  # noqa: E402

# 앱이 «채널 · 지표» 제목으로 묶는다. 이름을 바꾸면 Goals 제목도 같이 바꾼다.
CHANNELS = ['생명의 순간', '요정다이어리', '정치실검']
SUBS = ('구독자', 'subs', 1_000)
VIEWS = ('Shorts 조회수(90일)', 'views', 10_000_000)
WORKFLOW = 'ypp.yml'


def channel(name):
    key = name.replace(' ', '')
    for c in CHANNELS:
        if c.replace(' ', '') == key:
            return c
    sys.exit(f'모르는 채널: {name} — {", ".join(CHANNELS)}')


def parse(values):
    """«생명의순간 1219 170000; 정치실검 648 39000» → [(채널, 구독자, 조회수)]."""
    out = []
    for part in values.split(';'):
        w = part.replace(',', '').split()
        if not w:
            continue
        if len(w) != 3 or not (w[1].isdigit() and w[2].isdigit()):
            sys.exit(f'형식: «채널 구독자 조회수» — 받은 값: {part.strip()}')
        out.append((channel(w[0]), int(w[1]), int(w[2])))
    if not out:
        sys.exit('값이 없다.')
    return out


def credentials():
    e = {}
    path = os.path.join(HERE, 'env.local.json')
    if os.path.exists(path):
        with open(path) as f:
            e = json.load(f)
    pw = ''
    try:  # 맥 키체인 — Actions(리눅스)에는 없다
        r = subprocess.run(['security', 'find-generic-password', '-s',
                            'hy-capital-app', '-w'], capture_output=True, text=True)
        pw = r.stdout.strip() if r.returncode == 0 else ''
    except FileNotFoundError:
        pass
    pw = pw or os.environ.get('AUTO_PASSWORD') or e.get('AUTO_PASSWORD')
    email = os.environ.get('AUTO_EMAIL') or e.get('AUTO_EMAIL')
    return email, pw


def login():
    """토큰을 준다. 비밀번호가 없거나 틀리면 None."""
    email, pw = credentials()
    if not email or not pw:
        return None
    req = u.Request(URL + '/auth/v1/token?grant_type=password',
                    data=json.dumps({'email': email, 'password': pw}).encode(),
                    headers={'apikey': ANON, 'Content-Type': 'application/json'})
    try:
        return json.loads(u.urlopen(req).read())['access_token']
    except urllib.error.HTTPError as ex:
        if ex.code == 400:
            return None
        raise


def call(method, path, token, body=None):
    req = u.Request(URL + path, method=method,
                    data=json.dumps(body).encode() if body is not None else None,
                    headers={'apikey': ANON, 'Authorization': f'Bearer {token}',
                             'Content-Type': 'application/json',
                             'Prefer': 'return=representation'})
    return json.loads(u.urlopen(req).read() or b'[]')


def user_id(token):
    part = token.split('.')[1]
    return json.loads(base64.urlsafe_b64decode(part + '=' * (-len(part) % 4)))['sub']


def upsert(token, ch, metric, value, date):
    label, unit, target = metric
    title = f'{ch} · {label}'
    q = urllib.parse.quote(title)
    rows = call('GET', f'/rest/v1/goals?title=eq.{q}&select=id,current_value', token)
    if rows:
        before = int(float(rows[0]['current_value']))
        call('PATCH', f"/rest/v1/goals?id=eq.{rows[0]['id']}", token,
             {'current_value': value})
        print(f'  {title}: {before:,} → {value:,}')
        return
    order = CHANNELS.index(ch) * 2 + (0 if unit == 'subs' else 1)
    body = {'user_id': user_id(token), 'title': title, 'unit': unit,
            'target_value': target, 'current_value': value,
            'status': 'active', 'sort_order': 100 + order}
    if date:
        body['created_at'] = body['updated_at'] = f'{date}T12:00:00+09:00'
    call('POST', '/rest/v1/goals', token, body)
    print(f'  {title}: 새로 만듦 {value:,} / {target:,}')


def show(token):
    rows = call('GET', '/rest/v1/goals?unit=in.(subs,views)&select=*'
                '&order=sort_order', token)
    if not rows:
        print('수익화 목표가 아직 없다 — set 으로 만든다.')
    for r in rows:
        cur, tgt = int(float(r['current_value'])), int(float(r['target_value']))
        print(f"{r['title']}: {cur:,} / {tgt:,} "
              f"({cur / tgt * 100:.1f}%) · {r['updated_at'][:10]}")


def via_actions(values, date):
    """이 맥에서 로그인이 안 될 때 — 같은 값으로 ypp.yml 을 돌리고 기다린다."""
    print('이 맥에서 앱 로그인 실패 → GitHub Actions 로 갱신한다.')
    args = ['gh', 'workflow', 'run', WORKFLOW, '-f', f'values={values}']
    if date:
        args += ['-f', f'date={date}']
    since = time.time()
    subprocess.run(args, check=True, cwd=HERE)
    run_id = None
    for _ in range(30):
        time.sleep(4)
        r = subprocess.run(['gh', 'run', 'list', '--workflow', WORKFLOW, '-L', '1',
                            '--json', 'databaseId,createdAt'],
                           capture_output=True, text=True, cwd=HERE)
        runs = json.loads(r.stdout or '[]')
        if runs and calendar.timegm(time.strptime(
                runs[0]['createdAt'], '%Y-%m-%dT%H:%M:%SZ')) >= since - 30:
            run_id = str(runs[0]['databaseId'])
            break
    if not run_id:
        sys.exit('워크플로가 안 잡힌다 — gh run list --workflow ypp.yml 로 확인.')
    w = subprocess.run(['gh', 'run', 'watch', run_id, '--exit-status'],
                       capture_output=True, text=True, cwd=HERE)
    log = subprocess.run(['gh', 'run', 'view', run_id, '--log'],
                         capture_output=True, text=True, cwd=HERE).stdout
    for ln in log.splitlines():
        if '\t' in ln and ' · ' in ln:
            print(ln.split('Z ', 1)[-1])
    if w.returncode:
        sys.exit(f'워크플로 실패 — gh run view {run_id} --log')


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = p.add_subparsers(dest='cmd', required=True)
    sub.add_parser('show')
    s = sub.add_parser('set')
    s.add_argument('values', help='«채널 구독자 조회수» 를 ; 로 잇는다')
    s.add_argument('--date', help='처음 만들 때 갱신 날짜 YYYY-MM-DD')
    a = p.parse_args()

    token = login()
    if a.cmd == 'show':
        if not token:
            sys.exit('이 맥에서 앱 로그인 실패 — 앱 Goals 화면에서 본다.')
        show(token)
        return
    rows = parse(a.values)
    if not token:
        if os.environ.get('GITHUB_ACTIONS'):
            sys.exit('로그인 실패 — 시크릿 AUTO_EMAIL·AUTO_PASSWORD 확인.')
        via_actions(a.values, a.date)
        return
    for ch, subs, views in rows:
        print(ch)
        upsert(token, ch, SUBS, subs, a.date)
        upsert(token, ch, VIEWS, views, a.date)
    show(token)


if __name__ == '__main__':
    main()
