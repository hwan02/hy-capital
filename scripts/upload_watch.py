#!/usr/bin/env python3
"""앱에서 누른 요청(upload_commands INSERT)을 Supabase Realtime 으로 받아, 들어올 때만 upload_board.py 를 한 번 돌린다.

2026-12-28 주인: «1분마다 확인하고 5분마다 새로 정리하는 것을 없앤다. 새로고침 버튼을 눌렀을 때만».
- launchd com.hwan02.hy-capital.upload-board 가 이 파일을 KeepAlive 로 띄운다(2026-12-28 바꿈). 주기 확인은 없다.
  `python3 scripts/upload_watch.py install` 은 구독이 되는지 먼저 보고 그 launchd 를 이 파일로 바꾼다(새 맥에서).
- 매일 08:00 한 번은 launchd com.hwan02.hy-capital.upload-board-daily 가 upload_board.py --sync 로 올린다.
- 연결이 붙을 때마다(처음·다시 연결) 한 번 돌린다 — 끊긴 사이에 들어온 요청을 놓치지 않게.
- 끊기면 다시 연결만 한다(2초부터 60초까지 늘려 가며). 표를 주기로 읽는 방식으로 돌아가지 않는다.
- 25초마다 보내는 heartbeat 는 Realtime 이 연결을 유지하는 데 필요한 신호다(표는 안 읽는다). 토큰은 만료 전에 바꿔 준다.
- 일은 새 프로세스(upload_board.py)가 한다 — 스크립트를 고치면 다음 요청부터 바로 새 코드로 돈다.
- 표가 Realtime 에 올라가 있어야 한다: supabase/migrations/0105_upload_commands_realtime.sql
"""
import base64
import datetime
import json
import os
import plistlib
import socket
import ssl
import struct
import subprocess
import sys
import threading
import time
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import ypp_shorts as yp  # noqa: E402

BEAT = 25
TOPIC = 'realtime:upload-commands'
kick = threading.Event()


def log(*a):
    print(f'{datetime.datetime.now():%m/%d %H:%M:%S} [realtime]', *a, flush=True)


def worker():
    """요청이 왔을 때만 깬다. 도는 중에 또 오면 끝난 뒤 한 번 더 돈다."""
    while True:
        kick.wait()
        for wait in (0, 3, 10):  # 네트워크가 잠깐 끊겼을 때만 다시. 그래도 안 되면 다음 요청·다음 연결 때 처리된다
            time.sleep(wait)
            kick.clear()
            try:
                if subprocess.run([sys.executable, os.path.join(HERE, 'upload_board.py'), '--once'], timeout=1800).returncode == 0:
                    break
            except Exception as ex:  # noqa: BLE001
                log('요청 처리 실패:', ex)


class Socket:
    """표준 라이브러리만 쓰는 작은 WebSocket 클라이언트(글자 프레임)."""

    def __init__(self, url):
        p = urllib.parse.urlsplit(url)
        raw = socket.create_connection((p.hostname, 443), timeout=20)
        self.s = ssl.create_default_context().wrap_socket(raw, server_hostname=p.hostname)
        self.buf, self.parts = b'', []
        key = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall((f'GET {p.path}?{p.query} HTTP/1.1\r\nHost: {p.hostname}\r\nUpgrade: websocket\r\n'
                        f'Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n').encode())
        while b'\r\n\r\n' not in self.buf:
            self._more()
        head, self.buf = self.buf.split(b'\r\n\r\n', 1)
        if b' 101 ' not in head.split(b'\r\n')[0]:
            raise ConnectionError(head.split(b'\r\n')[0].decode(errors='replace'))

    def _more(self):
        d = self.s.recv(65536)
        if not d:
            raise ConnectionError('서버가 연결을 닫음')
        self.buf += d

    def _frame(self):
        b = self.buf
        if len(b) < 2:
            return None
        n, at = b[1] & 127, 2
        if n == 126:
            if len(b) < 4:
                return None
            n, at = struct.unpack('>H', b[2:4])[0], 4
        elif n == 127:
            if len(b) < 10:
                return None
            n, at = struct.unpack('>Q', b[2:10])[0], 10
        if len(b) < at + n:
            return None
        self.buf = b[at + n:]
        return b[0] & 128, b[0] & 15, b[at:at + n]

    def send(self, data, op=1):
        n, mask = len(data), os.urandom(4)
        head = bytes([128 | op]) + (bytes([128 | n]) if n < 126 else
                                    bytes([254]) + struct.pack('>H', n) if n < 65536 else
                                    bytes([255]) + struct.pack('>Q', n))
        self.s.settimeout(20)
        self.s.sendall(head + mask + bytes(c ^ mask[i % 4] for i, c in enumerate(data)))

    def recv(self, timeout):
        """다음 글 하나. timeout 초 안에 안 오면 None."""
        end = time.monotonic() + timeout
        while True:
            f = self._frame()
            if f:
                fin, op, data = f
                if op == 8:
                    raise ConnectionError('서버가 연결을 닫음')
                if op == 9:
                    self.send(data, 10)
                elif op in (0, 1, 2):
                    self.parts.append(data)
                    if fin:
                        text, self.parts = b''.join(self.parts).decode(), []
                        return text
                continue
            left = end - time.monotonic()
            if left <= 0:
                return None
            self.s.settimeout(left)
            try:
                self._more()
            except TimeoutError:
                return None

    def close(self):
        try:
            self.s.close()
        except OSError:
            pass


def login():
    t = yp.login()
    if not t:
        raise RuntimeError('앱 로그인 실패 — 키체인 hy-capital-app 비밀번호를 확인')
    part = t.split('.')[1]
    return t, json.loads(base64.urlsafe_b64decode(part + '=' * (-len(part) % 4)))['exp']


def listen(on_ready):
    """붙어 있는 동안 돌아오지 않는다. 끊기면 예외."""
    tok, exp = login()
    ws = Socket(yp.URL.replace('https://', 'wss://') + '/realtime/v1/websocket?vsn=1.0.0&apikey=' + yp.ANON)
    ref = 0

    def send(topic, event, payload):
        nonlocal ref
        ref += 1
        ws.send(json.dumps({'topic': topic, 'event': event, 'payload': payload, 'ref': str(ref)}).encode())
        return str(ref)

    try:
        send(TOPIC, 'phx_join', {'access_token': tok, 'config': {'postgres_changes': [
            {'event': 'INSERT', 'schema': 'public', 'table': 'upload_commands'}]}})
        beat, waiting = time.monotonic() + BEAT, None
        while True:
            text = ws.recv(max(0, beat - time.monotonic()))
            if text is None:
                if waiting:
                    raise ConnectionError('heartbeat 답이 없음')
                if time.time() > exp - 300:
                    tok, exp = login()
                    send(TOPIC, 'access_token', {'access_token': tok})
                waiting, beat = send('phoenix', 'heartbeat', {}), time.monotonic() + BEAT
                continue
            m = json.loads(text)
            ev, p = m.get('event'), m.get('payload') or {}
            if ev == 'phx_reply' and m.get('ref') == waiting:
                waiting = None
            elif ev == 'postgres_changes':
                r = (p.get('data') or {}).get('record') or {}
                log('요청:', r.get('channel_key'), r.get('action'), r.get('ref') or '')
                kick.set()
            elif ev == 'system' and p.get('extension') == 'postgres_changes':
                if p.get('status') != 'ok':
                    raise RuntimeError('구독 거절: ' + str(p.get('message'))[:200])
                on_ready()
            elif ev in ('phx_error', 'phx_close') or (ev == 'phx_reply' and p.get('status') == 'error'):
                raise ConnectionError(f'{ev} {json.dumps(p, ensure_ascii=False)[:200]}')
    finally:
        ws.close()


class Ready(Exception):
    pass


def install():
    """구독이 될 때만 launchd 를 바꾼다. 거절되면 예외로 끝나고 옛 작업은 그대로 돈다."""
    def ready():
        raise Ready
    try:
        listen(ready)
    except Ready:
        pass
    label = 'com.hwan02.hy-capital.upload-board'
    path = os.path.expanduser(f'~/Library/LaunchAgents/{label}.plist')
    with open(path, 'rb') as f:
        d = plistlib.load(f)
    d.pop('StartInterval', None)
    d.update(ProgramArguments=[d['ProgramArguments'][0], os.path.abspath(__file__)], KeepAlive=True, RunAtLoad=True)
    with open(path, 'wb') as f:
        plistlib.dump(d, f)
    dom = f'gui/{os.getuid()}'
    subprocess.run(['launchctl', 'bootout', f'{dom}/{label}'], capture_output=True)
    for _ in range(10):  # 옛 프로세스가 내려가는 동안은 bootstrap 이 거절된다
        if subprocess.run(['launchctl', 'bootstrap', dom, path], capture_output=True).returncode == 0:
            print('바꿨다:', path)
            return
        time.sleep(1)
    sys.exit(f'launchd 에 못 올렸다 — launchctl bootstrap {dom} {path}')


def main():
    os.environ.setdefault('AUTO_EMAIL', 'demo@hycapital.app')
    socket.setdefaulttimeout(30)  # 로그인 요청이 멈춰 서지 않게
    if sys.argv[1:] == ['install']:
        return install()
    threading.Thread(target=worker, daemon=True).start()
    wait = 2

    def ready():
        nonlocal wait
        wait = 2
        log('연결됨')
        kick.set()

    while True:
        try:
            listen(ready)
        except Exception as ex:  # noqa: BLE001
            log(f'끊김: {ex} → {wait}초 뒤 다시 연결')
        time.sleep(wait)
        wait = min(wait * 2, 60)


if __name__ == '__main__':
    main()
