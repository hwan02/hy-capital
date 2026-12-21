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
N = 5  # 매체마다 기사 수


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
    ('globaltimes', 'world', '중국', '글로벌타임스', [('rss', 'https://www.globaltimes.cn/rss/outbrain.xml')]),
    ('peoples', 'world', '중국', '인민일보', [('rss', 'http://en.people.cn/rss/90000.xml')]),
    # ── 중동 ──
    ('jordantimes', 'world', '중동', '요르단 타임스', [('rss', 'https://jordantimes.com/rss.xml'),
                                                 ('gn', gnews('site:jordantimes.com when:3d'))]),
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
        if strip_source:
            title = re.sub(r'\s+-\s+[^-]{2,60}$', '', title)
            desc = ''  # 구글 뉴스 description 은 제목 링크뿐이다
        desc = clean(desc, 260)
        if desc and desc.rstrip('…') in title:
            desc = ''
        out.append({'title': title, 'summary': desc, 'url': link,
                    'published_at': when(_t(e, 'pubDate', 'published', 'updated', 'date'))})
    return out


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
    n = src[5] if len(src) > 5 else N
    errs = []
    for i, (kind, arg) in enumerate(ways):
        try:
            if kind == 'fn':
                items = globals()['fn_' + arg]()
            else:
                items = parse_feed(get(arg), strip_source=(kind == 'gn'))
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
    with urllib.request.urlopen(req, timeout=40) as r:
        raw = r.read()
        return json.loads(raw) if raw else None


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('-')]
    dry = '--dry' in sys.argv
    srcs = [s for s in SOURCES if not args or s[0] in args]

    with cf.ThreadPoolExecutor(6) as ex:
        results = list(ex.map(fetch_source, srcs))

    # 한 번에 번역 — 한국 매체는 건너뛴다(translate 가 한글이면 둔다).
    texts = []
    for items, _ in results:
        for it in items or []:
            texts += [it['title'], it['summary']]
    ko = translate(texts)
    k = 0
    for items, _ in results:
        for it in items or []:
            # 화면에 중간점(«·»)을 쓰지 않는다(주인 규칙) — 번역·원문에 섞인 것도 쉼표로.
            it['title_ko'], it['summary_ko'] = (
                re.sub(r'\s*[·・]\s*', ', ', ko[k]), re.sub(r'\s*[·・]\s*', ', ', ko[k + 1]))
            k += 2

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
                'summary': (it['summary_ko'] or None), 'title_orig': it['title'][:500],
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
        rest('/rest/v1/news_sources?on_conflict=user_id,source', 'POST', [{
            'user_id': uid, 'source': 'ind_' + key, 'section': 'indicator', 'grp': '지표',
            'name': nm, 'sort': 900 + i, 'ok': key not in ind_err,
            'items': sum(1 for r in ind if r['key'] == key), 'note': ind_err.get(key),
            'checked_at': now, **({} if key in ind_err else {'ok_at': now}),
        } for i, (key, nm) in enumerate(names.items())], tok=tok,
             prefer='resolution=merge-duplicates,return=minimal')
    print('저장 끝')


if __name__ == '__main__':
    main()
