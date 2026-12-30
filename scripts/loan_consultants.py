#!/usr/bin/env python3
"""대출 상담사 목록을 앱 «부동산 › 상담사» 탭에 넣는다.

    python3 scripts/loan_consultants.py <목록.json>

전화번호가 같으면 고치고, 없던 번호면 더한다. 목록에 없는 사람은 그대로 둔다.
남의 이름과 번호라서 이 공개 저장소에는 넣지 않는다. Supabase 비공개 버킷의 주인 폴더
(knowledge/<사용자 id>/settings/loan_consultants.json, 0021 정책)에만 두고, 여기서는 사람 수만 출력한다.
"""
import json
import re
import sys
import urllib.error
import urllib.request

FIELDS = ('name', 'org', 'phone', 'status', 'recommended', 'limit', 'rate', 'note', 'replied', 'last_reply')
STATUSES = ('가능', '조건부', '통화 필요', '어려움')


def phone_key(row):
    return re.sub(r'\D', '', str(row.get('phone') or ''))


def check(rows):
    """이상한 줄이 있으면 아무것도 넣지 않는다. 이름과 번호는 알림에 적지 않는다."""
    if not isinstance(rows, list) or not rows:
        raise ValueError('목록이 비었거나 배열이 아니다')
    for i, r in enumerate(rows, 1):
        if len(phone_key(r)) < 8:
            raise ValueError(f'{i}번째 줄에 전화번호가 없다')
        if r.get('status') not in STATUSES:
            raise ValueError(f'{i}번째 줄의 상태를 모르겠다')


def merge(old, new):
    """번호를 기준으로 합친다. (합친 목록, 더한 수, 고친 수)"""
    out = {phone_key(r): r for r in old}
    added = changed = 0
    for r in new:
        k = phone_key(r)
        row = {f: r[f] for f in FIELDS if f in r}
        if k not in out:
            added += 1
        elif {**out[k], **row} != out[k]:
            changed += 1
        out[k] = {**out.get(k, {}), **row}
    return list(out.values()), added, changed


def main(path):
    from content_sync import ANON, URL, token, user_id  # 로그인은 다른 스크립트와 같은 길
    with open(path, encoding='utf-8') as f:
        new = json.load(f)
    check(new)
    t = token()
    obj = f'{URL}/storage/v1/object/knowledge/{user_id(t)}/settings/loan_consultants.json'
    head = {'apikey': ANON, 'Authorization': f'Bearer {t}', 'Cache-Control': 'no-cache'}

    def read():
        try:
            with urllib.request.urlopen(urllib.request.Request(obj, headers=head), timeout=60) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            body = e.read().decode()
            if e.code == 404 or 'not_found' in body:
                return []  # 처음 넣는 때만. 다른 오류는 던져서 있던 목록을 덮어쓰지 않는다
            raise RuntimeError(f'저장소에서 못 읽었다: {e.code}') from None

    old = read()
    rows, added, changed = merge(old, new)
    if rows != old:
        urllib.request.urlopen(urllib.request.Request(
            obj, method='POST', data=json.dumps(rows, ensure_ascii=False).encode(),
            headers={**head, 'Content-Type': 'application/json', 'Cache-Control': 'max-age=0',
                     'x-upsert': 'true'}), timeout=60).read()
        if read() != rows:
            raise RuntimeError('올린 뒤 다시 읽은 목록이 다르다')
    print(f'더함 {added}명, 고침 {changed}명, 모두 {len(rows)}명')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
