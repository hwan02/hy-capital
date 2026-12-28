#!/usr/bin/env python3
"""유튜브 채널 공개 페이지에서 구독자 수를 읽어 shorts_channels.subscribers 를 고친다(로그인 없음).

2026-12-13 사용자: «새로고침해도 안되는데 … 유튜브는 그 계정마다 구독자수랑 해서 보면 간단한거아니야?»
앱 콘텐츠 새로고침(upload_board.run_quick)이 부른다. 공개 페이지는 1,000명 넘으면 «1.33천명»처럼 반올림해서
보여 주므로, 지금 값(스튜디오에서 읽은 정확한 수)이 그 반올림 안에 있으면 그대로 둔다.
유효 Shorts 조회수(90일)는 스튜디오에만 있어 여기선 못 읽는다 — ypp_shorts.py(스킬 hy-ypp).

  python3 scripts/yt_public.py          # 읽어서 찍기만
  python3 scripts/yt_public.py --avatars  # 채널 프로필 사진을 web/yt/ 에 받는다(채널을 더하거나 사진을 바꿨을 때)
"""
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

sys.path.append(os.path.expanduser('~/orca/sync/tools'))
import yt_guard as ytg  # noqa: E402  유튜브 요청은 모두 이 관문으로 하나씩(2026-12-27)
# 로그인 없는 공개 요청이라 집 IP 대신 WARP 길을 먼저 쓴다(prefer_warp, 2026-12-28 사용자 «기본새로고침은 warp 통해서»)

ytg.LOCK_WAIT = 20.0  # 앱 새로고침이라 다른 유튜브 일이 길면 기다리지 않고 지난 값을 쓴다
CACHE = os.path.expanduser('~/.cache/hy-capital/yt_public.json')
CACHE_SEC = 6 * 3600  # 구독자 화면은 채널마다 6시간에 한 번만 받는다
LATEST_CACHE = os.path.expanduser('~/.cache/hy-capital/yt_latest.json')
LATEST_SEC = 3600  # 최근 영상 RSS 도 채널마다 1시간에 한 번만(2026-12-27 봇 확인 뒤 주인 «봇검사에 안걸리게»)

# shorts_channels.name → 채널 주소 (순서는 ypp_shorts.CHANNELS)
CHANNELS = {
    '생명의 순간': 'https://www.youtube.com/channel/UCElZ-4Tr1coUU3vnNdJWB3Q',
    '요정다이어리': 'https://www.youtube.com/@fairy_diary_kr',
    '정치실검': 'https://www.youtube.com/@' + urllib.parse.quote('정치실검'),
    '사실은요': 'https://www.youtube.com/@sasileunyo',  # 2026-12-16 추가
    '포커스온': 'https://www.youtube.com/@focuson_kr',  # 유튜브 이름은 «포커스_온»
    '버블망고': 'https://www.youtube.com/@bubblemango_kr',  # 2026-12-21 추가
}
# 공개 RSS(최근 영상과 조회수)용 채널 id — 채널 페이지 canonical 주소에서 읽은 값.
CHANNEL_IDS = {
    '생명의 순간': 'UCElZ-4Tr1coUU3vnNdJWB3Q',
    '요정다이어리': 'UCQgEHIS4CHbIV_R8PbuPOGg',
    '정치실검': 'UCwyTzAvBjeDVhWfe6Q4nIkA',
    '사실은요': 'UCoHrJGVx0F-XVu8R47fuyaw',
    '포커스온': 'UCZY581Uk9vw2-ycfEc_aO6Q',
    '버블망고': 'UCVZ4UqjReUbVij89ScZBmtw',
}
UNIT = {'': 1, '천': 1000, '만': 10000, '억': 100000000}
# 프로필 사진 파일 이름 — 앱 lib/features/shorts/shorts_ypp.dart 의 _avatars 와 같게.
AVATARS = {'생명의 순간': 'life', '요정다이어리': 'fairy', '정치실검': 'politics',
           '사실은요': 'sasileunyo', '포커스온': 'focuson',
           '버블망고': 'bubblemango'}


def read(url):
    """(구독자 수, 반올림 폭) 또는 None. «구독자 1.33천명» → (1330, 10)."""
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0', 'Accept-Language': 'ko-KR'})
    h = ytg.urlopen(req, timeout=20, prefer_warp=True).read().decode('utf-8', 'replace')
    m = re.search(r'구독자 ([0-9][0-9.,]*)([천만억]?)명', h)
    if not m:
        return None
    num, unit = m.group(1).replace(',', ''), UNIT[m.group(2)]
    dec = len(num.split('.')[1]) if '.' in num else 0
    return round(float(num) * unit), (unit / 10 ** dec if unit > 1 else 0)


def pmap(fn, items):
    """채널마다 하나씩 부른다. 12-20에는 나란히 불렀지만 한꺼번에 12번이 나가 봇 확인 위험이 커서 되돌렸다(2026-12-27).
    실패는 None. 관문이 막으면(쉬는 시간·한도) 나머지는 부르지 않는다."""
    out, stop = {}, False
    for x in items:
        out[x] = None
        if stop:
            continue
        try:
            out[x] = fn(x)
        except ytg.GuardError as e:
            stop = True
            print(str(e)[:200], file=sys.stderr)
        except Exception:  # noqa: BLE001
            pass
    return out


def subs_now():
    try:
        with open(CACHE, encoding='utf-8') as fh:
            cache = json.load(fh)
    except (OSError, ValueError):
        cache = {}
    old = {n: v for n, v in cache.items() if time.time() - v[0] < CACHE_SEC}
    got = pmap(lambda name: read(CHANNELS[name]), [n for n in CHANNELS if n not in old])
    cache.update({n: [time.time(), *r] for n, r in got.items() if r})
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    with open(CACHE, 'w', encoding='utf-8') as fh:
        json.dump(cache, fh, ensure_ascii=False)
    return {n: (v[1], v[2]) for n, v in cache.items() if n in CHANNELS}


def latest(name):
    """공개 RSS 의 가장 최근 영상 {id, title, views, at} 또는 None. 예약·비공개는 RSS 에 안 나온다."""
    import html
    cid = CHANNEL_IDS.get(name)
    if not cid:
        return None
    x = ytg.urlopen(urllib.request.Request(
        'https://www.youtube.com/feeds/videos.xml?channel_id=' + cid, headers={'User-Agent': 'Mozilla/5.0'}),
        timeout=20, prefer_warp=True).read().decode('utf-8', 'replace')
    if '<entry>' not in x:
        return None
    e = x.split('<entry>')[1]
    vid = re.search(r'<yt:videoId>([^<]+)<', e)
    title = re.search(r'<title>([^<]*)</title>', e)
    at = re.search(r'<published>([^<]+)<', e)
    views = re.search(r'views="(\d+)"', e)
    if not vid:
        return None
    return {'id': vid.group(1), 'title': html.unescape(title.group(1)) if title else '',
            'views': int(views.group(1)) if views else 0, 'at': at.group(1) if at else None}


def _keep_views(new, old):
    """RSS 가 조회수를 0 으로 줄 때가 있다(2026-12-27 정치실검 nJLzb2e20Oc: 스튜디오 7,799회인데 RSS 0).
    같은 영상인데 0 이 오면 지난 값을 둔다. 조회수는 줄지 않으니 더 작은 값도 버린다."""
    if old and old.get('id') == new['id'] and (old.get('views') or 0) > new['views']:
        return {**new, 'views': old['views']}
    return new


def _latest_fresh():
    try:
        with open(LATEST_CACHE, encoding='utf-8') as fh:
            c = json.load(fh)
    except (OSError, ValueError):
        c = {}
    return {n: at for n, at in c.items() if time.time() - at < LATEST_SEC}


def _latest_mark(names):
    c = _latest_fresh()
    c.update({n: time.time() for n in names})
    os.makedirs(os.path.dirname(LATEST_CACHE), exist_ok=True)
    with open(LATEST_CACHE, 'w', encoding='utf-8') as fh:
        json.dump(c, fh)


def update_latest(t, call):
    """shorts_channels.latest_video 를 고친다(0101). 못 읽은 채널 이름들. 1시간 안에 읽은 채널은 건너뛴다."""
    fresh = _latest_fresh()
    prev = {r['name']: r.get('latest_video')
            for r in call('GET', '/rest/v1/shorts_channels?select=name,latest_video', t) or []}

    def one(name):
        v = latest(name)
        if not v:
            return False
        v = _keep_views(v, prev.get(name))
        call('PATCH', '/rest/v1/shorts_channels?name=eq.' + urllib.parse.quote(name), t, {'latest_video': v})
        return True
    got = pmap(one, [n for n in CHANNEL_IDS if n not in fresh])
    _latest_mark([n for n, ok in got.items() if ok])
    return [n for n, ok in got.items() if not ok]


def update(t, call):
    """앱 표를 고친다. 고친 채널 수와 못 읽은 채널 이름들."""
    import ypp_shorts as yp
    rows = {r['name']: r for r in call('GET', '/rest/v1/shorts_channels?select=id,name,subscribers,views', t)}
    got = subs_now()

    def one(name):
        subs, step = got[name]
        r = rows.get(name)
        if not r:
            return False
        old = int(r['subscribers'] or 0)
        if old == subs or (step and abs(old - subs) <= step / 2 + 1):
            return False  # 같거나 정확한 값이 반올림 안 — 그대로
        call('PATCH', f"/rest/v1/shorts_channels?id=eq.{r['id']}", t, {'subscribers': subs})
        try:
            yp.history(t, name, subs, int(r['views'] or 0), yp.today())
        except Exception:  # noqa: BLE001
            pass
        return True
    changed = sum(1 for ok in pmap(one, got).values() if ok)
    return changed, [n for n in CHANNELS if n not in got]


def avatars():
    """공개 채널 페이지 og:image(프로필 사진)를 176px 로 web/yt/<이름>.jpg 에 받는다.
    2026-12-16 사용자: «세모 프로필 말고 실제 그 채널의 프로필». 앱과 같은 주소에서 열려야 하므로 배포에 넣는다."""
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'web', 'yt')
    os.makedirs(out, exist_ok=True)
    hdr = {'User-Agent': 'Mozilla/5.0', 'Accept-Language': 'ko-KR'}
    for name, url in CHANNELS.items():
        h = ytg.urlopen(urllib.request.Request(url, headers=hdr), timeout=20, prefer_warp=True).read().decode('utf-8', 'replace')
        m = re.search(r'<meta property="og:image" content="([^"]+)"', h)
        if not m:
            print(f'{name}: 프로필 사진 못 찾음')
            continue
        img = re.sub(r'=s\d+-', '=s176-', m.group(1))
        data = urllib.request.urlopen(urllib.request.Request(img, headers=hdr), timeout=20).read()
        with open(os.path.join(out, AVATARS[name] + '.jpg'), 'wb') as fh:
            fh.write(data)
        print(f'{name}: web/yt/{AVATARS[name]}.jpg ({len(data):,}바이트)')


if __name__ == '__main__':
    if '--avatars' in sys.argv:
        avatars()
        sys.exit(0)
    for n, (s, step) in subs_now().items():
        print(f'{n}: {s:,}명 (±{step / 2:g})')
    for n in CHANNEL_IDS:
        v = latest(n)
        print(f'{n} 최근: {v["views"]:,}회 {v["at"]} {v["title"]}' if v else f'{n} 최근: 못 읽음')
    sys.exit(0)
