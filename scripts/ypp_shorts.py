#!/usr/bin/env python3
"""유튜브 채널 수익화(YPP) 진행상황을 Shorts 채널(shorts_channels)에 적는다.

채널 한 줄에 구독자(subscribers)·유효 Shorts 조회수 90일(views)·읽은 날(stats_at).
콘텐츠 › Shorts 탭의 수익화 카드와 총 요약이 이 값을 읽는다. Goals 에는 쓰지 않는다
(2026-12-03 사용자: «goals에 있는거 지워»).
같은 값을 날짜별로 shorts_stats 에도 남긴다 — «채널 추이» 그래프(0090).

  python3 scripts/ypp_shorts.py show
  python3 scripts/ypp_shorts.py set "생명의순간 1219 170000; 요정다이어리 51 100000"
  python3 scripts/ypp_shorts.py set "정치실검 648 39000" --date 2026-11-27

값은 «채널 구독자 유효Shorts조회수(90일)»를 «;»로 잇는다. 스튜디오에서 모든 채널을
자동으로 읽어 이걸 부르는 건 scripts/ypp_auto.py(매일 아침 8시 launchd).
--date 는 스튜디오에서 값을 읽은 날(기본 오늘, 한국 시각).

로그인은 «키체인 hy-capital-app → AUTO_PASSWORD → env.local.json» 순.
이 맥에서 로그인이 안 되면(비밀번호가 바뀌어 400) GitHub Actions
«수익화 갱신»(ypp.yml)을 같은 값으로 돌리고 끝날 때까지 기다린다 —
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
from datetime import datetime, timedelta, timezone
import urllib.error
import urllib.parse
import urllib.request as u

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from daily_slack import ANON, URL  # noqa: E402

# shorts_channels.name 과 같은 글자. 순서는 앱 수익화 카드 순서(shorts_ypp.dart _order).
CHANNELS = ['생명의 순간', '요정다이어리', '정치실검', '사실은요', '포커스온', '버블망고']
ADS_SUBS, ADS_VIEWS = 1_000, 10_000_000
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


def today():
    return datetime.now(timezone(timedelta(hours=9))).date().isoformat()


def upsert(token, ch, subs, views, date):
    q = urllib.parse.quote(ch)
    rows = call('GET', f'/rest/v1/shorts_channels?name=eq.{q}'
                '&select=id,subscribers,views', token)
    body = {'subscribers': subs, 'views': views, 'stats_at': date}
    history(token, ch, subs, views, date)
    if rows:
        r = rows[0]
        call('PATCH', f"/rest/v1/shorts_channels?id=eq.{r['id']}", token, body)
        print(f"  {ch}: 구독자 {int(r['subscribers']):,} → {subs:,} · "
              f"조회수 {int(r['views']):,} → {views:,}")
        return
    body.update({'user_id': user_id(token), 'name': ch, 'platform': 'YouTube'})
    call('POST', '/rest/v1/shorts_channels', token, body)
    print(f'  {ch}: 새로 만듦 구독자 {subs:,} · 조회수 {views:,}')


def history(token, ch, subs, views, date):
    """콘텐츠 › Shorts «채널 추이»가 읽는 하루 한 줄(shorts_stats, 0090). 같은 날은 덮어쓴다.
    표가 아직 없으면(마이그레이션 전) 한 줄 알리고 채널 값은 그대로 고친다."""
    req = u.Request(URL + '/rest/v1/shorts_stats?on_conflict=user_id,channel,day',
                    method='POST',
                    data=json.dumps({'user_id': user_id(token), 'channel': ch, 'day': date,
                                     'subscribers': subs, 'views': views}).encode(),
                    headers={'apikey': ANON, 'Authorization': f'Bearer {token}',
                             'Content-Type': 'application/json',
                             'Prefer': 'resolution=merge-duplicates,return=minimal'})
    try:
        u.urlopen(req).read()
    except urllib.error.HTTPError as ex:
        if ex.code != 404:
            raise
        print('  (shorts_stats 표가 없다 — 0090 마이그레이션 전이라 추이는 건너뜀)')


def show(token):
    rows = call('GET', '/rest/v1/shorts_channels?platform=eq.YouTube'
                '&select=name,subscribers,views,stats_at&order=created_at', token)
    if not rows:
        print('유튜브 채널이 아직 없다 — set 으로 만든다.')
    for r in rows:
        s, v = int(r['subscribers']), int(r['views'])
        pct = min(s / ADS_SUBS, v / ADS_VIEWS, 1) * 100
        print(f"{r['name']}: 구독자 {s:,} · 조회수(90일) {v:,} · "
              f"광고 수익 {pct:.1f}% · {r['stats_at'] or '-'} 기준")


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
        if '\t' in ln and ('→' in ln or ' 기준' in ln):
            print(ln.split('Z ', 1)[-1])
    if w.returncode:
        sys.exit(f'워크플로 실패 — gh run view {run_id} --log')


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = p.add_subparsers(dest='cmd', required=True)
    sub.add_parser('show')
    s = sub.add_parser('set')
    s.add_argument('values', help='«채널 구독자 조회수» 를 ; 로 잇는다')
    s.add_argument('--date', help='스튜디오에서 읽은 날 YYYY-MM-DD (기본 오늘)')
    a = p.parse_args()

    token = login()
    if a.cmd == 'show':
        if not token:
            sys.exit('이 맥에서 앱 로그인 실패 — 앱 콘텐츠 › Shorts 탭에서 본다.')
        show(token)
        return
    rows = parse(a.values)
    if not token:
        if os.environ.get('GITHUB_ACTIONS'):
            sys.exit('로그인 실패 — 시크릿 AUTO_EMAIL·AUTO_PASSWORD 확인.')
        via_actions(a.values, a.date)
        return
    for ch, subs, views in rows:
        upsert(token, ch, subs, views, a.date or today())
    show(token)


if __name__ == '__main__':
    main()
