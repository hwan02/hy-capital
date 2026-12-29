#!/usr/bin/env python3
"""에어비앤비 예약 메일을 읽어 에비 거래 장부에 «예약 한 줄»을 자동으로 넣는다.

예약이 잡힐 때마다 앱에 체크인일·박수·수령액을 손으로 넣고 있었다.
에어비앤비는 예약이 확정되면 호스트 메일로 알려 주므로, 그 메일함을 IMAP 으로
읽어서 대신 넣는다. 매시 배치가 돌린다.

  · 메일 계정은 코드에 두지 않는다 — 공개 저장소다.
      KAKAO_MAIL_USER          메일 주소
      KAKAO_MAIL_APP_PASSWORD  카카오 «앱 비밀번호» (계정 비밀번호 아님)
    둘 다 GitHub 시크릿 / 로컬은 env.local.json 에 둔다.
  · «예약 확정» → «체크인 날이 되면» 체크인일을 거래일로, 박수·호스트 수입
    (수수료 뗀 금액)을 한 줄로 넣는다. 청소비는 기본값(CLEANING)으로 같이.
    2026-11 체크인부터.
    메모에 확인 코드(HM…)를 남겨 같은 예약을 두 번 넣지 않는다.
    같은 날·같은 박수의 예약이 이미 있으면(손으로 넣은 것) 넣지 않는다.
  · «예약 취소» → 이 스크립트가 넣은 줄(메모에 «메일»)만 지운다.
    손으로 넣은 줄은 건드리지 않는다.
  · 카카오 메일함은 IMAP 으로 «최근 400통»만 보인다. 몇 달 앞서 잡힌 예약은
    체크인 전에 확정 메일이 밀려난다(11/12~18 예약이 그렇게 빠졌다). 그래서
      ① 확정 메일을 처음 본 순간 airbnb_reservations 표에 적어 두고(0073),
         체크인 날에는 메일이 아니라 그 표를 보고 넣는다.
      ② 그래도 없는 예약은 체크인 다음 날 오는 «대금 지급» 메일(확인 코드·수령액)과
         게스트 대화 메일 제목의 「예약(11월 12일~18일)」로 체크인일·박수를 찾아 넣는다.
      ③ 숙박에 묶이지 않는 지급(보상금·위약금 등)은 지급일에 «추가지급»으로 넣는다.
  · 홍대 숙소(LISTING) 메일만 넣는다. 공동 호스트로 붙은 다른 숙소(2026-12-09부터 성수)의
    예약 메일도 같은 메일함으로 와서 장부에 섞였다(2026-12-17 «에어비앤비 내꺼 아니고 공용호스트까지
    다 가져왔네 … 홍대꺼만 가져와야해»). 확정·취소 메일 본문의 숙소 링크(/rooms/<id>)로 가른다.
    지급 메일엔 링크가 없지만 대금을 받는 숙소는 홍대뿐이라 그대로 본다.
  · 로그도 공개다 — 게스트 이름·금액은 찍지 않는다. 건수만.

    python3 scripts/airbnb_mail.py              # 넣는다
    python3 scripts/airbnb_mail.py --dry        # 무엇을 할지만 (건수)
    python3 scripts/airbnb_mail.py --dump       # «로컬 전용» 메일을 어떻게 읽었는지 자세히
    python3 scripts/airbnb_mail.py --days 30    # 며칠 치 메일을 볼지 (기본 400)
"""
import datetime
import email
import email.header
import email.utils
import html
import imaplib
import json
import os
import re
import ssl
import sys
import time
import urllib.error

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from import_moa_pdf import login, sb  # noqa: E402

KST = datetime.timezone(datetime.timedelta(hours=9))
IMAP_HOST = 'imap.kakao.com'
CONNECT_TIMEOUT = 30        # 초. 없으면 GitHub 러너에서 2분 넘게 매달린다
CONNECT_WAITS = (10, 20)    # 다시 걸기 전 쉬는 초. 모두 3번 건다
TAG = '메일'          # 이 스크립트가 넣은 줄 표시 — 취소 때 이것만 지운다
# 자동 입력을 시작한 체크인일 — 그 전 예약은 손으로 넣어 왔다. 옛 기록은 거래일
# 기준이 들쭉날쭉해서 «같은 예약»을 못 알아보고 두 번 넣을 수 있다.
START = datetime.date(2026, 11, 1)
# 예약마다 나가는 청소비 — 늘 같은 금액이라 기본으로 넣는다. 다르면 앱에서 고친다.
CLEANING = 55000

# 홍대(연희·연남) 숙소 — 에어비앤비 숙소 주소 /rooms/<id> 의 id. 다른 숙소 메일은 건너뛴다.
LISTING = '1679457331224179554'
ROOM = re.compile(r'/rooms/(?:plus/)?(\d{5,})')

CODE = re.compile(r'\b(HM[A-Z0-9]{8})\b')
NIGHTS = re.compile(r'(\d+)\s*박')
WON = r'₩\s?([\d,]+)'
# 호스트가 «받는» 돈. 게스트 결제액(총액)과 헷갈리지 않게 이 단어들 뒤의 금액만 본다.
PAYOUT_KEYS = ('호스트 수입', 'You earn', 'Host payout')
# 호스트 쪽 확정 메일 제목: 「예약 확정 - ○○ 님이 11월 10일에 체크인할 예정입니다」.
# «예약 확정»만 보면 내가 «게스트»로 묵은 영수증(「예약 확정: … 영수증」)까지 걸린다.
CONFIRM = ('체크인할 예정', 'Reservation confirmed')
CANCEL = ('취소', 'cancel')
# 체크인 다음 날 오는 대금 지급 메일 — 확인 코드와 «지급 총액»이 있다(날짜·박수는 없다).
PAYOUT_SUBJ = ('금액을 지급해 드렸습니다',)
PAID = re.compile(r'지급 총액\s*:?\s*₩\s?([\d,]+)')
# 게스트 대화 메일 제목 — 「… 예약(11월 12일~18일)」「… 예약(10월 31일 ~ 11월 6일)」
STAY = re.compile(r'예약\((\d{1,2})월\s*(\d{1,2})일\s*~\s*(?:(\d{1,2})월\s*)?(\d{1,2})일\)')
# 확정 메일 「게스트」 아래 줄 — 「성인 4명」「성인 2명, 어린이 1명」「2 adults」
GUESTS = re.compile(r'(성인|어린이|유아|반려동물)\s*\d+\s*명|\d+\s*(adults?|guests?)', re.I)


def env(key):
    v = os.environ.get(key)
    if v:
        return v
    # 로컬: env.local.json (gitignore)
    p = os.path.join(os.path.dirname(__file__), '..', 'env.local.json')
    try:
        return json.load(open(p)).get(key)
    except (OSError, ValueError):
        return None


def decode(s):
    out = ''
    for part, enc in email.header.decode_header(s or ''):
        out += part.decode(enc or 'utf-8', 'replace') if isinstance(part, bytes) else part
    return out


def body_text(msg):
    """text/plain 을 먼저, 없으면 HTML 에서 태그를 걷어낸 글자."""
    plain, htm = '', ''
    for part in msg.walk():
        ct = part.get_content_type()
        if part.get_content_maintype() == 'multipart':
            continue
        try:
            raw = part.get_payload(decode=True) or b''
            txt = raw.decode(part.get_content_charset() or 'utf-8', 'replace')
        except Exception:  # noqa: BLE001
            continue
        if ct == 'text/plain':
            plain += txt
        elif ct == 'text/html':
            htm += txt
    if plain.strip():
        return plain
    htm = re.sub(r'(?is)<(script|style).*?</\1>', ' ', htm)
    htm = re.sub(r'(?i)<br\s*/?>|</(p|div|tr|td|li|h\d)>', '\n', htm)
    htm = re.sub(r'<[^>]+>', ' ', htm)
    return html.unescape(htm)


def ko_date(s, year_hint):
    """「11월 5일」「2026년 11월 5일」「2026. 11. 5.」 → date."""
    m = re.search(r'(?:(\d{4})\s*[년.]\s*)?(\d{1,2})\s*[월.]\s*(\d{1,2})\s*일?', s)
    if not m:
        return None
    y = int(m.group(1) or year_hint)
    try:
        return datetime.date(y, int(m.group(2)), int(m.group(3)))
    except ValueError:
        return None


def parse(subject, text, sent):
    """메일 한 통 → {kind, code, checkin, nights, payout, listing} (못 읽은 칸은 None)."""
    flat = re.sub(r'[ \t\r\f\v]+', ' ', text)
    lines = [ln.strip() for ln in flat.split('\n') if ln.strip()]
    kind = None
    # 취소는 «제목»으로만 본다 — 확정 메일 본문에도 «취소 정책»이 나온다.
    if any(k.lower() in subject.lower() for k in CANCEL):
        kind = 'cancel'
    elif any(k.lower() in subject.lower() for k in CONFIRM):
        kind = 'confirm'
    elif any(k in subject for k in PAYOUT_SUBJ):
        kind = 'payout'

    code = CODE.search(subject + '\n' + flat)
    rooms = ROOM.findall(text)
    out = {'kind': kind, 'code': code.group(1) if code else None,
           'checkin': None, 'checkout': None, 'nights': None, 'payout': None,
           'listing': LISTING if LISTING in rooms else (rooms[0] if rooms else None),
           'guests': None}

    # 인원 — 「게스트」 머리 줄 «다음 줄»에 「성인 4명」「성인 2명, 어린이 1명」.
    for i, ln in enumerate(lines):
        if ln in ('게스트', 'Guests') and i + 1 < len(lines) \
                and GUESTS.search(lines[i + 1]):
            out['guests'] = lines[i + 1][:40]
            break

    # 체크인 / 체크아웃 — 「체크인 체크아웃」 머리 줄 «다음 줄»에 두 날짜가 나란히 온다.
    #   체크인 체크아웃
    #   2027년 1월 25일 (월) 2027년 2월 2일 (화)      ← 해가 바뀌면 연도가 붙는다
    #   12월 23일 (수) 12월 27일 (일)
    for i, ln in enumerate(lines):
        if '체크인' in ln and '체크아웃' in ln and i + 1 < len(lines):
            ds = [ko_date(m.group(0), sent.year) for m in re.finditer(
                r'(?:\d{4}\s*년\s*)?\d{1,2}\s*월\s*\d{1,2}\s*일', lines[i + 1])]
            ds = [d for d in ds if d]
            if ds:
                out['checkin'] = ds[0]
                out['checkout'] = ds[1] if len(ds) > 1 else None
            break
    # 연도가 안 붙은 날짜 — 메일보다 한참 앞이면 내년이다(12월 메일의 「1월 3일」).
    for f in ('checkin', 'checkout'):
        if out[f] and out[f] < sent - datetime.timedelta(days=60):
            out[f] = out[f].replace(year=out[f].year + 1)
    if out['checkin'] and out['checkout'] and out['checkout'] < out['checkin']:
        out['checkout'] = out['checkout'].replace(year=out['checkout'].year + 1)

    if out['checkin'] and out['checkout']:
        out['nights'] = (out['checkout'] - out['checkin']).days
    else:
        n = NIGHTS.search(flat)
        out['nights'] = int(n.group(1)) if n else None

    if kind == 'payout':
        m = PAID.search(flat)
        out['payout'] = int(m.group(1).replace(',', '')) if m else None
        out['paid_on'] = sent
        return out

    # 호스트가 «받는» 돈 — 「호스트 수령 대금」 표의 마지막 줄 「호스트 수입 ₩…」.
    # (그 위 「8박 숙박료」는 수수료 떼기 전이라 쓰면 안 된다)
    for key in PAYOUT_KEYS:
        for ln in lines:
            if ln.startswith(key):
                m = re.search(WON, ln)
                if m:
                    out['payout'] = int(m.group(1).replace(',', ''))
                    break
        if out['payout']:
            break
    return out


def connect():
    """메일 서버에 붙는다. 세 번 다 접속이 안 되면 None.

    GitHub 러너에서 접속만 가끔 시간 초과가 난다. 접속 오류만 넘기고,
    인증서 오류와 로그인 실패는 그대로 실패시킨다."""
    for wait in (*CONNECT_WAITS, None):
        try:
            im = imaplib.IMAP4_SSL(IMAP_HOST, 993, timeout=CONNECT_TIMEOUT)
            im.sock.settimeout(120)      # 붙은 뒤 읽기는 넉넉히
            return im
        except ssl.SSLCertVerificationError:
            raise
        except (OSError, imaplib.IMAP4.abort) as ex:
            print(f'메일 서버 접속 실패: {type(ex).__name__}', flush=True)
            if wait is not None:
                time.sleep(wait)
    return None


def fetch(days):
    user, pw = env('KAKAO_MAIL_USER'), env('KAKAO_MAIL_APP_PASSWORD')
    if not (user and pw):
        sys.exit('KAKAO_MAIL_USER / KAKAO_MAIL_APP_PASSWORD 없음 — 건너뜀')
    since = (datetime.date.today() - datetime.timedelta(days=days)).strftime('%d-%b-%Y')
    im = connect()
    if im is None:
        # 메일은 메일함에 남아 있어 다음 시간에 다시 읽는다. 실패 메일을 보내지 않는다.
        print('::warning::메일 서버에 접속하지 못해 이번 시간은 건너뜀')
        sys.exit(0)
    im.login(user, pw)
    im.select('INBOX', readonly=True)    # 읽음 표시를 바꾸지 않는다
    _, data = im.search(None, 'SINCE', since, 'FROM', '"airbnb"')
    mails, stays = [], set()
    for num in data[0].split():
        # 제목만 먼저 본다 — 후기·홍보 메일까지 본문을 다 받으면 느리다.
        # BODY.PEEK 라 읽음 표시는 그대로. 응답 모양이 서버마다 달라서
        # (카카오는 앞에 None 이 끼어 온다) 바이트가 든 튜플을 찾아 쓴다.
        _, hd = im.fetch(num, '(BODY.PEEK[HEADER.FIELDS (SUBJECT DATE)])')
        raw = next((x[1] for x in hd if isinstance(x, tuple)), b'')
        hdr = email.message_from_bytes(raw)
        subj = decode(hdr['Subject'])
        st = STAY.search(subj)
        if st:
            stays.add((st.groups(), hdr['Date']))
        if not any(k.lower() in subj.lower() for k in CONFIRM + CANCEL) and not any(k in subj for k in PAYOUT_SUBJ):
            continue
        _, msg_data = im.fetch(num, '(BODY.PEEK[])')
        raw = next((x[1] for x in msg_data if isinstance(x, tuple)), None)
        if not raw:
            continue
        msg = email.message_from_bytes(raw)
        sent = email.utils.parsedate_to_datetime(msg['Date']).astimezone(KST).date()
        mails.append((decode(msg['Subject']), body_text(msg), sent))
    im.logout()
    return mails, stay_dates(stays)


def stay_dates(raw):
    """제목의 「11월 12일~18일」 → (체크인, 체크아웃). 연도는 메일 날짜로 짐작한다."""
    out = set()
    for (m1, d1, m2, d2), date_hdr in raw:
        try:
            sent = email.utils.parsedate_to_datetime(date_hdr).astimezone(KST).date()
            a = datetime.date(sent.year, int(m1), int(d1))
            b = datetime.date(sent.year, int(m2 or m1), int(d2))
        except (TypeError, ValueError):
            continue
        if a < sent - datetime.timedelta(days=60):
            a, b = a.replace(year=a.year + 1), b.replace(year=b.year + 1)
        if b < a:
            b = b.replace(year=b.year + 1)
        out.add((a, b))
    return sorted(out)


def stay_for_payout(paid_on, stays):
    """지급 메일 날짜 → 그 예약의 (체크인, 체크아웃). 에어비앤비는 체크인 약 24시간 뒤에
    지급한다 — 지급일 하루 전 체크인을 먼저, 없으면 사흘 안쪽에서 하나뿐일 때만."""
    exact = [s for s in stays if s[0] == paid_on - datetime.timedelta(days=1)]
    if len(exact) == 1:
        return exact[0]
    near = [s for s in stays if paid_on - datetime.timedelta(days=3) <= s[0] < paid_on]
    return near[0] if len(near) == 1 else None


def main():
    dry = '--dry' in sys.argv
    dump = '--dump' in sys.argv
    # 예약은 몇 달 전에 잡힌다 — 체크인 날 넣으려면 그만큼 거슬러 본다.
    days = 400
    if '--days' in sys.argv:
        days = int(sys.argv[sys.argv.index('--days') + 1])

    mails, stays = fetch(days)
    parsed = [(s, parse(s, t, d)) for s, t, d in mails]
    other = sum(1 for _, p in parsed if p['listing'] not in (None, LISTING))
    parsed = [(s, p) for s, p in parsed if p['listing'] in (None, LISTING)]
    if other:
        print(f'다른 숙소 메일 {other}통 건너뜀')
    if dump:
        # 로컬에서만 — 메일을 어떻게 읽었는지 본다(게스트 이름은 제목에서 가린다).
        for s, p in parsed:
            print(re.sub(r'[가-힣A-Za-z]+님', '○○님', s)[:70])
            print('   ', {k: (str(v) if v is not None else None) for k, v in p.items()})
            if p['kind'] == 'payout':
                print('    → 대화 제목으로 찾은 숙박:', stay_for_payout(p['paid_on'], stays))
        print('대화 제목의 숙박:', [(str(a), str(b)) for a, b in stays])
        return

    tok, uid = login()
    units = sb('/rest/v1/airbnb_units?select=id,name,status', token=tok)
    if not units:
        print('호점 없음 — 건너뜀')
        return
    default = next((u for u in units if u.get('status') == 'open'), units[0])
    today = datetime.datetime.now(KST).date()
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()

    # ① 예약 표 — 확정 메일을 처음 본 순간 적어 둔다(메일함이 최근 400통만 보여서).
    cols = 'id,code,checkin,nights,payout,status,entered_at'
    has_guests = True            # 인원 칸(0076) — 없으면 인원만 빼고 예전처럼 돈다
    try:
        try:
            rows = sb(f'/rest/v1/airbnb_reservations?select={cols},guests', token=tok)
        except urllib.error.HTTPError as ex:
            if ex.code != 400:
                raise
            has_guests = False
            rows = sb(f'/rest/v1/airbnb_reservations?select={cols}', token=tok)
        saved = {r['code']: r for r in rows or []}
        has_table = True
    except urllib.error.HTTPError:
        saved, has_table = {}, False
        print('예약 표 없음(0073 실행 전?) — 메일만 본다')

    cancelled = {p['code'] for _, p in parsed if p['kind'] == 'cancel' and p['code']}
    stored = 0
    for _, p in parsed:
        if not has_table or p['kind'] != 'confirm':
            continue
        if not (p['code'] and p['checkin'] and p['nights'] and p['payout']):
            continue
        row = {'checkin': p['checkin'].isoformat(),
               'checkout': p['checkout'].isoformat() if p['checkout'] else None,
               'nights': p['nights'], 'payout': p['payout'],
               'status': 'cancelled' if p['code'] in cancelled else 'confirmed'}
        if has_guests and p['guests']:
            row['guests'] = p['guests']
        old = saved.get(p['code'])
        # 인원 칸을 나중에 만들었으면 이미 적힌 예약에도 채운다.
        if old is not None and row.get('guests') and not old.get('guests') \
                and old.get('id') and not dry:
            sb(f"/rest/v1/airbnb_reservations?id=eq.{old['id']}", 'PATCH',
               {'guests': row['guests']}, token=tok)
            old['guests'] = row['guests']
        if old is None:
            if not dry:
                got = sb('/rest/v1/airbnb_reservations', 'POST',
                         {'user_id': uid, 'code': p['code'], **row}, token=tok)
                saved[p['code']] = got[0] if got else {'code': p['code'], **row}
            stored += 1
        elif old.get('status') != row['status'] and not dry:
            sb(f"/rest/v1/airbnb_reservations?id=eq.{old['id']}", 'PATCH',
               {'status': row['status']}, token=tok)
            old['status'] = row['status']
    for code in cancelled:
        old = saved.get(code)
        if old and old.get('status') != 'cancelled' and not dry:
            sb(f"/rest/v1/airbnb_reservations?id=eq.{old['id']}", 'PATCH', {'status': 'cancelled'}, token=tok)
            old['status'] = 'cancelled'

    def mark(code):
        r = saved.get(code)
        if has_table and r and r.get('id') and not r.get('entered_at') and not dry:
            sb(f"/rest/v1/airbnb_reservations?id=eq.{r['id']}", 'PATCH', {'entered_at': now}, token=tok)
            r['entered_at'] = now

    def already(code, unit, checkin, nights):
        dup = sb(f"/rest/v1/airbnb_transactions?select=id&memo=ilike.*{code}*", token=tok)
        if not dup:
            # 손으로 먼저 넣은 같은 예약 — 같은 체크인일·같은 박수
            dup = sb(f"/rest/v1/airbnb_transactions?select=id&unit_id=eq.{unit['id']}"
                     f"&txn_date=eq.{checkin}&nights=eq.{nights}&payout=gt.0", token=tok)
        return bool(dup)

    def insert(code, unit, checkin, nights, payout, how):
        if not dry:
            sb('/rest/v1/airbnb_transactions', 'POST', {
                'user_id': uid,
                'unit_id': unit['id'],
                'txn_date': checkin.isoformat(),
                'nights': nights,
                'payout': payout,
                'cleaning_cost': CLEANING,
                'memo': f"예약 {code} ({how})",
            }, token=tok)

    # ② 넣을 예약 — 이번에 읽은 확정 메일 + 표에 남아 있는(메일은 밀려난) 예약
    todo = {}
    unread = 0
    early_days, wait_days = [], []
    for _, p in parsed:
        if p['kind'] != 'confirm':
            continue
        if not (p['code'] and p['checkin'] and p['nights'] and p['payout']):
            unread += 1              # 확정 메일인데 칸을 다 못 읽었다 — 형식이 바뀌었나
            continue
        todo[p['code']] = (p['checkin'], p['nights'], p['payout'])
    from_table = 0
    for code, r in saved.items():
        if r.get('status') != 'confirmed' or r.get('entered_at') or code in todo:
            continue
        checkin = datetime.date.fromisoformat(r['checkin'])
        if checkin < START:
            continue
        todo[code] = (checkin, int(r['nights']), int(float(r['payout'])))
        from_table += 1

    added = skipped = removed = 0
    for p in (p for _, p in parsed if p['kind'] == 'cancel' and p['code']):
        rows = sb(f"/rest/v1/airbnb_transactions?select=id"
                  f"&memo=ilike.*{p['code']}*&memo=ilike.*{TAG}*", token=tok)
        for r in rows:
            if not dry:
                sb(f"/rest/v1/airbnb_transactions?id=eq.{r['id']}", 'DELETE', token=tok)
            removed += 1
    for code, (checkin, nights, payout) in todo.items():
        if code in cancelled:
            continue
        if checkin < START:
            early_days.append(checkin)
            continue
        # 체크인 날 넣는다 — 손으로 넣던 방식 그대로. 미리 넣으면 아직 안 온
        # 달의 매출이 «누적»에 섞이고, 취소되면 숫자가 출렁인다.
        if checkin > today:
            wait_days.append(checkin)
            continue
        # 한 번 넣은 예약은 다시 넣지 않는다. 사용자가 그 줄을 고쳐 놓으면
        # (후기 작업 숙박 → 수입 0·메모 변경) 아래 «already» 가 같은 예약을
        # 못 알아보고 매시간 원래 줄을 또 넣었다 — 11/18·11/19.
        if (saved.get(code) or {}).get('entered_at'):
            skipped += 1
            continue
        if already(code, default, checkin, nights):
            skipped += 1
            mark(code)
            continue
        insert(code, default, checkin, nights, payout, TAG)
        mark(code)
        added += 1

    # ③ 그래도 없는 예약 — 체크인 다음 날 오는 «대금 지급» 메일로 채운다.
    #    확인 코드·수령액은 지급 메일에서, 체크인일·박수는 게스트 대화 제목에서.
    by_payout = 0
    extra_days = []
    for _, p in parsed:
        if p['kind'] != 'payout' or not (p['code'] and p['payout']):
            continue
        if p['code'] in todo or p['code'] in cancelled or p['code'] in saved:
            continue                 # 확정 메일·표로 이미 다룬 예약 (표에서 취소된 것 포함)
        stay = stay_for_payout(p['paid_on'], stays)
        if not stay:
            # 숙박에 묶이지 않는 지급 — 게스트가 낸 보상금(해결 센터), 취소 위약금, 조정금 등.
            # 12/5 보상금이 «숙박을 못 찾았다»며 버려져 앱에 안 보였다. 받은 돈은 받은 날
            # «추가지급»으로 넣는다(박수 0 — 예약 건수·박수에는 안 섞인다).
            if p['paid_on'] < START:
                continue
            dup = sb(f"/rest/v1/airbnb_transactions?select=id&memo=ilike.*{p['code']}*", token=tok) \
                or sb(f"/rest/v1/airbnb_transactions?select=id&unit_id=eq.{default['id']}"
                      f"&txn_date=eq.{p['paid_on']}&extra_income=eq.{p['payout']}", token=tok)
            if dup:
                continue
            if not dry:
                sb('/rest/v1/airbnb_transactions', 'POST', {
                    'user_id': uid, 'unit_id': default['id'],
                    'txn_date': p['paid_on'].isoformat(), 'nights': 0,
                    'extra_income': p['payout'],
                    'memo': f"지급 {p['code']} ({TAG}·지급, 숙박 없음 — 보상금 등)",
                }, token=tok)
            extra_days.append(p['paid_on'])
            continue
        checkin, checkout = stay
        nights = (checkout - checkin).days
        if checkin < START:
            continue
        if already(p['code'], default, checkin, nights):
            continue
        insert(p['code'], default, checkin, nights, p['payout'], f'{TAG}·지급')
        if has_table and not dry:
            got = sb('/rest/v1/airbnb_reservations', 'POST', {
                'user_id': uid, 'code': p['code'], 'checkin': checkin.isoformat(),
                'checkout': checkout.isoformat(), 'nights': nights, 'payout': p['payout'],
                'status': 'confirmed', 'entered_at': now}, token=tok)
        by_payout += 1

    if '--diag' in sys.argv:
        # 날짜·박수만(금액·이름·코드 없음) — 공개 로그에서 «무엇이 빠졌나»를 본다.
        since = (today - datetime.timedelta(days=30)).isoformat()
        tx = sb(f"/rest/v1/airbnb_transactions?select=txn_date,nights,payout,memo"
                f"&txn_date=gte.{since}&order=txn_date", token=tok) or []
        print('  [장부 최근 30일]', [f"{t['txn_date'][5:]}/{t['nights']}박/{'수입' if float(t['payout'] or 0) > 0 else '0'}"
                                   f"/{'메일' if TAG in (t.get('memo') or '') else '손'}" for t in tx])
        print('  [예약 표 최근]', sorted(f"{r['checkin'][5:]}/{r['nights']}박/{r['status'][:4]}/{'넣음' if r.get('entered_at') else '-'}"
                                      for r in saved.values() if r['checkin'] >= since))
        for _, p in parsed:
            if p['kind'] == 'payout' and p['code']:
                hit = sb(f"/rest/v1/airbnb_transactions?select=txn_date&memo=ilike.*{p['code']}*", token=tok)
                print(f"  [지급 {p['paid_on']}] 코드가 장부 메모에 {'있음 ' + str([h['txn_date'] for h in hit]) if hit else '없음'}"
                      f" · 예약 표에 {'있음' if p['code'] in saved else '없음'}")
    pre = '[dry] ' if dry else ''
    print(f'{pre}에비 메일 {len(mails)}통 — 예약 추가 {added} · 지급 메일로 추가 {by_payout}'
          f' · 추가지급 {len(extra_days)}'
          f' · 이미 있음 {skipped} · 체크인 전 {len(wait_days)} · 취소 반영 {removed} · 못 읽음 {unread}')
    if has_table:
        print(f'  예약 표: 새로 적음 {stored} · 메일이 밀려나 표에서 꺼냄 {from_table}')
    md = lambda ds: ', '.join(f'{d.month}/{d.day}' for d in sorted(set(ds))) or '없음'
    print(f'  체크인 기다리는 날: {md(wait_days)}')
    if extra_days:
        print(f'  숙박 없는 지급(보상금 등) → 추가지급으로 넣음: {md(extra_days)}')
    print(f'  {START.month}/{START.day} 전 체크인(손으로 넣던 것, 건너뜀) 최근: {md(sorted(early_days)[-5:])}')


if __name__ == '__main__':
    main()
