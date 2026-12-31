#!/usr/bin/env python3
"""배당 시세·월별 실적을 매일 갱신한다. 매일 아침 배치(daily.yml)가 돌린다.

배당 화면의 «시세·배당 새로고침» 버튼과 같은 일을 한다.
  · 종목마다 stock-price(Edge Function)로 현재가와 가장 최근 주당 분배금을 받는다.
  · 현재가(market_value)와 연배당률(annual_yield)을 고친다.
  · 그 분배금이 «산 뒤의 분배락»이면 지급 달(분배락 + 5일)의 월별 실적에 넣는다.

전엔 버튼을 눌러야만 월별 실적이 쌓였다. 2026-09-02 뒤로 아무도 안 눌러서
9월부터 배당 월별 추적이 비었다(2026-12-17 주인: «9월부터 뭐가 없는데»).
매월 분배락이 한 번씩이라 하루 한 번만 돌아도 빠지지 않는다.

공개 저장소라 Actions 로그도 공개된다 → 종목·금액은 찍지 않고 개수만 찍는다.

    python3 scripts/sync_dividend.py          # 넣는다
    python3 scripts/sync_dividend.py --dry    # 무엇을 넣을지만(이 맥에서 볼 때)
"""
import datetime
import json
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from import_moa_pdf import ANON, SB, login, sb  # noqa: E402

KST = datetime.timezone(datetime.timedelta(hours=9))


def usd_krw():
    try:
        with urllib.request.urlopen('https://open.er-api.com/v6/latest/USD', timeout=15) as r:
            v = json.load(r)['rates']['KRW']
            return float(v) if v else 1400.0
    except Exception:  # noqa: BLE001
        return 1400.0


def upsert_entries(tok, rows):
    req = urllib.request.Request(
        SB + '/rest/v1/monthly_entries?on_conflict=user_id,category,ref_id,month',
        method='POST', data=json.dumps(rows).encode())
    req.add_header('apikey', ANON)
    req.add_header('Authorization', f'Bearer {tok}')
    req.add_header('Content-Type', 'application/json')
    req.add_header('Prefer', 'resolution=merge-duplicates,return=minimal')
    with urllib.request.urlopen(req, timeout=30) as r:
        r.read()


def main():
    dry = '--dry' in sys.argv
    tok, uid = login()
    holdings = sb('/rest/v1/dividend_holdings?select=id,ticker,market,symbol,shares,created_at',
                  token=tok) or []
    holdings = [h for h in holdings if (h.get('symbol') or '').strip()]
    if not holdings:
        print('배당: 티커가 있는 종목 없음')
        return
    info = sb('/functions/v1/stock-price', 'POST',
              {'symbols': [h['symbol'].strip() for h in holdings]}, token=tok) or {}
    rate = usd_krw()

    priced, rows = 0, []
    for h in holdings:
        d = info.get(h['symbol'].strip())
        if not isinstance(d, dict):
            continue
        price, div = d.get('price'), d.get('dividend')
        if price and price > 0:
            upd = {'market_value': price}
            # 최근 1년 분배금 합으로(앱 annualDividend 와 같다). 옛 함수면 마지막 × 12.
            yearly = d.get('dividendTtm') or (div * 12 if div is not None else None)
            if yearly is not None:
                upd['annual_yield'] = yearly / price * 100
            if dry:
                print(f"  [시세] {h['ticker']} {price} · 연배당률 {upd.get('annual_yield')}")
            else:
                sb(f"/rest/v1/dividend_holdings?id=eq.{h['id']}", 'PATCH', upd, token=tok)
            priced += 1
        # 산 날(앱에 넣은 날) «뒤»의 분배락만 받은 것으로 친다.
        try:
            ex = datetime.date.fromisoformat(str(d.get('dividendDate') or ''))
        except ValueError:
            continue
        bought = (datetime.datetime.fromisoformat(h['created_at']).astimezone(KST).date()
                  if h.get('created_at') else None)
        if div is None or (bought is not None and not bought < ex):
            continue
        pay = ex + datetime.timedelta(days=5)  # 지급 달로 적는다(앱 버튼과 같다)
        usd = h.get('market') == '미장'
        rows.append({
            'user_id': uid, 'category': 'dividend', 'ref_id': h['id'],
            'ref_name': h['ticker'], 'month': f'{pay.year:04d}-{pay.month:02d}-01',
            'amount': div,
            'krw': round(div * float(h['shares']) * (rate if usd else 1)),
        })

    if dry:
        for r in rows:
            print(f"  [월별] {r['ref_name']} {r['month'][:7]} 주당 {r['amount']} → {r['krw']}원")
    elif rows:
        upsert_entries(tok, rows)
    print(f'배당: 시세 {priced}종목 · 월별 실적 {len(rows)}건{" (dry)" if dry else ""}')


if __name__ == '__main__':
    main()
