#!/usr/bin/env python3
"""성공사례(success_cases, 0106)를 맥의 realestate/success_cases.json 에서 앱으로 올린다.

2026-12-29 사용자 «공주가 1억이하 임반장 그리고 금강작가님꺼도 찾아서 성공사례 탭 만들어서 분류별로 넣어줘».
카페 글 요약은 남의 글이라 공개 저장소에 두지 않고 realestate/(gitignore)에만 둔다.
같은 원문 링크(url)는 덮어쓴다(중복 없음). 0106 SQL을 실행한 뒤에 돌린다.

  python3 scripts/import_success_cases.py            # 올리기
  python3 scripts/import_success_cases.py --dry-run  # 건수만
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
SRC = os.path.join(HERE, '..', 'realestate', 'success_cases.json')
COLS = ('category', 'title', 'who', 'url', 'posted_on', 'region', 'property_type', 'buy_way', 'strategy',
        'official_price', 'buy_price', 'invest', 'sell_price', 'monthly_cashflow', 'profit', 'hold_months',
        'summary', 'lesson')


def main():
    cases = json.load(open(SRC, encoding='utf-8'))
    by = {}
    for c in cases:
        by[c['category']] = by.get(c['category'], 0) + 1
    print('성공사례', len(cases), '건:', ', '.join(f'{k} {v}' for k, v in by.items()))
    if '--dry-run' in sys.argv:
        return
    import sync_auction_market as s
    token = s.app_token()
    uid = s._uid(token)
    rows = []
    for i, c in enumerate(cases):
        r = {k: c.get(k) for k in COLS}
        r['user_id'] = uid
        r['sort_order'] = i
        rows.append(r)
    s.upsert('success_cases', [r for r in rows if r['url']], token, 'user_id,url')
    no_url = [r for r in rows if not r['url']]
    if no_url:
        s.rest('success_cases', 'POST', no_url, token, 'return=minimal')
    print('올림', len(rows), '건')


if __name__ == '__main__':
    main()
