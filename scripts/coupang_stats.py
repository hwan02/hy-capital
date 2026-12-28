#!/usr/bin/env python3
"""콘텐츠 › 쿠팡파트너스 탭의 «요약» — 계정별 게시 수와 게시물별 조회수·좋아요·댓글을 앱에 올린다.

2026-12-10 사용자: «쿠팡파트너스 몇 건 올렸고 등등 요약 정보는 보여줘라, 조회수도 체크 되잖아».
클릭·주문·수익은 Orca «쿠팡파트너스» 프로필의 파트너스 리포트 화면 API 로 채널 아이디별로 읽는다(read_coupang).

- 게시물 목록: 각 프로젝트 기획/게시_기록.md 표(번호 = 인포크 번호, 날짜, 상품(이름·가격·상품 id), 인스타·스레드 주소).
- 숫자: 인스타툰 tools/insights.py 와 같은 방식.
    인스타 = instagram.com/insights/media/<게시물 번호>/ (조회수·좋아요·댓글·저장·공유)
    스레드 = 글 페이지의 '조회 N회' + 첫 글의 좋아요·답글 버튼 숫자
  계정마다 그 계정이 로그인된 Orca 프로필로 내 탭을 하나 열어 읽고, 끝나면 그 탭만 닫는다. 아무것도 누르지 않는다.
- 저장: ~/.cache/hy-capital/coupang_stats.json. 앱에는 upload_board 의 'coupang_stats' 한 줄로 간다
  (새 표를 만들면 마이그레이션을 사용자가 돌려야 해서, 이미 있는 표를 빌린다). upload_board.py 가 현황을 올릴 때마다
  이 캐시를 같이 올리므로 그쪽 DELETE 에 지워지지 않는다.
- 쿠팡 페이지는 열지 않는다(12-10 IP 차단). 가격은 게시_기록.md 에 적힌 값(올릴 때 값)이다.

    python3 scripts/coupang_stats.py           # 읽고 올리기
    python3 scripts/coupang_stats.py --dry     # 브라우저 없이 게시_기록만 읽어 찍기
    python3 scripts/coupang_stats.py install   # launchd com.hwan02.hy-capital.coupang-stats (매일 09:40·13:40·18:40·22:40)
"""
import datetime
import json
import os
import re
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from orca_lock import Busy, file_lock, profile_lock  # noqa: E402

P = os.path.expanduser('~/orca/projects/')
CACHE = os.path.expanduser('~/.cache/hy-capital/coupang_stats.json')
ORCA = '/Applications/Orca.app/Contents/Resources/bin/orca'
KST = datetime.timezone(datetime.timedelta(hours=9))
LABEL = 'com.hwan02.hy-capital.coupang-stats'
HOURS = [(9, 40), (13, 40), (18, 40), (22, 40)]
# profile = Orca 프로필 라벨 앞부분(각 프로젝트 CLAUDE.md «인스타·스레드 로그인 프로필»)
ACCOUNTS = [
    dict(key='자취픽', profile='주식 불개미', ig='jachipick', threads='jachipick', inpock='jachipick',
         subids=['jachiInsta', 'jachiThreads'], log=P + '자취픽/기획/게시_기록.md'),
    dict(key='차템픽', profile='생명의 순간', ig='chatem.pick', threads='chatem.pick', inpock='chatempick',
         subids=['carInsta', 'carThreads'], log=P + '차템픽/기획/게시_기록.md'),
]
B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'
IG = re.compile(r'instagram\.com/(?:[\w.]+/)?(?:reel|p)/([\w-]+)')
TH = re.compile(r'threads\.(?:com|net)/@[\w.]+/post/([\w-]+)')


def now_kst():
    return datetime.datetime.now(KST).replace(tzinfo=None)


# ── 게시_기록.md ─────────────────────────────────────────
def read_log(acc):
    try:
        lines = open(acc['log'], encoding='utf-8').read().splitlines()
    except OSError:
        return []
    head, out = None, []
    for line in lines:
        if not line.strip().startswith('|'):
            continue
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if head is None:
            head = cells
            continue
        if all(set(c) <= set('-: ') for c in cells):
            continue
        row = dict(zip(head, cells))
        m = re.match(r'(\d{4}-\d{2}-\d{2})(?:\s+(\d{1,2}:\d{2}))?', row.get('날짜', ''))
        if not m:
            continue
        prod = row.get('상품', '')
        price = re.search(r'([\d,]{3,})\s*원', prod)
        pid = re.search(r'(?<![\d,])(\d{8,12})(?!\d|,\d)', prod)
        ig, th = IG.search(row.get('인스타', '')), TH.search(row.get('스레드', '') or row.get('쓰레드', ''))
        out.append({'account': acc['key'], 'no': row.get('번호', ''), 'at': f"{m.group(1)} {m.group(2) or '00:00'}",
                    'product': re.sub(r'\s*\(.*$', '', prod).strip(), 'price': int(price.group(1).replace(',', '')) if price else None,
                    'product_id': pid.group(1) if pid else '',
                    'ig': {'code': ig.group(1), 'url': f'https://www.instagram.com/reel/{ig.group(1)}/'} if ig else None,
                    'th': {'code': th.group(1), 'url': f"https://www.threads.com/@{acc['threads']}/post/{th.group(1)}"} if th else None})
    return out


# ── Orca 브라우저 ────────────────────────────────────────
def orca(*args, timeout=120):
    r = subprocess.run([ORCA, *args, '--json'], capture_output=True, text=True, timeout=timeout)
    try:
        return json.loads(r.stdout)
    except json.JSONDecodeError:
        return {'ok': False, 'error': (r.stderr or r.stdout)[:300]}


def profile_id(prefix):
    for p in orca('tab', 'profile', 'list').get('result', {}).get('profiles', []):
        if (p.get('label') or '').startswith(prefix):
            return p['id']
    return None


class Tab:
    """그 프로필로 내 탭 하나. 여는 동안 프로필 잠금(orca_lock)을 잡아 같은 프로필을 두 작업이 동시에 열지 않는다."""
    def __init__(self, prof, url):
        self._lk = profile_lock(prof)
        self._lk.__enter__()
        try:
            self.pid = orca('tab', 'create', '--url', url, '--profile', prof)['result']['browserPageId']
        except Exception:
            self.release()
            raise
        time.sleep(6)
        orca('viewport', '--page', self.pid, '--width', '1231', '--height', '900')  # 좁으면 모바일 배치

    def ev(self, js):
        r = orca('eval', '--page', self.pid, '--expression', js).get('result', {}).get('result')
        return r if isinstance(r, str) else ('' if r is None else str(r))

    def goto(self, url, wait=2):  # 뒤 wait_text 가 주소·글자가 뜰 때까지 1초마다 본다
        orca('goto', '--page', self.pid, '--url', url)
        time.sleep(wait)

    def wait_text(self, needle, url_has, sel='main', tries=15):
        for _ in range(tries):
            t = self.ev(f"(document.querySelector('{sel}') || document.body).innerText")
            if needle in t and url_has in self.ev('location.href'):
                return t
            time.sleep(1)
        return ''

    def close(self):
        try:
            orca('tab', 'close', '--page', self.pid)
        finally:
            self.release()

    def release(self):
        if self._lk:
            self._lk.__exit__(None, None, None)
            self._lk = None


def num(s):
    """'7.5만' → 75000, '1,103' → 1103. 숫자가 아니면 None ('--' 포함)."""
    m = re.fullmatch(r'(\d+(?:\.\d+)?)(만|천)?', (s or '').strip().replace(',', ''))
    if not m:
        return None
    return int(float(m.group(1)) * {'만': 10000, '천': 1000, None: 1}[m.group(2)])


def after(L, label, start=0):
    for i in range(start, len(L) - 1):
        if L[i] == label and num(L[i + 1]) is not None:
            return num(L[i + 1]), i
    return None, start


def media_id(code):
    n = 0
    for ch in code:
        n = n * 64 + B64.index(ch)
    return n


class LoginGone(Exception):
    pass


def read_ig(tab, code):
    mid = media_id(code)
    tab.goto(f'https://www.instagram.com/insights/media/{mid}/')
    if '/accounts/login' in tab.ev('location.href'):
        raise LoginGone('인스타')
    L = [x.strip() for x in tab.wait_text('조회수', f'/insights/media/{mid}').split('\n') if x.strip()]
    if '조회수' not in L:
        return None
    views, _ = after(L, '조회수')  # 막 올린 릴스는 '--'(집계 중) → views 없이 좋아요·댓글만
    out = {'views': views}
    out['reach'], _ = after(L, '조회한 사람')
    _, ir = after(L, '좋아요')
    for k, label in (('likes', '좋아요'), ('comments', '댓글'), ('saves', '저장'), ('shares', '공유')):
        out[k], _ = after(L, label, max(ir - 1, 0))
    return {k: v for k, v in out.items() if v is not None}


def read_th(tab, acc, code):
    tab.goto(f"https://www.threads.com/@{acc['threads']}/post/{code}")
    t = tab.wait_text('조회', f'/post/{code}', sel='body')
    mv = re.search(r'조회\s*([\d,.만천]+)\s*회', t)
    if not mv:
        return None
    snap = subprocess.run([ORCA, 'snapshot', '--page', tab.pid, '--interactive'], capture_output=True, text=True, timeout=60).stdout
    top = snap.split(f"{acc['threads']}님에게 답글 남기기")[0]

    def cnt(pat):
        m = re.search(rf'button "{pat}\s*([\d,.만천]+)"', top)
        return num(m.group(1)) or 0 if m else 0
    # 답글 칸에는 우리 링크 답글(대가 문구·쿠팡 링크 2/2)이 하나 들어 있어 1을 뺀다.
    return {'views': num(mv.group(1)), 'likes': cnt('좋아요'), 'comments': max(cnt('(?:답글을 달았습니다|답글)') - 1, 0),
            'reposts': cnt('리포스트'), 'shares': cnt('공유하기')}


# ── 모으기 ───────────────────────────────────────────────
# ── 쿠팡파트너스 리포트(채널 아이디별 클릭·주문·수익) ────────────
# 2026-12-10 사용자: «쿠팡파트너스 하고 있는데 거기서 알아서 가져와서 넣어». Open API 키 없이, 링크 만들 때 쓰는
# Orca «쿠팡파트너스» 프로필(로그인됨)의 partners.coupang.com 탭에서 그 화면이 쓰는 /api/v1/report/daily 를
# 같은 방식(filters: subIds IN)으로 불러 읽기만 한다. 상품 페이지(www.coupang.com)는 열지 않는다.
# 로그인이 풀려 있으면 그 탭만 띄워 두고 메모를 남긴다(사용자가 그 칸에서 로그인).
COUPANG_PROFILE = '쿠팡파트너스'
COUPANG_START = '2026-12-10'  # 채널 아이디를 만든 날
# 2026-12-21 주인 "쿠팡 안 막히게 확실하게 해": 파트너스 API는 공용 가드(~/orca/sync/tools/coupang_guard.py)로
# 한 번에 요청 하나씩만 부른다(맥 전체 잠금, 분당 20회 이하, 차단 파일 시각 전엔 안 부름, 속도 제한이면 멈춤).
sys.path.insert(0, os.path.expanduser('~/orca/sync/tools'))
import coupang_guard as cg  # noqa: E402


def _report_body(sub_id, start, end):
    return {'filters': [{'column': 'startDate', 'operator': 'EQUAL', 'value': [start]},
                        {'column': 'endDate', 'operator': 'EQUAL', 'value': [end]},
                        {'column': 'subIds', 'operator': 'IN', 'value': [sub_id]}]}


def read_coupang():
    """{'kind': 'coupang', 'subids': {아이디: 합계+days}, ...} 또는 None(로그인 풀림 → 탭을 띄워 둠)."""
    bu = cg.blocked_until()
    if bu:
        return None, f'쿠팡파트너스 API 차단 중({bu:%m-%d %H:%M}까지) — 이번엔 안 읽음'
    prof = profile_id(COUPANG_PROFILE)
    if not prof:
        return None, f'Orca 프로필 «{COUPANG_PROFILE}» 이 없음'
    end = f'{now_kst():%Y-%m-%d}'
    try:
        tab = cg.guarded(lambda: Tab(prof, 'https://partners.coupang.com/#affiliate/ws/report/trend/daily'),
                         label='open report tab', check=lambda _: (None, ''))
    except (cg.Blocked, cg.RateLimited) as e:
        return None, f'쿠팡파트너스 가드: {e}'
    try:
        try:
            sub = cg.partners_fetch(tab.pid, '/api/v1/subId/internal', raw=True)
            sj = json.loads(sub.get('text') or '{}')
        except (cg.Blocked, cg.RateLimited) as e:
            tab.close()
            return None, f'쿠팡파트너스 가드: {e}'
        except (ValueError, cg.GuardError):
            sj = {}
        if sj.get('rCode') != '0':
            tab.release()  # 탭은 닫지 않는다 — 사용자가 그 칸에서 로그인하게
            return None, '쿠팡파트너스 로그인이 풀려 있음(Orca «쿠팡파트너스» 프로필 탭에서 로그인)'
        out = {}
        for sid in sj.get('data') or []:
            try:
                r = cg.partners_fetch(tab.pid, '/api/v1/report/daily', 'POST', _report_body(sid, COUPANG_START, end))
            except (cg.Blocked, cg.RateLimited) as e:
                tab.close()
                return None, f'쿠팡파트너스 가드: {e}'
            d = r.get('data') or {}
            out[sid] = {'clicks': d.get('clickCount') or 0, 'orders': d.get('orderCount') or 0,
                        'cancels': d.get('cancelOrderCount') or 0, 'gmv': d.get('gmv') or 0,
                        'commission': d.get('commission') or 0, 'updated': d.get('lastUpdatedDate') or '',
                        'days': [{'day': u.get('key'), 'clicks': u.get('clickCount') or 0, 'orders': u.get('orderCount') or 0,
                                  'gmv': u.get('gmv') or 0, 'commission': u.get('commission') or 0} for u in d.get('units') or []]}
    except Exception:
        tab.close()
        raise
    tab.close()
    return {'kind': 'coupang', 'start': COUPANG_START, 'end': end,
            'checked': f'{now_kst():%Y-%m-%d %H:%M}', 'subids': out}, ''


def load_cache():
    try:
        return json.load(open(CACHE, encoding='utf-8'))
    except Exception:  # noqa: BLE001
        return {}


def read_account(acc, rows, notes):
    """한 계정의 인스타·스레드 숫자를 그 계정 프로필 탭 하나로 읽어 rows 에 채운다."""
    prof = profile_id(acc['profile'])
    if not prof:
        notes.append(f"{acc['key']}: Orca 프로필 «{acc['profile']}…» 이 없음")
        return
    tab = Tab(prof, f"https://www.instagram.com/{acc['ig']}/")
    gone = set()
    try:
        for r in rows:
            for k, fn in (('ig', lambda c: read_ig(tab, c)), ('th', lambda c: read_th(tab, acc, c))):
                if not r[k] or k in gone:
                    continue
                try:
                    s = fn(r[k]['code'])
                except LoginGone as ex:  # 앞서 읽은 숫자는 그대로 두고 메모 한 줄
                    gone.add(k)
                    notes.append(f"{acc['key']} {ex} 로그인이 풀려 있어 앞서 읽은 숫자를 보여 줌(Orca «{acc['profile']}…» 프로필에서 다시 로그인)")
                    continue
                except Exception as ex:  # noqa: BLE001
                    s, msg = None, str(ex)[:80]
                else:
                    msg = ''
                if s:
                    r[k].update(s, checked=f'{now_kst():%Y-%m-%d %H:%M}')
                else:
                    notes.append(f"{acc['key']} {r['no']} {'인스타' if k == 'ig' else '스레드'} 숫자를 못 읽음 {msg}".strip())
                print(f"  {acc['key']} {r['no']} {k}: {s}", flush=True)
    finally:
        tab.close()


def collect(dry=False):
    """계정 둘과 쿠팡 리포트는 프로필이 서로 달라 나란히 읽는다(2026-12-13 «너무 오래 걸린다» — 11분 → 계정 하나 길이)."""
    old = {(p['account'], p['no']): p for p in load_cache().get('posts', [])}
    posts, notes, jobs = [], [], []
    for acc in ACCOUNTS:
        rows = read_log(acc)
        for r in rows:  # 앞서 읽은 숫자를 먼저 붙여 두고, 이번에 읽은 것으로 바꾼다
            prev = old.get((r['account'], r['no']), {})
            for k in ('ig', 'th'):
                if r[k] and (prev.get(k) or {}).get('code') == r[k]['code']:
                    r[k] = {**prev[k], **r[k]}
        posts += rows
        if not dry and rows:
            jobs.append((acc, rows))
    coupang = load_cache().get('coupang')
    got = {}

    def run_coupang():
        try:
            got['v'], got['msg'] = read_coupang()
        except Exception as ex:  # noqa: BLE001
            got['v'], got['msg'] = None, f'쿠팡 리포트를 못 읽음: {str(ex)[:80]}'

    def run_acc(acc, rows):
        try:
            read_account(acc, rows, notes)
        except Exception as ex:  # noqa: BLE001
            notes.append(f"{acc['key']}: 못 읽음 {str(ex)[:80]}")

    if not dry:
        ths = [threading.Thread(target=run_acc, args=j) for j in jobs] + [threading.Thread(target=run_coupang)]
        for th in ths:
            th.start()
        for th in ths:
            th.join()
        if got.get('v'):
            coupang = got['v']
            print('  쿠팡 리포트:', {k: (v['clicks'], v['orders'], v['commission']) for k, v in coupang['subids'].items()}, flush=True)
        else:
            notes.append(got.get('msg') or '쿠팡 리포트를 못 읽음')
    return {'checked_at': f'{now_kst():%Y-%m-%d %H:%M}', 'posts': posts, 'notes': notes[:10], 'coupang': coupang,
            'accounts': [{'key': a['key'], 'ig': a['ig'], 'threads': a['threads'], 'inpock': a['inpock'], 'subids': a['subids']}
                         for a in ACCOUNTS]}


def board_row():
    """upload_board.py 가 다른 채널과 같이 올리는 한 줄. 캐시가 없으면 None."""
    d = load_cache()
    if not d.get('posts'):
        return None
    return {'channel_key': 'coupang_stats', 'channel_name': '쿠팡파트너스 요약', 'plat': '쿠팡파트너스 요약', 'sort': 999,
            'drive_root': '', 'today_lines': [d.get('checked_at', '')] + d.get('notes', []), 'items': d['posts'] + ([d['coupang']] if d.get('coupang') else []),
            'synced_at': datetime.datetime.now(datetime.timezone.utc).isoformat()}


def install():
    py = '/opt/homebrew/bin/python3'
    plist = os.path.expanduser(f'~/Library/LaunchAgents/{LABEL}.plist')
    cal = ''.join(f'<dict><key>Hour</key><integer>{h}</integer><key>Minute</key><integer>{m}</integer></dict>' for h, m in HOURS)
    log = os.path.expanduser('~/Library/Logs/hy-capital-coupang-stats.log')
    open(plist, 'w').write(f'''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>{LABEL}</string>
<key>ProgramArguments</key><array><string>{py}</string><string>{os.path.abspath(__file__)}</string></array>
<key>EnvironmentVariables</key><dict><key>AUTO_EMAIL</key><string>demo@hycapital.app</string><key>LANG</key><string>ko_KR.UTF-8</string>
<key>PATH</key><string>/Applications/Orca.app/Contents/Resources/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string></dict>
<key>StartCalendarInterval</key><array>{cal}</array>
<key>StandardOutPath</key><string>{log}</string><key>StandardErrorPath</key><string>{log}</string>
</dict></plist>
''')
    uid = os.getuid()
    subprocess.run(['launchctl', 'bootout', f'gui/{uid}/{LABEL}'], capture_output=True)
    subprocess.run(['launchctl', 'bootstrap', f'gui/{uid}', plist], check=True)
    print('설치:', LABEL, HOURS)


def main():
    args = sys.argv[1:]
    if 'install' in args:
        return install()
    dry = '--dry' in args
    print(f'{now_kst():%m/%d %H:%M} 쿠팡파트너스 요약', flush=True)
    if dry:
        print(json.dumps(collect(dry), ensure_ascii=False, indent=1))
        return
    # 하루 4번 launchd 와 앱 «실제 상태 확인»이 겹치면 두 번 돌리지 않는다 — 돌던 것이 끝나길 기다려 그 결과를 쓴다
    lk = file_lock('item_coupang', wait=0)
    try:
        lk.__enter__()
    except Busy:
        print('이미 읽는 중 — 끝나길 기다림', flush=True)
        with file_lock('item_coupang', wait=1800):
            print('방금 끝난 확인 결과를 씀', flush=True)
        return
    try:
        run()
    finally:
        lk.__exit__(None, None, None)


def run():
    d = collect()
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    tmp = CACHE + '.tmp'
    json.dump(d, open(tmp, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    os.replace(tmp, CACHE)
    import upload_board as ub  # 다른 채널 줄과 같이 올린다(혼자 올리면 upload_board.py 가 지운다)
    ub.push(ub.token(), ub.board())
    print(f"올림: 게시물 {len(d['posts'])}개, 못 읽음 {len(d['notes'])}", flush=True)


if __name__ == '__main__':
    main()
