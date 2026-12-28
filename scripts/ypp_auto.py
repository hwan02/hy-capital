#!/usr/bin/env python3
"""유튜브 채널 수익화(YPP) 진행상황을 스튜디오에서 직접 읽어 ypp_shorts.py set 으로 넣는다.

2026-12-21 주인: «채널 다 열려있고 로그인 되어 있으니 그걸로 하면 되지, 왜 수동으로 하라고 하냐».
채널마다 이미 로그인된 Orca 프로필로 유튜브 스튜디오를 열어
  구독자            = 대시보드 «현재 구독자 수»
  유효 Shorts 조회수 = 인사이트 고급 모드, 지난 90일, 콘텐츠 유형별 «Shorts» 줄의 유효 조회수
  최근 영상         = 콘텐츠 › Shorts 목록에서 맨 위 «공개» 영상의 제목·게시일·조회수 → shorts_channels.latest_video
                      (2026-12-28 주인 «1로 하자»: 공개 RSS가 503을 자주 내고 숫자도 늦어서 스튜디오에서 읽는다)
를 읽고, 모든 채널을 한 번에 ypp_shorts.set 으로 넣는다.
«수익 창출» 화면 숫자는 «39만회»처럼 반올림되고 며칠 늦어서 쓰지 않는다.

  python3 scripts/ypp_auto.py           # 읽어서 넣는다
  python3 scripts/ypp_auto.py --dry     # 읽기만
  python3 scripts/ypp_auto.py --views --channel 정치실검   # 그 채널 조회수만 고친다(앱 칸 누르기)
  python3 scripts/ypp_auto.py --latest   # 최근 영상만 읽어 넣는다(앱 Shorts 새로고침, upload_board quick:shorts)

매일 아침 8시 launchd `com.hwan02.hy-capital.ypp`(~/Library/LaunchAgents, 로그 ~/Library/Logs/hy-capital-ypp.log)가 돈다.
탭은 프로필 잠금(orca_lock)을 잡고 열고, 연 탭만 닫는다. 로그인이 풀린 채널은 건너뛴다.
"""
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from orca_lock import Busy, profile_lock  # noqa: E402

ORCA = '/Applications/Orca.app/Contents/Resources/bin/orca'
MUTE = os.path.expanduser('~/orca/sync/tools/orca_mute/orca_mute.py')

# shorts_channels.name, Orca 프로필 라벨 앞부분, 채널 id. 순서는 ypp_shorts.CHANNELS.
# 버블망고·포커스온은 같은 계정(dallae629)의 브랜드 채널이라 활성 채널이 다른 프로필 둘을 쓴다.
# 전에는 주인 크롬 Profile 3 창을 뒤에서 열었는데 launchd 에서는 창을 못 열어 늘 실패했다. 주인이 두 Orca
# 프로필에 로그인해 두어(버블망고 12-22, 포커스온 12-27) 크롬은 더 쓰지 않는다.
CHANNELS = [
    ('생명의 순간', '생명의 순간', 'UCElZ-4Tr1coUU3vnNdJWB3Q'),
    ('요정다이어리', '요정다이어리', 'UCQgEHIS4CHbIV_R8PbuPOGg'),
    ('정치실검', '정치실검', 'UCwyTzAvBjeDVhWfe6Q4nIkA'),
    ('사실은요', '사실은요', 'UCoHrJGVx0F-XVu8R47fuyaw'),
    ('포커스온', '남자아이돌', 'UCZY581Uk9vw2-ycfEc_aO6Q'),
    ('버블망고', '버블망고', 'UCVZ4UqjReUbVij89ScZBmtw'),
]

STUDIO = 'https://studio.youtube.com/channel/'
EXPLORE = ('{c}/analytics/tab-overview/period-default/explore?entity_type=CHANNEL&entity_id={c}'
           '&time_period=quarter&explore_type=TABLE_AND_CHART&metric=ENGAGED_VIEWS&granularity=DAY'
           '&t_metrics=ENGAGED_VIEWS&t_metrics=VIEWS&dimension=CREATOR_CONTENT_TYPE'
           '&o_column=ENGAGED_VIEWS&o_direction=ANALYTICS_ORDER_DIRECTION_DESC')

# 콘텐츠 유형별 표: 줄마다 [이름, 첫 값(유효 조회수)]. 합계 줄은 '합계'.
JS_TABLE = r'''(() => {
  const rows = [...document.querySelectorAll('tp-yt-paper-dialog yta-explore-table-row')];
  if (!rows.length) return '';
  return JSON.stringify(rows.map(r => {
    const total = r.classList.contains('total-row');
    const name = total ? '합계' : ((r.querySelector('yta-title-cell .text') || {}).textContent || '').trim();
    const v = r.querySelector('.value');
    const val = v ? v.textContent.trim()
                  : ((r.innerText.match(/합계\s+([\d,]+)/) || [])[1] || '');
    return [name, val];
  }));
})()'''
JS_SUBS = r'''(() => {
  const t = document.body.innerText;
  const m = t.match(/현재 구독자 수\s*\n\s*([\d,]+)/);
  return m ? m[1] : '';
})()'''


def orca(*args, timeout=60):
    r = subprocess.run([ORCA, *args, '--json'], capture_output=True, text=True, timeout=timeout)
    try:
        return json.loads(r.stdout)
    except json.JSONDecodeError:
        return {'ok': False, 'error': (r.stderr or r.stdout)[:300]}


def profile_id(prefix):
    for p in orca('tab', 'profile', 'list').get('result', {}).get('profiles', []):
        if (p.get('label') or '').startswith(prefix):
            return p['id']
    return None


# 콘텐츠 › Shorts 목록(게시일 내림차순) 맨 위 «공개» 줄. 예약·비공개는 건너뛴다.
JS_LATEST = r"""(() => {
  const rows = [...document.querySelectorAll('ytcp-video-row')];
  if (!rows.length) return '';
  for (const r of rows) {
    const cell = (k) => ((r.querySelector('.tablecell-' + k) || {}).innerText || '').trim();
    if (!cell('visibility').startsWith('공개')) continue;
    const a = [...r.querySelectorAll('a')].map(x => x.href).find(h => /\/video\/[\w-]{11}\//.test(h)) || '';
    const d = cell('date').match(/(\d{4})\. (\d{1,2})\. (\d{1,2})\./);
    return JSON.stringify({
      id: (a.match(/\/video\/([\w-]{11})\//) || [])[1] || '',
      title: ((r.querySelector('#video-title') || {}).textContent || '').trim(),
      views: cell('views').replace(/[^\d]/g, ''),
      at: d ? `${d[1]}-${d[2].padStart(2, '0')}-${d[3].padStart(2, '0')}T00:00:00+09:00` : null,
    });
  }
  return 'none';
})()"""
LATEST = {}  # 채널 이름 → {id, title, views, at}


def ev(page, js):
    r = orca('eval', '--page', page, '--expression', js).get('result', {}).get('result')
    return r if isinstance(r, str) else ('' if r is None else str(r))


def poll(page, js, tries=25):
    for _ in range(tries):
        v = ev(page, js)
        if v:
            return v
        time.sleep(1)
    return ''


def num(s):
    return int(s.replace(',', ''))


def read_channel(prof, cid):
    """(구독자, 유효 Shorts 조회수 90일) 또는 (None, 사유)."""
    page = orca('tab', 'create', '--url', STUDIO + cid, '--profile', prof).get('result', {}).get('browserPageId')
    if not page:
        return None, '탭을 못 열었다'
    try:
        subprocess.run(['python3', MUTE, page], capture_output=True, timeout=30)
        subs = ''
        for _ in range(25):
            href = ev(page, 'location.href')
            if 'accounts.google.com' in href:
                return None, 'Orca 프로필 로그인이 풀려 있다'
            if '권한이 없습니다' in ev(page, "document.body.innerText.slice(0,300)"):
                return None, '채널 권한이 없다 — 프로필에서 고른 채널이 다르거나 계정이 다르다'
            subs = ev(page, JS_SUBS)
            if subs:
                break
            time.sleep(1)
        if not subs:
            return None, '대시보드에서 구독자 수를 못 읽었다'
        orca('goto', '--page', page, '--url', STUDIO + EXPLORE.format(c=cid))
        time.sleep(3)
        raw = poll(page, JS_TABLE, tries=30)
        if not raw:
            return None, '인사이트 표를 못 읽었다'
        rows = json.loads(raw)
        shorts = next((v for n, v in rows if n == 'Shorts'), None)
        if shorts is None:
            # 합계만 있고 Shorts 줄이 없으면 90일 동안 Shorts 조회가 없던 것
            shorts = '0' if any(n == '합계' for n, _ in rows) else None
        if shorts is None or not re.fullmatch(r'[\d,]+', shorts):
            return None, f'Shorts 줄을 못 찾았다: {rows}'
        try:
            v = read_latest(page, cid)
            if v:
                LATEST[cid] = v
        except Exception as ex:  # noqa: BLE001  최근 영상을 못 읽어도 구독자·조회수는 넣는다
            print(f'  최근 영상 못 읽음: {ex}')
        return (num(subs), num(shorts)), ''
    finally:
        orca('tab', 'close', '--page', page)


def read_latest_only(prof, cid):
    """탭을 콘텐츠 › Shorts 목록으로 바로 열어 최근 영상만 읽는다. (값, 사유)."""
    page = orca('tab', 'create', '--url', STUDIO + cid + '/videos/short', '--profile', prof).get('result', {}).get('browserPageId')
    if not page:
        return None, '탭을 못 열었다'
    try:
        subprocess.run(['python3', MUTE, page], capture_output=True, timeout=30)
        for _ in range(30):
            if 'accounts.google.com' in ev(page, 'location.href'):
                return None, 'Orca 프로필 로그인이 풀려 있다'
            if '권한이 없습니다' in ev(page, "document.body.innerText.slice(0,300)"):
                return None, '채널 권한이 없다'
            raw = ev(page, JS_LATEST)
            if raw == 'none':
                return None, '공개된 Shorts 가 없다'
            if raw:
                v = json.loads(raw)
                if v.get('id') and v.get('views'):
                    v['views'] = int(v['views'])
                    return v, ''
            time.sleep(1)
        return None, '콘텐츠 목록을 못 읽었다'
    finally:
        orca('tab', 'close', '--page', page)


def read_latest(page, cid):
    """콘텐츠 › Shorts 목록 맨 위 공개 영상 {id, title, views, at} 또는 None."""
    orca('goto', '--page', page, '--url', STUDIO + cid + '/videos/short')
    time.sleep(2)
    raw = poll(page, JS_LATEST, tries=30)
    if not raw or raw == 'none':
        return None
    v = json.loads(raw)
    if not v.get('id') or not v.get('views'):
        return None
    v['views'] = int(v['views'])
    return v


def write_latest(token=None):
    """읽은 최근 영상을 shorts_channels.latest_video 에 넣는다. 같은 영상이면 RSS 가 준 정확한 시각을 둔다."""
    if not LATEST:
        return
    import urllib.parse
    import ypp_shorts as yp
    os.environ.setdefault('AUTO_EMAIL', 'demo@hycapital.app')
    token = token or yp.login()
    if not token:
        return
    ids = {cid: name for name, _l, cid in CHANNELS}
    for cid, v in LATEST.items():
        q = '/rest/v1/shorts_channels?name=eq.' + urllib.parse.quote(ids[cid])
        old = (yp.call('GET', q + '&select=latest_video', token) or [{}])[0].get('latest_video') or {}
        if old.get('id') == v['id'] and old.get('at'):
            v = {**v, 'at': old['at']}
        yp.call('PATCH', q, token, {'latest_video': v})
        print(f"  {ids[cid]}: 최근 영상 «{v['title'][:30]}» {v['views']:,}회")


def write_views(got):
    """조회수만 고친다 — 구독자는 DB 값 그대로(앱 «Shorts 조회수(90일)» 칸 누르기, 2026-12-22)."""
    import urllib.parse
    import ypp_shorts as yp
    os.environ.setdefault('AUTO_EMAIL', 'demo@hycapital.app')
    token = yp.login()
    if not token:
        sys.exit('앱 로그인 실패 — 키체인 hy-capital-app 확인')
    for name, _subs, views in got:
        rows = yp.call('GET', '/rest/v1/shorts_channels?name=eq.' + urllib.parse.quote(name) + '&select=subscribers', token)
        subs = int(rows[0]['subscribers']) if rows else _subs
        yp.upsert(token, name, subs, views, yp.today())


def main():
    args = sys.argv[1:]
    dry, views_only = '--dry' in args, '--views' in args
    only = {args[i + 1] for i, a in enumerate(args) if a == '--channel' and i + 1 < len(args)}
    chans = [c for c in CHANNELS if not only or c[0] in only]
    if not chans:
        sys.exit(f'모르는 채널: {", ".join(only)}')
    got, notes = [], []
    if '--latest' in args:
        for name, label, cid in chans:
            prof = profile_id(label)
            if not prof:
                notes.append(f'{name}: Orca 프로필 없음')
                continue
            try:
                with profile_lock(prof):
                    v, why = read_latest_only(prof, cid)
            except Busy:
                v, why = None, '프로필을 다른 작업이 쓰는 중'
            except Exception as ex:  # noqa: BLE001
                v, why = None, f'오류 {ex}'
            if v:
                LATEST[cid] = v
            else:
                notes.append(f'{name}: {why}')
        if not dry:
            write_latest()
        else:
            print(json.dumps(LATEST, ensure_ascii=False))
        for n in notes:
            print('최근 영상 못 읽음 —', n)
        sys.exit(1 if notes else 0)
    for name, label, cid in chans:
        prof = profile_id(label)
        if not prof:
            notes.append(f'{name}: Orca 프로필 «{label}…» 이 없다')
            continue
        try:
            with profile_lock(prof):
                val, why = read_channel(prof, cid)
        except Busy:
            val, why = None, '프로필을 다른 작업이 쓰는 중'
        except Exception as ex:  # 한 채널이 깨져도 나머지는 넣는다
            val, why = None, f'오류 {ex}'
        if val:
            got.append((name, *val))
            print(f'{name}: 구독자 {val[0]:,} · 유효 Shorts 조회수(90일) {val[1]:,}')
        else:
            notes.append(f'{name}: 건너뜀 — {why}')
    for n in notes:
        print(n)
    if not got:
        sys.exit('읽은 채널이 없다.')
    if dry:
        print('값:', '; '.join(f'{n.replace(" ", "")} {s} {v}' for n, s, v in got))
        print('최근 영상:', json.dumps(LATEST, ensure_ascii=False))
        return
    write_latest()
    if views_only:
        write_views(got)
        sys.exit(1 if notes else 0)
    values = '; '.join(f'{n.replace(" ", "")} {s} {v}' for n, s, v in got)
    r = subprocess.run([sys.executable, os.path.join(HERE, 'ypp_shorts.py'), 'set', values], cwd=os.path.dirname(HERE))
    sys.exit(r.returncode or (1 if notes else 0))


if __name__ == '__main__':
    main()
