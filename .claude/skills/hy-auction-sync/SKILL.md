---
name: hy-auction-sync
description: HY CAPITAL 경매 DB(행크옥션 경매, 공매 목록, 공주가, 임차인과 등기 상세, 공매 명세서, 정비구역, 방 수, 경공매 달력 새 회차)를 매시간 조금씩 받아 오는 맥 launchd 작업을 다른 맥(집 맥북)으로 옮기거나, 돌고 있는지 확인하거나, 멈췄을 때 고친다. "경매 DB 동기화", "집 맥북에 동기화 옮겨", "경매 DB 업데이트 되고 있어?", "행크 401", "동기화 멈췄어요 슬랙" 이라고 하거나 /hy-auction-sync 를 부를 때 쓴다.
---

# 경매 DB 매시 동기화

`scripts/sync_auction_market.py --hourly`를 launchd가 **매시 20분**에 돌린다(2026-12-17부터, 그 전엔 매일 06:40 한 번에 전부).

- 한 번에: 권리 상세 200, 공주가 150, 공매 40, 공주가격알리미 40건. 목록은 3시간마다, 구역, 행크 지도, 방 수는 20시간마다.
- 행크옥션은 공식 API가 없어 **로그인된 Orca 탭 안에서** 부른다. 맥이 깨어 있고 그 탭의 행크 로그인이 살아 있어야 돈다.
- 행크는 한 계정 한 세션이다. **두 맥이 같이 돌면 서로 로그아웃시킨다.** 그래서 `--install` 한 맥이 «맡은 맥»이 되고(앱 파일 저장소 `knowledge/<user id>/sync/auction_host.json`), 나머지 맥의 매시 작업은 `<맥 이름> 맥이 맡고 있어 건너뜀`만 찍고 끝난다.
- 공주가 단계가 느린 건 행크 시세 API가 한 건 6초라서다. 묶음을 키우면 Orca eval 60초 제한에 걸리고, 많이 보내면 행크가 늦춘다.

## 다른 맥(집 맥북)으로 옮기기

맡은 맥만 바꾸면 된다. 원래 맥은 끄지 않아도 다음 시각부터 알아서 건너뛴다.

1. 저장소를 최신으로: `git pull` (없으면 `git clone https://github.com/hwan02/hy-capital`).
2. `/usr/bin/python3`이 있는지 본다. 없으면 `xcode-select --install`(launchd가 이 파이썬으로 돈다).
3. Orca를 연다. 이름이 **«HY CAPITAL»로 시작하는 프로필**(예: «HY CAPITAL 부동산 (개인)»)이 있어야 한다. 없으면 만든다.
   - 그 프로필 탭에서 `https://hy-capital.vercel.app` 에 로그인한다(앱 토큰을 여기서 읽는다).
   - 같은 프로필 탭에서 `https://www.hauction.co.kr` 에 로그인한다. 다른 기기에서 행크에 다시 로그인하면 여기가 풀린다.
   - 로그인은 사용자가 직접 한다(본인 확인). Claude는 탭을 열어 주고 기다린다.
   - «HY CAPITAL» 프로필이 없으면 행크는 기본(Default) 프로필 탭으로, 앱 토큰은 키체인 비밀번호로 받는다. 집 맥북(«서승환의 MacBook Pro»)은 2026-12-17 이렇게 옮겼다(기본 프로필 행크 카카오 로그인).
4. 슬랙 알림을 받으려면 `env.local.json`(git에 없다)을 원래 맥에서 가져와 저장소 맨 위에 둔다. `SLACK_WEBHOOK`만 있으면 된다. 없어도 동기화는 돈다.
5. 설치하고 맡는다:
   ```bash
   python3 scripts/sync_auction_market.py --install
   ```
   `매시 동기화를 이 맥(<이름>)이 맡는다 — 전에는 <원래 맥 이름>` 이 나오면 된다.
6. 바로 한 번 돌려 확인한다(10분쯤, 첫 회차는 하루 한 번 단계까지 돈다):
   ```bash
   launchctl kickstart gui/$(id -u)/com.ssh.hycapital.auction
   tail -f ~/Library/Logs/hy_capital_auction.log     # «끝 (N분)» 이 나오면 성공
   ```
7. 맥북은 뚜껑을 닫거나 잠들면 안 돈다(깨면 한 번 몰아서 돈다). 집에서 계속 돌리려면 전원에 꽂고, 시스템 설정 › 배터리 › 옵션에서 «전원 어댑터 연결 시 디스플레이가 꺼져도 자동으로 잠자기 방지»를 켠다.

다시 원래 맥으로 돌리려면 그 맥에서 5번만 하면 된다. 아예 끄려면 그 맥에서 `launchctl bootout gui/$(id -u)/com.ssh.hycapital.auction`.

## 돌고 있는지 보기

- 로그: `~/Library/Logs/hy_capital_auction.log`. 회차마다 `── 12-17 14:20 calendar,detail,price,…` 머리줄과 `끝 (N분)`이 찍힌다.
- 단계별 마지막 시각: `~/Library/Application Support/hy-capital/auction_sync.json`
- 작업 상태: `launchctl print gui/$(id -u)/com.ssh.hycapital.auction | grep -E "state|last exit"`
- 앱에서: 경매 찾기 위 «읽은 것 N건»이 늘어나면 돌고 있는 것이다.

## 멈췄을 때

| 증상(로그, 슬랙) | 원인 | 할 일 |
|---|---|---|
| `행크옥션: 401 — 탭에서 다시 로그인해야 한다` | 다른 기기에서 행크에 로그인해 이 맥 탭이 풀렸다 | 맡은 맥의 Orca «HY CAPITAL» 프로필에서 행크 다시 로그인. 다음 정각 20분에 이어서 돈다. 로그아웃이나 «Orca 탭 오류»인 동안은 list·detail·price·onbid만 건너뛰고 calendar·realty·zones·hank·rooms는 계속 돈다(2026-12-28) |
| `앱 탭에 로그인 토큰이 없다` | 앱 로그인이 풀렸다 | 같은 프로필에서 hy-capital.vercel.app 다시 로그인 |
| `Orca 프로필 «HY CAPITAL…» 가 없다` | 프로필 이름이 다르다 | 프로필 이름을 «HY CAPITAL …»로 시작하게 바꾼다 |
| `… 맥이 맡고 있어 건너뜀` 만 찍힌다 | 다른 맥이 맡았다 | 정상. 이 맥에서 돌리려면 `--install` |
| `포털 BZ… 실패: HTTP Error 403` | 서울도시공간포털이 POST에 CSRF 토큰을 요구한다(응답 본문 `ERR.CSRF`, 차단 아님). 2026-12-29 고침 | 포털 POST는 `scripts/seoul_portal.py`로만 부른다. 또 나면 응답 본문의 `msgCd`부터 본다 |
| 슬랙 «다시 돌아요» | 멈췄다가 다시 돈다 | 할 일 없음. 멈춤 알림은 처음 한 번만 간다 |
| `No such file or directory: 'scutil'` | launchd PATH 에 /usr/sbin 이 없어 맡은 맥 이름을 못 읽었다(12-17 14:54~22:50 어느 맥이든 매시 작업이 매번 멈춤) | e057cd7 에서 고침 → 그 맥에서 `git pull` 후 `--install` |

## 하지 말 것

- 매시 20분 근처에 `sync_auction_market.py`를 손으로 또 돌리지 않는다. 같은 행크 탭에서 eval이 줄을 서서 둘 다 느려진다.
- 두 맥에 `--install`을 번갈아 하지 않는다. 마지막에 한 맥이 맡는다.
