#!/usr/bin/env python3
"""서울 경매(행크옥션)를 통째로 auction_market 에 넣고, 필지별 정비구역을 parcel_zones 에 붙인다.

왜: 물건 고를 때마다 목록을 다시 받고 지도에 번지를 하나씩 대조하느라 수십 분 걸렸다.
    한 번 넣어 두고 auction_market_v 에 select 한다 (supabase/migrations/0082_auction_market.sql).

단계 (기본은 전부, 이미 한 것은 건너뛴다)
  list   행크 목록 → auction_market (감정가·최저가·면적·연식·특이사항 …)
  calendar 앱에서 보는 중(관심·임장·입찰예정·추적)으로 단 물건의 지금 회차(유찰·변경 뒤 새 매각기일) → 경공매 달력 sale_items
  price  행크 시세 API → 공주가·같은 건물 공주가 범위·세대수·반경 1km 정비사업 (주거용만, 7일 지나면 다시)
  detail 행크 상세 → 임차인(대항력·보증금·인수 분석)·말소기준·인수 등기·건물(세대·주차·승강기·위반)·
         지역 낙찰가율·방 수(건물현황 글)·감정평가서 주소 (주거용, 3일 지나면 다시). 초당 4건쯤.
         행크가 800건쯤 뒤로 늦추므로 한 번에 --detail-limit(기본 700)건. 보는 중(WATCH) → 안 읽은 빌라 → 안 읽은 나머지
         → 3일 지난 빌라 → 3일 지난 나머지, 각각 입찰 가까운 순. price 보다 먼저 돈다 — 시세 API 가 한 건 6초라 price 3천 건 뒤에는
         상세가 거의 안 돌아, 진행 중 빌라 1,795건 중 1,386건이 «인수 보증금»을 몰랐다(2026-12-17).
  onbid  행크 공매 상세 → 앱 파일 저장소 knowledge/<user id>/onbid/<id>.json (주거용 공매, 3일 지나면 다시).
         공매재산명세서의 표(배분요구·채권신고, 등기, 임대차, 점유)라 앱 «공매분석» 버튼이 그 물건 권리분석을 채운다.
  zones  서울도시공간포털 지도 → parcel_zones (처음 보는 필지만) + 포털 목록으로 추진단계 + 필지 좌표(lat/lng)
  hank   행크옥션 지도 구역(로그인 없음) → parcel_zones.hank_* — 서울시 지도에 없는 선정 전 후보지 경계(0087)
  realty 주거용 새 물건 전부 → 부동산공주가격알리미에서 해당 호 공주가·단지/동/호 코드
         (scripts/realty_price.py, 로그인 없음, 한 건 3~4초). 앱 «공주가격알리미» 버튼이 이 코드로
         그 호 화면을 바로 연다 — 코드가 없으면 검색창이라 주소를 다시 쳐야 한다(2026-12-07 사용자).
         알리미는 Vercel·클라우드 IP 를 막는다(서울 리전도 시간 초과) → 이 맥에서 받아 둔다.
  rooms  detail 에서 방 수를 못 찾은 빌라만 감정평가서 PDF 글자에서 «방N·욕실N» (정비구역 안만, 한 번만).
         스캔본은 못 읽는다.

  목록에서 빠진 물건(낙찰·취하·변경)은 지우지 않고 gone_at 을 찍는다 → 뷰에서 is_live 로 거른다.

【행크옥션】 공식 API 가 없다. 로그인된 Orca 브라우저 탭 «안에서» fetch 한다
  (쿠키 access → 헤더 Authorization: 'JWT '+access, X-HANK-DEVICE-KEY, X-HANK-PLATFORM: web).
  같은 계정이 다른 기기에서 접속하면 탭이 로그아웃된다 — 그때는 탭에서 다시 로그인.

    python3 scripts/sync_auction_market.py                    # 전부
    python3 scripts/sync_auction_market.py --steps price,zones
    python3 scripts/sync_auction_market.py --page <browserPageId>
    python3 scripts/sync_auction_market.py --steps detail --ids marked   # 보는 중(WATCH)만 지금 상세
    python3 scripts/sync_auction_market.py --hourly           # 한 시간치만(단계마다 몇백 건, list 3시간마다)
    python3 scripts/sync_auction_market.py --install          # 이 맥 launchd 매시 20분 --hourly (멈추면 슬랙 한 번)
"""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import seoul_portal  # noqa: E402
from import_moa_pdf import ANON, SB, app_password, login  # noqa: E402

ORCA = '/Applications/Orca.app/Contents/Resources/bin/orca'
HANK = 'https://api.hauction.co.kr/api'
UPIS = ('https://urban.seoul.go.kr/proxy/proxy.jsp?'
        'http://98.33.2.225:6080/arcgis/rest/services/UPIS/20200526_WFS/MapServer')
HOUSING = ('다세대/빌라', '아파트', '오피스텔', '다가구', '주택', '근린주택', '도시형생활주택')
KIND = {'BZ101': '신속통합기획', 'BZ102': '재개발(도시정비형)', 'BZ103': '재개발(주택정비형)',
        'BZ104': '재건축(단독)', 'BZ105': '재건축(공동)', 'BZ107': '주거환경개선(관리형)',
        'BZ201': '모아타운', 'BZ202': '가로주택', 'BZ203': '자율주택', 'BZ301': '역세권 장기전세',
        'BZ302': '역세권 활성화', 'BZ401': '재정비촉진지구', 'BZ402': '재정비촉진구역',
        'BZ502': '도심 공공주택 복합', 'BZ604': '도시재생활성화지역'}
NOW = lambda: time.strftime('%Y-%m-%dT%H:%M:%S+09:00')


# ── Supabase ───────────────────────────────────────────────
_TOKEN = {}  # Supabase 앱 토큰은 1시간이면 만료된다 — 401 이면 다시 로그인해 여기 바꿔 둔다
_OPENED = []  # find_page 가 연 탭 — 끝나면 닫는다


def app_token():
    """키체인 비밀번호로 로그인. 없으면 Orca «HY CAPITAL» 앱 탭의 세션 토큰(content_sync) — 이 맥 launchd 용."""
    if app_password():
        return login()[0]
    from content_sync import app_tab_token
    return app_tab_token()


def rest(path, method='GET', body=None, token=None, prefer=None):
    for attempt in range(2):
        req = urllib.request.Request(SB + '/rest/v1/' + urllib.parse.quote(path, safe="/?&=.,()*:-_%"),
                                     method=method)
        req.add_header('apikey', ANON)
        req.add_header('Authorization', f"Bearer {_TOKEN.get('v') or token}")
        req.add_header('Content-Type', 'application/json')
        if prefer:
            req.add_header('Prefer', prefer)
        data = json.dumps(body, ensure_ascii=False).encode() if body is not None else None
        try:
            with urllib.request.urlopen(req, data, timeout=120) as r:
                raw = r.read()
                return json.loads(raw) if raw else None
        except urllib.error.HTTPError as e:
            if e.code != 401 or attempt:
                raise
            _TOKEN['v'] = app_token()


def upsert(table, rows, token, key):
    """한 번에 올리는 줄들은 열이 같아야 한다(PostgREST) — 열 묶음별로 나눠 올린다."""
    groups = {}
    for r in rows:
        groups.setdefault(tuple(sorted(r)), []).append(r)
    for g in groups.values():
        for i in range(0, len(g), 300):
            rest(f'{table}?on_conflict={key}', 'POST', g[i:i + 300], token,
                 'resolution=merge-duplicates,return=minimal')


def select_all(path, token):
    out, off = [], 0
    while True:
        sep = '&' if '?' in path else '?'
        got = rest(f'{path}{sep}limit=1000&offset={off}', token=token)
        out += got
        if len(got) < 1000:
            return out
        off += 1000


# ── 행크옥션 (Orca 탭 안에서 fetch) ──────────────────────────
class HankDown(SystemExit):
    """행크 로그인이 풀렸거나 탭이 죽었다 — run() 이 로그인이 필요한 단계만 건너뛰고 나머지는 계속 돈다."""


class HankLogout(HankDown):
    """행크 로그인만 풀렸다 — run() 이 kakao_login() 으로 다시 로그인하고 그 단계부터 잇는다."""


class KakaoNeedsOwner(HankDown):
    """카카오가 비밀번호·추가 인증을 요구한다 — 주인만 할 수 있다."""


def orca_eval(page, js):
    # 한 번의 eval 이 길면 Orca 가 «Timed out waiting for the Orca runtime» 을 낸다 — 묶음을 작게, 실패는 다시.
    for t in range(4):
        p = subprocess.run([ORCA, 'eval', '--page', page, '--expression', js, '--json'],
                           capture_output=True, text=True, timeout=600)
        d = json.loads(p.stdout)
        if d.get('ok'):
            break
        msg = d.get('error', {}).get('message') or ''
        if 'Timed out' not in msg and 'navigated' not in msg:  # 탭이 저절로 새로고침되면 잠깐 뒤 다시
            raise HankDown(f"Orca 탭 오류: {msg}")
        if t == 3:
            raise TimeoutError(msg)
        time.sleep(5)
    r = d['result']
    return r.get('result') if isinstance(r, dict) and 'result' in r else r


def hank_get(page, urls, gap=0.35, par=1):
    """urls 를 GET 해서 JSON 목록을 준다(순서 유지). par 개씩 동시에. 실패한 칸은 {'_err': ...}.

    Orca eval 한 번에 20초 안팎이 더 붙는다 — 한 번에 여러 개를 묶어 보낸다.
    """
    js = ("(async()=>{const c=Object.fromEntries(document.cookie.split('; ').map(x=>x.split('=')));"
          "if(!c.access)return JSON.stringify({err:'로그아웃'});"
          "const h={'Authorization':'JWT '+c.access,'X-HANK-DEVICE-KEY':c.hank_device_key,'X-HANK-PLATFORM':'web'};"
          f"const U={json.dumps(urls, ensure_ascii=False)};const o=new Array(U.length);let n=0;"
          "const one=async u=>{try{const r=await fetch(u,{headers:h,signal:AbortSignal.timeout(20000)});"
          "return r.status==200?await r.json():{_err:'HTTP '+r.status}}catch(e){return {_err:String(e)}}};"
          f"const w=async()=>{{while(n<U.length){{const i=n++;o[i]=await one(U[i]);await new Promise(r=>setTimeout(r,{int(gap * 1000)}))}}}};"
          f"await Promise.all(Array.from({{length:{par}}},w));"
          "return JSON.stringify({o})})()")
    d = json.loads(orca_eval(page, js))
    if d.get('err'):
        raise HankLogout(f"행크옥션: {d['err']} — 탭에서 다시 로그인해야 한다.")
    if any(x.get('_err') == 'HTTP 401' for x in d['o'] if isinstance(x, dict)):
        raise HankLogout('행크옥션: 401 — 탭에서 다시 로그인해야 한다.')
    return d['o']


HANK_HOME = 'https://www.hauction.co.kr/'
# 로그인 창이 닫혀 있으면 위쪽 «로그인», 열려 있으면 «카카오로 3초만에 시작하기» 를 누른다.
LOGIN_CLICK = """(()=>{if(location.host!='www.hauction.co.kr')return 'away';
const k=document.querySelector('img[alt=kakao]');if(k){k.parentElement.click();return 'kakao'}
const l=document.querySelector('#login');if(l){l.click();return 'login'}
return document.cookie.includes('access=')?'in':'wait'})()"""
LOGIN_LOOK = """(()=>{const v=e=>e.offsetWidth>0&&e.offsetHeight>0;
return JSON.stringify({host:location.host,access:document.cookie.includes('access='),
ask:[...document.querySelectorAll('input')].some(e=>v(e)&&/^(password|text|tel|email|number)$/.test(e.type))})})()"""


def kakao_login(page):
    """행크 로그인이 풀린 탭(page)의 프로필에서 «카카오 로그인» 버튼만 눌러 다시 로그인한다
    (2026-12-29 주인 «멈추지 말고 카카오 로그인 버튼을 눌러 다시 로그인한 뒤 이어서»).

    그 프로필에 남아 있는 카카오 로그인으로 넘어간다. 비밀번호·인증번호는 절대 입력하지 않는다:
    카카오 화면이 입력을 요구하거나 넘어가지 않으면 KakaoNeedsOwner 로 멈춘다.
    page(robots.txt 탭, 남의 탭일 수도 있다)는 건드리지 않고 새 탭에서 한다. 쿠키는 프로필이 같이 쓴다."""
    from content_sync import close_tab, open_tab, orca
    prof = next((t.get('profileId') for t in orca('tab', 'list')['tabs'] if t['browserPageId'] == page), None)
    if not prof:
        raise HankDown('행크옥션: 로그인할 탭의 프로필을 못 찾았다')
    print('행크옥션: 로그인이 풀렸다 → 카카오 로그인 버튼을 누른다', flush=True)
    tab = open_tab(HANK_HOME, prof)
    try:
        # 401 이면 못 쓰는 access 가 남아 로그인된 화면으로 보인다 — 그것만 지우고 새로 연다.
        orca_eval(tab, "(()=>{for(const d of ['',';domain=.hauction.co.kr',';domain=www.hauction.co.kr'])"
                       "document.cookie='access=;path=/;max-age=0'+d;return 'ok'})()")
        orca('goto', '--page', tab, '--url', HANK_HOME)
        clicked = False
        end = time.time() + 40
        while time.time() < end and not clicked:
            time.sleep(3)
            got = orca_eval(tab, LOGIN_CLICK)
            if got == 'in':  # 행크가 refresh 로 스스로 다시 로그인했다
                break
            clicked = got == 'kakao'
        else:
            if not clicked:
                raise HankDown('행크옥션: 카카오 로그인 버튼을 못 찾았다 — 화면이 바뀌었는지 본다')
        end, look = time.time() + 45, {}
        while time.time() < end:
            time.sleep(3)
            look = json.loads(orca_eval(tab, LOGIN_LOOK))
            if look['host'] == 'www.hauction.co.kr' and look['access']:
                break
            if look['host'].endswith('kakao.com') and look['ask']:
                raise KakaoNeedsOwner('행크옥션: 카카오가 비밀번호나 추가 인증을 요구한다 — '
                                      'Orca 그 프로필 탭에서 직접 로그인해 주세요.')
        else:
            if (look.get('host') or '').endswith('kakao.com'):
                raise KakaoNeedsOwner('행크옥션: 카카오 화면에서 넘어가지 않는다(계정 확인이나 추가 인증) — '
                                      'Orca 그 프로필 탭에서 직접 로그인해 주세요.')
            raise HankDown('행크옥션: 카카오 로그인 버튼을 눌렀지만 로그인되지 않았다')
    finally:
        close_tab(tab)
    # 쿠키만 믿지 않고 실제로 한 건 받아 본다. 아직 401 이면 HankLogout 이 난다.
    hank_get(page, [f'{HANK}/v1/auction/realestate?' + urllib.parse.urlencode({'page_size': 1, 'page': 1})])
    print('행크옥션: 다시 로그인했다 — 이어서 돈다', flush=True)


def find_page():
    """행크 본 페이지는 1~2분마다 저절로 새로고침돼 긴 fetch 가 끊긴다(2026-12-06).
    같은 사이트의 robots.txt 탭은 새로고침이 없고 로그인 쿠키도 보인다 → 그 탭을 먼저 쓴다.
    행크는 한 계정 한 세션이라 마지막에 로그인한 탭만 산다 — 프로필을 가리지 않고 쿠키 access 가 있는 탭을 고른다.
    로그인된 탭이 없으면(매일 launchd) HY CAPITAL 프로필로 robots.txt 탭을 열고 끝나면 닫는다."""
    p = subprocess.run([ORCA, 'tab', 'list', '--json'], capture_output=True, text=True)
    tabs = [t for t in json.loads(p.stdout).get('result', {}).get('tabs', [])
            if 'hauction.co.kr' in (t.get('url') or '')]
    tabs.sort(key=lambda t: 'robots.txt' not in t.get('url', ''))
    for t in tabs:
        try:
            if orca_eval(t['browserPageId'], "document.cookie.includes('access=')?'yes':''") == 'yes':
                return t['browserPageId']
        except (SystemExit, TimeoutError):
            continue
    # 로그인된 탭이 없으면 HY CAPITAL 프로필 탭을 새로 연다. 거기도 로그아웃이면 hank_get 이 «다시 로그인» 으로 멈춘다.
    # 2026-12-17: «HY CAPITAL» 프로필이 없어 매일 실행이 여기서 멈췄다 → 없으면 Default(행크 로그인 프로필)로 연다.
    from content_sync import APP_PROFILE, open_tab, profile
    try:
        prof = profile(APP_PROFILE)
    except RuntimeError:
        # 기본 프로필의 id 는 'default'(소문자)다. 이름 «Default» 를 넘기면 Orca 가 «not found» 로 멈춘다(2026-12-17).
        prof = 'default'
    page = open_tab('https://www.hauction.co.kr/robots.txt', prof)
    _OPENED.append(page)
    return page


def pnu_of(a):
    """필지 19자리. 주소의 «현재» 지번(법정동코드+산여부+본번+부번)으로 만든다.

    bdMgtSn 앞 19자리는 재개발로 새로 지은 단지에서 «옛» 지번이 남아 지적도와 안 맞는다
    (2026-12-06: 110곳이 «지적도에 PNU 없음»). 주소 지번이 없을 때만 bdMgtSn 을 쓴다.
    """
    if a.get('admCd') and a.get('lnbrMnnm'):
        return (a['admCd'] + ('2' if a.get('mtYn') == '1' else '1')
                + str(a['lnbrMnnm']).zfill(4) + str(a.get('lnbrSlno') or 0).zfill(4))
    return (a.get('bdMgtSn') or '')[:19] or None


def to_row(x):
    a = x.get('address_raw') or {}
    parts = (x.get('address') or '').split()
    num = lambda v: float(v) if v not in (None, '') else None
    dp = x.get('develop_plan')
    bid = x.get('bid_dttm')
    return {
        'id': x['id'], 'auction_type': x.get('auction_type'), 'case_no': x.get('unique_id'),
        'court': x.get('court_name'), 'status': x.get('status'), 'category': x.get('category'),
        'address': x.get('address'), 'address_key': x.get('address_key'),
        'gu': a.get('sggNm') or (parts[1] if len(parts) > 1 else None),
        'dong': a.get('emdNm') or (parts[2] if len(parts) > 2 else None),
        'building_name': a.get('bdNm') or None,
        'pnu': pnu_of(a),
        'bid_at': (bid + '+09:00') if bid and '+' not in bid else bid,
        'appraisal': x.get('apsl_amount'), 'min_price': x.get('minb_amount'), 'fail_count': x.get('fb_count'),
        'land_sqm': num(x.get('rt_sqm')), 'bldg_sqm': num(x.get('bldg_sqm')), 'built_year': x.get('bldg_year') or None,
        'hank_price': x.get('hank_price'), 'kb_price': (x.get('kb_price') or {}).get('trade_avg_price'),
        'special': ','.join(t.strip() for t in (x.get('special_condition') or '').split(',') if t.strip()) or None, 'procedure': x.get('procedure'),
        'develop_plan': dp if isinstance(dp, str) or dp is None else json.dumps(dp, ensure_ascii=False),
        'redev_special': x.get('in_redevelopment_special'),
        'redev_planned': x.get('in_redevelopment_planned_special'),
        'visible_dev_area': x.get('in_visible_development_area'),
        'use_location': x.get('use_location'),
        'raw': {k: v for k, v in x.items() if not k.startswith('car_')}, 'fetched_at': NOW(), 'gone_at': None,
    }


ONBID_ID = 10_000_000_000  # 공매 id = 행크 공매 id + 100억. 2026-12-15 행크 경매 목록이 공매를 이 번호로 섞어 줬다
# 보는 중 표시 — 앱 lib/core/data/mark_status.dart 의 kMarkStatuses 에서 패스만 뺀 것(2026-12-17 통일).
# 상세 먼저 읽기·달력 새 회차 넣기가 이걸 쓴다.
WATCH = ('관심', '임장', '입찰예정', '추적')


def onbid_row(x):
    """행크 공매 목록 한 줄 → auction_market 줄. 입찰 «마감» 시각을 입찰일로, 공매 기관을 법원 칸에 둔다."""
    return to_row({**x, 'id': ONBID_ID + x['id'], 'bid_dttm': x.get('bid_end_dttm'),
                   'court_name': x.get('organization'), 'rt_sqm': x.get('land_sqm')})


def fetch_list(page, kind):
    """서울 진행 목록 전부 (원래 줄들, 전체 건수). kind = realestate(경매) | onbid(공매)."""
    base = {'page_size': 100, 'addr1': '서울특별시', 'status': '진행'}
    first = hank_get(page, [f'{HANK}/v1/auction/{kind}?' + urllib.parse.urlencode({**base, 'page': 1})])[0]
    total = first['count']
    pages = (total + 99) // 100
    items = list(first['results'])
    for s in range(2, pages + 1, 5):
        urls = [f'{HANK}/v1/auction/{kind}?' + urllib.parse.urlencode({**base, 'page': p})
                for p in range(s, min(s + 5, pages + 1))]
        for j in hank_get(page, urls, 0.6):
            items += j.get('results', [])
        print(f'  {kind} 목록 {len(items)}/{total}', flush=True)
    return items, total


def pnu_from_text(r, codes):
    """주소 글에서 동 바로 뒤 첫 지번 + 법정동 코드(codes[(구, 동)]) → 필지 19자리. 못 만들면 None."""
    dong = r.get('dong') or ''
    code = codes.get((r.get('gu'), dong))
    addr = re.split(r'\s\(', r.get('address') or '')[0]
    i = addr.find(f' {dong} ')
    m = re.match(r'(산)?\s*(\d+)(?:-(\d+))?', addr[i + len(dong) + 2:]) if dong and i >= 0 else None
    if not code or not m:
        return None
    return f"{code}{'2' if m.group(1) else '1'}{int(m.group(2)):04d}{int(m.group(3) or 0):04d}"


def fill_pnu(rows, token):
    """행크가 지번(address_raw)을 안 준 주거 물건 — 대개 «외 1필지»·여러 호 묶음 — 은 pnu 가 비어 지도 구역·좌표·
    공주가가 다 «미확인»이었다(2026-12-17 진행 주거 35건, 사용자 «지역 체크 안된거 왜캐많음»). 카카오 키가 없는
    맥에서도 되게, 같은 구·동 다른 물건의 법정동 코드(pnu 앞 10자리)에 주소 글의 첫 지번을 붙인다."""
    want = HOUSING + ('주거용 기타',)
    miss = [r for r in rows if not r.get('pnu') and r.get('category') in want and r.get('gu') and r.get('dong')]
    if not miss:
        return 0
    codes = {(r['gu'], r['dong']): r['pnu'][:10] for r in rows if r.get('pnu') and r.get('gu') and r.get('dong')}
    if any((r['gu'], r['dong']) not in codes for r in miss):
        for r in select_all('auction_market?select=gu,dong,pnu&pnu=not.is.null', token):
            if r['gu'] and r['dong']:
                codes.setdefault((r['gu'], r['dong']), r['pnu'][:10])
    n = 0
    for r in miss:
        r['pnu'] = pnu_from_text(r, codes)
        n += bool(r['pnu'])
    return n


def _list_key(r):
    """목록에서 바뀌면 상세를 다시 읽을 칸들. 입찰일은 시간대 표기가 달라도(+09:00 / +00:00) 같은 때면 같게."""
    b = r.get('bid_at')
    try:
        b = datetime.fromisoformat(b).timestamp() if b else None
    except (TypeError, ValueError):
        pass
    num = lambda v: float(v) if v not in (None, '') else None
    return (r.get('status'), r.get('fail_count'), num(r.get('min_price')), b)


def step_list(page, token):
    t0 = NOW()
    # 공매는 2026-12-16부터 경매 목록에 안 온다 → 공매 목록을 따로 받는다. 매각만(임대·대부는 뺀다).
    for kind, typ, conv, keep in (('realestate', '경매', to_row, lambda x: True),
                                  ('onbid', '공매', onbid_row, lambda x: x.get('dpsl_method') == '매각')):
        items, total = fetch_list(page, kind)
        rows = list({r['id']: r for r in map(conv, filter(keep, items))}.values())
        if (k := fill_pnu(rows, token)):
            print(f'list: {typ} 지번 없는 주거 {k}건은 주소 글로 필지번호를 만들었다', flush=True)
        # 같은 물건(id)은 덮어쓴다(중복 없음). 상태·유찰 횟수·최저가·입찰일이 바뀐 물건은 상세(임차인·등기)를
        # 다음 실행에서 맨 먼저 다시 읽게 rights_at 을 비운다(2026-12-28 사용자 «중복은 제외, 상태가 변경됐다면 업데이트»).
        old = {r['id']: r for r in select_all(
            f'auction_market?select=id,status,fail_count,min_price,bid_at&auction_type=eq.{typ}&gone_at=is.null', token)}
        changed = [r['id'] for r in rows if r['id'] in old and _list_key(old[r['id']]) != _list_key(r)]
        upsert('auction_market', rows, token, 'id')
        print(f'list: auction_market 에 {typ} {len(rows)}건 (새 물건 {sum(r["id"] not in old for r in rows)}건, '
              f'바뀐 물건 {len(changed)}건)', flush=True)
        for i in range(0, len(changed), 200):
            rest(f'auction_market?id=in.({",".join(map(str, changed[i:i + 200]))})', 'PATCH',
                 {'rights_at': None}, token, 'return=minimal')
        # 이번 목록에 없는 물건 = 낙찰·취하·변경 → gone_at. 목록을 덜 받았으면(95% 미만) 찍지 않는다.
        if len(items) >= total * 0.95:
            rest(f'auction_market?auction_type=eq.{typ}&gone_at=is.null&fetched_at=lt.{urllib.parse.quote(t0)}',
                 'PATCH', {'gone_at': NOW()}, token, 'return=minimal')


def market_of(same, area):
    """같은 건물 실거래(행크 same_transactions) → (same_tx, 시세 추정 칸들).

    시세 = 이 호와 면적이 비슷한(±25%) 최근 18개월 거래의 ㎡당 중앙값 × 이 호 전용.
    행크 실거래는 몇 달 늦다 — 최근 거래는 국토부(rt.molit.go.kr)에서 따로 본다."""
    since3 = time.strftime('%Y-%m-%d', time.localtime(time.time() - 3 * 365 * 86400))
    since18 = time.strftime('%Y-%m-%d', time.localtime(time.time() - 548 * 86400))
    tx = sorted((t for t in same or [] if t.get('amount') and t.get('contract_date')),
                key=lambda t: t['contract_date'], reverse=True)
    out = {'same_tx': [{'d': t['contract_date'], 'amt': t['amount'], 'sqm': t.get('bldg_sqm'), 'fl': t.get('floor')}
                       for t in tx if t['contract_date'] >= since3],
           'market_est': None, 'market_n': 0, 'market_last_date': None, 'market_last_amount': None,
           'market_last_sqm': None, 'market_checked_at': NOW()}
    area = float(area or 0)
    near = [t for t in tx if area and t['contract_date'] >= since18 and t.get('bldg_sqm')
            and 0.75 <= t['bldg_sqm'] / area <= 1.33]
    if near:
        pp = sorted(t['amount'] / t['bldg_sqm'] for t in near)
        mid = (pp[(len(pp) - 1) // 2] + pp[len(pp) // 2]) / 2
        out.update(market_est=round(mid * area), market_n=len(near), market_last_date=near[0]['contract_date'],
                   market_last_amount=near[0]['amount'], market_last_sqm=near[0]['bldg_sqm'])
    return out


def step_price(page, token, max_age_days=7, limit=None):
    cats = ','.join(f'"{c}"' for c in HOUSING)
    since = time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - max_age_days * 86400))
    todo = select_all(f'auction_market?select=id,address_key,bldg_sqm&category=in.({cats})'
                      f'&or=(detail_at.is.null,detail_at.lt.{since})&gone_at=is.null&bid_at=gte.{time.strftime("%Y-%m-%d")}'
                      '&order=bid_at', token)
    print(f'price: 공주가 읽을 물건 {len(todo)}건' + (f' — 이번엔 {min(limit, len(todo))}건' if limit else ''), flush=True)
    todo = todo[:limit]
    for i in range(0, len(todo), 20):
        chunk = todo[i:i + 20]
        urls = [f'{HANK}/v1/auction/marketprice/house?' + urllib.parse.urlencode(
            {'address': r['address_key'] or '', 'auction_id': r['id'], 'auction_type': 'real'}) for r in chunk]
        out = []
        try:
            got = hank_get(page, urls, 0.3, 4)
        except TimeoutError:  # 이 묶음은 detail_at 이 비어 있으니 다음 실행에서 다시 읽힌다
            print(f'  공주가 {i}~ 묶음 시간 초과 — 건너뜀', flush=True)
            time.sleep(10)
            continue
        for r, j in zip(chunk, got):
            if not isinstance(j, dict) or j.get('_err'):
                continue
            pr, gs, bi = j.get('price') or {}, j.get('gongsi') or {}, j.get('base_info') or {}
            out.append({'id': r['id'], 'official_price': pr.get('gongsi_price') or gs.get('amount'),
                        'official_base': gs.get('base_date') or None,
                        'official_min': gs.get('min_amount'), 'official_max': gs.get('max_amount'),
                        'hhld_count': bi.get('count'),
                        'nearby_projects': [{k: f.get(k) for k in ('name', 'step', 'category', 'distance')}
                                            for f in (j.get('favorablefactors') or [])],
                        **market_of(j.get('same_transactions'), r.get('bldg_sqm')),  # 같은 건물 실거래 (0088)
                        'detail_at': NOW()})
        for o in out:  # 기존 줄 일부만 고친다 — upsert 는 not null 칸이 없어 실패하므로 patch
            rest(f"auction_market?id=eq.{o.pop('id')}", 'PATCH', o, token, 'return=minimal')
        print(f'  공주가 {min(i + 20, len(todo))}/{len(todo)}', flush=True)


# ── 정비구역 (UPIS 지도 + 포털 목록) ───────────────────────────
def upis(path, q):
    u = UPIS + path + '?' + urllib.parse.urlencode(q)
    r = urllib.request.Request(u, headers={'User-Agent': 'Mozilla/5.0',
                                           'Referer': 'https://urban.seoul.go.kr/view/new/main.html'})
    return json.loads(urllib.request.urlopen(r, timeout=60).read().decode('utf-8', 'replace'))


def portal_stages():
    """PRESENT_SN → 추진단계 이름. 지도 속성의 PROPEL_CD 는 코드뿐이라 포털 목록으로 이름을 단다."""
    out = {}
    for code in KIND:
        try:
            for c in seoul_portal.projects(code):
                out[c.get('presentSn')] = c.get('propelCdNm') or ''
        except Exception as e:  # noqa: BLE001
            print(f'  포털 {code} 실패: {str(e)[:60]}')
    return out


def zone_of(pnu, stages):
    err = None
    for t in range(4):
        try:
            g = upis('/1/query', {'where': f"PNU='{pnu}'", 'outFields': 'PNU',
                                  'returnGeometry': 'true', 'f': 'json'})
            if 'features' not in g:
                raise ValueError(str(g)[:80])
            if not g['features']:
                return {'pnu': pnu, 'error': '지적도에 PNU 없음'}
            ring = g['features'][0]['geometry']['rings'][0]
            cx = sum(p[0] for p in ring) / len(ring)
            cy = sum(p[1] for p in ring) / len(ring)
            sr = g.get('spatialReference', {})
            out = {}
            for L in (12, 64):
                z = upis(f'/{L}/query', {'geometry': json.dumps({'x': cx, 'y': cy, 'spatialReference': sr}),
                                         'geometryType': 'esriGeometryPoint',
                                         'spatialRel': 'esriSpatialRelIntersects',
                                         'outFields': '*', 'returnGeometry': 'false', 'f': 'json'})
                if 'features' not in z:
                    raise ValueError(str(z)[:80])
                out[str(L)] = [{k: v for k, v in f['attributes'].items() if v not in (None, '', ' ')}
                               for f in z['features']]
            zs = out['12']
            return {'pnu': pnu, 'zone_names': [a.get('DGM_NM') or '' for a in zs],
                    'zone_codes': [a.get('SCLAS_CL') or '' for a in zs],
                    'zone_kinds': [KIND.get(a.get('SCLAS_CL'), a.get('SCLAS_CL') or '') for a in zs],
                    'zone_stages': [stages.get(a.get('PRESENT_SN'), a.get('PROPEL_CD') or '') for a in zs],
                    'mgmt_area': [a.get('DGM_NM') or a.get('PRESENT_SN') or '' for a in out['64']],
                    'zones': out, 'error': None}
        except Exception as e:  # noqa: BLE001  포털이 자주 흔들린다 — 잠깐 쉬고 다시
            err = str(e)[:120]
            time.sleep(2 + t * 3)
    return {'pnu': pnu, 'error': err}


def name_stage_codes(stages, token):
    """포털 목록을 못 받은 날(2026-12-25 403) 저장된 필지는 단계 이름 대신 코드(PP1603)가 남고, 이미 본 필지라
    다시 안 본다 → 목록을 받으면 그 칸만 이름으로 바꾼다. 목록에 없는 구역은 코드 그대로 둔다."""
    n = 0
    for r in select_all('parcel_zones?select=pnu,zone_stages,zones&error=is.null', token):
        old = r.get('zone_stages') or []
        zs = (r.get('zones') or {}).get('12') or []
        if len(old) != len(zs):
            continue
        new = [stages.get(z.get('PRESENT_SN')) or s if s and s == z.get('PROPEL_CD') else s for s, z in zip(old, zs)]
        if new != old:
            rest(f"parcel_zones?pnu=eq.{r['pnu']}", 'PATCH', {'zone_stages': new}, token, 'return=minimal')
            n += 1
    print(f'  단계 코드를 이름으로 바꾼 필지 {n}곳', flush=True)


def step_zones(token):
    have = {r['pnu'] for r in select_all('parcel_zones?select=pnu&error=is.null', token)}
    want = {r['pnu'] for r in select_all('auction_market?select=pnu&pnu=not.is.null', token)}
    todo = sorted(want - have)
    print(f'zones: 지도 조회할 필지 {len(todo)}곳 (이미 본 곳 {len(have)})', flush=True)
    if not todo:
        step_coords(token)
        return
    stages = portal_stages()
    print(f'  포털 추진단계 목록 {len(stages)}곳', flush=True)
    if stages:
        name_stage_codes(stages, token)
    buf = []
    # 동시에 여러 개를 물으면 포털이 이 맥 접속을 통째로 끊는다(2026-12-06 겪음) — 한 곳씩, 쉬어 가며.
    def one(p):
        r = zone_of(p, stages)
        time.sleep(0.8)
        return r
    if True:
        for i, r in enumerate(map(one, todo), 1):
            r['checked_at'] = NOW()
            buf.append(r)
            if len(buf) >= 100 or i == len(todo):
                upsert('parcel_zones', buf, token, 'pnu')
                print(f'  지도 {i}/{len(todo)}', flush=True)
                buf = []
    step_coords(token)
    bad = rest('parcel_zones?select=pnu&error=not.is.null', token=token)
    if bad:
        print(f'  지도 조회 실패 {len(bad)}곳 — 다시 돌리면 그것만 본다')


HANK_AREA = 'https://api.hauction.co.kr/api/v1/common/map/development-area'
SEOUL_BBOX = '126.76,37.41,127.19,37.72'


def hank_areas():
    """행크옥션 지도 정비구역 폴리곤(서울 전체). 로그인 없이 된다.
    기본 응답엔 모아타운이 없어서 biz_types 로 한 번 더 받는다."""
    out = {}
    for bt in (None, '모아타운,소규모정비관리'):
        q = {'bbox': SEOUL_BBOX, **({'biz_types': bt} if bt else {})}
        req = urllib.request.Request(HANK_AREA + '?' + urllib.parse.urlencode(q), headers={'User-Agent': 'Mozilla/5.0'})
        for a in json.loads(urllib.request.urlopen(req, timeout=60).read()):
            out[a['id']] = a
    return list(out.values())


def _inside(rings, x, y):
    ins = False
    for r in rings:  # 구멍 링까지 짝홀로 센다
        for i in range(len(r)):
            x1, y1 = r[i][0], r[i][1]
            x2, y2 = r[i - 1][0], r[i - 1][1]
            if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
                ins = not ins
    return ins


def step_hank_zones(token):
    """필지 중심 좌표 → 행크옥션 지도 구역 → parcel_zones.hank_* (0087).

    왜 (2026-12-07 사용자: «등촌동은 계속 안 나오는데»): 서울시 지도(layer12)엔 선정 전 신통 후보지
    («(가)등촌동 566-1» 같은 행크 «연번부여»)가 없다. 반경을 «안 씀»으로 두면 경계로만 보니 빠진다.
    행크 지도엔 그 경계가 있다 → 뷰에서 서울시 지도에 없는 종류만 행크로 채운다.
    폴리곤이 자주 바뀌니 좌표 있는 필지를 매번 전부 다시 잰다(3천 곳 몇 초)."""
    areas = []
    for a in hank_areas():
        g = a.get('geometry') or []
        rings = g if g and isinstance(g[0][0][0], (int, float)) else [r for poly in g for r in poly]
        if not rings:
            continue
        xs = [p[0] for r in rings for p in r]
        ys = [p[1] for r in rings for p in r]
        kind = a.get('biz_type_display_name') or ''
        areas.append((min(xs), min(ys), max(xs), max(ys), rings,
                      a.get('area_name') or '', '모아타운' if kind == '소규모관리지역' else kind, a.get('propel_nm') or ''))
    parcels = select_all('parcel_zones?select=pnu,lat,lng&lat=not.is.null', token)
    print(f'hank: 행크 지도 구역 {len(areas)}곳 × 필지 {len(parcels)}곳', flush=True)
    rows, hit = [], 0
    for p in parcels:
        x, y = p['lng'], p['lat']
        names, kinds, stages = [], [], []
        for x0, y0, x1, y1, rings, name, kind, stage in areas:
            if x0 <= x <= x1 and y0 <= y <= y1 and _inside(rings, x, y):
                names.append(name)
                kinds.append(kind)
                stages.append(stage)
        hit += bool(names)
        rows.append({'pnu': p['pnu'], 'hank_zone_names': names, 'hank_zone_kinds': kinds,
                     'hank_zone_stages': stages, 'hank_checked_at': NOW()})
    upsert('parcel_zones', rows, token, 'pnu')
    print(f'  행크 구역 안 필지 {hit}곳', flush=True)


def step_coords(token):
    """필지 중심 위경도(WGS84) → parcel_zones.lat/lng. 앱 구역(zones)과 거리를 재는 데 쓴다(0084).
    지적도에 PNU 를 100개씩 IN 으로 묻는다(한 번 0.4초) — 2천 곳도 1분이면 끝난다."""
    todo = [r['pnu'] for r in select_all('parcel_zones?select=pnu&lat=is.null', token)]
    if not todo:
        return
    print(f'coords: 좌표 받을 필지 {len(todo)}곳', flush=True)
    for i in range(0, len(todo), 100):
        chunk = todo[i:i + 100]
        try:
            g = upis('/1/query', {'where': "PNU IN ('" + "','".join(chunk) + "')", 'outFields': 'PNU',
                                  'returnGeometry': 'true', 'outSR': '4326', 'f': 'json'})
        except Exception as e:  # noqa: BLE001  다음 실행에서 다시 본다
            print(f'  좌표 {i}~ 실패: {str(e)[:60]}', flush=True)
            time.sleep(3)
            continue
        rows = []
        for f in g.get('features') or []:
            ring = f['geometry']['rings'][0]
            rows.append((f['attributes']['PNU'], sum(p[1] for p in ring) / len(ring), sum(p[0] for p in ring) / len(ring)))
        for pnu, lat, lng in rows:
            rest(f'parcel_zones?pnu=eq.{pnu}', 'PATCH', {'lat': lat, 'lng': lng}, token, 'return=minimal')
        print(f'  좌표 {min(i + 100, len(todo))}/{len(todo)}', flush=True)
        time.sleep(0.5)


# ── 방 수 (감정평가서) ───────────────────────────────────────
ROOM = re.compile(r'방\s*([1-9])')
BATH = re.compile(r'(?:욕실|화장실)[^\d·,]{0,6}([1-9])')


def rooms_from_pdf(url):
    with tempfile.NamedTemporaryFile(suffix='.pdf') as f:
        f.write(urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'}),
                                       timeout=120).read())
        f.flush()
        t = subprocess.run(['pdftotext', '-layout', f.name, '-'], capture_output=True, text=True).stdout
    for line in t.splitlines():
        if ROOM.search(line) and re.search(r'거실|주방|욕실|화장실|현관|발코니|이용', line):
            b = BATH.search(line)
            return int(ROOM.search(line).group(1)), int(b.group(1)) if b else None, re.sub(r'\s+', ' ', line).strip()
    return None, None, ('스캔본(글자 없음)' if len(t) < 2000 else '방 수 표기 없음')


def _won(t, key):
    m = re.search(key + r':\s*([\d,]+)원', t or '')
    return int(m.group(1).replace(',', '')) if m else None


def _day(t, key):
    m = re.search(key + r':\s*(\d{4}-\d{2}-\d{2})', t or '')
    return m.group(1) if m else None


def _int(v):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return None


def parse_detail(d):
    """행크 상세 한 건 → auction_market 에 고칠 칸."""
    tenants, risk, unknown, full = [], {}, False, False
    for x in (d.get('leas_info') or {}).get('items') or []:
        if not any(x.get(k) for k in ('prsn', 'moneyStr', 'mfsDtStr', 'analy')):  # 임차인 없음 = 빈 줄 하나
            continue
        money, dates = x.get('moneyStr') or '', x.get('mfsDtStr') or ''
        analy = re.sub(r'\s*\r?\n\s*', ' / ', x.get('analy') or '').strip()
        t = {'name': x.get('prsn'), 'opwr': x.get('opwr') or None, 'deposit': _won(money, '보'),
             'monthly': _won(money, '월'), 'move_in': _day(dates, '전입'), 'fixed': _day(dates, '확정'),
             'dividend': _day(dates, '배당'), 'analy': analy or None,
             'note': re.sub(r'\s+', ' ', x.get('note') or '').strip() or None}
        tenants.append(t)
        # 대항력이 «없음»이 아니고 분석에 «매수인 인수»가 있으면 떠안을 수 있는 보증금.
        # HUG 가 임차인 채권을 승계하면 같은 보증금이 두 줄로 나온다 → 같은 전입일은 한 번만 센다.
        if t['opwr'] != '없음' and '인수' in analy:
            if t['deposit'] is None:
                unknown = True
            else:
                k = t['move_in'] or t['deposit']
                risk[k] = max(risk.get(k, 0), t['deposit'])
            full = full or '전액 매수인 인수' in analy
    regs = (d.get('rg_bldg_info') or {}).get('items') or []
    base = next((r for r in regs if '말소기준' in (r.get('note') or '')), None)
    one = lambda r: re.sub(r'\s+', ' ', ' '.join(filter(None, [r.get('rgNm'), r.get('rcDt'), r.get('prsn')]))).strip()
    th = d.get('townhouse_info') or {}
    bl = next((b for b in (d.get('bldg_info') or {}).get('items') or []
               if str(b.get('dvsnNm') or '').startswith('건물')), {})
    state = ' / '.join(b.get('state') or '' for b in (d.get('bldg_info') or {}).get('items') or []
                       if b.get('state')).strip()
    st6 = next((i for i in (d.get('stats_info') or {}).get('items') or [] if i.get('mnth') == 6), {})
    pdf = next((f['file'] for f in (d.get('file_info') or [])
                if f.get('category') == '감정평가서' and f.get('file')), None)
    row = {
        'tenants': tenants, 'tenant_count': len(tenants),
        'tenant_assume_amt': None if unknown else sum(risk.values()),  # null = 대항력 임차인 보증금 미상
        'tenant_full_assume': full,
        'base_right': one(base) if base else None,
        'assumed_regs': [one(r) for r in regs if r.get('take') == '인수'],
        'lease_note': (re.sub(r'\s+', ' ', (d.get('leas_info') or {}).get('leasNote') or '').strip() or None),
        'hhld_cnt': _int(th.get('hhld_cnt')), 'parking_cnt': _int(th.get('tot_pkng_cnt')),
        'elevator_cnt': _int(th.get('ride_use_elvt_cnt')),
        'floor_area_ratio': th.get('vl_rat') or None, 'plat_sqm': th.get('plat_area') or None,
        'illegal_bldg': {'O': True, 'X': False}.get(th.get('illegal')),
        'floor_no': bl.get('flr') or None, 'total_floors': _int(bl.get('totFlr')),
        'bldg_state': state[:500] or None,
        'area_sucb_pct': st6.get('sucbPct'), 'area_bidders': st6.get('bidrCnt'), 'area_sucb_cnt': st6.get('cnt'),
        'appraisal_pdf': pdf, 'court_url': (d.get('base_info') or {}).get('crtLnk') or None,
        'rights_at': NOW(),
    }
    if row['lease_note']:
        row['lease_note'] = row['lease_note'][:600]
    # 건물현황 글에 방 수가 있으면 PDF 를 안 읽어도 된다(«방2, 거실…», «원룸형»)
    rm = ROOM.search(state)
    rooms = int(rm.group(1)) if rm else (1 if '원룸' in state else None)
    if rooms:
        bt = BATH.search(state)
        row.update({'rooms': rooms, 'baths': int(bt.group(1)) if bt else None,
                    'rooms_note': '건물현황: ' + state[:280], 'rooms_checked_at': NOW()})
    return row


def marked_ids(token):
    """앱에서 보는 중(WATCH)으로 찍은 경매 물건 id(공매 줄 제외)."""
    return [r['id'] for r in rest(f'auction_marks?select=id&status=in.({",".join(WATCH)})', token=token)
            if r["id"] < ONBID_ID]


_ITEM_NO = re.compile(r'\(\d+\)$')


def _sale_case(a):
    """행크 사건번호 → 달력 사건번호. 경매 2025-11248(2) → 2025타경11248(2), 공매는 그대로."""
    c = (a['case_no'] or '').strip()
    return c if a['id'] >= ONBID_ID else re.sub(r'^(\d{4})-', r'\1타경', c)


def _sale_addr(a):
    """달력 주소 — 뒤에 붙은 도로명 «(서울 양천구 오목로15길 26)»을 뗀다."""
    return re.sub(r'\s*\(서울[^()]*\)\s*$', '', a['address'] or '').strip()


def _same_auction(s, a):
    """달력 칸 s 가 경매 a 인가(회차 상관없이). 앱 lib/core/data/calendar_link.dart isSameAuction 과 같은 기준."""
    m = re.search(r'/search/auction/(\d+)', s.get('url') or '')
    if m:
        return int(m.group(1)) == a['id']
    mine = _sale_case(a)
    if _ITEM_NO.sub('', s['case_no']) != _ITEM_NO.sub('', mine):
        return False
    parts = (s.get('address') or '').split()
    if a.get('gu') and len(parts) > 1 and parts[1] != a['gu']:
        return False
    if not _ITEM_NO.search(mine):
        return True
    if _ITEM_NO.search(s['case_no']):
        return s['case_no'] == mine
    p = _sale_addr(a).split()
    return len(p) < 4 or f'{p[2]} {p[3]}' in (s.get('address') or '')


def step_marks_from_calendar(token):
    """경공매 달력에서 단 태그 → 찾기·공주가 1억 이하 표시(auction_marks). 앱이 놓친 것만 메운다.

    2026-12-17 사용자 «내가 분명 패스한곳인데 경매찾기에서는 또 나오고 … 달력만 연동이된건가».
    앱의 달력 → 찾기 연동(sale_calendar_view.dart _linkMark)은 경매 목록을 이미 불러온 때만 돌아,
    달력만 열고 태그를 단 34건(패스 32)이 찾기에 안 넘어갔다.
    지금 회차(매각기일이 같은) 칸이 표시보다 나중에 손봤거나 표시가 없을 때만 칸 태그를 따른다.
    «자동 패스»(12/11 일괄 거르기)는 사용자 판단이 아니라 넘기지 않는다."""
    cal = [s for s in select_all('sale_items?select=case_no,sale_date,address,tag,url,memo,updated_at&tag=not.is.null',
                                 token) if '자동 패스' not in (s['memo'] or '')]
    if not cal:
        return
    marks = {m['id']: m for m in rest('auction_marks?select=id,status,updated_at', token=token)}
    live = select_all(f'auction_market_v?select=id,case_no,gu,dong,address,bid_date&is_live=eq.true'
                      f'&bid_date=gte.{time.strftime("%Y-%m-%d")}', token)
    by_day = {}
    for s in cal:
        by_day.setdefault(s['sale_date'], []).append(s)
    rows = []
    for a in live:
        hits = [s for s in by_day.get(a['bid_date'], []) if _same_auction(s, a)]
        if not hits:
            continue
        s = max(hits, key=lambda x: x['updated_at'])
        m = marks.get(a['id'])
        if m and (m['status'] == s['tag'] or m['updated_at'] >= s['updated_at']):
            continue
        rows.append({'id': a['id'], 'status': s['tag'], 'updated_at': s['updated_at']})
        print(f'  찾기 표시 ← 달력: {s["case_no"]} {a["bid_date"]} {s["tag"]}', flush=True)
    if rows:
        rest('auction_marks?on_conflict=id', 'POST', rows, token, 'resolution=merge-duplicates,return=minimal')
    print(f'marks: 달력 태그 {len(rows)}건을 찾기 표시로', flush=True)


def step_calendar(token):
    """찾기·공주가 1억 이하에서 관심·임장·입찰예정·추적을 단 물건의 «지금 회차»를 경공매 달력(sale_items)에 꽂는다.

    2026-12-17 사용자 «경매찾기에서 찾은거 자동으로 경매 달력에 연동이 되고있어? 안되면 되게 만들어».
    앱은 누를 때 그 회차 칸을 만든다(calendar_link.dart). 여기서는 유찰·변경으로 매각기일이 바뀐 새 회차와
    앱이 놓친 칸을 넣는다. 이미 있는 칸은 건드리지 않는다(달력에서 바꾼 태그가 먼저).
    앞 회차 칸을 표시보다 나중에 손봤으면 그 칸 태그를 잇는다 — 달력에서 «패스»했으면 넣지 않는다.
    «자동 패스»(12/11 일괄 거르기)는 사용자 판단이 아니라 표시를 따른다."""
    marks = {m['id']: m for m in rest(f'auction_marks?select=id,status,memo,updated_at&status=in.({",".join(WATCH)})',
                                      token=token)}
    if not marks:
        return
    live = rest('auction_market_v?select=id,case_no,category,gu,dong,address,bid_date,appraisal,min_price,'
                f'fail_count,zone_names,hank_url&is_live=eq.true&bid_date=gte.{time.strftime("%Y-%m-%d")}'
                f'&id=in.({",".join(map(str, marks))})', token=token)
    cal = select_all('sale_items?select=zone,case_no,kind,sale_date,address,tag,url,memo,updated_at', token)
    uid, rows = _uid(token), []
    for a in live:
        same = sorted((s for s in cal if _same_auction(s, a)), key=lambda s: s['sale_date'])
        if not a['bid_date'] or any(s['sale_date'] == a['bid_date'] for s in same):
            continue
        prev = ([s for s in same if s['sale_date'] < a['bid_date']] or [None])[-1]
        m = marks[a['id']]
        tag = m['status']
        if prev and prev['tag'] and prev['updated_at'] > m['updated_at'] and '자동 패스' not in (prev['memo'] or ''):
            tag = prev['tag']
        if tag == '패스':
            continue
        zone = next((z.replace('(행크)', '').strip() for z in a['zone_names'] or [] if z.replace('(행크)', '').strip()),
                    a['dong'] or a['gu'] or '')
        onbid = a['id'] >= ONBID_ID
        rows.append({
            'user_id': uid, 'zone': prev['zone'] if prev else zone,
            'case_no': prev['case_no'] if prev else _sale_case(a), 'source': '공매' if onbid else '경매',
            'kind': prev['kind'] if prev else a['category'],
            'appraisal': a['appraisal'] or 0, 'min_price': a['min_price'] or 0, 'fails': a['fail_count'] or 0,
            'sale_date': a['bid_date'], 'address': prev['address'] if prev else _sale_addr(a),
            'tag': tag, 'memo': m['memo'],
            'url': (prev and prev['url']) or (None if onbid else a['hank_url']),
        })
        print(f'  달력 새 칸: {rows[-1]["case_no"]} {a["bid_date"]} {tag}', flush=True)
    if rows:
        rest('sale_items?on_conflict=user_id,case_no,address,sale_date', 'POST', rows, token,
             'resolution=ignore-duplicates,return=minimal')
    print(f'calendar: 보는 중 {len(live)}건 중 달력에 새 회차 {len(rows)}칸', flush=True)


def step_detail(page, token, limit, max_age_days=3, ids=None):
    """ids 를 주면 그 물건만 지금 읽는다(나이·입찰일 상관없이).

    2026-12-17 사용자 «왜 안읽었냐»: 관심·입찰예정 3건이 «임차인·등기 상세를 아직 안 읽었습니다»였다.
    상세는 입찰 가까운 순 limit 건만 읽고, 12-06 뒤로 이 단계가 돌지 않아 빌라 1,402건이 비어 있었다.
    → 관심·입찰예정은 늘 맨 앞에, 하루만 지나도 다시 읽는다."""
    if ids is None:
        cats = ','.join(f'"{c}"' for c in HOUSING)
        since = time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - max_age_days * 86400))
        rows = select_all(
            f'auction_market?select=id,category,rights_at&category=in.({cats})&gone_at=is.null&auction_type=eq.경매'
            f'&or=(rights_at.is.null,rights_at.lt.{since})&bid_at=gte.{time.strftime("%Y-%m-%d")}&order=bid_at', token)
        # 한 번도 안 읽은 물건 먼저, 그 안에서 빌라 먼저(경매 찾기 기본 종류), 그다음 3일 지난 것.
        # 정렬은 안정적이라 각 묶음 안은 입찰 가까운 순 그대로.
        # 2026-12-17 사용자 «권리분석 안된거 왜캐많음»: 700건을 가까운 입찰 다시 읽기에 먼저 써서
        # 1~2월 입찰 물건 1,700건이 한 번도 안 읽혔다(앱에 «권리 미확인»).
        rest_ids = [r['id'] for r in sorted(rows, key=lambda r: (r['rights_at'] is not None,
                                                                 r['category'] != '다세대/빌라'))]
        day = time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - 86400))
        mk = marked_ids(token)
        mine = [r['id'] for r in rest(
            f'auction_market?select=id&id=in.({",".join(map(str, mk or [0]))})&gone_at=is.null'
            f'&or=(rights_at.is.null,rights_at.lt.{day})', token=token)]
        todo = mine + [x for x in rest_ids if x not in set(mine)]
        print(f'detail: 보는 중 {len(mine)}건 먼저', flush=True)
    else:
        todo = list(ids)
    # 행크는 빠르게 800건쯤 받으면 한 건에 9초씩 늦춘다(2026-12-06) → 한 번에 limit 건만, 입찰 가까운 순.
    print(f'detail: 상세 읽을 물건 {len(todo)}건 — 이번엔 {min(limit, len(todo))}건', flush=True)
    todo = todo[:limit]
    from concurrent.futures import ThreadPoolExecutor
    pool = ThreadPoolExecutor(8)
    for i in range(0, len(todo), 20):
        chunk = todo[i:i + 20]
        try:
            got = hank_get(page, [f'{HANK}/v3/auction/realestate/{x}?is_privacy=false' for x in chunk], 0.2, 4)
        except TimeoutError:  # rights_at 이 비어 있으니 다음 실행에서 다시 읽힌다
            print(f'  상세 {i}~ 묶음 시간 초과 — 건너뜀', flush=True)
            time.sleep(10)
            continue
        jobs = [(x, parse_detail(d)) for x, d in zip(chunk, got) if isinstance(d, dict) and not d.get('_err')]
        for x, d in zip(chunk, got):
            if not isinstance(d, dict) or d.get('_err'):
                print(f'  상세 {x} 실패: {(d or {}).get("_err") if isinstance(d, dict) else d}', flush=True)
        list(pool.map(lambda j: rest(f'auction_market?id=eq.{j[0]}', 'PATCH', j[1], token, 'return=minimal'), jobs))
        print(f'  상세 {min(i + 20, len(todo))}/{len(todo)}', flush=True)
    pool.shutdown()


def onbid_spec(d):
    """행크 공매 상세 → 공매분석 탭이 쓰는 칸만(공매재산명세서와 같은 표)."""
    b = d.get('base_info') or {}
    items = lambda k: (d.get(k) or {}).get('items') or []
    return {'base': {k: b.get(k) for k in ('mgmtNo', 'cltrNm', 'ctgrNm', 'orgNm', 'dptNm', 'dlgtOrg',
                                           'dstbEndDt', 'etcDtl')},
            'dstb': items('dstb_req_info'), 'rg': items('rg_bldg_info'),
            'leas': items('leas_info'), 'ocpy': items('ocpy_info'), 'fetched': NOW()}


# 공매 명세서는 DB 칸 대신 앱의 비공개 파일 저장소에 둔다 — knowledge 버킷 <user id>/onbid/<auction_market id>.json.
# 칸을 새로 만들려면 사용자가 SQL 을 돌려야 해서, 그 사이 «명세서 못 받음»만 떴다(2026-12-16). 버킷은 이미 있고
# 내 폴더는 앱 토큰으로 쓸 수 있다(0021 정책). 앱 «공매분석» 버튼이 이 파일을 읽는다(rights_analysis_view.dart).
ONBID_BUCKET = 'knowledge'


def _storage(path, token, body=None, method='GET', upsert=False):
    req = urllib.request.Request(f'{SB}/storage/v1/{path}', method=method)
    req.add_header('apikey', ANON)
    req.add_header('Authorization', f"Bearer {_TOKEN.get('v') or token}")
    req.add_header('Content-Type', 'application/json')
    if upsert:
        req.add_header('x-upsert', 'true')
    data = json.dumps(body, ensure_ascii=False).encode() if body is not None else None
    with urllib.request.urlopen(req, data, timeout=60) as r:
        raw = r.read()
        return json.loads(raw) if raw else None


def _uid(token):
    p = token.split('.')[1]
    return json.loads(__import__('base64').urlsafe_b64decode(p + '=' * (-len(p) % 4)))['sub']


def step_onbid(page, token, max_age_days=3, limit=None):
    uid = _uid(token)
    since = time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - max_age_days * 86400))
    done, off = {}, 0
    while True:  # 이미 받은 파일 — 3일 안에 받은 건 건너뛴다
        got = _storage(f'object/list/{ONBID_BUCKET}', token,
                       {'prefix': f'{uid}/onbid/', 'limit': 1000, 'offset': off}, 'POST') or []
        done.update({o['name']: o.get('updated_at') or '' for o in got})
        if len(got) < 1000:
            break
        off += 1000
    cats = ','.join(f'"{c}"' for c in HOUSING + ('주거용 기타',))
    todo = [r['id'] for r in select_all(
        f'auction_market?select=id&category=in.({cats})&gone_at=is.null&auction_type=eq.공매'
        f'&bid_at=gte.{time.strftime("%Y-%m-%d")}&order=bid_at', token)
            if done.get(f"{r['id']}.json", '') < since]
    print(f'onbid: 공매 상세 읽을 물건 {len(todo)}건 (받아 둔 것 {len(done)}건)', flush=True)
    todo = todo[:limit]
    ok = 0
    for i in range(0, len(todo), 20):
        chunk = todo[i:i + 20]
        try:
            got = hank_get(page, [f'{HANK}/v3/auction/onbid/{x - ONBID_ID}?is_privacy=false' for x in chunk], 0.2, 4)
        except TimeoutError:  # 파일이 없으니 다음 실행에서 다시 읽힌다
            print(f'  공매 상세 {i}~ 묶음 시간 초과 — 건너뜀', flush=True)
            continue
        for x, d in zip(chunk, got):
            if isinstance(d, dict) and not d.get('_err'):
                _storage(f'object/{ONBID_BUCKET}/{uid}/onbid/{x}.json', token, onbid_spec(d), 'POST', upsert=True)
                ok += 1
        print(f'  공매 상세 {min(i + 20, len(todo))}/{len(todo)}', flush=True)
    print(f'onbid: 끝 — 받음 {ok}/{len(todo)}', flush=True)


def step_rooms(token, scope):
    """detail 이 방 수를 못 찾은 빌라만 감정평가서 PDF 를 읽는다(행크 호출 없음)."""
    q = ('auction_market_v?select=id&category=eq.다세대/빌라&is_live=is.true&rooms=is.null'
         f'&bid_date=gte.{time.strftime("%Y-%m-%d")}' + ('&in_zone=is.true' if scope == 'zone' else ''))
    ids = {r['id'] for r in select_all(q, token)}
    rows = [r for r in select_all('auction_market?select=id,appraisal_pdf&rooms_checked_at=is.null&rooms=is.null'
                                  '&category=eq.다세대/빌라&gone_at=is.null', token) if r['id'] in ids]
    print(f'rooms: 감정평가서 읽을 빌라 {len(rows)}건', flush=True)
    from concurrent.futures import ThreadPoolExecutor

    def one(r):
        rm = bt = None
        note = '감정평가서 없음(detail 먼저)' if not r['appraisal_pdf'] else None
        if r['appraisal_pdf']:
            try:
                rm, bt, note = rooms_from_pdf(r['appraisal_pdf'])
            except Exception as e:  # noqa: BLE001
                note = f'PDF 실패: {str(e)[:60]}'
        rest(f"auction_market?id=eq.{r['id']}", 'PATCH',
             {'rooms': rm, 'baths': bt, 'rooms_note': note[:300], 'rooms_checked_at': NOW()},
             token, 'return=minimal')

    with ThreadPoolExecutor(4) as pool:  # PDF 는 법원 서버에서 받는다 — 4개씩
        for n, _ in enumerate(pool.map(one, rows), 1):
            if n % 20 == 0 or n == len(rows):
                print(f'  감정평가서 {n}/{len(rows)}', flush=True)


# ── 한 시간마다 조금씩 (--hourly) ─────────────────────────────
# 2026-12-17 사용자 «매번 할 수는 없으니까 … 시간마다 몇개씩 가져와서 업데이트 치는게 낫지 않아? 너무 많잖아».
# 하루 한 번 전부 돌리면 행크 시세 API(한 건 6초)에 3천 건이 몰려 1시간 반이 걸리고, 그 사이 로그인이 풀리면
# 그날 뒤 단계가 통째로 빠졌다(12-17 아침 공주가 160/3202 에서 401). 한 시간에 조금씩 읽으면 행크도 덜 늦추고
# 멈춰도 한 시간치만 빠진다. 다 읽고 나면 매시간 새 물건과 기한이 지난 것만 남아 몇 분이면 끝난다.
# 한 번에 읽을 수 — 합쳐 10분 안쪽. 상세는 700건에 3.4분으로 빠르고, 시세(price)는 한 건 6초라 적게.
HOURLY = {'detail': 200, 'price': 150, 'onbid': 40, 'realty': 40}
EVERY = {'list': 3, 'zones': 20, 'hank': 20, 'rooms': 20}  # 이 시간(h)이 지나야 다시 — 나머지는 매번
STATE = os.path.expanduser('~/Library/Application Support/hy-capital/auction_sync.json')


def load_state():
    try:
        with open(STATE) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return {}


def save_state(st):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, 'w') as fh:
        json.dump(st, fh, ensure_ascii=False)


HOST_FILE = 'sync/auction_host.json'  # 앱 파일 저장소 knowledge/<user id>/… — 매시 동기화를 맡은 맥


def sync_host():
    # launchd PATH 에는 /usr/sbin 이 없다 → 절대 경로로. 맡은 맥 파일이 생긴 뒤(12-17 14:54) 매시 작업이
    # 이 줄에서 «No such file: 'scutil'» 로 매번 멈췄다(2026-12-17 22:47 집 맥북으로 옮기며 찾음).
    try:
        p = subprocess.run(['/usr/sbin/scutil', '--get', 'ComputerName'], capture_output=True, text=True)
        return p.stdout.strip() or os.uname().nodename
    except OSError:
        return os.uname().nodename


def host_owner(token):
    """매시 동기화를 맡은 맥 이름. 행크는 한 계정 한 세션이라 두 맥이 같이 돌면 서로 로그아웃시킨다 —
    --install 한 맥이 맡고, 나머지 맥의 --hourly 는 건너뛴다(다른 곳에서는 원래 맥 작업을 끌 수 없어서, 2026-12-17)."""
    try:
        return (_storage(f'object/{ONBID_BUCKET}/{_uid(token)}/{HOST_FILE}', token) or {}).get('host')
    except urllib.error.HTTPError:
        return None


def claim_host(token):
    _storage(f'object/{ONBID_BUCKET}/{_uid(token)}/{HOST_FILE}', token,
             {'host': sync_host(), 'at': NOW()}, 'POST', upsert=True)


def hourly_steps(st):
    now = time.time()
    return [s for s in ('list', 'calendar', 'detail', 'price', 'realty', 'onbid', 'zones', 'hank', 'rooms')
            if now - st.get(s, 0) >= EVERY.get(s, 0) * 3600]


LABEL = 'com.ssh.hycapital.auction'
PLIST = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>{label}</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/python3</string>
    <string>{script}</string>
    <string>--notify</string>
    <string>--hourly</string>
  </array>
  <key>StartCalendarInterval</key><dict><key>Minute</key><integer>20</integer></dict>
  <key>StandardOutPath</key><string>{log}</string>
  <key>StandardErrorPath</key><string>{log}</string>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/Applications/Orca.app/Contents/Resources/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>PYTHONIOENCODING</key><string>utf-8</string>
  </dict>
</dict></plist>
"""


def install():
    """이 맥 launchd 에 매시 20분 --hourly 동기화를 건다. 앱 «경매 › 기준 물건» 탭이 이걸 읽는다(2026-12-16 사용자 «매번 업데이트하자»).
    행크는 같은 계정이 다른 기기에서 접속하면 탭이 로그아웃된다 — 한 대에만 건다."""
    path = os.path.expanduser(f'~/Library/LaunchAgents/{LABEL}.plist')
    with open(path, 'w') as fh:
        fh.write(PLIST.format(label=LABEL, script=os.path.abspath(__file__),
                              log=os.path.expanduser('~/Library/Logs/hy_capital_auction.log')))
    dom = f'gui/{os.getuid()}'
    subprocess.run(['launchctl', 'bootout', f'{dom}/{LABEL}'], capture_output=True)
    subprocess.run(['launchctl', 'bootstrap', dom, path], check=True)
    token = app_token()
    before = host_owner(token)
    claim_host(token)
    print(f'깔았다: {path} — 매시 20분. 멈추기: launchctl bootout {dom}/{LABEL}')
    print(f'매시 동기화를 이 맥({sync_host()})이 맡는다' + (f' — 전에는 {before}' if before and before != sync_host() else ''))


def notify(text):
    """슬랙(env.local.json 의 SLACK_WEBHOOK)에 한 줄. 매일 돌다 멈추면 사용자가 알아야 행크에 다시 로그인한다."""
    path = os.path.join(os.path.dirname(HERE), 'env.local.json')
    hook = os.environ.get('SLACK_WEBHOOK') or (json.load(open(path)).get('SLACK_WEBHOOK') if os.path.exists(path) else None)
    if not hook:
        return
    req = urllib.request.Request(hook, json.dumps({'text': text}).encode(), {'Content-Type': 'application/json'})
    urllib.request.urlopen(req, timeout=20).read()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--page')
    ap.add_argument('--steps', default='list,calendar,price,realty,detail,onbid,zones,hank,rooms')
    ap.add_argument('--rooms-scope', default='zone', choices=['zone', 'all'],
                    help='zone: 정비구역 안 빌라만(기본) · all: 빌라 전부')
    ap.add_argument('--detail-limit', type=int, default=700, help='한 번에 읽을 상세 수(행크가 많이 받으면 늦춘다)')
    ap.add_argument('--ids', help='이 물건 id(쉼표)만 상세를 지금 읽는다. «marked» = 보는 중(WATCH) 전부')
    ap.add_argument('--notify', action='store_true', help='멈추면 슬랙으로 알린다(launchd)')
    ap.add_argument('--hourly', action='store_true',
                    help='한 시간치만: 단계마다 HOURLY 건씩, list 는 3시간·zones/hank/rooms 는 20시간마다(--steps 무시)')
    ap.add_argument('--install', action='store_true', help='이 맥 launchd 에 매시 20분 --hourly 실행을 건다')
    a = ap.parse_args()
    if a.install:
        return install()
    try:
        run(a)
    except BaseException as e:  # noqa: BLE001  sys.exit(«다시 로그인») 도 여기서 잡아 알린다
        if a.notify and not (isinstance(e, SystemExit) and not e.code):
            # 매시간 도니 로그인이 풀린 동안 같은 알림이 매시간 간다 — 멈춘 첫 번만 알리고, 다시 돌면 한 번 더.
            st = load_state()
            # 카카오가 본인 확인을 요구하면 주인만 풀 수 있으니, 다른 까닭으로 이미 멈춰 있었어도 한 번 알린다.
            if not st.get('failing') or (isinstance(e, KakaoNeedsOwner) and not st.get('kakao_told')):
                notify(f'⚠️ 경매 DB 동기화가 멈췄어요 — {e}'[:500])
            st['failing'] = str(e)[:200]
            if isinstance(e, KakaoNeedsOwner):
                st['kakao_told'] = True
            save_state(st)
        raise
    else:
        st = load_state()
        if st.pop('failing', None):
            st.pop('kakao_told', None)
            save_state(st)
            if a.notify:
                notify('✅ 경매 DB 동기화가 다시 돌아요')
    finally:
        for page in _OPENED:
            subprocess.run([ORCA, 'tab', 'close', '--page', page], capture_output=True)


HANK_LOGIN = ('list', 'detail', 'price', 'onbid')  # 행크 로그인이 있어야 하는 단계. «hank»(지도 구역)는 로그인 없이 된다


def run(a):
    st = load_state()
    steps = hourly_steps(st) if a.hourly else a.steps.split(',')
    lim = HOURLY if a.hourly else {'detail': a.detail_limit}
    token = app_token()
    if a.hourly:
        owner = host_owner(token)
        if owner and owner != sync_host():
            print(f'── {time.strftime("%m-%d %H:%M")} {owner} 맥이 맡고 있어 건너뜀', flush=True)
            return
    page = a.page or (find_page() if set(HANK_LOGIN) & set(steps) else None)
    t0 = time.time()
    print(f'── {time.strftime("%m-%d %H:%M")} {",".join(steps)}', flush=True)

    def done(step):  # 끝낸 시각 — --hourly 가 다음에 이 단계를 건너뛸지 본다
        st[step] = time.time()
        save_state(st)

    # 로그인이 풀리면 첫 단계 list 에서 통째로 끝나 로그인이 필요 없는 단계까지 멈췄다(12-23 14:20~12-25, 12-26 01:20~12-28).
    # 2026-12-29부터 로그아웃이면 카카오 버튼으로 다시 로그인해 그 단계부터 잇는다. 한 번 실행에 두 번까지만 —
    # 행크는 한 계정 한 세션이라, 주인이 다른 기기에서 쓰는 중이면 서로 끝없이 로그아웃시킨다.
    down, skipped, logins = None, [], 0

    def with_login(step, fn):  # 로그아웃·탭 오류면 이 단계와 뒤의 로그인 단계만 건너뛴다. 돌았으면 True
        nonlocal down, logins
        while not down:
            try:
                fn()
                if st.pop('kakao_wait', None):
                    save_state(st)
                return True
            except HankLogout as e:
                # 카카오가 본인 확인을 요구한 뒤에는 매시간 또 누르지 않는다. 주인이 로그인하면 저절로 풀린다.
                if logins >= 2 or (a.hourly and st.get('kakao_wait')):
                    down = e
                    break
                logins += 1
                try:
                    kakao_login(page)
                except KakaoNeedsOwner as k:
                    st['kakao_wait'] = True
                    save_state(st)
                    down = k
                except (HankDown, RuntimeError, TimeoutError) as k:
                    down = k
            except HankDown as e:
                down = e
        skipped.append(step)
        print(f'{step}: 건너뜀 — {down}', flush=True)
        return False

    if 'list' in steps and with_login('list', lambda: step_list(page, token)):
        done('list')
    if 'calendar' in steps:  # 달력 태그 → 찾기 표시, 보는 중(WATCH) 물건의 새 회차 → 경공매 달력
        step_marks_from_calendar(token)
        step_calendar(token)
    if 'detail' in steps:  # price 보다 먼저 — 행크가 늦추기 전에 임차인·등기를 읽는다(2026-12-17)
        ids = None
        if a.ids:
            ids = marked_ids(token) if a.ids == 'marked' else [int(x) for x in a.ids.split(',')]
        with_login('detail', lambda: step_detail(page, token, lim['detail'], ids=ids))
    if 'price' in steps:
        with_login('price', lambda: step_price(page, token, limit=lim.get('price')))
    if 'realty' in steps:  # 아직 안 본 주거용 → 공주가격알리미 호 코드·공주가 (scripts/realty_price.py)
        from realty_price import step_realty
        step_realty(token, limit=lim.get('realty'), all_=True)
    if 'onbid' in steps:
        with_login('onbid', lambda: step_onbid(page, token, limit=lim.get('onbid')))
    if 'zones' in steps:
        step_zones(token)
        done('zones')
    if 'hank' in steps:  # 행크 지도 구역 — zones 의 필지 좌표가 있어야 한다
        step_hank_zones(token)
        done('hank')
    if 'rooms' in steps:
        step_rooms(token, a.rooms_scope)
        done('rooms')
    print(f'끝 ({(time.time() - t0) / 60:.1f}분)', flush=True)
    if down:  # 나머지를 다 돌린 뒤 실패로 끝낸다 — main() 이 슬랙에 처음 한 번 알리고, 로그인되면 «다시 돌아요»
        raise type(down if isinstance(down, HankDown) else HankDown())(f'{down} (건너뛴 단계: {", ".join(skipped)}, 나머지는 돌았다)')


if __name__ == '__main__':
    main()
