"""Orca 로그인 프로필 하나를 한 번에 한 작업만 쓰게 하는 잠금(파일 flock, 프로세스 사이).

2026-12-13 사용자: «실제 상태 확인»을 항목별로 나란히 돌리되 «같은 프로필을 동시에 두 번 열지 않게».
핑펜 예약 목록과 블로그 수익은 둘 다 «네이버 블로그 여행» 프로필을 쓴다 — 나중에 온 쪽이 기다린다.

    with profile_lock(pid):              # 비면 바로, 아니면 풀릴 때까지(기본 15분) 기다림
    with profile_lock(pid, wait=0):      # 쓰는 중이면 Busy — 1시간마다 도는 백그라운드 읽기는 건너뛴다
"""
import contextlib
import fcntl
import os
import re
import time

DIR = os.path.expanduser('~/.cache/hy-capital/orca_locks')


class Busy(RuntimeError):
    pass


@contextlib.contextmanager
def file_lock(name, wait=900):
    os.makedirs(DIR, exist_ok=True)
    f = open(os.path.join(DIR, re.sub(r'[^\w.-]', '_', name) + '.lock'), 'w')
    end = time.time() + wait
    try:
        while True:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                if time.time() >= end:
                    raise Busy(f'{name} 를 다른 작업이 쓰는 중')
                time.sleep(1)
        yield
    finally:
        f.close()  # 닫으면 flock 도 풀린다


def profile_lock(pid, wait=900):
    return file_lock('profile_' + (pid or 'none'), wait)
