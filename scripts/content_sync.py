#!/usr/bin/env python3
"""«콘텐츠» 메뉴(체험단·Shorts·블로그)가 읽는 자료를 받아 Supabase 에 넣는다(0090).

  blog       네이버 블로그 방문자·누적 방문자·이웃·글 수 → blog_stats (로그인 없음)
  revenue    네이버 브랜드커넥트 쇼핑/여행 커넥트 실적, 최근 7일 → blog_revenue
  campaigns  드라이브 «쇼츠/체험단_관리_리스트.xlsx» → campaigns (엑셀이 원본, 통째로 맞춘다)
  all        셋 다(기본)
  install    이 맥 launchd «com.ssh.hycapital.content» 를 깐다 — 매일 09:20·21:20 all

  /usr/bin/python3 scripts/content_sync.py
  /usr/bin/python3 scripts/content_sync.py blog --dry      # 넣지 않고 찍기만

blog 는 GitHub Actions «매일 동기화»도 돌린다 — 맥이 꺼져 있어도 방문자 줄이 빠지지 않게.
공개 방문자 그래프가 최근 5일만 주므로 닷새 넘게 안 돌면 그 사이는 빈다.
revenue·campaigns 는 이 맥에서만 된다(Orca 블로그 프로필 로그인, 드라이브 폴더).

【로그인】 ypp_shorts.login()(키체인·AUTO_PASSWORD) → 안 되면 Orca «HY CAPITAL» 프로필의 앱 탭에서
  Supabase 세션 토큰을 읽는다. 이 맥 env.local.json 은 데모 계정이라 틀린다(2026-12-07).
【수익】 블로그 프로필은 블로그 프로젝트(fit_check·blog) 것이다. 사용자가 «수익 리포트 읽기만»
  허락했다(2026-12-09) — 새 탭을 열어 실적 API 만 읽고 그 탭만 닫는다. 아무것도 누르지 않는다.
  예상 수익은 주문 기준이다. 정산은 구매확정 뒤 매월 22일 확정(브랜드커넥트 «정산 관리»).
【엑셀】 brew python 은 expat 이 깨져 있어 ElementTree 를 안 쓰고 정규식으로 읽는다.
  드라이브 폴더 이름은 NFD 로 저장된 것이 있어 NFC 로 맞춰 찾는다.
"""
import argparse
import ctypes
import glob
import html
import io
import json
import os
import re
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.request as u
import zipfile
from datetime import date, datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from daily_slack import ANON, URL  # noqa: E402
from ypp_shorts import login, user_id  # noqa: E402

KST = timezone(timedelta(hours=9))
ORCA = '/Applications/Orca.app/Contents/Resources/bin/orca'

# 앱 «블로그» 탭 순서. profile = Orca 프로필 라벨 앞부분(맥마다 id 가 달라 라벨로 찾는다),
# space = 브랜드커넥트 크리에이터 스페이스 id (각 블로그 프로젝트 references/affiliate*.md).
BLOGS = [
    {'id': 'fit_check', 'profile': '네이버 블로그 패션', 'space': '1023348147189792'},
    {'id': 'ssh6582', 'profile': '네이버 블로그 여행', 'space': '1023336214054752'},
]
APP_PROFILE = 'HY CAPITAL'
APP_URL = 'https://hy-capital.vercel.app/'
SESSION_KEY = 'sb-rbksmjnfaqglnzypgxqa-auth-token'
SHEET = ('쇼츠', '체험단_관리_리스트.xlsx')
SHEET_NAME = '체험단 관리 리스트'
LABEL = 'com.ssh.hycapital.content'

_TOKEN = {}


def today():
    return datetime.now(KST).date()


# ── Supabase ─────────────────────────────────────────────
def token():
    if 'v' not in _TOKEN:
        t = login()
        if not t and os.environ.get('GITHUB_ACTIONS'):
            raise RuntimeError('앱 로그인 실패 — 시크릿 AUTO_EMAIL·AUTO_PASSWORD 확인')
        _TOKEN['v'] = t or app_tab_token()
    return _TOKEN['v']


def rest(path, method='GET', body=None, prefer='return=minimal'):
    req = u.Request(URL + '/rest/v1/' + path, method=method,
                    data=json.dumps(body).encode() if body is not None else None,
                    headers={'apikey': ANON, 'Authorization': f'Bearer {token()}',
                             'Content-Type': 'application/json', 'Prefer': prefer})
    try:
        raw = u.urlopen(req, timeout=60).read()
    except urllib.error.HTTPError as e:
        if e.code == 404:
            raise RuntimeError(f'{path.split("?")[0]} 표가 없다 — '
                               'supabase/migrations/0090_content_hub.sql 을 먼저 실행한다.')
        raise RuntimeError(f'{method} {path.split("?")[0]} → {e.code} {e.read().decode()[:200]}')
    return json.loads(raw) if raw else None


def upsert(table, rows, key):
    """한 번에 올리는 줄들은 열이 같아야 한다(PostgREST) — 열 묶음별로 나눠 올린다."""
    uid = user_id(token())
    groups = {}
    for r in rows:
        r = dict(r, user_id=uid)
        groups.setdefault(tuple(sorted(r)), []).append(r)
    for g in groups.values():
        rest(f'{table}?on_conflict={key}', 'POST', g,
             'resolution=merge-duplicates,return=minimal')


# ── Orca ─────────────────────────────────────────────────
def orca(*args):
    p = subprocess.run([ORCA, *args, '--json'], capture_output=True, text=True, timeout=300)
    try:
        d = json.loads(p.stdout)
    except ValueError:
        raise RuntimeError(f'Orca 가 안 열려 있다 — {(p.stderr or p.stdout).strip()[:200]}')
    if not d.get('ok'):
        raise RuntimeError(f"Orca: {d.get('error', {}).get('message') or d}")
    return d.get('result')


def orca_eval(page, js):
    for t in range(3):
        try:
            r = orca('eval', '--page', page, '--expression', js)
            return r.get('result') if isinstance(r, dict) and 'result' in r else r
        except RuntimeError as e:  # 탭이 막 열렸거나 저절로 새로고침되면 잠깐 뒤 다시
            if t == 2 or ('Timed out' not in str(e) and 'navigat' not in str(e)):
                raise
            time.sleep(5)


def profile(prefix):
    for p in orca('tab', 'profile', 'list')['profiles']:
        if (p.get('label') or '').startswith(prefix):
            return p['id']
    raise RuntimeError(f'Orca 프로필 «{prefix}…» 가 없다')


def open_tab(url, prof):
    page = orca('tab', 'create', '--url', url, '--profile', prof)['browserPageId']
    try:
        orca('wait', '--page', page, '--load', 'load')
    except RuntimeError:
        pass
    return page


def close_tab(page):
    try:
        orca('tab', 'close', '--page', page)
    except RuntimeError:
        pass


def app_tab_token():
    """앱(hy-capital.vercel.app) 탭의 Supabase 세션 토큰. 만료됐으면 탭을 다시 열어 앱이 새로 받게 한다.
    refresh 토큰은 쓰지 않는다 — 앱과 같이 쓰면 한쪽이 로그아웃된다."""
    page = open_tab(APP_URL, profile(APP_PROFILE))
    try:
        for _ in range(3):
            time.sleep(6)
            s = orca_eval(page, f'localStorage[{json.dumps(SESSION_KEY)}]||""')
            if s:
                d = json.loads(s)
                if d.get('expires_at', 0) > time.time() + 300:
                    return d['access_token']
            orca('goto', '--page', page, '--url', APP_URL)
        raise RuntimeError('앱 탭에 로그인 토큰이 없다 — Orca «HY CAPITAL» 프로필에서 '
                           'hy-capital.vercel.app 에 로그인해 둔다.')
    finally:
        close_tab(page)


# ── 블로그 방문자 ────────────────────────────────────────
def fetch(url, referer):
    req = u.Request(url, headers={'Referer': referer, 'User-Agent': 'Mozilla/5.0'})
    return u.urlopen(req, timeout=30).read().decode('utf-8')


def naver_json(url):
    t = fetch(url, 'https://m.blog.naver.com/')
    return json.loads(t.split('\n', 1)[1] if t.startswith(")]}'") else t)['result']


def blog(dry):
    day_rows, snap_rows = [], []
    for b in BLOGS:
        bid = b['id']
        xml = fetch(f'https://blog.naver.com/NVisitorgp4Ajax.naver?blogId={bid}',
                    'https://blog.naver.com/')
        days = re.findall(r'<visitorcnt id="(\d{8})" cnt="(\d+)"', xml)
        info = naver_json(f'https://m.blog.naver.com/rego/BlogInfo.naver?blogId={bid}')
        cats = naver_json(f'https://m.blog.naver.com/api/blogs/{bid}/category-list')
        for d, c in days:
            day_rows.append({'blog': bid, 'day': f'{d[:4]}-{d[4:6]}-{d[6:]}',
                             'visitors': int(c)})
        snap = {'blog': bid, 'day': today().isoformat(),
                'visitors': int(info.get('dayVisitorCount') or 0),
                'total_visitors': int(info.get('totalVisitorCount') or 0),
                'neighbors': int(info.get('subscriberCount') or 0),
                'posts': int(cats.get('mylogPostCount') or 0)}
        snap_rows.append(snap)
        recent = ' '.join(f'{d[4:6]}/{d[6:]} {int(c):,}' for d, c in days)
        print(f"  {bid}: {recent} · 누적 {snap['total_visitors']:,} · "
              f"이웃 {snap['neighbors']:,} · 글 {snap['posts']:,}")
    if dry:
        return
    # 지난날은 방문자만 고치고(이웃·글 수는 그날 읽은 값을 지킨다), 오늘 줄은 통째로.
    upsert('blog_stats', day_rows, 'user_id,blog,day')
    upsert('blog_stats', snap_rows, 'user_id,blog,day')
    print(f'  blog_stats {len(day_rows)}줄 + 오늘 {len(snap_rows)}줄')


# ── 블로그 수익(브랜드커넥트) ────────────────────────────
REVENUE_JS = r'''(async()=>{
const S=__SPACE__,D=__DAYS__,G='https://gw-brandconnect.naver.com';
const o={credentials:'include',headers:{'Accept':'application/json','X-Space-Id':S}};
const g=async p=>{try{const r=await fetch(G+p,o);return r.status==200?await r.json():{_err:r.status}}catch(e){return {_err:String(e)}}};
const shop=[];for(const d of D)shop.push([d,await g('/affiliate/query/sales-performances/summary?startDate='+d+'&endDate='+d)]);
const travel=await g('/affiliate/query/connect-performances/chart?summaryPeriodType=CUSTOM&chartPeriodType=DAILY&startDate='+D[0]+'&endDate='+D[D.length-1]);
return JSON.stringify({shop,travel})})()'''


def revenue(dry, days=7):
    # 실적은 하루 늦게 붙는다(«최근 업데이트»가 어제) — 어제까지 7일. 늦게 잡히는 주문·취소도 다시 받는다.
    ds = [(today() - timedelta(days=i)).isoformat() for i in range(days, 0, -1)]
    rows, failed = [], []
    from orca_lock import profile_lock  # 같은 프로필을 다른 작업(핑펜 예약 목록 등)과 동시에 열지 않는다
    for b in BLOGS:
        page = None
        try:
            prof = profile(b['profile'])
            with profile_lock(prof):
                try:
                    page = open_tab(f"https://brandconnect.naver.com/{b['space']}/affiliate/sales-dashboard", prof)
                    time.sleep(3)
                    js = REVENUE_JS.replace('__SPACE__', json.dumps(b['space'])).replace('__DAYS__', json.dumps(ds))
                    d = json.loads(orca_eval(page, js))
                finally:
                    if page:
                        close_tab(page)
        except RuntimeError as e:  # orca_lock.Busy 도 RuntimeError
            failed.append(f"{b['id']}: {e}")
            continue
        errs = [x[1]['_err'] for x in d['shop'] if '_err' in x[1]] + \
               ([d['travel']['_err']] if '_err' in d['travel'] else [])
        if errs:
            failed.append(f"{b['id']}: 브랜드커넥트 {errs[0]} — 그 블로그 프로필에서 네이버 로그인이 풀렸다")
            continue
        for day, s in d['shop']:
            rows.append({'blog': b['id'], 'day': day, 'source': '쇼핑커넥트',
                         'clicks': s.get('accessCnt') or 0, 'orders': s.get('productOrderCnt') or 0,
                         'sales': s.get('salesAmount') or 0, 'commission': s.get('commissionAmount') or 0})
        for c in d['travel'].get('chart') or []:
            rows.append({'blog': b['id'], 'day': c['startDate'], 'source': '여행커넥트',
                         'clicks': c.get('clickCount') or 0, 'orders': c.get('orderCount') or 0,
                         'sales': c.get('salesAmount') or 0, 'commission': c.get('commissionAmount') or 0})
        mine = [r for r in rows if r['blog'] == b['id']]
        print(f"  {b['id']}: {ds[0]}~{ds[-1]} 클릭 {sum(r['clicks'] for r in mine):,} · "
              f"주문 {sum(r['orders'] for r in mine):,} · 예상 수익 {sum(r['commission'] for r in mine):,.0f}원")
    if rows and not dry:
        upsert('blog_revenue', rows, 'user_id,blog,day,source')
        print(f'  blog_revenue {len(rows)}줄')
    if failed:
        raise RuntimeError(' / '.join(failed))


# ── 체험단(드라이브 엑셀) ────────────────────────────────
def nfc_join(base, *names):
    """드라이브 폴더·파일 이름이 NFD 로 저장된 것이 있다 — NFC 로 맞춰 찾는다."""
    p = base
    for n in names:
        want = unicodedata.normalize('NFC', n)
        hit = [x for x in os.listdir(p) if unicodedata.normalize('NFC', x) == want]
        if not hit:
            raise RuntimeError(f'드라이브에 «{n}» 이 없다 ({p})')
        p = os.path.join(p, hit[0])
    return p


def sheet_path():
    for acct in glob.glob(os.path.expanduser('~/Library/CloudStorage/GoogleDrive-*')):
        try:
            return nfc_join(acct, '내 드라이브', *SHEET)
        except (RuntimeError, OSError):
            continue
    # 2026-12-28 «쇼츠» 폴더가 «결혼» 밑으로 옮겨져 새로고침이 멈췄다 — 정해진 자리에 없으면 두 단계 아래까지 이름으로 찾는다.
    want = unicodedata.normalize('NFC', SHEET[-1])
    for acct in glob.glob(os.path.expanduser('~/Library/CloudStorage/GoogleDrive-*')):
        root = os.path.join(acct, '내 드라이브')
        for pat in ('*', '*/*', '*/*/*'):
            for f in glob.glob(os.path.join(root, pat)):
                if unicodedata.normalize('NFC', os.path.basename(f)) == want:
                    return f
    raise RuntimeError('드라이브 «내 드라이브/쇼츠/체험단_관리_리스트.xlsx» 를 못 찾았다')


def allow_download():
    """드라이브가 맥에서 비운(온라인에만 있는) 파일을 읽을 때 내려받게 한다.

    launchd 로 도는 프로세스는 이게 꺼져 있어, 비워진 엑셀을 열면 «[Errno 11] Resource deadlock avoided» 가 났다(2026-12-27).
    setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_ON)
    """
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.setiopolicy_np(3, 0, 2) != 0:
        print(f'  내려받기 허용 못 함: {os.strerror(ctypes.get_errno())}')


def _text(s):
    return html.unescape(''.join(re.findall(r'<t[^>]*>(.*?)</t>', s, re.S)))


def xlsx_rows(data, name):
    """시트 name 의 줄들 → [(행 번호, {열: (값, 수식)})]."""
    z = zipfile.ZipFile(io.BytesIO(data))
    ss = []
    if 'xl/sharedStrings.xml' in z.namelist():
        ss = [_text(si) for si in re.findall(r'<si>(.*?)</si>', z.read('xl/sharedStrings.xml').decode(), re.S)]
    wb = z.read('xl/workbook.xml').decode()
    rid = re.search(r'<sheet [^>]*name="%s"[^>]*r:id="([^"]+)"' % re.escape(html.escape(name, quote=False)), wb)
    target = 'worksheets/sheet1.xml'
    if rid:
        rels = z.read('xl/_rels/workbook.xml.rels').decode()
        m = re.search(r'<Relationship [^>]*Id="%s"[^>]*Target="([^"]+)"' % rid.group(1), rels) or \
            re.search(r'<Relationship [^>]*Target="([^"]+)"[^>]*Id="%s"' % rid.group(1), rels)
        if m:
            target = m.group(1).lstrip('/').replace('xl/', '', 1)
    xml = z.read('xl/' + target).decode()
    out = []
    for rn, body in re.findall(r'<row [^>]*?r="(\d+)"[^>]*>(.*?)</row>', xml, re.S):
        cells = {}
        for col, attrs, inner in re.findall(r'<c r="([A-Z]+)\d+"([^>]*?)(?:/>|>(.*?)</c>)', body, re.S):
            t = re.search(r't="(\w+)"', attrs)
            t = t.group(1) if t else ''
            v = re.search(r'<v>(.*?)</v>', inner or '', re.S)
            v = html.unescape(v.group(1)) if v else None
            f = re.search(r'<f[^>/]*>(.*?)</f>', inner or '', re.S)
            f = html.unescape(f.group(1)) if f else None
            if t == 's' and v is not None:
                v = ss[int(v)]
            elif t == 'inlineStr':
                v = _text(inner or '')
            cells[col] = (v, f)
        out.append((int(rn), cells))
    return out


def _day(v):
    """엑셀 날짜 일련번호(46363 = 2026-12-07) 또는 «2026-12-07» → ISO 날짜."""
    if not v:
        return None
    try:
        return (date(1899, 12, 30) + timedelta(days=int(float(v)))).isoformat()
    except ValueError:
        m = re.match(r'(\d{4})-(\d{2})-(\d{2})', v)
        return m.group(0) if m else None


def _num(v):
    try:
        return float(v) if v not in (None, '') else None
    except ValueError:
        return None


def campaigns(dry):
    allow_download()
    path = sheet_path()
    with open(path, 'rb') as fh:  # cp·find 는 File Provider 에서 멈출 때가 있다 — 바로 읽는다
        data = fh.read()
    rows, started = [], False
    for _, c in xlsx_rows(data, SHEET_NAME):
        val = {k: (v[0].strip() if isinstance(v[0], str) else v[0]) for k, v in c.items()}
        a = val.get('A') or ''
        if a == 'No.':
            started = True
            continue
        if not started:
            continue
        if a.startswith('합계'):
            break
        if not val.get('C'):  # 빈 칸(No.만 있는 줄)
            continue
        link = re.search(r'HYPERLINK\("([^"]+)"', (c.get('Q') or (None, None))[1] or '')
        rows.append({
            'no': int(float(a)), 'platform': val.get('B'), 'title': val['C'],
            'offer': val.get('D'), 'amount': _num(val.get('E')), 'kind': val.get('F'),
            'channel': val.get('G'), 'announced_on': _day(val.get('H')),
            'receipt': val.get('I'), 'received_on': _day(val.get('J')),
            'due_on': _day(val.get('K')), 'review': val.get('M'),
            'uploaded_on': _day(val.get('N')), 'memo': val.get('P'),
            'url': link.group(1) if link else None,
            'synced_at': datetime.now(timezone.utc).isoformat(),
        })
    todo = [r for r in rows if r['review'] != '업로드완료']
    print(f'  체험단 {len(rows)}건 (진행 {len(todo)} · 완료 {len(rows) - len(todo)}) ← {os.path.basename(path)}')
    if dry:
        for r in rows:
            print(f"    {r['no']:>3} {r['platform'] or '-'} | {r['title']} | 마감 {r['due_on'] or '-'} | {r['review'] or '-'}")
        return
    if not rows:
        raise RuntimeError('엑셀에서 체험단 줄을 못 읽었다 — 머리줄(No.)·합계 줄이 바뀌었는지 본다')
    upsert('campaigns', rows, 'user_id,no')
    keep = ','.join(str(r['no']) for r in rows)
    rest(f'campaigns?no=not.in.({keep})', 'DELETE')  # 엑셀에서 지운 줄
    print(f'  campaigns {len(rows)}줄 맞춤')


# ── launchd ──────────────────────────────────────────────
PLIST = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>{label}</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/python3</string>
    <string>{script}</string>
  </array>
  <key>StartCalendarInterval</key><array>
    <dict><key>Hour</key><integer>9</integer><key>Minute</key><integer>20</integer></dict>
    <dict><key>Hour</key><integer>21</integer><key>Minute</key><integer>20</integer></dict>
  </array>
  <key>StandardOutPath</key><string>{log}</string>
  <key>StandardErrorPath</key><string>{log}</string>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/Applications/Orca.app/Contents/Resources/bin:/usr/bin:/bin</string>
    <key>PYTHONIOENCODING</key><string>utf-8</string>
  </dict>
</dict></plist>
'''


def install():
    path = os.path.expanduser(f'~/Library/LaunchAgents/{LABEL}.plist')
    with open(path, 'w') as fh:
        fh.write(PLIST.format(label=LABEL, script=os.path.abspath(__file__),
                              log=os.path.expanduser('~/Library/Logs/hy_capital_content.log')))
    dom = f'gui/{os.getuid()}'
    subprocess.run(['launchctl', 'bootout', f'{dom}/{LABEL}'], capture_output=True)
    subprocess.run(['launchctl', 'bootstrap', dom, path], check=True)
    print(f'깔았다: {path} — 매일 09:20·21:20. 멈추기: launchctl bootout {dom}/{LABEL}')


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('step', nargs='?', default='all',
                   choices=['all', 'blog', 'revenue', 'campaigns', 'install'])
    p.add_argument('--dry', action='store_true', help='넣지 않고 찍기만')
    a = p.parse_args()
    if a.step == 'install':
        install()
        return
    print(datetime.now(KST).strftime('%Y-%m-%d %H:%M'), a.step)
    steps = ['blog', 'revenue', 'campaigns'] if a.step == 'all' else [a.step]
    failed = []
    for s in steps:  # 한 곳이 죽어도 나머지는 돌린다
        print(f'[{s}]')
        try:
            globals()[s](a.dry)
        except Exception as e:  # noqa: BLE001
            failed.append(s)
            print(f'  실패: {e}')
    if failed:
        sys.exit(f"실패: {', '.join(failed)}")


if __name__ == '__main__':
    main()
