#!/usr/bin/env python3
"""유튜브 채널 공개 페이지에서 구독자 수를 읽어 shorts_channels.subscribers 를 고친다(로그인 없음).

2026-12-13 사용자: «새로고침해도 안되는데 … 유튜브는 그 계정마다 구독자수랑 해서 보면 간단한거아니야?»
앱 콘텐츠 새로고침(upload_board.run_quick)이 부른다. 공개 페이지는 1,000명 넘으면 «1.33천명»처럼 반올림해서
보여 주므로, 지금 값(스튜디오에서 읽은 정확한 수)이 그 반올림 안에 있으면 그대로 둔다.
유효 Shorts 조회수(90일)는 스튜디오에만 있어 여기선 못 읽는다 — ypp_shorts.py(스킬 hy-ypp).

  python3 scripts/yt_public.py          # 읽어서 찍기만
"""
import re
import sys
import urllib.parse
import urllib.request

# shorts_channels.name → 채널 주소 (순서는 ypp_shorts.CHANNELS)
CHANNELS = {
    '생명의 순간': 'https://www.youtube.com/channel/UCElZ-4Tr1coUU3vnNdJWB3Q',
    '요정다이어리': 'https://www.youtube.com/@fairy_diary_kr',
    '정치실검': 'https://www.youtube.com/@' + urllib.parse.quote('정치실검'),
    '사실은요': 'https://www.youtube.com/@sasileunyo',  # 2026-12-16 추가
    '포커스온': 'https://www.youtube.com/@focuson_kr',  # 유튜브 이름은 «포커스_온»
}
UNIT = {'': 1, '천': 1000, '만': 10000, '억': 100000000}


def read(url):
    """(구독자 수, 반올림 폭) 또는 None. «구독자 1.33천명» → (1330, 10)."""
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0', 'Accept-Language': 'ko-KR'})
    h = urllib.request.urlopen(req, timeout=20).read().decode('utf-8', 'replace')
    m = re.search(r'구독자 ([0-9][0-9.,]*)([천만억]?)명', h)
    if not m:
        return None
    num, unit = m.group(1).replace(',', ''), UNIT[m.group(2)]
    dec = len(num.split('.')[1]) if '.' in num else 0
    return round(float(num) * unit), (unit / 10 ** dec if unit > 1 else 0)


def subs_now():
    out = {}
    for name, url in CHANNELS.items():
        try:
            r = read(url)
        except Exception:  # noqa: BLE001
            r = None
        if r:
            out[name] = r
    return out


def update(t, call):
    """앱 표를 고친다. 고친 채널 수와 못 읽은 채널 이름들."""
    import ypp_shorts as yp
    got = subs_now()
    changed = 0
    for name, (subs, step) in got.items():
        rows = call('GET', '/rest/v1/shorts_channels?name=eq.' + urllib.parse.quote(name)
                    + '&select=id,subscribers,views', t)
        if not rows:
            continue
        r = rows[0]
        old = int(r['subscribers'] or 0)
        if step and abs(old - subs) <= step / 2 + 1:
            continue  # 정확한 값이 반올림 안 — 그대로
        call('PATCH', f"/rest/v1/shorts_channels?id=eq.{r['id']}", t, {'subscribers': subs})
        try:
            yp.history(t, name, subs, int(r['views'] or 0), yp.today())
        except Exception:  # noqa: BLE001
            pass
        changed += 1
    return changed, [n for n in CHANNELS if n not in got]


if __name__ == '__main__':
    for n, (s, step) in subs_now().items():
        print(f'{n}: {s:,}명 (±{step / 2:g})')
    sys.exit(0)
