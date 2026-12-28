#!/usr/bin/env python3
"""채널별 예약 현황을 앱(Shorts → 예약)에 올리고, 앱에서 누른 버튼(예약대로 올리기·지금 공개·시간 옮기기)을 실행한다.

2026-12-09 사용자: «맨날 물어보기 귀찮아 죽겠는데 shorts에 정치실검 상세 클릭해서 예약 뭐뭐 걸려있는지 볼 수 있게 …
바로 갈지 … 예약 시간 옮기게». 예약은 맥에만 있어서(업로드_일정.json · launchd 시한 작업 · Orca 자동화) 맥이 올린다.

- 읽기는 아침 8시 슬랙 공유(upload_share.py)와 같은 함수를 쓴다. 채널 하나당 upload_board 한 줄.
  today_lines = 슬랙과 같은 오늘 줄, items = 오늘부터 14일 안에 걸린 칸.
- 버튼: upload_commands 의 '대기' 줄을 오래된 것부터 하나씩 <프로젝트>/scripts/app_action.py 로 넘긴다.
  그 파일이 있는 채널(정치실검=기사)은 컨펌 대기 편까지, YT_PROFILES 채널은 유튜브에 예약된 영상의 지금 공개·시간 옮기기만
  (yt_studio_action.py). 3시간 넘게 '대기'면 맥이 꺼져 있던 것이라 실행하지 않는다.
- launchd com.hwan02.hy-capital.upload-board 가 1분마다 돈다(KeepAlive + ThrottleInterval 30 — 5분 돌고 끝나면 바로 다시 뜬다.
  StartInterval 만이면 끝난 뒤 60초 동안 새로고침 요청을 아무도 안 봤다, 2026-12-20). 현황은 5분마다, 버튼을 실행한 뒤엔 바로 올린다.
- 앱 콘텐츠 탭의 새로고침을 누르면 upload_commands('콘텐츠', 'sync', 'quick:<탭>')가 쌓인다 → 업로드_일정.json 들과
  그 탭 원본만(블로그 탭은 방문자, Shorts 탭은 유튜브 구독자 yt_public.py·최근 영상 ypp_auto.py --latest) 다시 읽어 바로 올린다. ref 'quick'은 전부
  (2026-12-11 «새로고침하면 최신 정보 가져올 수 없어?», 12-16 «전체가 다 새로고침되는거 같은데 해당 탭이 아니라??»). 한 번 돌 때 5분 동안
  3초마다 요청을 봐서 몇 초 안에 뜬다. '실제 상태 확인'은 Orca 로그인 프로필로 쿠팡 조회수·핑펜 예약 목록·
  블로그 수익을 읽어 올린다 — 항목별('deep:coupang' 등) 또는 전체('deep', 나란히)를 따로 띄운 프로세스
  (--deep <id> <항목,...>)가 한다. 같은 프로필은 orca_lock 으로 한 번에 하나만 연다(2026-12-13).

    python3 scripts/upload_board.py            # 버튼 처리 + (5분마다) 현황 올리기
    python3 scripts/upload_board.py --once     # 쌓인 요청만 처리하고 끝(upload_watch.py 가 부른다)
    python3 scripts/upload_board.py --sync     # 지금 현황만 올리기
    python3 scripts/upload_board.py --dry      # 올리지 않고 현황 JSON 만 보기

로그인은 ypp_shorts.login (키체인 hy-capital-app + AUTO_EMAIL).
"""
import datetime
import json
import os
import re
import subprocess
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import upload_share as us  # noqa: E402
import ypp_shorts as yp  # noqa: E402

DAYS = 14
EXPIRE = datetime.timedelta(hours=3)
STAMP = os.path.expanduser('~/.cache/hy-capital/upload_board_synced.txt')
PY = '/opt/homebrew/bin/python3'
YT_ID = re.compile(r'^[A-Za-z0-9_-]{11}$')
EP = re.compile(r'^n\d+$')
# 아침 슬랙 공유(upload_share.CHANNELS)에는 없는 블로그. 앱 «걸린 예약»에만 보인다(2026-12-09 «shorts나 블로그»).
# 핑펜(blog)은 컨펌 흐름(글/컨펌/*.json)을 아직 한 번도 안 써서 뺐다. 쓰기 시작하면 여기에 넣는다.
BLOGS = [
    dict(key='fit_check', name='핏체크 블로그', plat='네이버 블로그', main='naver_blog', slots=['08:00', '14:00', '20:00'],
         per_day=3, files=[us.P + 'fit_check/업로드_일정.json'], dirs=['fit_check'], jobs=[],
         post_url='https://blog.naver.com/fit_check/'),
    # 핑펜은 예약이 네이버 '예약 발행' 목록에만 있다 → pingpen_refresh()가 1시간마다 읽어 캐시 파일로 둔다(2026-12-09 «핑펜 걸린 예약 왜 안보여»)
    dict(key='blog', name='핑펜 블로그', plat='네이버 블로그', main='naver_blog', slots=['08:00'], per_day=None,
         files=['~/.cache/hy-capital/pingpen_schedule.json'], dirs=['blog'], jobs=[],
         post_url='https://blog.naver.com/ssh6582/'),
]
PINGPEN = os.path.expanduser('~/.cache/hy-capital/pingpen_schedule.json')
PINGPEN_EVERY = datetime.timedelta(minutes=60)


PINGPEN_PROFILE = '네이버 블로그 여행'  # 핑펜(ssh6582) 네이버 로그인 프로필. 블로그 수익(content_sync revenue)도 이 프로필을 쓴다
ORCA_BIN = '/Applications/Orca.app/Contents/Resources/bin/orca'


def _orca(*args, timeout=60):
    r = subprocess.run([ORCA_BIN, *args, '--json'], capture_output=True, text=True, timeout=timeout)
    try:
        d = json.loads(r.stdout or '{}')
    except json.JSONDecodeError:
        d = {}
    return d.get('result') or {}, (r.stdout or r.stderr)[:200]


def orca_profile(prefix):
    for p in _orca('tab', 'profile', 'list')[0].get('profiles', []):
        if (p.get('label') or '').startswith(prefix):
            return p['id']
    raise RuntimeError(f'Orca 프로필 «{prefix}…» 이 없음')


def pingpen_rss():
    """핑펜 RSS 최근 공개 글 [{log, title, at}] — 로그인 없음."""
    from email.utils import parsedate_to_datetime
    s = yp.u.urlopen(yp.u.Request('https://rss.blog.naver.com/ssh6582.xml', headers={'User-Agent': 'Mozilla/5.0'}),
                     timeout=20).read().decode('utf-8', 'ignore')
    out = []
    for it in re.findall(r'<item>(.*?)</item>', s, re.S):
        t = re.search(r'<title>(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?</title>', it, re.S).group(1).strip()
        log = re.search(r'/(\d{9,})', re.search(r'<link>(.*?)</link>', it).group(1)).group(1)
        out.append({'log': log, 'title': t, 'at': parsedate_to_datetime(re.search(r'<pubDate>(.*?)</pubDate>', it).group(1))})
    return out


def pingpen_resv(prof):
    """네이버 '예약 발행' 목록 [(제목, 'YYYY.MM.DD HH:MM')]. 블로그 프로필로 글쓰기 탭을 열어 읽고 닫는다(아무것도 저장 안 함).
    옛 blog/글/카드원본/check_posts.py resv_list 를 옮겨 왔다 — 그 파일이 blog 저장소에서 빠져(12/12) 핑펜 읽기가 계속 실패했다."""
    r, raw = _orca('tab', 'create', '--url', 'https://blog.naver.com/ssh6582/postwrite', '--profile', prof)
    page = r.get('browserPageId')
    if not page:
        raise RuntimeError('탭 못 엶: ' + raw)
    try:
        import time
        time.sleep(9)
        js = """(async () => { const s = (ms) => new Promise(r => setTimeout(r, ms));
          const c = document.querySelector('.se-popup-alert button.se-popup-button-cancel'); if (c && c.offsetParent) { c.click(); await s(500); }
          const b = document.querySelector('button.reserve_btn__Yc1V8'); if (!b) return 'NOLOGIN ' + location.href; b.click(); await s(1800);
          return JSON.stringify([...document.querySelectorAll('li.item__k1QHQ')].map(l => l.innerText.replace(/\\s+/g, ' ').trim())); })()"""
        res = str(_orca('eval', '--page', page, '--expression', js)[0].get('result') or '')
        if not res.startswith('['):
            raise RuntimeError('예약 목록 못 읽음(로그인 확인): ' + res[:200])
        items = []
        for line in json.loads(res):
            m = re.search(r'(.*)\s(\d{4}\.\d{2}\.\d{2} \d{2}:\d{2})$', line)
            if m:
                items.append((m.group(1).strip(), m.group(2)))
        return items
    finally:
        _orca('tab', 'close', '--page', page, timeout=30)


def pingpen_refresh(force=False):
    """핑펜 예약 목록(블로그 Orca 프로필 탭을 잠깐 열고 닫음) + RSS 최근 공개 글 → 캐시 파일. 로그인이 풀렸으면 앞 목록을 두고 메모만 단다.
    force(앱 «핑펜 예약» 확인)면 프로필이 비길 기다리고, 1시간마다 도는 읽기는 프로필을 누가 쓰는 중이면 건너뛴다."""
    from orca_lock import Busy, profile_lock
    try:
        old = json.load(open(PINGPEN, encoding='utf-8'))
    except Exception:  # noqa: BLE001
        old = {}
    last = old.get('checked_at', '')
    if not force and last and now_kst() - datetime.datetime.fromisoformat(last) < PINGPEN_EVERY:
        return
    eps, notes = [], []
    try:
        for x in pingpen_rss()[:20]:
            at = x['at'].astimezone(us.KST).replace(tzinfo=None)
            eps.append({'slot': f'{at:%Y-%m-%d %H:%M}', 'video': x['log'], 'title': x['title'], 'platform': 'naver_blog'})
    except Exception as ex:  # noqa: BLE001
        notes.append(f'{now_kst():%Y-%m-%d} RSS를 못 읽음: {ex}')
    try:
        prof = orca_profile(PINGPEN_PROFILE)
        with profile_lock(prof, wait=900 if force else 0):
            resv = pingpen_resv(prof)
        for title, when in resv:
            eps.append({'slot': when.replace('.', '-'), 'title': title, 'platform': 'naver_blog', 'status': '예약'})
    except Busy:
        if not force:
            return  # 다음 실행 때 다시
        notes.append(f'{now_kst():%Y-%m-%d} 블로그 프로필을 다른 작업이 오래 써서 예약 목록을 못 읽음')
        eps += [e for e in old.get('episodes', []) if e.get('status') == '예약']
    except Exception as ex:  # noqa: BLE001
        msg = '네이버 로그인이 풀려 예약 목록을 못 읽음(핑펜 블로그 프로필에서 다시 로그인)' if 'NOLOGIN' in str(ex) else f'예약 목록을 못 읽음: {ex}'
        notes.append(f'{now_kst():%Y-%m-%d} {msg}')
        eps += [e for e in old.get('episodes', []) if e.get('status') == '예약']
    os.makedirs(os.path.dirname(PINGPEN), exist_ok=True)
    tmp = PINGPEN + '.tmp'
    json.dump({'slots': ['08:00'], 'episodes': sorted(eps, key=lambda e: e['slot']), 'notes': notes,
               'checked_at': now_kst().isoformat()}, open(tmp, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    os.replace(tmp, PINGPEN)


# 채널별 드라이브 폴더(내 드라이브 아래). 플랫폼별로 나뉜 채널은 (경로, 플랫폼들). 앱에서 유튜브 계정 없이도 영상을 보게(2026-12-09
# 사용자: «내가 그 유튜브 계정 아니면 예약은 못 보니까 드라이브 폴더링크까지 걸어줘»).
# 2026-12-22 주인 드라이브 정리: 콘텐츠/{유튜브(릴스),인스타툰,블로그,쿠팡파트너스}/ 아래로 옮김
DRIVE_ROOTS = {
    '쇼츠': [('콘텐츠/유튜브(릴스)/아이돌', None)], '동물': [('콘텐츠/유튜브(릴스)/동물', None)], '주식이슈': [('콘텐츠/유튜브(릴스)/불개미', None)], '인스타툰': [('콘텐츠/인스타툰/월천베리', None)],
    '시니어건강': [('콘텐츠/유튜브(릴스)/시니어건강', None)], '기사': [('콘텐츠/유튜브(릴스)/정치실검/유튜브', ('youtube',)), ('콘텐츠/유튜브(릴스)/정치실검/인스타', ('instagram', 'threads'))],
    '월천스님': [('콘텐츠/유튜브(릴스)/스님', None)], '30일동안키즈유튜브': [('콘텐츠/유튜브(릴스)/이나', None)], 'ani': [('콘텐츠/유튜브(릴스)/드라마/사람시세', None)],
    '사실은요': [('콘텐츠/유튜브(릴스)/사실은요', None)], '남자아이돌': [('콘텐츠/유튜브(릴스)/남자아이돌', None)],
    'fit_check': [('콘텐츠/블로그/fit_check', None)], 'blog': [('콘텐츠/블로그/ssh6582', None)],
}
FOLDER = 'https://drive.google.com/drive/folders/'
# 유튜브에 이미 예약된 영상의 '지금 공개'·'시간 옮기기'는 채널 전용 Orca 프로필로 yt_studio_action.py 가 한다(2026-12-09
# 사용자: «바로 공개해줘 이런 버튼 없네 예약시간바꾸는거도»). 프로필은 각 프로젝트 orca_upload 의 PROFILE.
YT_PROFILES = {
    '쇼츠': '6b88ae89-95b6-4d52-828c-dbbaccde1abf', '동물': '7e499831-b4cc-4be1-9f04-eed70e0b4e05',
    '기사': '189042d6-5e4b-42bb-99f3-0cf7f16c0fbb',
    '월천스님': 'd1a1700e-35c8-48b0-9b0e-82012235b3d1',
    '사실은요': 'd1468c6e-8213-4595-9577-b113a664e460',  # 포커스온(남자아이돌)은 Orca 프로필 로그인이 안 돼 버튼 없음(12/15)
}
# 2026-12-09 사용자: «베이비도담 주식불개미 인생이란 사람시세는 빼줘» → 앱 «걸린 예약»에 안 올린다(슬랙 아침 공유는 그대로)
HIDE = {'30일동안키즈유튜브', '주식이슈', '시니어건강', 'ani'}
YT_ACTION = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'yt_studio_action.py')


def drive_folders():
    """DriveFS 메타데이터(읽기 전용)로 '내 드라이브/…' 경로 → (폴더 id, 이름). 드라이브 폴더(CloudStorage)는 건드리지 않는다
    (launchd 에서 열면 macOS 권한 창이 뜰 수 있다). 못 읽으면 빈 값 — 링크만 빠진다."""
    import glob
    import sqlite3
    try:
        db = glob.glob(os.path.expanduser('~/Library/Application Support/Google/DriveFS/[0-9]*/metadata_sqlite_db'))[0]
        con = sqlite3.connect(f'file:{db}?mode=ro', uri=True)
        fs = {sid: (i, t or '') for sid, i, t in con.execute(
            'select stable_id, id, local_title from items where is_folder=1 and trashed=0 and is_tombstone=0')}
        par = {}
        for c, p in con.execute('select item_stable_id, parent_stable_id from stable_parents'):
            par.setdefault(c, p)
        con.close()
    except Exception:  # noqa: BLE001
        return {}
    memo = {}

    def path(sid, depth=0):
        if sid in memo:
            return memo[sid]
        p = par.get(sid)
        up = path(p, depth + 1) if p in fs and depth < 15 else ''
        memo[sid] = (up + '/' if up else '') + fs[sid][1]
        return memo[sid]

    return {path(sid): v for sid, v in fs.items() if not v[0].startswith('local-')}


def _grams(t):
    t = re.sub(r'[^0-9A-Za-z가-힣]', '', t.lower())
    return {t[i:i + 2] for i in range(len(t) - 1)}


def drive_children(folders, ch):
    """채널 폴더 바로 아래 MMDD_ 폴더들: {root: [(이름, id, 날짜들)]}"""
    out = {}
    for root, _ in DRIVE_ROOTS.get(ch['key'], []):
        pre = '내 드라이브/' + root + '/'
        kids = []
        for path, (fid, name) in folders.items():
            if path.startswith(pre) and '/' not in path[len(pre):]:
                m = re.match(r'(\d{2})(\d{2})_', name)
                if m:
                    kids.append((name, fid, (int(m.group(1)), int(m.group(2)))))
        out[root] = kids
    return out


def drive_for(ch, e, folders, kids):
    """그 칸의 드라이브 폴더 (주소, 폴더 이름, 추정 여부). 일정 파일에 적힌 것 → 날짜·제목이 맞는 MMDD_ 폴더 → 채널 폴더."""
    roots = [r for r, plats in DRIVE_ROOTS.get(ch['key'], []) if plats is None or e['platform'] in plats] or \
        [r for r, _ in DRIVE_ROOTS.get(ch['key'], [])][:1]
    if not roots:
        return '', '', False
    days = {((e['at'] - k * us.DAY).month, (e['at'] - k * us.DAY).day): k for k in range(0, 4)}
    want = _grams(e['title'])
    nums = set(re.findall(r'\d+', e['episode']))
    best = None
    for root in roots:
        for name, fid, md in kids.get(root, []):
            if md not in days:
                continue
            slug = name[5:]
            if e['platform'] == ch['main'] and re.search(r'카드뉴스|클립', slug):
                continue
            score = len(want & _grams(re.sub(r'\d+편|쇼츠\d+|^t\d+_|Day\d+_', '', slug)))
            if nums and nums & set(re.findall(r'\d+', slug)):
                score += 5
            if score >= 2 and (best is None or (score, -days[md]) > best[0]):
                best = ((score, -days[md]), fid, name)
    if best:
        return FOLDER + best[1], best[2], True
    rid = folders.get('내 드라이브/' + roots[0], ('', ''))[0]
    return (FOLDER + rid, roots[0].split('/')[-1] + ' 폴더', True) if rid else ('', '', False)


def now_kst():
    return datetime.datetime.now(us.KST).replace(tzinfo=None)


def project_dir(ch):
    return os.path.expanduser(us.P + (ch.get('dirs') or [ch['key']])[0])


def action_script(ch):
    p = os.path.join(project_dir(ch), 'scripts', 'app_action.py')
    return p if os.path.exists(p) else None


def raw_extra(ch):
    """norm()이 버리는 칸(드라이브 폴더·썸네일)을 (시각, 플랫폼)으로 찾게."""
    out = {}
    for p in ch['files']:
        p = os.path.expanduser(p)
        try:
            d = json.load(open(p, encoding='utf-8'))
        except Exception:  # noqa: BLE001
            continue
        for e in (d.get('episodes') or []) + (d.get('videos') or []):
            if isinstance(e, dict):
                n = us.norm(e, ch['main'])
                if n:
                    out.setdefault((n['at'], n['platform']), e)
    return out


def item(ch, e, raw, now, jobs, can_act, folders=None, kids=None):
    st = us.state(e)
    vid = e['video']
    if st == 'failed':
        label = '실패'
    elif st == 'pending':
        label = e['pending'] or e['status'] or '대기'
    else:
        label = '공개' if e['at'] <= now else ('예약됨' if e['platform'] in ('youtube', 'naver_blog') else '게시 예정')
    url = e['url'] or (vid if vid.startswith('http') else (f'https://youtube.com/shorts/{vid}' if YT_ID.match(vid) else ''))
    if not url and vid.isdigit() and ch.get('post_url'):
        url = ch['post_url'] + vid
    r = raw.get((e['at'], e['platform']), {})
    auto = [t for t in us.job_times(jobs, ch['jobs'], e['at'].date(), True) if e['at'] - 240 * us.MIN <= t <= e['at'] + 5 * us.MIN]
    if e['at'].hour < 4:  # 새벽 칸의 시한은 전날 밤일 수 있다
        auto += [t for t in us.job_times(jobs, ch['jobs'], e['at'].date() - us.DAY, True) if t >= e['at'] - 240 * us.MIN]
    auto = [t for t in auto if t >= now - 5 * us.MIN]
    drive, dname, guess = str(r.get('drive_folder') or r.get('drive') or ''), '', False
    if drive and not drive.startswith('http'):
        drive = ''
    if not drive and folders:
        drive, dname, guess = drive_for(ch, e, folders, kids)
    actions, ref = [], ''
    if e['at'] > now - 30 * us.MIN:
        if can_act and st == 'pending' and EP.match(e['episode']) and e['status'] == '컨펌 대기':
            ref, actions = e['episode'], ['confirm', 'publish_now', 'move']
        elif (can_act or ch['key'] in YT_PROFILES) and st == 'ok' and e['platform'] == 'youtube' \
                and YT_ID.match(vid) and e['at'] > now:
            ref, actions = vid, ['publish_now', 'move']
    return {
        'at': f"{e['at']:%Y-%m-%d %H:%M}", 'platform': e['platform'], 'title': e['title'] or e['episode'] or '(제목 없음)',
        'state': st, 'label': label, 'episode': e['episode'], 'video': vid, 'url': url,
        'deadline': e['deadline'] or e['auto_at'], 'auto': f'{min(auto):%m/%d %H:%M}' if auto else '',
        'drive': drive, 'drive_name': dname, 'drive_guess': guess, 'moved_from': e['moved_from'],
        'ref': ref, 'actions': actions,
    }


def board():
    try:
        pingpen_refresh()
    except Exception as ex:  # noqa: BLE001
        print('핑펜 예약 목록 실패:', ex, flush=True)
    now = now_kst()
    today = now.date()
    autos = us.automations() or {}
    jobs = us.launch_jobs()
    folders = drive_folders()
    rows = []
    for i, ch in enumerate(us.CHANNELS + BLOGS):
        if ch['key'] in HIDE:
            continue
        kids = drive_children(folders, ch)
        data = us.load(ch) or {'slots': None, 'per_day': ch['per_day'], 'lead': None, 'entries': [], 'notes': [], 'todo': []}
        try:
            lines = us.channel_rows(ch, data, today, now, now, autos, jobs) + us.note_rows(data['notes'], today)
        except Exception as ex:  # noqa: BLE001
            lines = [f'⚠️ 오늘 줄을 못 만듦: {ex}']
        raw, can = raw_extra(ch), bool(action_script(ch))
        end = datetime.datetime.combine(today + DAYS * us.DAY, datetime.time(23, 59))
        ents = [e for e in data['entries'] if datetime.datetime.combine(today, datetime.time()) <= e['at'] <= end]
        items = sorted((item(ch, e, raw, now, jobs, can, folders, kids) for e in ents), key=lambda x: (x['at'], x['platform']))
        root = DRIVE_ROOTS.get(ch['key'], [('', None)])[0][0]
        rid = folders.get('내 드라이브/' + root, ('', ''))[0] if root else ''
        rows.append({'channel_key': ch['key'], 'channel_name': ch['name'], 'plat': ch['plat'], 'sort': i,
                     'drive_root': FOLDER + rid if rid else '',
                     'today_lines': lines or ['— 오늘 예약 없음'], 'items': items,
                     'synced_at': datetime.datetime.now(datetime.timezone.utc).isoformat()})
    try:  # 쿠팡파트너스 요약(coupang_stats.py 캐시) — 같이 올려야 아래 DELETE 에 안 지워진다(12/10)
        import coupang_stats
        r = coupang_stats.board_row()
        if r:
            rows.append(r)
    except Exception as ex:  # noqa: BLE001
        print('쿠팡 요약 캐시 실패:', ex, flush=True)
    return rows


def token():
    os.environ.setdefault('AUTO_EMAIL', 'demo@hycapital.app')
    t = yp.login()
    if not t:
        sys.exit('앱 로그인 실패 — 키체인 hy-capital-app 비밀번호를 확인')
    return t


def push(t, rows):
    uid = yp.user_id(t)
    for r in rows:
        r['user_id'] = uid
    req = yp.u.Request(yp.URL + '/rest/v1/upload_board?on_conflict=user_id,channel_key', method='POST',
                       data=json.dumps(rows, ensure_ascii=False).encode(),
                       headers={'apikey': yp.ANON, 'Authorization': f'Bearer {t}', 'Content-Type': 'application/json',
                                'Prefer': 'resolution=merge-duplicates,return=minimal'})
    yp.u.urlopen(req, timeout=30).read()
    keep = ','.join('"%s"' % r['channel_key'] for r in rows)  # 뺀 채널의 옛 줄은 지운다
    yp.call('DELETE', '/rest/v1/upload_board?channel_key=not.in.(' + urllib.parse.quote(keep) + ')', t)
    os.makedirs(os.path.dirname(STAMP), exist_ok=True)
    open(STAMP, 'w').write(now_kst().isoformat())


def patch(t, cid, body):
    yp.call('PATCH', '/rest/v1/upload_commands?id=eq.' + urllib.parse.quote(cid), t, body)


def run_sync(t, c):
    patch(t, c['id'], {'status': '실행 중'})
    print(f'{now_kst():%m/%d %H:%M} 체험단 시트 다시 읽기', flush=True)
    try:
        r = subprocess.run(['/usr/bin/python3', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'content_sync.py'),
                            'campaigns'], capture_output=True, text=True, timeout=300, env={**os.environ, 'LANG': 'ko_KR.UTF-8'})
        out, ok = (r.stdout + '\n' + r.stderr).strip(), r.returncode == 0
    except Exception as ex:  # noqa: BLE001
        out, ok = str(ex), False
    print(out[-1000:], flush=True)
    lines = [x.strip() for x in out.splitlines() if x.strip()]
    if not ok:  # 앱은 첫 줄만 보인다 — «[campaigns]» 말고 까닭이 보이게
        lines = [x for x in lines if x.startswith('실패: ')][:1] or lines[-1:]
    patch(t, c['id'], {'status': '완료' if ok else '실패', 'result': '\n'.join(lines[-3:])[:800],
                       'done_at': datetime.datetime.now(datetime.timezone.utc).isoformat()})
    return t


def run_command(t, c):
    utc = datetime.datetime.now(datetime.timezone.utc)
    created = datetime.datetime.fromisoformat(c['created_at'].replace('Z', '+00:00'))
    if utc - created > EXPIRE:
        return patch(t, c['id'], {'status': '실패', 'result': '맥이 꺼져 있던 사이 3시간이 지나 실행하지 않았어요. 다시 눌러 주세요',
                                  'done_at': utc.isoformat()})
    if c['action'] == 'sync' and c['channel_key'] == '체험단':  # 앱 체험단 새로고침 → 드라이브 엑셀 다시 읽기
        return run_sync(t, c)
    ch = next((x for x in us.CHANNELS + BLOGS if x['key'] == c['channel_key']), None)
    script = action_script(ch) if ch else None
    if ch and not script and YT_ID.match(c['ref'] or '') and ch['key'] in YT_PROFILES and c['action'] in ('publish_now', 'move'):
        args = [PY, YT_ACTION, c['action'], c['ref'], '--profile', YT_PROFILES[ch['key']], '--files', ','.join(ch['files'])]
    elif script:
        args = [PY, script, c['action'], c['ref']]
    else:
        return patch(t, c['id'], {'status': '실패', 'result': '이 채널은 앱 버튼을 아직 지원하지 않아요', 'done_at': utc.isoformat()})
    if c.get('new_slot'):
        args += ['--slot', c['new_slot']]
    if c.get('title'):
        args += ['--title', c['title']]
    patch(t, c['id'], {'status': '실행 중'})
    print(f'{now_kst():%m/%d %H:%M} 실행: {c["channel_key"]} {c["action"]} {c["ref"]} {c.get("new_slot") or ""}', flush=True)
    try:
        from orca_lock import profile_lock
        import contextlib
        # 유튜브 스튜디오 버튼은 채널 프로필을 쓴다 — 같은 프로필을 쓰는 쿠팡 조회수(생명의 순간) 등과 겹치지 않게
        with (profile_lock(YT_PROFILES[ch['key']]) if args[1] == YT_ACTION else contextlib.nullcontext()):
            r = subprocess.run(args, cwd=project_dir(ch), capture_output=True, text=True, timeout=3600,
                               env={**os.environ, 'PATH': '/Applications/Orca.app/Contents/Resources/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin',
                                    'LANG': 'ko_KR.UTF-8'})
        out = (r.stdout + '\n' + r.stderr).strip()
        ok = r.returncode in (0, 3)  # 3 = 올리기는 됐고 표지만 실패(orca_upload)
    except subprocess.TimeoutExpired:
        out, ok = '1시간이 지나도 안 끝나 멈췄어요', False
    except Exception as ex:  # noqa: BLE001  '실행 중'으로 남지 않게
        out, ok = f'맥에서 실행을 못 했어요: {ex}', False
    lines = [x for x in out.splitlines() if x.strip()]
    keep = [x for x in lines if x.startswith(('✅', '지금', '  상태', '올리기 실패', '예약', '공개'))] or lines
    print(out[-2000:], flush=True)
    t = token()  # 오래 걸렸으면 토큰이 만료됐을 수 있다
    patch(t, c['id'], {'status': '완료' if ok else '실패', 'result': '\n'.join(keep[-6:])[:1500] or ('끝' if ok else '실패'),
                       'done_at': datetime.datetime.now(datetime.timezone.utc).isoformat()})
    return t


HERE = os.path.dirname(os.path.abspath(__file__))
# 한 번 돌 때 이만큼(초) 앱 요청을 3초마다 더 본다. launchd 는 실행이 «끝난 뒤» 1분쯤 쉬고 다시 띄워서(재 보니 주기 ~105초)
# 짧게 보면 새로고침이 1분 넘게 밀렸다. 5분 보고 끝나면 쉬는 1분만 틈이 된다. 현황 5분 올리기도 이 안에서 한다.
WATCH = 300


def done(t, cid, ok, result):
    patch(t, cid, {'status': '완료' if ok else '실패', 'result': result[:1500],
                   'done_at': datetime.datetime.now(datetime.timezone.utc).isoformat()})


def run_quick(t, c, tab=''):
    """콘텐츠 새로고침(빠름, 로그인 없음): 업로드_일정.json 들 + 누른 탭 원본만 다시 읽어 바로 올린다.
    tab = 'shorts'(유튜브 구독자) · 'blog'(블로그 방문자) · 'coupang'(예약만) · ''(전부, 옛 앱의 'quick').
    2026-12-20부터 앱 Shorts 새로고침은 맥을 거치지 않고 서버(api/yt-channels.js)가 유튜브를 바로 읽는다 — 'shorts' 는 옛 앱 호환."""
    patch(t, c['id'], {'status': '실행 중'})
    print(f'{now_kst():%m/%d %H:%M:%S} 콘텐츠 새로고침 {tab or "전체"}', flush=True)
    read, notes = ['예약'], []
    if tab in ('', 'blog'):
        read.append('블로그')
        try:
            r = subprocess.run(['/usr/bin/python3', os.path.join(HERE, 'content_sync.py'), 'blog'], capture_output=True,
                               text=True, timeout=60, env={**os.environ, 'LANG': 'ko_KR.UTF-8'})
            if r.returncode != 0:
                notes.append('블로그 방문자를 못 읽음')
        except Exception:  # noqa: BLE001
            notes.append('블로그 방문자를 못 읽음')
    if tab in ('', 'shorts'):
        read.append('유튜브 구독자')
        import yt_public  # 구독자(공개 채널 페이지, 2026-12-13)와 최근 영상 조회수(공개 RSS, 12-18)를 나란히 읽는다(12-20)
        # 유튜브 요청은 나란히 보내지 않는다(2026-12-27 봇 확인) — 구독자 다음에 최근 영상
        try:
            _, miss = yt_public.update(t, yp.call)
            if miss:
                notes.append('유튜브 구독자 못 읽음: ' + ', '.join(miss))
        except Exception:  # noqa: BLE001
            notes.append('유튜브 구독자를 못 읽음')
        # 최근 영상은 공개 RSS(503이 잦고 숫자가 늦다) 대신 채널별 로그인 Orca 프로필로 스튜디오에서(2026-12-28 «1로 하자»)
        try:
            from orca_lock import file_lock
            with file_lock('item_ypp', wait=300):  # «Shorts 조회수» 칸과 같은 프로필을 동시에 열지 않게
                r = subprocess.run([PY, os.path.join(HERE, 'ypp_auto.py'), '--latest'], capture_output=True, text=True,
                                   timeout=300)
            miss = [ln.split('— ', 1)[1] for ln in r.stdout.splitlines() if ln.startswith('최근 영상 못 읽음 —')]
            if miss:
                notes.append('최근 영상 못 읽음: ' + ', '.join(miss))
            elif r.returncode != 0:  # 채널별 까닭도 못 남기고 죽었을 때
                print((r.stdout + r.stderr)[-800:], flush=True)
                notes.append('최근 영상 조회수를 못 읽음')
        except Exception:  # noqa: BLE001
            notes.append('최근 영상 조회수를 못 읽음')
    push(t, board())
    done(t, c['id'], True, '\n'.join(['·'.join(read) + ' 최신으로 바꿈'] + notes))


# «실제 상태 확인» 항목(앱 upload_commands ref 'deep:<항목>'). 2026-12-13 사용자: «한 번에 몇 분씩 돌려 너무 오래 걸린다 —
# 항목마다 따로 확인». 항목은 따로 띄운 프로세스가 하나씩 맡고, ref 'deep'(전체)은 세 항목을 나란히 돌려 끝나는 대로 결과 줄을 바꾼다.
# Orca 로그인 프로필은 orca_lock 으로 한 번에 한 작업만 연다(핑펜 예약과 블로그 수익은 «네이버 블로그 여행»을 같이 쓴다).
DEEP_ITEMS = {
    'coupang': '쿠팡 조회수',      # 주식 불개미·생명의 순간·쿠팡파트너스 프로필 — 계정 둘·리포트를 나란히
    'pingpen': '핑펜 예약 목록',    # 네이버 블로그 여행
    'revenue': '블로그 수익',       # 네이버 블로그 패션 → 여행
}


def deep_item(key, env):
    """한 항목 확인. (성공?, 한 줄 메모). 같은 항목이 이미 돌고 있으면 끝나길 기다려 그 결과를 쓴다."""
    from orca_lock import Busy, file_lock
    if key == 'coupang':  # coupang_stats.py 가 스스로 항목 잠금을 잡는다(하루 4번 launchd 와 겹쳐도 한 번만)
        r = subprocess.run([PY, os.path.join(HERE, 'coupang_stats.py')], capture_output=True, text=True, timeout=1800, env=env)
        out = r.stdout + r.stderr
        if r.returncode != 0:
            print(out[-800:], flush=True)
            return False, '실패'
        m = re.search(r'못 읽음 (\d+)', out)
        return True, (f'못 읽은 칸 {m.group(1)}개' if m and m.group(1) != '0' else '')
    lk = file_lock('item_' + key, wait=0)
    try:
        lk.__enter__()
    except Busy:
        with file_lock('item_' + key, wait=1800):
            return True, '다른 확인이 막 끝남'
    try:
        if key == 'pingpen':
            pingpen_refresh(force=True)
            notes = json.load(open(PINGPEN, encoding='utf-8')).get('notes') or []
            return not notes, (notes[0].split(' ', 1)[-1] if notes else '')
        r = subprocess.run(['/usr/bin/python3', os.path.join(HERE, 'content_sync.py'), 'revenue'], capture_output=True,
                           text=True, timeout=1800, env=env)
        if r.returncode != 0:
            print((r.stdout + r.stderr)[-800:], flush=True)
            return False, (r.stdout + r.stderr).strip().splitlines()[-1][-120:] if (r.stdout + r.stderr).strip() else '실패'
        return True, ''
    finally:
        lk.__exit__(None, None, None)


def run_deep(cid, keys):
    """«실제 상태 확인»(Orca 로그인 프로필). keys 를 나란히 돌리고, 하나 끝날 때마다 결과 줄을 바꾸고 현황을 다시 올린다."""
    import threading
    import time
    t = token()
    env = {**os.environ, 'LANG': 'ko_KR.UTF-8',
           'PATH': '/Applications/Orca.app/Contents/Resources/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin'}
    start = time.time()
    state = {k: None for k in keys}  # None = 읽는 중, (ok, 메모, 초)
    mu = threading.Lock()

    def text():
        out = []
        for k in keys:
            v = state[k]
            out.append(f'⏳ {DEEP_ITEMS[k]} 읽는 중' if v is None else
                       f'{"✅" if v[0] else "⚠️"} {DEEP_ITEMS[k]} {v[2]}초' + (f' · {v[1]}' if v[1] else ''))
        return '\n'.join(out)

    def work(k):
        print(f'{now_kst():%m/%d %H:%M:%S} 실제 상태 확인 시작: {DEEP_ITEMS[k]}', flush=True)
        try:
            ok, note = deep_item(k, env)
        except Exception as ex:  # noqa: BLE001
            ok, note = False, str(ex)[:120]
        sec = int(time.time() - start)
        print(f'{now_kst():%m/%d %H:%M:%S} 실제 상태 확인 끝: {DEEP_ITEMS[k]} {ok} {sec}초 {note}', flush=True)
        with mu:
            state[k] = (ok, note, sec)
            tt = token()  # 오래 걸리면 토큰이 만료된다
            try:
                push(tt, board())
            except Exception as ex:  # noqa: BLE001
                print('현황 올리기 실패:', ex, flush=True)
            if any(v is None for v in state.values()):
                patch(tt, cid, {'result': text()})

    patch(t, cid, {'status': '실행 중', 'result': text()})
    ths = [threading.Thread(target=work, args=(k,)) for k in keys]
    for th in ths:
        th.start()
    for th in ths:
        th.join()
    done(token(), cid, all(v and v[0] for v in state.values()), text())


def run_ypp(cid, name):
    """앱에서 누른 채널의 유효 Shorts 조회수(90일)만 스튜디오에서 읽어 고친다. 2026-12-22 주인:
    «Shorts 조회수(90일)는 클릭하면 그것만 가져오는 걸로 하자. 못 가져오면 조그맣게 실패 이렇게 뜨게 해줘»."""
    from orca_lock import file_lock
    env = {**os.environ, 'LANG': 'ko_KR.UTF-8', 'AUTO_EMAIL': os.environ.get('AUTO_EMAIL', 'demo@hycapital.app'),
           'PATH': '/Applications/Orca.app/Contents/Resources/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin'}
    print(f'{now_kst():%m/%d %H:%M:%S} Shorts 조회수 읽기: {name}', flush=True)
    try:
        with file_lock('item_ypp', wait=900):  # 같은 프로필을 두 번 동시에 열지 않게
            r = subprocess.run([PY, os.path.join(HERE, 'ypp_auto.py'), '--views', '--channel', name],
                               capture_output=True, text=True, timeout=900, env=env)
        out, ok = (r.stdout + '\n' + r.stderr).strip(), r.returncode == 0
    except Exception as ex:  # noqa: BLE001
        out, ok = str(ex), False
    print(out[-1500:], flush=True)
    lines = [x.strip() for x in out.splitlines() if x.strip()]
    note = next((x for x in lines if '건너뜀' in x or '실패' in x or '오류' in x), lines[-1] if lines else '')
    done(token(), cid, ok, (next((x for x in lines if x.startswith(name)), '') if ok else note)[:300])


def handle(t):
    """앱에서 쌓인 '대기' 요청 처리. (토큰, 버튼 실행 여부, 현황을 이미 올렸는지)"""
    ran = pushed = False
    todo = yp.call('GET', '/rest/v1/upload_commands?status=eq.' + urllib.parse.quote('대기')
                   + '&order=created_at.asc&select=*', t)
    trial = [c for c in todo if c['action'] in ('explore', 'apply')]
    if trial:  # 체험단 탐색·신청은 오래 걸려 따로 띄운다(trial_board.py, 잠금으로 하나만)
        todo = [c for c in todo if c not in trial]
        subprocess.Popen([PY, os.path.join(HERE, 'trial_board.py')],
                         stdout=open(os.path.expanduser('~/.cache/hy-capital/trial_board.log'), 'a'),
                         stderr=subprocess.STDOUT, start_new_session=True,
                         env={**os.environ, 'LANG': 'ko_KR.UTF-8'})
    syncs_all = [c for c in todo if c['action'] == 'sync' and c['channel_key'] in ('체험단', '콘텐츠')]
    groups = {}
    for c in syncs_all:  # 새로고침을 여러 번 눌러도 같은 종류는 한 번만 읽는다
        ref = c.get('ref') or 'campaigns'
        groups.setdefault((c['channel_key'], ref), []).append(c)
    todo = [c for c in todo if c not in syncs_all]
    for (key, ref), syncs in groups.items():
        last = syncs[-1]
        if key == '체험단':
            t = run_command(t, last) or t
        elif ref == 'deep' or ref.startswith('deep:'):
            keys = list(DEEP_ITEMS) if ref == 'deep' else [ref.split(':', 1)[1]]
            if not all(k in DEEP_ITEMS for k in keys):
                done(t, last['id'], False, '모르는 확인 항목: ' + ref)
            else:
                patch(t, last['id'], {'status': '실행 중', 'result': '시작'})
                subprocess.Popen([PY, os.path.abspath(__file__), '--deep', last['id'], ','.join(keys)],
                                 stdout=open(os.path.expanduser('~/Library/Logs/hy-capital-upload-board.log'), 'a'),
                                 stderr=subprocess.STDOUT, start_new_session=True,
                                 env={**os.environ, 'LANG': 'ko_KR.UTF-8'})
        elif ref.startswith('ypp:'):  # 앱 «Shorts 조회수(90일)» 칸 — 그 채널 조회수만 스튜디오에서(ypp_auto.py)
            patch(t, last['id'], {'status': '실행 중', 'result': '스튜디오 읽는 중'})
            subprocess.Popen([PY, os.path.abspath(__file__), '--ypp', last['id'], ref.split(':', 1)[1]],
                             stdout=open(os.path.expanduser('~/Library/Logs/hy-capital-upload-board.log'), 'a'),
                             stderr=subprocess.STDOUT, start_new_session=True,
                             env={**os.environ, 'LANG': 'ko_KR.UTF-8'})
        else:  # 'quick' · 'quick:<탭>'
            run_quick(t, last, ref.partition(':')[2])
            pushed = True
        for c in syncs[:-1]:
            done(t, c['id'], True, '다음 요청과 같이 처리')
    for c in todo:
        t = run_command(t, c) or t
        ran = True
    return t, ran, pushed


def main():
    args = sys.argv[1:]
    if '--dry' in args:
        print(json.dumps(board(), ensure_ascii=False, indent=1, default=str))
        return
    if '--ypp' in args:
        i = args.index('--ypp')
        return run_ypp(args[i + 1], args[i + 2])
    if '--deep' in args:
        i = args.index('--deep')
        keys = args[i + 2].split(',') if len(args) > i + 2 else list(DEEP_ITEMS)
        return run_deep(args[i + 1], keys)
    start = datetime.datetime.now()
    t = token()
    if '--once' in args:  # upload_watch.py 가 요청이 들어올 때만 부른다 — 쌓인 요청만 처리하고 끝난다
        _, ran, pushed = handle(t)
        if ran and not pushed:
            push(token(), board())
        return
    ran = pushed = False
    if '--sync' not in args:
        stale = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=2)).isoformat()
        for c in yp.call('GET', '/rest/v1/upload_commands?status=eq.' + urllib.parse.quote('실행 중')
                         + '&created_at=lt.' + urllib.parse.quote(stale) + '&select=id', t):
            patch(t, c['id'], {'status': '실패', 'result': '실행 중에 멈췄어요(맥이 꺼졌거나 작업이 죽음)'})
        t, ran, pushed = handle(t)
    last = open(STAMP).read().strip() if os.path.exists(STAMP) else ''
    due = not last or now_kst() - datetime.datetime.fromisoformat(last) >= 5 * us.MIN - datetime.timedelta(seconds=20)
    if (ran or due or '--sync' in args) and not pushed:
        push(t, board())
    if '--sync' in args:
        return
    # 남은 시간 동안 3초마다 새 요청만 본다(가벼운 GET 한 번). 앱 새로고침이 몇 초 안에 반영되게.
    import time
    while (datetime.datetime.now() - start).total_seconds() < WATCH:
        time.sleep(3)
        try:
            ran = pushed = False
            if yp.call('GET', '/rest/v1/upload_commands?status=eq.' + urllib.parse.quote('대기') + '&select=id&limit=1', t):
                t, ran, pushed = handle(t)
            last = open(STAMP).read().strip() if os.path.exists(STAMP) else ''
            due = not last or now_kst() - datetime.datetime.fromisoformat(last) >= 5 * us.MIN
            if (ran or due) and not pushed:
                push(t, board())
        except Exception as ex:  # noqa: BLE001  다음 1분 실행이 받친다
            print('요청 확인 실패:', ex, flush=True)
            return


if __name__ == '__main__':
    main()
