#!/usr/bin/env python3
"""부동산공주가격알리미(realtyprice.kr)에서 경매 물건 «해당 호»의 공동주택 공주가격을 받는다.

왜: 행크 시세 API 는 빌라 4분의 1(2026-12 기준 600건쯤)에 해당 호 공주가가 없다. 그 자리를 같은 건물
    최저 공주가로 채웠더니 큰 평형이 «공주가 1억 이하»로 잘못 걸렸다(2026-12-07 백련산파크타운 나동 203호:
    같은 건물 9,770만~1.51억, 해당 호 1.51억). 정부 원본에서 호 단위로 받는다.

받는 법 (로그인·보안문자 없음, 2026-12-07 확인):
  1 /notice/search/searchApt.search          지번(reg=시군구 5자리, eub=법정동 5자리, bun1, bun2) → 단지 목록(code, notice_date)
  2 같은 주소 + gbnApt=DONG, apt_code        → 동 목록(code, name «가»·«101»·«A»)
  3 같은 주소 + gbnApt=HO, dong_code         → 호 목록(code, name «203»)
  4 /notice/search/townPriceListPastYearMap.search + apt/dong/ho → 연도별 공주가(notice_amt), 전용면적
  화면에서 보는 링크: popTownBasePrint.search 에 notice_date·apt_code·dong_code·ho_code 를 «POST» 하면 그 호의
  산정기초자료(공주가 포함)가 열린다. GET 은 «잘못된 페이지». 앱은 web/gongsi.html 이 폼을 대신 보낸다.
  한 번에 많이 물으면 보안문자(ERROR_STOP)를 요구할 수 있다 — 그러면 멈추고 다음에 이어서 한다.
  단독·다가구는 호가 없다: /notice/search/hpiSearchListApi.search (gbn=1, reg, eub, san=1|2, bun1·bun2 네 자리)
  → 필지의 개별단독주택가격(hprice_w). 2026-12-16 사용자: «공주가격알리미에서 다 체크해 주소 다 나오잖아».

    python3 scripts/realty_price.py --limit 30           # 공주가 없는 물건부터
    python3 scripts/realty_price.py --all                # 주거용 전부(해당 호 공주가가 있어도 원본으로 덮어 확인)
"""
import argparse
import json
import re
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, __import__('os').path.dirname(__file__))
from sync_auction_market import NOW, app_token, rest, select_all  # noqa: E402

RP = 'https://www.realtyprice.kr/notice/search/'
GAP = 0.25


class Captcha(Exception):
    pass


def rp(path, **q):
    u = RP + path + '?' + urllib.parse.urlencode(q)
    req = urllib.request.Request(u, headers={'User-Agent': 'Mozilla/5.0'})
    for k in range(3):
        try:
            j = json.loads(urllib.request.urlopen(req, timeout=30).read().decode('utf-8', 'replace'))
            break
        except Exception:
            if k == 2:
                raise
            time.sleep(2)
    time.sleep(GAP)
    m = j.get('model') or {}
    if m.get('error_gbn') == 'ERROR_STOP' or (m.get('message') and 'captcha' in str(m).lower()):
        raise Captcha(m.get('message'))
    if m.get('message'):
        raise RuntimeError(m['message'])
    return m.get('list') or []


# 주소에서 번지 뒤 «… 나동 2층203호» 부분을 읽는다.
_HANGUL_ABC = {'에이': 'A', '비': 'B', '씨': 'C', '시': 'C', '디': 'D', '이': 'E', '에프': 'F'}


def _norm(s):
    s = (s or '').strip().replace(' ', '')
    s = re.sub(r'^제', '', s)
    s = re.sub(r'동$', '', s)
    s = _HANGUL_ABC.get(s, s)
    return s.upper().lstrip('0') or '0'


def parse_unit(address, building=None):
    """(산여부, bun1, bun2, 동이름 or None, 호이름, 지하?)"""
    a = re.split(r'\s\(서울', address or '')[0]
    a = re.sub(r'외\s*\d+\s*(필지|개호)', '', a)
    m = re.search(r'[가-힣0-9]+[동가로]\s+(산)?\s*(\d+)(?:-(\d+))?', a)
    if not m:
        return None
    san, b1, b2 = bool(m.group(1)), m.group(2), m.group(3) or '0'
    rest_ = a[m.end():]
    under = bool(re.search(r'지하|지\d+층|지층', rest_))
    dh = re.search(r'(\d+)-(\d+)\s*호', rest_)  # «102-1503호» = 102동 1503호
    if dh:
        return san, b1, b2, dh.group(1), dh.group(2), under
    dh = re.search(r'(?:층|\s)([A-Za-z]|에이|비|씨|시|디)-(\d+)\s*호', rest_)  # «17층비-1702호» = B동 1702호
    if dh:
        return san, b1, b2, dh.group(1), dh.group(2), under
    ho = re.findall(r'제?\s*((?:비|B|b|지)?\d+|[가-하])\s*호', rest_)
    if not ho:
        return None
    dong = None
    dm = re.search(r'(?:^|[\s,(])제?([0-9A-Za-z가-힣]{1,8}?)동\s*(?:\(\d+\))?\s*,?\s*(?:제?\s*(?:지하|지)?\s*\d*\s*층|제?\s*[A-Za-z]?\d+\s*호)', rest_)
    if dm:
        dong = dm.group(1)
        for k in sorted(_HANGUL_ABC, key=len, reverse=True):  # «미다움에이동» → A
            if dong.endswith(k) and len(dong) > len(k) and k in ('에이', '비', '씨', '디'):
                dong = _HANGUL_ABC[k]
                break
    if dong is None:
        pm = re.search(r'[가-힣A-Za-z]\(?(\d)동\)', rest_) or re.search(r'동\((\d{3})\)', rest_)
        if pm:  # «세담파크뷰(1동)», «무화과동(102)»
            dong = pm.group(1)
    if dong is None:  # «도화엘리시아101 제2층» — 건물 이름 끝 세 자리 = 동
        bm = re.search(r'[가-힣](1\d\d)\s+제?\d+층', rest_)
        if bm:
            dong = bm.group(1)
    return san, b1, b2, dong, ho[-1], under


def _ho_key(name):
    """알리미 호 이름 → (앞붙이, 호 번호, 지하?). «102-1503»·«B-1702»·«4층402호»·«3동805»·«B01»·«지101»."""
    s = str(name).replace(' ', '')
    m = re.match(r'^(.*?)([B지비]?)(\d+)호?$', s, re.I)
    if not m:
        return s, s, False
    pre = re.sub(r'(\d+층|-)$', '', m.group(1).rstrip('-'))
    pre = re.sub(r'\d+층$', '', pre)
    return pre, m.group(3).lstrip('0') or '0', bool(m.group(2)) or '지하' in s or '지층' in s


def _floor_of(address):
    """주소의 지상 층 «제2층 제2호»·«4층2호» → '2'·'4'."""
    m = re.findall(r'(?<![지\d])(\d+)\s*층', re.split(r'\s\(서울', address or '')[0])
    return m[-1].lstrip('0') if m else None


def _by_floor(hit, floor):
    """호 번호에 층이 없는 빌라는 알리미 호 이름이 «1층2»·«2층-2»다 — 주소 층과 같은 것만 남긴다."""
    if not floor or len(hit) < 2:
        return hit
    same = []
    for x in hit:
        m = re.match(r'^(\d+)층', str(x[2]['name']).replace(' ', ''))
        if m and m.group(1).lstrip('0') == floor:
            same.append(x)
    return same or hit


def _want_key(ho, under):
    m = re.match(r'^([B지비]?)(\d+)$', ho, re.I)
    if not m:
        return ho, under
    return m.group(2).lstrip('0') or '0', under or bool(m.group(1))


def _dong_ok(want, dong_name, pre):
    if want is None:
        return True
    w = _norm(want)
    for s in (dong_name, pre):
        s = str(s or '')
        if not s:
            continue
        n = _norm(s)
        if n == w or re.sub(r'\D', '', n) == w and w.isdigit():
            return True
        if n.endswith(w) and not n[-len(w) - 1:-len(w)].isdigit() if len(n) > len(w) else False:
            return True  # «별장양지쉐르빌C» ← C
    return False


def _area_ok(area, bldg):
    if not area or not bldg:
        return None
    return abs(area - bldg) <= 1 or abs(area / 2 - bldg) <= 1  # 지분(1/2) 매각도 같은 호


def _base(pnu, b1, b2):
    # 빈 칸도 다 보내야 한다(빠지면 500). year 는 올해.
    return dict(gbn='1', year=time.strftime('%Y'), notice_date='', notice_date_year='', gbnApt='',
                road_reg='', road='', initialword='', build_bun1='', build_bun2='',
                reg=pnu[:5], eub=pnu[5:10], apt_name='', bun1=b1, bun2=b2, apt_code='', dong_code='',
                ho_code='', past_yn='1', init_gbn='N', searchGbnRoad='', searchGbnBunji='1',
                searchGbnBunjiYear='')


_EUB = {}


def _eub_apts(pnu):
    k = pnu[:10]
    if k not in _EUB:
        _EUB[k] = rp('searchApt.search', **_base(pnu, '', ''))
    return _EUB[k]


def _core(name):
    n = re.sub(r'^\([^)]*\)\s*', '', name or '')
    n = re.sub(r'\(.*?\)', '', n)
    n = re.sub(r'\s', '', n)
    n = re.sub(r'(아파트|빌라|주건축물)$', '', n)
    n = re.sub(r'([A-Za-z]|에이|비|씨|디|\d+)동?$', '', n)  # 뒤 A·B·1동 떼기
    return n


def _units(apt, base, dong=None):
    """단지 하나의 (동, 호). 동을 알면 이름이 맞는 동만(없으면 전부 — «주거» 동에 «102-1503»처럼 오른 단지)."""
    q = dict(base, apt_code=apt['code'], notice_date=str(apt['notice_date']))
    out = []
    ds = rp('searchApt.search', **dict(q, gbnApt='DONG'))
    if dong is not None:
        ds = [d for d in ds if _dong_ok(dong, d['name'], '')] or ds
    for d in ds:
        for h in rp('searchApt.search', **dict(q, gbnApt='HO', dong_code=d['code'])):
            out.append((apt, d, h))
    return out


def _price(apt, d, h, base):
    q = dict(base, apt_code=apt['code'], notice_date=str(apt['notice_date']))
    prices = rp('townPriceListPastYearMap.search', **dict(q, dong_code=d['code'], ho_code=h['code'], print_yn='0'))
    if not prices:
        return None
    top = max(prices, key=lambda x: str(x.get('notice_date')))
    return dict(rp_apt_code=int(apt['code']), rp_dong_code=int(d['code']), rp_ho_code=int(h['code']),
                rp_notice_date=str(top['notice_date']),
                rp_price=int(re.sub(r'\D', '', top.get('notice_amt') or '') or 0) or None,
                rp_area=float(top['priv_area']) if top.get('priv_area') else None,
                rp_name=f"{apt['name']} {d['name']} {h['name']}")


def _match(units, dong, ho, under, strict_under=True):
    wnum, wunder = _want_key(ho, under)
    hit = []
    for apt, d, h in units:
        pre, num, hu = _ho_key(h['name'])
        if num != wnum or strict_under and hu != wunder:
            continue
        # 동이 «동명없음»이면 동이 단지 이름 끝에 붙어 있다(«런던빌A동» ← 에이동)
        if not _dong_ok(dong, d['name'], pre) and not (d['name'] == '동명없음' and _dong_ok(dong, apt['name'], '')):
            continue
        hit.append((apt, d, h))
    return hit


def _xy(lat, lng):
    """WGS84 → 알리미 x/y(중부원점 베셀 TM) 근사. 서울에서 수십 m 안쪽."""
    import math
    return (200000 + (lng - 127) * math.cos(math.radians(lat)) * 111320 - 64,
            500000 + (lat - 38) * 110950 - 314)


def lookup(pnu, address, building=None, bldg_sqm=None, latlng=None):
    """해당 호 공주가. (dict, None) 또는 (None, 이유).

    1 주소 번지(없으면 필지 번지)의 단지에서 동·호 이름을 맞춘다. 동을 모르고 여러 동에 같은 호가 있으면
      전용면적이 맞는 하나만.
    2 거기 없으면 같은 법정동에서 이름이 같고 150m 안인 단지(A·B동이 옆 번지로 따로 오른 경우)에서 찾되,
      전용면적이 맞을 때만 받는다(옆 건물 같은 호수를 잘못 집지 않게).
    3 그래도 없으면 «알리미에 이 호 없음» — 공동주택가격이 공시되지 않는 호(상가·오피스텔·근생 등)다.
    """
    u = parse_unit(address, building)
    if not u or not pnu or len(pnu) < 10:
        return None, '주소에서 동·호를 못 읽음'
    san, b1, b2, dong, ho, under = u
    floor = _floor_of(address)
    if san:
        return None, '산 번지'
    base = _base(pnu, b1, b2)
    apts = rp('searchApt.search', **base)
    if not apts and pnu[10] == '1' and (int(pnu[11:15]), int(pnu[15:19])) != (int(b1), int(b2)):
        # 주소 번지에 없으면 필지(PNU) 번지로 — 여러 필지 건물은 다른 번지로 올라 있다(덕수펠리체 68-18 → 68-1)
        base.update(bun1=str(int(pnu[11:15])), bun2=str(int(pnu[15:19])))
        apts = rp('searchApt.search', **base)
    apts = [x for x in apts if str(x.get('bunji', '')).strip() in (f'({b1}-{b2})', f'({b1})', f"({base['bun1']}-{base['bun2']})", f"({base['bun1']})")] or apts

    def pick(hit, need_area):
        if not hit:
            return None, None
        got = [_price(*x, base) for x in hit]
        got = [g for g in got if g]
        if not got:
            return None, '공주가 목록이 비었음'
        if len(got) == 1 and not need_area:
            g = got[0]
            ok = _area_ok(g['rp_area'], bldg_sqm)
            if ok is False and len(hit) == 1:
                g['rp_note'] = f"전용 {bldg_sqm}㎡ ≠ 알리미 {g['rp_area']}㎡"
            return g, None
        fit = [g for g in got if _area_ok(g['rp_area'], bldg_sqm)]
        if len(fit) == 1:
            return fit[0], None
        return None, f"후보 {len(got)}개 중 전용면적으로 못 고름 ({', '.join(g['rp_name'] for g in got[:4])})"

    floor_seen = False
    if apts:
        units = [x for a in apts for x in _units(a, base, dong)]
        hit = _by_floor(_match(units, dong, ho, under), floor)
        if dong is None and len({(a['code'], d['code']) for a, d, h in hit}) > 1:
                g, why = pick(hit, True)
        else:
            g, why = pick(hit, False)
        if not hit and under:  # 지하 호를 «101»처럼 올린 단지 — 전용면적이 맞을 때만
            hit = _by_floor(_match(units, dong, ho, under, strict_under=False), floor)
            g, why = pick(hit, True)
            if not g and hit and bldg_sqm and not any(_ho_key(h['name'])[2] for _, _, h in units):
                # 2026-12-17 다온빌 비101(41㎡)·스카이뷰 비101(179㎡): 단지 목록에 지하 호가 하나도 없고 같은 번호
                # 지상 호는 면적이 다르다 → 지하 호는 알리미에 안 올라 있다(공주가 미공시). «미확인» 말고 «없음».
                areas = [x and x.get('rp_area') for x in (_price(*y, base) for y in hit)]
                if areas and all(a and _area_ok(a, bldg_sqm) is False for a in areas):
                    return None, (f'알리미에 이 호 없음 — 지하 호가 알리미 목록에 없다 '
                                  f'(같은 번호 지상 호 전용 {", ".join(map(str, areas))}㎡ ≠ {bldg_sqm}㎡)')
        if not hit and floor and not under and ho.isdigit() and len(ho) <= 2:
            # «제2층 제2호» — 알리미에는 «202»로 올라 있다(화곡로얄라동 459-11)
            hit = _match(units, dong, f'{floor}{int(ho):02d}', under)
            g, why = pick(hit, len(hit) > 1)
        if g or why:
            return g, why
        floor_seen = bool(units)
    # 2 이름이 같은 옆 번지 단지
    paren = re.findall(r'\(([^)]*)\)', address.split(' (서울')[0])
    names = [_core(building), _core(re.sub(r'^.*[,(]', '', paren[-1])) if paren else '']
    names = [n for n in names if n and len(n) >= 2]
    anchor = None
    if apts:
        anchor = (apts[0]['x_coord'], apts[0]['y_coord'])
    elif latlng and latlng[0]:
        anchor = _xy(*latlng)
    if anchor:
        near = []
        for x in _eub_apts(pnu):
            if apts and x['code'] in {a['code'] for a in apts}:
                continue
            dist = ((x['x_coord'] - anchor[0]) ** 2 + (x['y_coord'] - anchor[1]) ** 2) ** .5
            cn = _core(x['name'])
            same = any(n and cn and (n in cn or cn in n) for n in names)
            if dist <= 150 and same or dist <= 40 and not apts:
                near.append(x)
        if near:
            units = [y for a in near[:6] for y in _units(a, base, dong)]
            hit = _by_floor(_match(units, dong, ho, under), floor)
            if hit:
                g, why = pick(hit, True)
                if g:
                    g['rp_note'] = f"옆 번지 단지 {g['rp_name']} (전용면적 일치)"
                    return g, None
                return None, why
    if not apts:
        return None, '공주가격알리미에 이 번지 단지가 없음'
    return None, f'알리미에 이 호 없음 — 공동주택가격 미공시(상가·오피스텔·근생 등) (동 {dong}, 호 {ho})'


HOUSE = ('주택', '다가구', '근린주택')  # 근린주택(겸용) 2026-12-17 추가 — 주택 부분 개별주택가격


def _pnu_of(address):
    """행크가 필지번호를 안 준 물건 — 카카오 주소검색의 법정동 코드 + 주소 번지로 만든다."""
    from geocode_zones import kakao, kakao_key
    m = re.search(r'[가-힣0-9]+[동가로]\s+(산)?\s*(\d+)(?:-(\d+))?', re.split(r'\s\(서울', address or '')[0])
    key = kakao_key()
    if not m or not key:
        return None
    doc = kakao('https://dapi.kakao.com/v2/local/search/address.json', address[:m.end()], key)
    code = ((doc or {}).get('address') or {}).get('b_code') or ''
    if len(code) != 10:
        return None
    return f"{code}{'2' if m.group(1) else '1'}{int(m.group(2)):04d}{int(m.group(3) or 0):04d}"


def lookup_house(pnu):
    """단독·다가구 — 필지의 개별단독주택가격(hpiSearchListApi.search, 2026-12-16 확인). (dict, None) 또는 (None, 이유).

    한 필지에 동이 여럿이면(dong_gbn 10·20…) 동마다 가격이 따로 나온다. 어느 동인지 몰라도 전부 1억 이하거나
    전부 1억 넘으면 판단은 같으니 가장 비싼 값을 쓰고, 1억을 사이에 두고 갈리면 모른다고 둔다.
    """
    if not pnu or len(pnu) < 19:
        return None, '필지번호 없음'
    y = int(time.strftime('%Y'))
    rows = rp('hpiSearchListApi.search', page_no=1, gbn=1, year='', reg=pnu[:5], eub=pnu[5:10], san=pnu[10],
              bun1=pnu[11:15], bun2=pnu[15:19], road_code='', p_initialword='', build_bun1='', build_bun2='',
              from_year=y - 1, to_year=y, dong_gbn='', tabGbn='Text')
    if not rows:
        return None, '알리미에 이 필지 개별주택가격 없음'
    last = max(r['base_ymd'] for r in rows)
    top = [r for r in rows if r['base_ymd'] == last]
    won = sorted({int(re.sub(r'\D', '', r.get('hprice_w') or '') or 0) for r in top} - {0})
    if not won:
        return None, '알리미에 이 필지 개별주택가격 없음'
    if won[0] <= 1e8 < won[-1]:
        return None, f'동 {len(top)}개 — 개별주택가격 {won[0]:,}~{won[-1]:,}원, 어느 동인지 모름'
    area = max((float(r['res_area']) for r in top if r.get('res_area')), default=None)
    return dict(rp_notice_date=last.replace('/', ''), rp_price=won[-1], rp_area=area), None


def step_realty(token, limit=None, all_=False, ids=None, recheck=False):
    # «주거용 기타»는 공매(온비드) 주거 — 대부분 동·호가 있는 다세대라 공동주택으로 먼저 찾는다.
    sel = ('auction_market_v?select=id,pnu,address,building_name,bldg_sqm,lat,lng,category'
           '&category=in.("다세대/빌라","아파트","도시형생활주택","주거용 기타","주택","다가구","근린주택","오피스텔")'
           '&is_live=is.true&order=bid_date')
    if ids:
        sel += f'&id=in.({",".join(map(str, ids))})'
    elif recheck:  # 알리미 값을 쓰는 물건을 새 규칙으로 다시(2026-12-08: 호가 하나뿐인 동에서 아무 호나 집던 잘못)
        # 행크 해당 호 공주가와 알리미 값이 같으면 두 출처가 맞으니 건너뛴다. 행크 값이 없거나 다른 것만.
        need = {r['id'] for r in select_all('auction_market?select=id,official_price,rp_price,rp_checked_at', token)
                if (r['rp_checked_at'] or '') < recheck
                and not (r['official_price'] and r['rp_price']
                         and abs(r['official_price'] - r['rp_price']) <= r['rp_price'] * 0.001)}
    elif not all_:
        sel += '&rp_checked_at=is.null&official_price=is.null'
    else:
        sel += '&rp_checked_at=is.null'
    todo = select_all(sel, token)
    if recheck and not ids:
        todo = [r for r in todo if r['id'] in need]
    if limit:
        todo = todo[:limit]
    print(f'realty: 공주가격알리미에서 읽을 물건 {len(todo)}건', flush=True)
    ok = 0
    for i, r in enumerate(todo, 1):
        try:
            if not r['pnu']:
                r['pnu'] = _pnu_of(r['address'])
            if r.get('category') == '오피스텔':
                # 2026-12-17 사용자 «공주가체크 안된거 왜캐많음»: 오피스텔 900여 건이 «미확인»이었다.
                # 오피스텔은 공동주택가격을 매기지 않는다 → 묻지 않고 «없음»(앱이 «알리미에 이 호 없음»으로 읽는다).
                got, why = None, '알리미에 이 호 없음 — 오피스텔은 공동주택가격을 매기지 않는다'
            elif r.get('category') in HOUSE:
                got, why = lookup_house(r['pnu'])
            else:
                got, why = lookup(r['pnu'], r['address'], r.get('building_name'), r.get('bldg_sqm'),
                                  (r.get('lat'), r.get('lng')))
                if why == '주소에서 동·호를 못 읽음' and r.get('category') == '주거용 기타':
                    got, why = lookup_house(r['pnu'])  # 호 없는 공매 주거 = 단독
        except Captcha as e:
            print(f'  보안문자 요구 — 여기서 멈춤 ({i - 1}건 함): {e}', flush=True)
            break
        except Exception as e:  # noqa: BLE001
            got, why = None, f'오류 {e}'[:200]
        body = {'rp_checked_at': NOW(), 'rp_error': why, 'rp_apt_code': None, 'rp_dong_code': None,
                'rp_ho_code': None, 'rp_notice_date': None, 'rp_price': None, 'rp_area': None}
        if got:
            got.pop('rp_name', None)
            got.pop('rp_note', None)
            body.update(got)
            ok += 1
        rest(f"auction_market?id=eq.{r['id']}", 'PATCH', body, token, 'return=minimal')
        if i % 25 == 0:
            print(f'  {i}/{len(todo)} (찾음 {ok})', flush=True)
    print(f'realty: 끝 — 찾음 {ok}/{len(todo)}', flush=True)


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--limit', type=int)
    ap.add_argument('--all', action='store_true')
    ap.add_argument('--ids', help='물건 id 쉼표')
    ap.add_argument('--recheck', metavar='시각', help='이 시각(ISO) 전에 본 물건을 다시 — 예 2026-12-08T00:00')
    ap.add_argument('--dry', help='주소 하나만 시험: "pnu|주소|건물명"')
    a = ap.parse_args()
    if a.dry:
        p, ad, bn = (a.dry.split('|') + [None])[:3]
        print(parse_unit(ad))
        print(lookup(p, ad, bn))  # 전용면적 확인은 --ids 로
        sys.exit()
    t = app_token()
    step_realty(t, a.limit, a.all, [int(x) for x in a.ids.split(',')] if a.ids else None, a.recheck)
