#!/usr/bin/env python3
"""서울 경매(행크옥션)를 통째로 auction_market 에 넣고, 필지별 정비구역을 parcel_zones 에 붙인다.

왜: 물건 고를 때마다 목록을 다시 받고 지도에 번지를 하나씩 대조하느라 수십 분 걸렸다.
    한 번 넣어 두고 auction_market_v 에 select 한다 (supabase/migrations/0082_auction_market.sql).

단계 (기본은 전부, 이미 한 것은 건너뛴다)
  list   행크 목록 → auction_market (감정가·최저가·면적·연식·특이사항 …)
  price  행크 시세 API → 공시가·같은 건물 공시가 범위·세대수·반경 1km 정비사업 (주거용만, 7일 지나면 다시)
  zones  서울도시공간포털 지도 → parcel_zones (처음 보는 필지만) + 포털 목록으로 추진단계
  rooms  감정평가서 PDF 글자에서 «방N·욕실N» (빌라·정비구역 안만, 한 번만). 스캔본은 못 읽는다.

【행크옥션】 공식 API 가 없다. 로그인된 Orca 브라우저 탭 «안에서» fetch 한다
  (쿠키 access → 헤더 Authorization: 'JWT '+access, X-HANK-DEVICE-KEY, X-HANK-PLATFORM: web).
  같은 계정이 다른 기기에서 접속하면 탭이 로그아웃된다 — 그때는 탭에서 다시 로그인.

    python3 scripts/sync_auction_market.py                    # 전부
    python3 scripts/sync_auction_market.py --steps price,zones
    python3 scripts/sync_auction_market.py --page <browserPageId>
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

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from import_moa_pdf import ANON, SB, login  # noqa: E402

ORCA = '/Applications/Orca.app/Contents/Resources/bin/orca'
HANK = 'https://api.hauction.co.kr/api'
UPIS = ('https://urban.seoul.go.kr/proxy/proxy.jsp?'
        'http://98.33.2.225:6080/arcgis/rest/services/UPIS/20200526_WFS/MapServer')
PORTAL = 'https://urban.seoul.go.kr/bsns/getPageListbsnsIntegrated2.json'
HOUSING = ('다세대/빌라', '아파트', '오피스텔', '다가구', '주택', '근린주택', '도시형생활주택')
KIND = {'BZ101': '신속통합기획', 'BZ102': '재개발(도시정비형)', 'BZ103': '재개발(주택정비형)',
        'BZ104': '재건축(단독)', 'BZ105': '재건축(공동)', 'BZ107': '주거환경개선(관리형)',
        'BZ201': '모아타운', 'BZ202': '가로주택', 'BZ203': '자율주택', 'BZ301': '역세권 장기전세',
        'BZ302': '역세권 활성화', 'BZ401': '재정비촉진지구', 'BZ402': '재정비촉진구역',
        'BZ502': '도심 공공주택 복합', 'BZ604': '도시재생활성화지역'}
NOW = lambda: time.strftime('%Y-%m-%dT%H:%M:%S+09:00')


# ── Supabase ───────────────────────────────────────────────
_TOKEN = {}  # Supabase 앱 토큰은 1시간이면 만료된다 — 401 이면 다시 로그인해 여기 바꿔 둔다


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
            _TOKEN['v'] = login()[0]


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
def orca_eval(page, js):
    # 한 번의 eval 이 길면 Orca 가 «Timed out waiting for the Orca runtime» 을 낸다 — 묶음을 작게, 실패는 다시.
    for t in range(4):
        p = subprocess.run([ORCA, 'eval', '--page', page, '--expression', js, '--json'],
                           capture_output=True, text=True, timeout=600)
        d = json.loads(p.stdout)
        if d.get('ok'):
            break
        msg = d.get('error', {}).get('message') or ''
        if 'Timed out' not in msg:
            sys.exit(f"Orca 탭 오류: {msg}")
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
        sys.exit(f"행크옥션: {d['err']} — 탭에서 다시 로그인해야 한다.")
    if any(x.get('_err') == 'HTTP 401' for x in d['o'] if isinstance(x, dict)):
        sys.exit('행크옥션: 401 — 탭에서 다시 로그인해야 한다.')
    return d['o']


def find_page():
    p = subprocess.run([ORCA, 'tab', 'list', '--json'], capture_output=True, text=True)
    for t in json.loads(p.stdout).get('result', {}).get('tabs', []):
        if 'hauction.co.kr' in (t.get('url') or ''):
            return t.get('browserPageId')
    sys.exit('행크옥션 탭이 없다. orca tab create --url https://www.hauction.co.kr/ 로 열고 로그인한다.')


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
        'special': (x.get('special_condition') or '').strip() or None, 'procedure': x.get('procedure'),
        'develop_plan': dp if isinstance(dp, str) or dp is None else json.dumps(dp, ensure_ascii=False),
        'redev_special': x.get('in_redevelopment_special'),
        'redev_planned': x.get('in_redevelopment_planned_special'),
        'visible_dev_area': x.get('in_visible_development_area'),
        'use_location': x.get('use_location'),
        'raw': {k: v for k, v in x.items() if not k.startswith('car_')}, 'fetched_at': NOW(),
    }


def step_list(page, token):
    base = {'page_size': 100, 'addr1': '서울특별시', 'status': '진행'}
    first = hank_get(page, [f'{HANK}/v1/auction/realestate?' + urllib.parse.urlencode({**base, 'page': 1})])[0]
    total = first['count']
    pages = (total + 99) // 100
    items = list(first['results'])
    for s in range(2, pages + 1, 5):
        urls = [f'{HANK}/v1/auction/realestate?' + urllib.parse.urlencode({**base, 'page': p})
                for p in range(s, min(s + 5, pages + 1))]
        for j in hank_get(page, urls, 0.6):
            items += j.get('results', [])
        print(f'  목록 {len(items)}/{total}', flush=True)
    rows = list({r['id']: r for r in map(to_row, items)}.values())
    upsert('auction_market', rows, token, 'id')
    print(f'list: auction_market 에 {len(rows)}건', flush=True)


def step_price(page, token, max_age_days=7):
    cats = ','.join(f'"{c}"' for c in HOUSING)
    since = time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(time.time() - max_age_days * 86400))
    todo = select_all(f'auction_market?select=id,address_key&category=in.({cats})'
                      f'&or=(detail_at.is.null,detail_at.lt.{since})&bid_at=gte.{time.strftime("%Y-%m-%d")}', token)
    print(f'price: 공시가 읽을 물건 {len(todo)}건', flush=True)
    for i in range(0, len(todo), 20):
        chunk = todo[i:i + 20]
        urls = [f'{HANK}/v1/auction/marketprice/house?' + urllib.parse.urlencode(
            {'address': r['address_key'] or '', 'auction_id': r['id'], 'auction_type': 'real'}) for r in chunk]
        out = []
        try:
            got = hank_get(page, urls, 0.3, 4)
        except TimeoutError:  # 이 묶음은 detail_at 이 비어 있으니 다음 실행에서 다시 읽힌다
            print(f'  공시가 {i}~ 묶음 시간 초과 — 건너뜀', flush=True)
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
                        'detail_at': NOW()})
        for o in out:  # 기존 줄 일부만 고친다 — upsert 는 not null 칸이 없어 실패하므로 patch
            rest(f"auction_market?id=eq.{o.pop('id')}", 'PATCH', o, token, 'return=minimal')
        print(f'  공시가 {min(i + 20, len(todo))}/{len(todo)}', flush=True)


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
            req = urllib.request.Request(PORTAL, method='POST', headers={
                'Content-Type': 'application/json', 'User-Agent': 'Mozilla/5.0'},
                data=json.dumps({'bsnsCdList': [code], 'pageSize': 2000}).encode())
            for c in json.loads(urllib.request.urlopen(req, timeout=60).read())['content']:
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


def step_zones(token):
    have = {r['pnu'] for r in select_all('parcel_zones?select=pnu&error=is.null', token)}
    want = {r['pnu'] for r in select_all('auction_market?select=pnu&pnu=not.is.null', token)}
    todo = sorted(want - have)
    print(f'zones: 지도 조회할 필지 {len(todo)}곳 (이미 본 곳 {len(have)})', flush=True)
    if not todo:
        return
    stages = portal_stages()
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
    bad = rest('parcel_zones?select=pnu&error=not.is.null', token=token)
    if bad:
        print(f'  지도 조회 실패 {len(bad)}곳 — 다시 돌리면 그것만 본다')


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


def step_rooms(page, token, scope):
    q = ('auction_market_v?select=id&category=eq.다세대/빌라'
         f'&bid_date=gte.{time.strftime("%Y-%m-%d")}' + ('&in_zone=is.true' if scope == 'zone' else ''))
    ids = {r['id'] for r in select_all(q, token)}
    done = {r['id'] for r in select_all('auction_market?select=id&rooms_checked_at=not.is.null', token)}
    todo = sorted(ids - done)
    print(f'rooms: 감정평가서 읽을 빌라 {len(todo)}건', flush=True)
    for i in range(0, len(todo), 12):
        chunk = todo[i:i + 12]
        dets = hank_get(page, [f'{HANK}/v3/auction/realestate/{x}?is_privacy=false' for x in chunk], 0.5, 3)
        for x, d in zip(chunk, dets):
            urls = [f['file'] for f in (d.get('file_info') or []) if f.get('category') == '감정평가서' and f.get('file')]
            rm = bt = None
            note = '감정평가서 없음'
            if urls:
                try:
                    rm, bt, note = rooms_from_pdf(urls[0])
                except Exception as e:  # noqa: BLE001
                    note = f'PDF 실패: {str(e)[:60]}'
            rest(f'auction_market?id=eq.{x}', 'PATCH',
                 {'rooms': rm, 'baths': bt, 'rooms_note': note[:300], 'rooms_checked_at': NOW()},
                 token, 'return=minimal')
        print(f'  감정평가서 {min(i + 12, len(todo))}/{len(todo)}', flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--page')
    ap.add_argument('--steps', default='list,price,zones,rooms')
    ap.add_argument('--rooms-scope', default='zone', choices=['zone', 'all'],
                    help='zone: 정비구역 안 빌라만(기본) · all: 빌라 전부')
    a = ap.parse_args()
    steps = a.steps.split(',')
    token, _uid = login()
    page = a.page or (find_page() if {'list', 'price', 'rooms'} & set(steps) else None)
    t0 = time.time()
    if 'list' in steps:
        step_list(page, token)
    if 'price' in steps:
        step_price(page, token)
    if 'zones' in steps:
        step_zones(token)
    if 'rooms' in steps:
        step_rooms(page, token, a.rooms_scope)
    print(f'끝 ({(time.time() - t0) / 60:.1f}분)')


if __name__ == '__main__':
    main()
