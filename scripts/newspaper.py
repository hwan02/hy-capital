#!/usr/bin/env python3
"""신문 메뉴 — 해외 신문·경제 매체 주요 기사를 한국어로 모은다 (2026-12-22).

매체마다 RSS(없으면 공개 페이지·구글 뉴스 RSS)에서 주요 기사 몇 개를 받아
제목과 요약(RSS 본문 첫머리)을 한국어로 옮겨 news_items 에 넣는다.
유료벽 매체도 RSS·공개 헤드라인까지만 본다. 막힌 곳은 news_sources.ok=false
로 남기고, 앱이 작게 «못 가져옴»을 띄운다.

【번역은 돈이 안 든다】 구글 번역 크롬 확장이 쓰는 공개 주소(clients5)를 쓴다.
키도 결제도 없다. LLM 요약은 쓰지 않는다 — RSS 가 주는 요약문을 옮기면 충분하고,
매일 수백 줄을 LLM 에 넣을 돈을 쓰지 않는다. 번역이 막히면 원문 그대로 넣는다.

지표: CNN 공포탐욕지수, 달러 인덱스(DXY), 브렌트유 → market_indicators (날짜별).

    python3 scripts/newspaper.py --dry          # 받아서 화면에만(저장 안 함)
    python3 scripts/newspaper.py --dry nyt ft   # 몇 매체만
    python3 scripts/newspaper.py                # 저장 (GitHub Actions newspaper.yml)
"""
import concurrent.futures as cf
import datetime
import email.utils
import html
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

UA = ('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Safari/537.36')
N = 1  # 매체마다 기사 수 — 1순위만(2027-01-01 주인 «너무 많아서 잘 안 읽게 된다»)


def gnews(q, lang='en'):
    """구글 뉴스 RSS — RSS 가 없거나 막힌 매체의 공개 헤드라인."""
    hl, gl = {'en': ('en-US', 'US'), 'gb': ('en-GB', 'GB'), 'ja': ('ja', 'JP'),
              'ko': ('ko', 'KR')}[lang]
    return ('https://news.google.com/rss/search?q=' + urllib.parse.quote(q)
            + f'&hl={hl}&gl={gl}&ceid={gl}:{hl.split("-")[0]}')


# (id, section, 묶음, 화면 이름, [가져오는 길 …], 기사 수)
# 길은 앞에서부터 시도한다. ('rss', url) · ('gn', url) · ('fn', 함수 이름)
# 'gn' 은 제목 끝 « - 매체명»을 뗀다. 첫 길이 아니면 note 에 «대체» 를 적는다.
SOURCES = [
    # ── 미국 ──
    ('nyt', 'world', '미국', '뉴욕타임스', [('rss', 'https://rss.nytimes.com/services/xml/rss/nyt/HomePage.xml')]),
    ('wapo', 'world', '미국', '워싱턴포스트', [('rss', 'https://feeds.washingtonpost.com/rss/world'),
                                           ('gn', gnews('site:washingtonpost.com when:1d'))]),
    ('wsj', 'world', '미국', '월스트리트저널', [('rss', 'https://feeds.a.dj.com/rss/RSSWorldNews.xml'),
                                            ('gn', gnews('site:wsj.com when:1d'))]),
    # CNN 공식 RSS 는 2023-04 에 멈췄다 — 구글 뉴스로 본다.
    ('cnn', 'world', '미국', 'CNN', [('gn', gnews('site:cnn.com when:1d'))]),
    ('fox', 'world', '미국', 'Fox News', [('rss', 'https://moxie.foxnews.com/google-publisher/latest.xml')]),
    ('houston', 'world', '미국', '휴스턴 크로니클', [('gn', gnews('site:houstonchronicle.com when:1d'))]),
    # ── 영국 ──
    ('ft', 'world', '영국', '파이낸셜타임스', [('rss', 'https://www.ft.com/rss/home')]),
    ('times', 'world', '영국', '더 타임스', [('gn', gnews('site:thetimes.com when:1d', 'gb'))]),
    # 가디언은 유료벽이 없어 공개 본문으로 자세한 요약이 된다(2026-12-22 주인 «무료 매체로 충실하게»).
    ('guardian', 'world', '영국', '가디언', [('rss', 'https://www.theguardian.com/world/rss')]),
    ('reuters', 'world', '영국', '로이터', [('gn', gnews('site:reuters.com when:1d'))]),
    # ── 러시아 ── EIN 은 자동 접속을 403 으로 막는다(2026-12-22 이 맥·Actions 둘 다).
    # 막히면 구글 뉴스 «러시아» 헤드라인으로 대신하고 note 에 원래 길 실패를 남긴다.
    ('ein_ru', 'world', '러시아', 'EIN World News Report', [('rss', 'https://world.einnews.com/rss/russia'),
                                                         ('gn', gnews('Russia Kremlin when:1d'))]),
    # ── 일본 ──
    ('asahi', 'world', '일본', '아사히', [('rss', 'https://www.asahi.com/rss/asahi/newsheadlines.rdf')]),
    ('yomiuri', 'world', '일본', '요미우리', [('gn', gnews('site:yomiuri.co.jp when:1d', 'ja'))]),
    ('nikkei', 'world', '일본', '니혼게이자이', [('rss', 'https://assets.wor.jp/rss/rdf/nikkei/news.rdf'),
                                           ('gn', gnews('site:nikkei.com when:1d', 'ja'))]),
    ('yahoojp', 'world', '일본', 'Yahoo Japan', [('rss', 'https://news.yahoo.co.jp/rss/topics/top-picks.xml')]),
    # ── 중국 ──
    # 글로벌타임스 RSS 는 순서가 뒤죽박죽이고 맨 위가 몇 주 묵은 기사다(2027-01-01) — 묵으면 구글 뉴스로.
    ('globaltimes', 'world', '중국', '글로벌타임스', [('rss', 'https://www.globaltimes.cn/rss/outbrain.xml'),
                                               ('gn', gnews('site:globaltimes.cn when:1d'))]),
    # 인민일보 RSS 는 2025-06 에 멈췄다 — 영문판 첫 화면의 최신 기사 목록을 읽는다.
    ('peoples', 'world', '중국', '인민일보', [('fn', 'peoples'),
                                         ('gn', gnews('site:en.people.cn when:2d'))]),
    # ── 중동 ──
    # 요르단 타임스는 Cloudflare 확인 화면으로 자동 접속을 막는다(403). 구글 뉴스 site: 검색은
    # 2016년 «Local», «About us» 같은 메뉴 페이지만 준다(2027-01-01 화면에 «국내 뉴스»로 뜸) —
    # 이름 검색으로 받고, 제목 끝이 « - Jordan Times» 인 것만 남긴다(GN_ONLY).
    ('jordantimes', 'world', '중동', '요르단 타임스', [('rss', 'https://jordantimes.com/rss.xml'),
                                                 ('gn', gnews('"Jordan Times" when:2d'))]),
    # ── 프랑스·독일 ──
    ('lemonde', 'world', '프랑스', '르몽드', [('rss', 'https://www.lemonde.fr/rss/une.xml')]),
    ('figaro', 'world', '프랑스', '르피가로', [('rss', 'https://www.lefigaro.fr/rss/figaro_actualites.xml')]),
    ('spiegel', 'world', '독일', '슈피겔', [('rss', 'https://www.spiegel.de/schlagzeilen/index.rss')]),
    ('welt', 'world', '독일', '디벨트', [('rss', 'https://www.welt.de/feeds/latest.rss')]),
    ('faz', 'world', '독일', '프랑크푸르터 알게마이네', [('rss', 'https://www.faz.net/rss/aktuell')]),

    # ── 경제: 주요 기사 ──
    ('yfinance', 'econ', '주요 기사', 'Yahoo Finance', [('gn', gnews('site:finance.yahoo.com when:1d'))]),
    ('cnbc', 'econ', '주요 기사', 'CNBC', [('rss', 'https://www.cnbc.com/id/100003114/device/rss/rss.html')]),
    ('bloomberg', 'econ', '주요 기사', 'Bloomberg', [('rss', 'https://feeds.bloomberg.com/markets/news.rss')]),
    ('marketscreener', 'econ', '주요 기사', 'MarketScreener', [('gn', gnews('site:marketscreener.com when:1d'))]),
    ('investing', 'econ', '주요 기사', 'Investing.com', [('rss', 'https://www.investing.com/rss/news.rss'),
                                                     ('gn', gnews('site:investing.com when:1d'))]),
    ('finviz', 'econ', '주요 기사', 'Finviz', [('fn', 'finviz')]),
    ('dividend', 'econ', '주요 기사', 'Dividend.com', [('gn', gnews('site:dividend.com when:14d'))]),
    ('fed', 'econ', '연준', '미 연준 새 소식', [('rss', 'https://www.federalreserve.gov/feeds/press_all.xml')]),
    # ── 경제: 종목·기관 ──
    ('marketbeat', 'econ', '종목 조사', 'MarketBeat 재무제표', [('gn', gnews('site:marketbeat.com earnings when:2d'))], 1),
    # WhaleWisdom 은 화면을 자바스크립트로 그려서 못 긁는다 — 13F 기사로 대신 본다.
    ('whalewisdom', 'econ', '종목 조사', 'WhaleWisdom 기관 동향', [('gn', gnews('whalewisdom when:30d')),
                                                             ('gn', gnews('13F filing hedge fund when:7d'))]),
    ('tipranks', 'econ', '종목 조사', 'TipRanks', [('gn', gnews('site:tipranks.com when:1d'))]),
    ('seekingalpha', 'econ', '종목 조사', 'Seeking Alpha', [('rss', 'https://seekingalpha.com/market_currents.xml'),
                                                        ('gn', gnews('site:seekingalpha.com when:1d'))]),
    ('marks', 'econ', '종목 조사', '하워드 막스 메모', [('fn', 'oaktree'),
                                                ('gn', gnews('"Howard Marks" memo when:60d'))], 3),
    # ── 한국 ── (번역 안 함)
    ('hk_consensus', 'econ', '한국', '한경컨센서스', [('fn', 'hankyung')]),
    ('paxnet', 'econ', '한국', '팍스넷', [('gn', gnews('site:paxnet.co.kr when:3d', 'ko'))]),
    ('naver_fin', 'econ', '한국', '네이버금융', [('fn', 'naver')]),
]


# ── 받기 ──────────────────────────────────────────────────

def get(url, timeout=25, headers=None):
    """429(너무 잦음)면 조금 쉬었다 두 번 더 해 본다 — 구글 뉴스를 몰아 부르면 가끔 걸린다."""
    import time
    for attempt in range(3):
        req = urllib.request.Request(url, headers={
            'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.8', **(headers or {})})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code != 429 or attempt == 2:
                raise
            time.sleep(4 * (attempt + 1))


def clean(s, cap=None):
    s = html.unescape(re.sub(r'<[^>]+>', ' ', html.unescape(s or '')))
    s = re.sub(r'\s+', ' ', s).strip()
    if cap and len(s) > cap:
        s = s[:cap].rsplit(' ', 1)[0].rstrip(',.;:') + '…'
    return s


def when(s):
    if not s:
        return None
    try:
        return email.utils.parsedate_to_datetime(s).astimezone(datetime.timezone.utc).isoformat()
    except Exception:  # noqa: BLE001
        pass
    try:
        return datetime.datetime.fromisoformat(s.replace('Z', '+00:00')).isoformat()
    except Exception:  # noqa: BLE001
        return None


def _t(el, *names):
    for n in names:
        for c in el:
            if c.tag.split('}')[-1] == n:
                if n == 'link' and not (c.text or '').strip():
                    href = c.get('href')
                    if href:
                        return href
                    continue
                return c.text or ''
    return ''


def parse_feed(raw, strip_source=False):
    root = ET.fromstring(raw)
    nodes = [e for e in root.iter() if e.tag.split('}')[-1] in ('item', 'entry')]
    out = []
    for e in nodes:
        title = clean(_t(e, 'title'))
        link = _t(e, 'link').strip()
        if not title or not link:
            continue
        desc = _t(e, 'description', 'summary', 'encoded')
        src = ''
        if strip_source:
            m = re.search(r'\s+-\s+([^-]{2,60})$', title)
            if m:
                src, title = m.group(1).strip(), title[:m.start()]
            desc = ''  # 구글 뉴스 description 은 제목 링크뿐이다
        desc = clean(desc, 260)
        if desc and desc.rstrip('…') in title:
            desc = ''
        out.append({'title': title, 'summary': desc, 'url': link, 'src': src,
                    'published_at': when(_t(e, 'pubDate', 'published', 'updated', 'date'))})
    return out


# 구글 뉴스 결과에서 이 매체 기사만 남긴다(제목 끝 « - 매체명»).
GN_ONLY = {'jordantimes': 'Jordan Times'}
# 너무 묵은 기사는 버린다 — 구글 뉴스가 when: 을 무시하고 몇 년 묵은 메뉴·필자 페이지를 주고,
# WSJ RSS 는 2025-01 에서 멈춰 있었다(2027-01-01). 다 버려지면 다음 길(구글 뉴스)로 간다.
MAX_DAYS = 14
OLD_OK = {'marks'}  # 하워드 막스 메모는 몇 달에 한 번이다


def fn_finviz():
    b = get('https://finviz.com/news.ashx').decode('utf8', 'ignore')
    out = []
    for m in re.finditer(r'<a href="([^"]+)"[^>]*class="nn-tab-link"[^>]*>(.*?)</a>', b, re.S):
        out.append({'title': clean(m.group(2)), 'summary': '', 'url': html.unescape(m.group(1)),
                    'published_at': None})
    return out


def fn_oaktree():
    b = get('https://www.oaktreecapital.com/insights/memos').decode('utf8', 'ignore')
    out, seen = [], set()
    for m in re.finditer(r'href="(/insights/memo/[^"#?]+)"[^>]*>(.*?)</a>', b, re.S):
        path, text = m.group(1), clean(m.group(2))
        if path in seen:
            continue
        seen.add(path)
        title = text if len(text) > 3 else path.rsplit('/', 1)[-1].replace('-', ' ').title()
        out.append({'title': 'Howard Marks memo: ' + title, 'summary': '',
                    'url': 'https://www.oaktreecapital.com' + path, 'published_at': None})
    return out


def fn_peoples():
    b = get('https://en.people.cn/').decode('utf8', 'ignore')
    out, seen = [], set()
    for m in re.finditer(r'<a[^>]+href="((?:https?://en\.people\.cn)?/n3/(\d{4})/(\d{4})/[^"]+)"[^>]*>([^<]{15,})</a>', b):
        url = m.group(1) if m.group(1).startswith('http') else 'https://en.people.cn' + m.group(1)
        if url in seen:
            continue
        seen.add(url)
        y, md = m.group(2), m.group(3)
        out.append({'title': clean(m.group(4)), 'summary': '', 'url': url,
                    'published_at': f'{y}-{md[:2]}-{md[2:]}T00:00:00+08:00'})
    out.sort(key=lambda x: x['published_at'], reverse=True)
    return out


def fn_hankyung():
    b = get('https://consensus.hankyung.com/analysis/list').decode('utf8', 'ignore')
    out = []
    for tr in re.findall(r'<tr[^>]*>(.*?)</tr>', b, re.S):
        m = re.search(r'<a href="(/analysis/downpdf\?report_idx=\d+)"[^>]*>(.*?)</a>', tr, re.S)
        if not m:
            continue
        tds = [clean(x) for x in re.findall(r'<td[^>]*>(.*?)</td>', tr, re.S)]
        li = clean(' '.join(re.findall(r'<li>(.*?)</li>', tr, re.S)), 200)
        kind = tds[1] if len(tds) > 1 else ''
        firm = tds[4] if len(tds) > 4 else ''
        title = clean(m.group(2))
        summ = ' '.join(x for x in [f'[{kind}]' if kind else '', firm, li if li != title else ''] if x)
        out.append({'title': title, 'summary': summ,
                    'url': 'https://consensus.hankyung.com' + html.unescape(m.group(1)),
                    'published_at': None})
    return out


def fn_naver():
    rows = json.loads(get('https://m.stock.naver.com/api/news/list?category=mainnews&page=1&pageSize=10'))
    out = []
    for r in rows:
        dt = r.get('dt') or ''
        pub = None
        if len(dt) >= 12:
            pub = datetime.datetime.strptime(dt[:12], '%Y%m%d%H%M').replace(
                tzinfo=datetime.timezone(datetime.timedelta(hours=9))).isoformat()
        out.append({'title': clean(r.get('tit')), 'summary': clean(r.get('subcontent'), 200),
                    'url': f"https://n.news.naver.com/mnews/article/{r['oid']}/{r['aid']}",
                    'published_at': pub})
    return out


def fetch_source(src):
    sid, section, grp, name, ways = src[:5]
    n = min(src[5] if len(src) > 5 else N, N)
    errs = []
    for i, (kind, arg) in enumerate(ways):
        try:
            if kind == 'fn':
                items = globals()['fn_' + arg]()
            else:
                items = parse_feed(get(arg), strip_source=(kind == 'gn'))
            cut = (datetime.datetime.now(datetime.timezone.utc)
                   - datetime.timedelta(days=MAX_DAYS)).isoformat()
            items = [it for it in items
                     if (sid in OLD_OK or not it.get('published_at') or it['published_at'] >= cut)
                     and (kind != 'gn' or sid not in GN_ONLY or it.get('src') == GN_ONLY[sid])]
            seen, uniq = set(), []
            for it in items:
                k = it['title'].lower()
                if k in seen:
                    continue
                seen.add(k)
                uniq.append(it)
            if not uniq:
                raise ValueError('기사 0건')
            note = None
            if i > 0 or kind == 'gn':
                note = '구글 뉴스 헤드라인' if kind == 'gn' else '대체 경로'
                if errs:
                    note += f' (원래 길 실패: {errs[0]})'
            return uniq[:n], note
        except Exception as e:  # noqa: BLE001
            errs.append(str(e)[:80])
    return None, '; '.join(errs)[:300]


# ── 번역 ──────────────────────────────────────────────────

def translate(texts):
    """한국어로. 실패한 칸은 원문 그대로 둔다. 여러 줄을 한 요청에 묶는다."""
    out = list(texts)
    todo = [i for i, t in enumerate(texts) if t and not re.search(r'[가-힣]', t)]
    chunk, size = [], 0

    def flush(idx):
        if not idx:
            return
        body = urllib.parse.urlencode([('q', texts[i]) for i in idx]).encode()
        req = urllib.request.Request(
            'https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=ko',
            data=body, headers={'User-Agent': UA,
                                'Content-Type': 'application/x-www-form-urlencoded'})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                res = json.loads(r.read())
            for i, v in zip(idx, res):
                tr = v[0] if isinstance(v, list) else v
                if isinstance(tr, str) and tr.strip():
                    out[i] = html.unescape(tr.strip())
        except Exception as e:  # noqa: BLE001
            print(f'  [번역 실패 {len(idx)}줄] {str(e)[:80]}', file=sys.stderr)

    for i in todo:
        if size + len(texts[i]) > 4000 or len(chunk) >= 40:
            flush(chunk)
            chunk, size = [], 0
        chunk.append(i)
        size += len(texts[i])
    flush(chunk)
    return out


# ── 본문 읽기 ─────────────────────────────────────────────
# 구글 뉴스 링크(news.google.com/rss/articles/…)는 원문 주소를 숨긴다. 구글 뉴스 화면이
# 쓰는 batchexecute 로 원문 주소를 받아 링크를 바꾸고, 원문 페이지의 설명문(og:description)
# 과 첫 문단을 읽어 요약 재료로 쓴다. 유료벽·차단이면 제목만으로 간다.

_GN_LOCK = __import__('threading').Lock()
_GN_BLOCKED = []


def resolve_gnews(url):
    # 구글은 몰아 부르면 429 를 건다(2026-12-22 62건 전부 막힘) — 한 줄씩 1.5초 간격.
    # 한 번 429 를 받으면 이번 회차는 더 부르지 않는다 — 기다려 봐야 한 건에 15초씩 날린다.
    import time
    with _GN_LOCK:
        if _GN_BLOCKED:
            raise RuntimeError('구글 뉴스 429 — 이번 회차 건너뜀')
        time.sleep(1.5)
        try:
            return _resolve_gnews(url)
        except urllib.error.HTTPError as e:
            if e.code == 429:
                _GN_BLOCKED.append(1)
            raise


def _resolve_gnews(url):
    aid = url.split('/articles/')[1].split('?')[0]
    page = urllib.request.urlopen(urllib.request.Request(
        f'https://news.google.com/articles/{aid}', headers={'User-Agent': UA}), timeout=15).read()
    page = page.decode('utf8', 'ignore')
    sg = re.search(r'data-n-a-sg="([^"]+)"', page).group(1)
    ts = re.search(r'data-n-a-ts="([^"]+)"', page).group(1)
    req = ['Fbv4je', '["garturlreq",[["X","X",["X","X"],null,null,1,1,"US:en",null,1,null,null,'
           'null,null,null,0,1],"X","X",1,[1,1,1],1,1,null,0,0,null,0],"' + aid + f'",{ts},"{sg}"]']
    body = ('f.req=' + urllib.parse.quote(json.dumps([[req]]))).encode()
    r = urllib.request.urlopen(urllib.request.Request(
        'https://news.google.com/_/DotsSplashUi/data/batchexecute', data=body,
        headers={'User-Agent': UA,
                 'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8'}),
        timeout=15).read().decode('utf8', 'ignore')
    real = json.loads(json.loads(r.split('\n\n')[1])[0][2])[1]
    if not real.startswith('http'):
        raise ValueError('원문 주소 없음')
    return real


def page_text(url):
    """원문 설명문 + 공개된 첫 문단들(최대 2500자). 못 읽으면 ''.

    유료벽은 우회하지 않는다 — 쿠키·아카이브 사이트 없이 누구나 받는 페이지 글자만 쓴다."""
    raw = get(url, timeout=12)
    m = re.search(rb'charset=["\']?([\w-]+)', raw[:3000])
    enc = (m.group(1).decode() if m else 'utf-8').lower()
    b = raw.decode('euc-kr' if enc in ('euc-kr', 'ks_c_5601-1987', 'cp949') else 'utf-8', 'ignore')
    parts = []
    for pat in (r'<meta[^>]+property="og:description"[^>]+content="([^"]*)"',
                r'<meta[^>]+content="([^"]*)"[^>]+property="og:description"',
                r'<meta[^>]+name="description"[^>]+content="([^"]*)"'):
        mm = re.search(pat, b, re.I)
        if mm:
            parts.append(clean(mm.group(1)))
            break
    # ① 기사 구조화 데이터(JSON-LD articleBody) — 메뉴·관련기사 잡문이 없다.
    for m in re.finditer(r'"articleBody"\s*:\s*"((?:[^"\\]|\\.){200,})"', b):
        try:
            parts.append(clean(json.loads('"' + m.group(1) + '"'), 2500))
            return clean(' '.join(parts), 2500)
        except Exception:  # noqa: BLE001
            pass
    body = re.sub(r'<(script|style|noscript|aside|nav|footer|figure)[^>]*>.*?</\1>', ' ', b,
                  flags=re.S | re.I)
    # ② <article> 안 문단, 없으면 ③ 페이지 전체 문단.
    arts = re.findall(r'<article[^>]*>(.*?)</article>', body, re.S | re.I)
    scope = max(arts, key=len) if arts and len(max(arts, key=len)) > 2000 else body
    junk = re.compile(r'©|All rights reserved|subscribe|newsletter|cookies?|구독|Copyright', re.I)
    for para in re.findall(r'<p[^>]*>(.*?)</p>', scope, re.S | re.I):
        t = clean(para)
        if len(t) > 80 and not junk.search(t):
            parts.append(t)
        if sum(len(x) for x in parts) > 2500:
            break
    return clean(' '.join(parts), 2500)


def nyt_key():
    """NYT 개발자 키(무료) — 환경변수 NYT_API_KEY 또는 키체인 hy-capital-nyt. 없으면 ''."""
    k = os.environ.get('NYT_API_KEY', '')
    if not k:
        try:
            import subprocess
            r = subprocess.run(['security', 'find-generic-password', '-s', 'hy-capital-nyt', '-w'],
                               capture_output=True, text=True, timeout=10)
            k = r.stdout.strip() if r.returncode == 0 else ''
        except Exception:  # noqa: BLE001
            k = ''
    return k


def nyt_lead(url, key):
    """NYT Article Search API — 공식 요약(abstract)과 첫 문단(lead_paragraph). 분당 5회 제한."""
    import time
    time.sleep(12)
    q = urllib.parse.urlencode({'fq': f'web_url:("{url.split("?")[0]}")', 'api-key': key})
    d = json.loads(get('https://api.nytimes.com/svc/search/v2/articlesearch.json?' + q))
    docs = (d.get('response') or {}).get('docs') or []
    if not docs:
        return ''
    doc = docs[0]
    return clean(' '.join(x for x in [doc.get('abstract'), doc.get('lead_paragraph'),
                                       doc.get('snippet')] if x), 2500)


def enrich(item):
    try:
        if 'news.google.com/' in item['url']:
            item['url'] = resolve_gnews(item['url'])
    except Exception:  # noqa: BLE001
        pass
    item['body'] = ''
    if 'news.google.com/' not in item['url'] \
            and not item['url'].endswith('.pdf') and 'downpdf' not in item['url']:
        try:
            item['body'] = page_text(item['url'])
        except Exception:  # noqa: BLE001
            pass
    return item


# ── Claude 로 신문체 다듬기 ────────────────────────────────
# 2026-12-22 주인: «이거 번역 맞아? 신문 어색하고 이상한데?» — 기계 번역을 버리고
# 이 맥의 claude CLI(구독, 따로 돈 안 듦)로 제목과 2~3줄 요약을 쓴다.
# Actions 에는 Claude 가 없다 → 맥 launchd(com.hwan02.hy-capital.newspaper)가 돌린다.

CLAUDE_RULES = """너는 한국 경제신문의 국제부 데스크다. 외신 기사 목록(JSON)을 받아 한국 독자용으로 다시 쓴다.

규칙
- title: 한국 신문 제목체. 25~40자 안팎, 핵심 주어와 사건을 앞에. 직역 금지. 끝은 명사형이나 «…했다» 대신 «…해», «…키로», «…전망» 같은 신문 제목 어미. 따옴표 인용은 작은따옴표.
- summary: 2~3문장, 140~260자. «~했다», «~이다» 평서문. 누가, 무엇을, 왜 중요한지. 주어진 title·text 에 있는 사실만 쓴다. 없는 숫자, 날짜, 평가를 지어내지 않는다.
- detail: 앱 팝업에 띄울 자세한 기사 요약. 원문을 못 읽는 독자가 이것만 읽고 기사 내용을 다 알 수 있어야 한다.
  text 가 600자 이상이면 반드시 5~8문장, 400~800자. 무슨 일이 있었나, 핵심 숫자와 날짜, 당사자 발언(인용), 배경, 앞으로의 전망을 text 에 나온 만큼 빠짐없이 담는다.
  text 가 300~600자면 3~5문장. 300자 미만이면 summary 와 같게. text 에 섞인 메뉴, 광고, 구독 안내, 사진 설명 같은 잡문은 무시한다.
  text 에 없는 사실은 쓰지 않는다.
- text 가 비어 제목밖에 없으면 summary 와 detail 은 제목이 말하는 사실을 풀어 쓴 1문장만. 추측이 필요하면 빈 문자열.
- 인명, 지명, 회사명은 국립국어원 외래어 표기법의 한국어로(예: 젠슨 황, 엔비디아). 널리 쓰는 약어(AI, ECB, S&P500)는 그대로.
- 이미 한국어 기사면 title 은 군더더기(«| 시황분석 | 종목홈» 같은 꼬리)만 떼고, summary 를 같은 규칙으로 다듬는다.
- 가운뎃점(·, ・) 글자는 절대 쓰지 않는다. 나열은 쉼표나 «와/과».
- 출력은 JSON 배열 하나만: [{"id": 번호, "title": "...", "summary": "...", "detail": "..."}]. 설명, 코드 블록 표시 금지. 입력의 모든 id 를 빠짐없이."""


def claude_bin():
    import shutil
    for c in (shutil.which('claude'), os.path.expanduser('~/.local/bin/claude'),
              '/opt/homebrew/bin/claude'):
        if c and os.path.exists(c):
            return c
    return None


def claude_rewrite(batch):
    """batch: [{id, source, title, text}] → {id: (title, summary)}. 실패하면 예외."""
    import subprocess
    exe = claude_bin()
    if not exe:
        raise RuntimeError('claude CLI 없음')
    prompt = CLAUDE_RULES + '\n\n입력:\n' + json.dumps(batch, ensure_ascii=False)
    r = subprocess.run(
        [exe, '-p', '--model', os.environ.get('NEWS_MODEL', 'sonnet'), '--tools', '',
         '--no-session-persistence', '--strict-mcp-config', '--setting-sources', '',
         '--system-prompt', '너는 신문 편집자다. 요청한 JSON 만 출력한다.'],
        input=prompt, capture_output=True, text=True, timeout=600, cwd='/tmp')
    out = r.stdout.strip()
    m = re.search(r'\[.*\]', out, re.S)
    if r.returncode != 0 or not m:
        raise RuntimeError(f'claude 실패({r.returncode}): {(r.stderr or out)[:200]}')
    res = {}
    for row in json.loads(m.group(0)):
        try:
            res[int(row['id'])] = (str(row.get('title') or '').strip(),
                                   str(row.get('summary') or '').strip(),
                                   str(row.get('detail') or '').strip())
        except Exception:  # noqa: BLE001
            continue
    return res


def rewrite_all(flat, use_claude=True):
    """flat 의 각 item 에 title_ko·summary_ko·by 를 채운다."""
    done = {}
    if use_claude and claude_bin():
        batches, cur = [], []
        for i, it in enumerate(flat):
            cur.append({'id': i, 'source': it['_src'], 'title': it['title'],
                        'text': clean(' '.join(x for x in [it.get('summary'), it.get('body')] if x), 2500)})
            if len(cur) >= 20:
                batches.append(cur)
                cur = []
        if cur:
            batches.append(cur)

        def run(b):
            for attempt in range(2):
                try:
                    return claude_rewrite(b)
                except Exception as e:  # noqa: BLE001
                    print(f'  [claude 묶음 {len(b)}건 실패{attempt + 1}] {str(e)[:120]}', file=sys.stderr)
            return {}
        with cf.ThreadPoolExecutor(3) as ex:
            for res in ex.map(run, batches):
                done.update({k: v for k, v in res.items() if v[0]})
    # Claude 가 못 한 것만 기계 번역.
    rest_idx = [i for i in range(len(flat)) if i not in done]
    if rest_idx:
        texts = []
        for i in rest_idx:
            texts += [flat[i]['title'], flat[i].get('summary') or '']
        ko = translate(texts)
        for n, i in enumerate(rest_idx):
            done[i] = (ko[2 * n], ko[2 * n + 1], '')
    for i, it in enumerate(flat):
        t, sm, dt = done[i]
        it['title_ko'] = re.sub(r'\s*[·・]\s*', ', ', t)
        it['summary_ko'] = re.sub(r'\s*[·・]\s*', ', ', sm)
        it['detail_ko'] = re.sub(r'\s*[·・]\s*', ', ', dt)
        it['by'] = 'machine' if i in rest_idx else 'claude'
    return len(flat) - len(rest_idx)


# ── 지표 ──────────────────────────────────────────────────

def indicators():
    """[{key, day, value, note}] — 받은 만큼만. 실패는 errors 에."""
    rows, errors = [], {}
    try:
        d = json.loads(get('https://production.dataviz.cnn.io/index/fearandgreed/graphdata',
                           headers={'Referer': 'https://edition.cnn.com/',
                                    'Origin': 'https://edition.cnn.com',
                                    'Accept': 'application/json'}))
        hist = d.get('fear_and_greed_historical', {}).get('data', [])
        for p in hist[-200:]:
            day = datetime.datetime.fromtimestamp(p['x'] / 1000, datetime.timezone.utc).date()
            rows.append({'key': 'fear_greed', 'day': day.isoformat(),
                         'value': round(float(p['y']), 1), 'note': p.get('rating')})
        fg = d['fear_and_greed']
        day = fg['timestamp'][:10]
        rows = [r for r in rows if not (r['key'] == 'fear_greed' and r['day'] == day)]
        rows.append({'key': 'fear_greed', 'day': day, 'value': round(float(fg['score']), 1),
                     'note': fg.get('rating')})
    except Exception as e:  # noqa: BLE001
        errors['fear_greed'] = str(e)[:120]

    since = (datetime.date.today() - datetime.timedelta(days=200)).strftime('%Y%m%d')
    for key, sym in (('dxy', '.DXY'), ('brent', '@LCO.1')):
        try:
            d = json.loads(get('https://ts-api.cnbc.com/harmony/app/charts/1Y.json?symbol='
                               + urllib.parse.quote(sym)))
            n = 0
            for b in d['barData']['priceBars']:
                t = b['tradeTime'][:8]
                if t < since or not b.get('close'):
                    continue
                rows.append({'key': key, 'day': f'{t[:4]}-{t[4:6]}-{t[6:8]}',
                             'value': round(float(b['close']), 3), 'note': None})
                n += 1
            # 오늘 장중 값
            q = json.loads(get('https://quote.cnbc.com/quote-html-webservice/restQuote/symbolType/symbol?symbols='
                               + urllib.parse.quote(sym)
                               + '&requestMethod=itv&noform=1&partnerId=2&fund=1&exthrs=1&output=json'))
            fq = q['FormattedQuoteResult']['FormattedQuote'][0]
            last = float(str(fq['last']).replace(',', ''))
            day = fq.get('last_time', '')[:10] or datetime.date.today().isoformat()
            rows = [r for r in rows if not (r['key'] == key and r['day'] == day)]
            rows.append({'key': key, 'day': day, 'value': last, 'note': None})
            if n == 0:
                errors[key] = '추이 0건'
        except Exception as e:  # noqa: BLE001
            errors[key] = str(e)[:120]
    return rows, errors


# ── 저장 ──────────────────────────────────────────────────

def rest(path, method='GET', body=None, tok=None, prefer=None):
    from import_moa_pdf import ANON, SB
    req = urllib.request.Request(SB + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None)
    req.add_header('apikey', ANON)
    req.add_header('Authorization', f'Bearer {tok}')
    req.add_header('Content-Type', 'application/json')
    if prefer:
        req.add_header('Prefer', prefer)
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        # 400 만 찍혀선 왜인지 모른다 — Supabase 가 준 이유를 붙인다(기사 제목은 안 찍는다).
        print(f'{method} {path.split("?")[0]} → {e.code} {e.read()[:300].decode("utf8", "ignore")}',
              file=sys.stderr)
        raise


def main():
    argv = sys.argv[1:]
    if '--if-stale' in argv:
        del argv[argv.index('--if-stale') + 1]
    args = [a for a in argv if not a.startswith('-')]
    dry = '--dry' in sys.argv
    srcs = [s for s in SOURCES if not args or s[0] in args]

    # Actions 는 맥(Claude 로 다듬는 쪽)이 최근에 돌았으면 건너뛴다 — 기계 번역으로 덮지 않게.
    if '--if-stale' in sys.argv:
        hours = float(sys.argv[sys.argv.index('--if-stale') + 1])
        from import_moa_pdf import login
        tok, _ = login()
        row = rest('/rest/v1/news_sources?select=checked_at&source=eq.nyt', tok=tok) or []
        if row:
            age = (datetime.datetime.now(datetime.timezone.utc)
                   - datetime.datetime.fromisoformat(row[0]['checked_at'])).total_seconds() / 3600
            if age < hours:
                print(f'맥이 {age:.1f}시간 전에 모았다 — 건너뜀')
                return

    with cf.ThreadPoolExecutor(6) as ex:
        results = list(ex.map(fetch_source, srcs))

    flat = []
    for src, (items, _) in zip(srcs, results):
        for it in items or []:
            it['_src'] = src[3]
            flat.append(it)
    with cf.ThreadPoolExecutor(8) as ex:
        list(ex.map(enrich, flat))
    key = nyt_key()
    if key:
        for it in flat:
            if 'nytimes.com/' in it['url']:
                try:
                    it['body'] = nyt_lead(it['url'], key) or it.get('body', '')
                except Exception as e:  # noqa: BLE001
                    print(f'  [NYT API] {str(e)[:80]}', file=sys.stderr)
    n_claude = rewrite_all(flat, use_claude='--no-claude' not in sys.argv)
    print(f'다듬기: Claude {n_claude}건, 기계 번역 {len(flat) - n_claude}건')

    ind, ind_err = ([], {}) if args else indicators()

    ok = sum(1 for items, _ in results if items)
    print(f'매체 {ok}/{len(srcs)} 성공 · 지표 {len(ind)}줄'
          + (f' · 지표 실패 {list(ind_err)}' if ind_err else ''))
    for src, (items, note) in zip(srcs, results):
        mark = f'{len(items)}건' if items else '못 가져옴'
        print(f'  [{src[2]}] {src[3]}: {mark}' + (f' — {note}' if note else ''))
        if dry and items:
            for it in items[:2]:
                print(f'      · {it["title_ko"]}')
                if it['summary_ko']:
                    print(f'        {it["summary_ko"][:90]}')
    if dry:
        return

    from import_moa_pdf import login
    tok, uid = login()
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    try:
        rest('/rest/v1/news_sources?select=source&limit=1', tok=tok)
    except urllib.error.HTTPError as e:
        sys.exit(f'news_sources 표가 없다({e.code}) — supabase/migrations/0103_newspaper.sql 을 먼저 실행한다.')

    for order, (src, (items, note)) in enumerate(zip(srcs, results)):
        sid, section, grp, name = src[:4]
        status = {'user_id': uid, 'source': sid, 'section': section, 'grp': grp, 'name': name,
                  'sort': SOURCES.index(src), 'ok': bool(items), 'items': len(items or []),
                  'note': note, 'checked_at': now}
        if items:
            status['ok_at'] = now
            # 성공했을 때만 갈아 끼운다 — 실패하면 어제 기사가 남는다.
            rest(f'/rest/v1/news_items?user_id=eq.{uid}&source=eq.{sid}', 'DELETE', tok=tok)
            rest('/rest/v1/news_items', 'POST', [{
                'user_id': uid, 'source': sid, 'rank': i, 'title': it['title_ko'][:500],
                'summary': (it['summary_ko'] or None),
                'detail': (it.get('detail_ko') or None), 'title_orig': it['title'][:500],
                'url': it['url'], 'published_at': it['published_at'], 'fetched_at': now,
            } for i, it in enumerate(items)], tok=tok, prefer='return=minimal')
        rest('/rest/v1/news_sources?on_conflict=user_id,source', 'POST', [status], tok=tok,
             prefer='resolution=merge-duplicates,return=minimal')

    if ind:
        rest('/rest/v1/market_indicators?on_conflict=user_id,key,day', 'POST',
             [{**r, 'user_id': uid} for r in ind], tok=tok,
             prefer='resolution=merge-duplicates,return=minimal')
    # 지표 성공·실패도 같은 표에 — 앱이 «못 가져옴»을 띄운다.
    if not args:
        names = {'fear_greed': '공포탐욕지수', 'dxy': '달러 인덱스', 'brent': '브렌트유'}
        # 한 줄씩 넣는다 — 실패한 지표는 ok_at 을 빼서(지난 성공 시각을 남기려고) 칸이 달라지는데,
        # 여러 줄을 한 번에 넣으면 PostgREST 가 «All object keys must match»(400)로 거절한다
        # (2027-01-01 지표 하나가 실패해 맥 자동 실행이 통째로 실패로 끝나던 것).
        for i, (key, nm) in enumerate(names.items()):
            rest('/rest/v1/news_sources?on_conflict=user_id,source', 'POST', [{
                'user_id': uid, 'source': 'ind_' + key, 'section': 'indicator', 'grp': '지표',
                'name': nm, 'sort': 900 + i, 'ok': key not in ind_err,
                'items': sum(1 for r in ind if r['key'] == key), 'note': ind_err.get(key),
                'checked_at': now, **({} if key in ind_err else {'ok_at': now}),
            }], tok=tok, prefer='resolution=merge-duplicates,return=minimal')
    print('저장 끝')


if __name__ == '__main__':
    main()
