"""서울도시공간포털(urban.seoul.go.kr) POST 조회. 네 스크립트가 같이 쓴다.

2026-12 부터 포털이 POST 에 CSRF 토큰을 요구한다. 없으면 403 {"msgCd":"ERR.CSRF"} 다(차단이 아니다).
사이트 화면(/static/script/csrf.js)과 똑같이 첫 화면에서 세션 쿠키와 토큰을 받아 X-CSRF-TOKEN 으로 보낸다.
요청은 한 번에 하나씩, 1초 넘게 띄워 보낸다. 다른 403 은 다시 걸지 않는다.
"""
import http.cookiejar
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from import_moa_pdf import open_retry  # noqa: E402

BASE = 'https://urban.seoul.go.kr'
MAIN = BASE + '/view/new/main.html'
UA = 'Mozilla/5.0'
GAP = 1.2

_jar = http.cookiejar.CookieJar()
_opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(_jar))
_token = None
_last = 0.0


def _send(req, timeout):
    global _last
    time.sleep(max(0, _last + GAP - time.time()))
    try:
        return open_retry(req, timeout=timeout, opener=_opener)
    finally:
        _last = time.time()


def _new_token(timeout):
    global _token
    html = _send(urllib.request.Request(MAIN, headers={'User-Agent': UA}), timeout).decode('utf-8', 'replace')
    m = re.search(r'name="csrf_value"\s+content="([^"]+)"', html)
    if not m:
        raise RuntimeError('포털 첫 화면에 CSRF 토큰이 없다. 화면이 또 바뀌었는지 본다')
    _token = m.group(1)


def post(path, body, timeout=60):
    """path 에 JSON 을 POST 하고 JSON 을 돌려준다. 토큰이 만료됐으면 새로 받아 한 번만 다시 보낸다."""
    fresh = _token is None
    if fresh:
        _new_token(timeout)
    while True:
        req = urllib.request.Request(BASE + path, method='POST', data=json.dumps(body).encode(), headers={
            'Content-Type': 'application/json', 'User-Agent': UA, 'Referer': MAIN, 'X-CSRF-TOKEN': _token})
        try:
            return json.loads(_send(req, timeout))
        except urllib.error.HTTPError as e:
            if fresh or e.code != 403 or b'ERR.CSRF' not in e.read():
                raise
        _new_token(timeout)
        fresh = True


def projects(code, page_size=2000):
    """정비사업 목록. code 는 BZ201(모아타운), BZ101(신통기획) 같은 사업 코드."""
    return post('/bsns/getPageListbsnsIntegrated2.json',
                {'bsnsCdList': [code], 'pageSize': page_size})['content']
