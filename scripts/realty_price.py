#!/usr/bin/env python3
"""부동산공시가격알리미(realtyprice.kr)에서 경매 물건 «해당 호»의 공동주택 공시가격을 받는다.

왜: 행크 시세 API 는 빌라 4분의 1(2026-12 기준 600건쯤)에 해당 호 공시가가 없다. 그 자리를 같은 건물
    최저 공시가로 채웠더니 큰 평형이 «공시가 1억 이하»로 잘못 걸렸다(2026-12-07 백련산파크타운 나동 203호:
    같은 건물 9,770만~1.51억, 해당 호 1.51억). 정부 원본에서 호 단위로 받는다.

받는 법 (로그인·보안문자 없음, 2026-12-07 확인):
  1 /notice/search/searchApt.search          지번(reg=시군구 5자리, eub=법정동 5자리, bun1, bun2) → 단지 목록(code, notice_date)
  2 같은 주소 + gbnApt=DONG, apt_code        → 동 목록(code, name «가»·«101»·«A»)
  3 같은 주소 + gbnApt=HO, dong_code         → 호 목록(code, name «203»)
  4 /notice/search/townPriceListPastYearMap.search + apt/dong/ho → 연도별 공시가(notice_amt), 전용면적
  화면에서 보는 링크: popTownBasePrint.search 에 notice_date·apt_code·dong_code·ho_code 를 «POST» 하면 그 호의
  산정기초자료(공시가 포함)가 열린다. GET 은 «잘못된 페이지». 앱은 web/gongsi.html 이 폼을 대신 보낸다.
  한 번에 많이 물으면 보안문자(ERROR_STOP)를 요구할 수 있다 — 그러면 멈추고 다음에 이어서 한다.

    python3 scripts/realty_price.py --limit 30           # 공시가 없는 물건부터
    python3 scripts/realty_price.py --all                # 주거용 전부(해당 호 공시가가 있어도 원본으로 덮어 확인)
"""
import argparse
import json
import re
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, __import__('os').path.dirname(__file__))
from sync_auction_market import NOW, login, rest, select_all  # noqa: E402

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
_HANGUL_ABC = {'에이': 'A', '비': 'B', '씨': 'C', '디': 'D', '이': 'E', '에프': 'F'}


def _norm(s):
    s = (s or '').strip().replace(' ', '')
    s = re.sub(r'^제', '', s)
    s = re.sub(r'동$', '', s)
    s = _HANGUL_ABC.get(s, s)
    return s.upper().lstrip('0') or '0'


def parse_unit(address):
    """(산여부, bun1, bun2, 동이름 or None, 호이름, 지하?)"""
    a = re.split(r'\s\(서울', address or '')[0]
    a = re.sub(r'외\s*\d+\s*필지', '', a)
    m = re.search(r'[가-힣0-9]+[동가로]\s+(산)?\s*(\d+)(?:-(\d+))?', a)
    if not m:
        return None
    san, b1, b2 = bool(m.group(1)), m.group(2), m.group(3) or '0'
    rest_ = a[m.end():]
    dh = re.search(r'(\d+)-(\d+)\s*호', rest_)  # «102-1503호» = 102동 1503호
    if dh:
        return san, b1, b2, dh.group(1), dh.group(2), '지하' in rest_
    ho = re.findall(r'제?\s*([A-Za-z]?\d+)\s*호', rest_)
    if not ho:
        return None
    dong = None
    dm = re.search(r'(?:^|[\s,(])제?([0-9A-Za-z가-힣]{1,6})동\s*,?\s*(?:제?\s*(?:지하)?\s*\d*\s*층|제?\s*[A-Za-z]?\d+\s*호)', rest_)
    if dm:
        dong = dm.group(1)
    under = '지하' in rest_
    return san, b1, b2, dong, ho[-1], under


def _pick(items, want, key='name'):
    """이름이 맞는 것. 하나뿐이면 그것."""
    if want is not None:
        w = _norm(want)
        hit = [x for x in items if _norm(str(x.get(key))) == w]
        if len(hit) == 1:
            return hit[0]
        dig = re.sub(r'\D', '', want)
        if dig:
            hit = [x for x in items if re.sub(r'\D', '', str(x.get(key))).lstrip('0') == dig.lstrip('0')]
            if len(hit) == 1:
                return hit[0]
    if len(items) == 1:
        return items[0]
    return None


def lookup(pnu, address, building=None):
    """해당 호 공시가. 돌려주는 것: dict(apt, dong, ho, notice_date, price, area) 또는 (None, 이유)."""
    u = parse_unit(address)
    if not u or not pnu or len(pnu) < 10:
        return None, '주소에서 동·호를 못 읽음'
    san, b1, b2, dong, ho, under = u
    if san:
        return None, '산 번지'
    # 빈 칸도 다 보내야 한다(빠지면 500). year 는 올해.
    base = dict(gbn='1', year=time.strftime('%Y'), notice_date='', notice_date_year='', gbnApt='',
                road_reg='', road='', initialword='', build_bun1='', build_bun2='',
                reg=pnu[:5], eub=pnu[5:10], apt_name='', bun1=b1, bun2=b2, apt_code='', dong_code='',
                ho_code='', past_yn='1', init_gbn='N', searchGbnRoad='', searchGbnBunji='1',
                searchGbnBunjiYear='')
    apts = rp('searchApt.search', **base)
    if not apts and pnu[10] == '1' and (int(pnu[11:15]), int(pnu[15:19])) != (int(b1), int(b2)):
        # 주소 번지에 없으면 필지(PNU) 번지로 — 여러 필지 건물은 다른 번지로 올라 있다(덕수펠리체 68-18 → 68-1)
        base.update(bun1=str(int(pnu[11:15])), bun2=str(int(pnu[15:19])))
        apts = rp('searchApt.search', **base)
    if not apts:
        return None, '공시가격알리미에 이 번지 단지가 없음'
    if len(apts) > 1 and building:
        bn = re.sub(r'\s', '', building)
        hit = [x for x in apts if bn and (bn in re.sub(r'\s', '', x['name']) or re.sub(r'^\([^)]*\)', '', re.sub(r'\s', '', x['name'])) in bn)]
        apts = hit or apts
    for apt in apts:
        nd = str(apt['notice_date'])
        q = dict(base, apt_code=apt['code'], notice_date=nd)
        dongs = rp('searchApt.search', **dict(q, gbnApt='DONG'))
        d = _pick(dongs, dong)
        if d is None:
            continue
        hos = rp('searchApt.search', **dict(q, gbnApt='HO', dong_code=d['code']))
        want = ho
        h = _pick(hos, want)
        if h is None and under:
            h = _pick(hos, 'B' + want.lstrip('0')) or _pick(hos, '지' + want.lstrip('0'))
        if h is None:
            continue
        prices = rp('townPriceListPastYearMap.search', **dict(q, dong_code=d['code'], ho_code=h['code'],
                                                              print_yn='0'))
        if not prices:
            return None, '공시가 목록이 비었음'
        top = max(prices, key=lambda x: str(x.get('notice_date')))
        amt = int(re.sub(r'\D', '', top.get('notice_amt') or '') or 0) or None
        return dict(rp_apt_code=int(apt['code']), rp_dong_code=int(d['code']), rp_ho_code=int(h['code']),
                    rp_notice_date=str(top['notice_date']), rp_price=amt,
                    rp_area=float(top['priv_area']) if top.get('priv_area') else None,
                    rp_name=f"{top.get('apt_name')} {top.get('dong_name')}동 {top.get('ho_name')}호"), None
    return None, f'동·호를 못 맞춤 (동 {dong}, 호 {ho})'


def step_realty(token, limit=None, all_=False, ids=None):
    sel = ('auction_market_v?select=id,pnu,address,building_name'
           '&category=in.("다세대/빌라","아파트","도시형생활주택")&is_live=is.true&order=bid_date')
    if ids:
        sel += f'&id=in.({",".join(map(str, ids))})'
    elif not all_:
        sel += '&rp_checked_at=is.null&official_price=is.null'
    else:
        sel += '&rp_checked_at=is.null'
    todo = select_all(sel, token)
    if limit:
        todo = todo[:limit]
    print(f'realty: 공시가격알리미에서 읽을 물건 {len(todo)}건', flush=True)
    ok = 0
    for i, r in enumerate(todo, 1):
        try:
            got, why = lookup(r['pnu'], r['address'], r.get('building_name'))
        except Captcha as e:
            print(f'  보안문자 요구 — 여기서 멈춤 ({i - 1}건 함): {e}', flush=True)
            break
        except Exception as e:  # noqa: BLE001
            got, why = None, f'오류 {e}'[:200]
        body = {'rp_checked_at': NOW(), 'rp_error': why}
        if got:
            got.pop('rp_name', None)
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
    ap.add_argument('--dry', help='주소 하나만 시험: "pnu|주소|건물명"')
    a = ap.parse_args()
    if a.dry:
        p, ad, bn = (a.dry.split('|') + [None])[:3]
        print(parse_unit(ad))
        print(lookup(p, ad, bn))
        sys.exit()
    t, _ = login()
    step_realty(t, a.limit, a.all, [int(x) for x in a.ids.split(',')] if a.ids else None)
