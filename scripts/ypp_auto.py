#!/usr/bin/env python3
"""유튜브 채널 수익화(YPP) 진행상황을 스튜디오에서 직접 읽어 ypp_shorts.py set 으로 넣는다.

2026-12-21 주인: «채널 다 열려있고 로그인 되어 있으니 그걸로 하면 되지, 왜 수동으로 하라고 하냐».
채널마다 이미 로그인된 Orca 프로필로 유튜브 스튜디오를 열어
  구독자            = 대시보드 «현재 구독자 수»
  유효 Shorts 조회수 = 인사이트 고급 모드, 지난 90일, 콘텐츠 유형별 «Shorts» 줄의 유효 조회수
를 읽고, 모든 채널을 한 번에 ypp_shorts.set 으로 넣는다.
«수익 창출» 화면 숫자는 «39만회»처럼 반올림되고 며칠 늦어서 쓰지 않는다.

  python3 scripts/ypp_auto.py           # 읽어서 넣는다
  python3 scripts/ypp_auto.py --dry     # 읽기만
  python3 scripts/ypp_auto.py --views --channel 정치실검   # 그 채널 조회수만 고친다(앱 칸 누르기)

매일 아침 8시 launchd `com.hwan02.hy-capital.ypp`(~/Library/LaunchAgents, 로그 ~/Library/Logs/hy-capital-ypp.log)가 돈다.
탭은 프로필 잠금(orca_lock)을 잡고 열고, 연 탭만 닫는다. 포커스온·버블망고는 주인 크롬 Profile 3 창을 뒤에서 열어 읽는다. 로그인이 풀린 채널은 건너뛴다.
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

# shorts_channels.name, Orca 프로필 라벨 앞부분(None = 크롬), 채널 id. 순서는 ypp_shorts.CHANNELS.
# 포커스온·버블망고는 dallae629(주인 와이프) 계정 브랜드 채널. Orca 프로필(남자아이돌 42407ffc)은 로그인이
# 안 돼 있고, 같은 계정인 «사실은요» Orca 프로필은 활성 채널이 사실은요라 권한이 없다(2026-12-21 확인).
# 그래서 포커스온 자동 업로드가 쓰는 주인 크롬 Profile 3 를 chrome_bg 로 뒤에서 읽는다
# (2026-12-21 주인 «dallae629 로그인된 거 있을 건데, 크롬을 보던가»). headless 복사본은 쿠키가 안 풀려 못 쓴다.
CHANNELS = [
    ('생명의 순간', '생명의 순간', 'UCElZ-4Tr1coUU3vnNdJWB3Q'),
    ('요정다이어리', '요정다이어리', 'UCQgEHIS4CHbIV_R8PbuPOGg'),
    ('정치실검', '정치실검', 'UCwyTzAvBjeDVhWfe6Q4nIkA'),
    ('사실은요', '사실은요', 'UCoHrJGVx0F-XVu8R47fuyaw'),
    ('포커스온', None, 'UCZY581Uk9vw2-ycfEc_aO6Q'),
    ('버블망고', None, 'UCVZ4UqjReUbVij89ScZBmtw'),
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
                return None, '이 프로필 계정에 채널 권한이 없다'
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
        return (num(subs), num(shorts)), ''
    finally:
        orca('tab', 'close', '--page', page)


# ── 크롬 Profile 3 (dallae629) ──────────────────────────────────────────────
CB = os.path.expanduser('~/orca/sync/tools/chrome_bg.py')
SWITCH = os.path.expanduser('~/orca/projects/드라마/scripts/yt_switch.py')
CHROME_PROFILE = 'Profile 3'
# 크롬은 창이 가려지면 innerText 가 비어서 textContent 로 읽는다.
CB_SUBS = 'var t=document.body.textContent.replace(/\\s+/g," ");(t.match(/현재 구독자 수 ([\\d,]+)/)||[])[1]||""'
CB_TABLE = ('JSON.stringify([...document.querySelectorAll("tp-yt-paper-dialog yta-explore-table-row")].map(r=>['
            'r.classList.contains("total-row")?"합계":((r.querySelector("yta-title-cell .text")||{}).textContent||"").trim(),'
            '((r.querySelector(".value")||{}).textContent||"").trim()]))')


def cb(*args, timeout=120):
    r = subprocess.run([sys.executable, CB, *args], capture_output=True, text=True, timeout=timeout)
    return (r.stdout + r.stderr).strip()


def cb_poll(w, t, js, ok, tries=25):
    for _ in range(tries):
        v = cb('js', w, t, js).splitlines()[-1:] or ['']
        if ok(v[0]):
            return v[0]
        time.sleep(1)
    return ''


def cb_read(w, t, cid):
    """크롬 탭에서 (구독자, 유효 Shorts 조회수). 새 채널은 대시보드에 구독자 칸이 없어 0으로 둔다."""
    cb('goto', w, t, STUDIO + cid)
    time.sleep(5)
    # 채널을 막 바꾼 직후엔 «권한이 없습니다»가 잠깐 떴다가 스튜디오가 다시 읽는다 — 끝까지 남을 때만 실패
    subs = cb_poll(w, t, CB_SUBS, lambda v: re.fullmatch(r'[\d,]+', v), tries=20)
    if not subs and '권한이 없습니다' in cb('js', w, t, 'document.body.textContent.slice(0,3000)'):
        cb('goto', w, t, STUDIO + cid)
        time.sleep(10)
        subs = cb_poll(w, t, CB_SUBS, lambda v: re.fullmatch(r'[\d,]+', v), tries=15)
        if not subs and '권한이 없습니다' in cb('js', w, t, 'document.body.textContent.slice(0,3000)'):
            return None, '활성 채널이 달라 권한이 없다'
    cb('goto', w, t, STUDIO + EXPLORE.format(c=cid))
    time.sleep(5)
    raw = cb_poll(w, t, CB_TABLE, lambda v: v.startswith('[[') , tries=30)
    if not raw:
        return None, '인사이트 표를 못 읽었다'
    rows = json.loads(raw)
    shorts = next((v for n, v in rows if n == 'Shorts'), '0')
    shorts = shorts if re.fullmatch(r'[\d,]+', shorts) else '0'  # «—» = 조회 없음
    return (num(subs) if subs else 0, num(shorts)), ''


def read_chrome(names):
    """dallae629 크롬 창을 뒤에서 열어 포커스온을 읽고, 활성 채널을 버블망고로 잠깐 바꿔 읽은 뒤 꼭 포커스_온으로 되돌린다.
    포커스온 자동 업로드(매일 11:00)가 이 프로필을 쓰니 10:30~11:30 에는 바꾸지 않는다."""
    out, notes = {}, []
    want = {n: c for n, l, c in CHANNELS if l is None and n in names}
    if not want:
        return out, notes
    line = cb('openwin', CHROME_PROFILE, 'https://www.youtube.com/account', timeout=700).splitlines()
    parts = (line[-1] if line else '').split('\t')
    if len(parts) < 2 or not parts[0].isdigit():
        return out, [f'{n}: 건너뜀 — 크롬 {CHROME_PROFILE} 창을 못 열었다' for n in want]
    w, t = parts[0], parts[1]
    try:
        time.sleep(5)
        who = cb('js', w, t, '(document.body.textContent.match(/[a-z0-9._]+@gmail\\.com/)||[""])[0]')
        if 'dallae629' not in who:
            return out, [f'{n}: 건너뜀 — 크롬 {CHROME_PROFILE} 이 dallae629 로그인이 아니다' for n in want]
        if '포커스온' in want:
            v, why = cb_read(w, t, want['포커스온'])
            (out.__setitem__('포커스온', v) if v else notes.append(f'포커스온: 건너뜀 — {why}'))
        if '버블망고' in want:
            hm = time.localtime()
            if (10, 30) <= (hm.tm_hour, hm.tm_min) <= (11, 30):
                notes.append('버블망고: 건너뜀 — 포커스온 업로드 시간(10:30~11:30)이라 채널을 안 바꾼다')
            else:
                try:
                    r = subprocess.run([sys.executable, SWITCH, 'bubble', w], capture_output=True, text=True, timeout=180)
                    if r.returncode == 0:
                        v, why = cb_read(w, t, want['버블망고'])
                        (out.__setitem__('버블망고', v) if v else notes.append(f'버블망고: 건너뜀 — {why}'))
                    else:
                        notes.append('버블망고: 건너뜀 — 채널 전환 실패 ' + (r.stdout + r.stderr).strip()[-120:])
                finally:
                    r = subprocess.run([sys.executable, SWITCH, 'focus', w], capture_output=True, text=True, timeout=180)
                    if r.returncode:
                        notes.append('⚠ 크롬 Profile 3 활성 채널을 포커스_온으로 못 되돌렸다 — 11:00 업로드 전에 확인 필요')
    finally:
        cb('closetab', w, t)  # 내가 연 창의 탭 하나 → 창째 닫힌다
    return out, notes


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
    for name, label, cid in chans:
        if label is None:
            continue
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
    try:
        cv, cn = read_chrome({n for n, l, _ in chans if l is None})
    except Exception as ex:
        cv, cn = {}, [f'크롬 채널 오류 {ex}']
    for name, _, _ in chans:
        if name in cv:
            got.append((name, *cv[name]))
            print(f'{name}: 구독자 {cv[name][0]:,} · 유효 Shorts 조회수(90일) {cv[name][1]:,} (크롬)')
    notes += cn
    for n in notes:
        print(n)
    if not got:
        sys.exit('읽은 채널이 없다.')
    if dry:
        print('값:', '; '.join(f'{n.replace(" ", "")} {s} {v}' for n, s, v in got))
        return
    if views_only:
        write_views(got)
        sys.exit(1 if notes else 0)
    values = '; '.join(f'{n.replace(" ", "")} {s} {v}' for n, s, v in got)
    r = subprocess.run([sys.executable, os.path.join(HERE, 'ypp_shorts.py'), 'set', values], cwd=os.path.dirname(HERE))
    sys.exit(r.returncode or (1 if notes else 0))


if __name__ == '__main__':
    main()
