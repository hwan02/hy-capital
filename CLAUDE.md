# HY CAPITAL

개인 CFO 앱. Flutter 웹 + Supabase, Vercel 배포(https://hy-capital.vercel.app). 사용자 혼자 쓴다.

## 절대 규칙

- **글자 크기는 `AppFont.*` 토큰만 쓴다.** 임의 숫자(`13`, `14.5`) 금지 — `lib/core/theme/app_theme.dart:44`.
  `hero 34 · display 22 · title 18 · section 16 · body 14 · label 12.5 · caption 11.5 · micro 10.5`
- **마이그레이션은 사용자가 Supabase SQL Editor에서 직접 실행한다.** `supabase/migrations/`에 파일을 만들고 실행을 부탁한다. 실행됐다고 가정하지 않는다.
- **공개 저장소다** (github.com/hwan02/hy-capital). 비밀번호·이메일·토큰을 코드나 커밋에 넣지 않는다. 시크릿은 `String.fromEnvironment` + `env.local.json`(gitignore) + Vercel 환경변수.
- 사용자 회사(한샘) 관련 내용은 이 저장소에 넣지 않는다.
- **쿠팡파트너스 API는 `coupang_guard` 경유만** (2026-12-21 주인 «쿠팡 안 막히게 확실하게 해»: 분당 50회를 넘으면 24시간 차단·경고, 3회면 이용 제한). `scripts/coupang_stats.py`처럼 partners.coupang.com `/api/v1/*`를 부를 땐 `~/orca/sync/tools/coupang_guard.py`(`cg.partners_fetch` 등)로 한 번에 요청 하나씩만 부른다. 브라우저 안에서 반복문으로 몰아 부르지 않는다. 막혀 있으면(`coupang_guard.py status`) 그날은 건너뛴다.
- **표기는 공시가 말고 «공주가»** (주인 지시 2026-12-17: «공시가가 아니라 공주가로 써달라니까 절대 안고치네 고쳐 좀»). 공시가격도 공주가격으로. 화면 글자·주석·스크립트 출력·DB 표시 문자열 모두. 변수명·DB 열 이름(`official_price`, `gongsi` 등)은 그대로 둔다.

## 새 화면을 만들 때

화면은 `ModulePage`로 감싼다 (`lib/core/widgets/module_page.dart:9`) — `title` · `icon` · `color` · `action`(헤더 버튼) · `fab`(우하단 고정, 페이지가 길 때) · `children`.

**설명 부제목을 달지 않는다.** `SectionHeader`·`ModulePage`의 `subtitle`에 «~마다 쌓인다»·«~기준»·«수익화 = …» 같은 설명 문구를 넣지 않는다. 제목과 숫자만(2026-12-14 사용자: «이런것좀 넣지말라니까 왜 자꾸 넣냐»).

**화면 글자에 중간점(«·»)을 쓰지 않는다.** «평가 487만원 · 월 2.4만원»처럼 «·»로 잇지 말고 `Text`를 나눠 `Wrap(spacing: …)`으로 띄우거나 줄을 바꾼다. 폼 라벨·버튼·스낵바도 같다(2026-12-17 사용자: «중간점? 그건 절대 쓰지마»). 테스트로 막을 때는 `find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains('·'))`.

**새 위젯을 쓰기 전에 이미 있는 것을 찾는다:**

| 필요한 것 | 쓸 것 | 위치 |
|---|---|---|
| 카드 | `GlassCard` | `lib/core/widgets/common.dart:7` |
| 섹션 제목(+trailing) | `SectionHeader` | `common.dart:44` |
| 작은 배지 | `Pill` | `common.dart:194` |
| 진행바 | `ProgressBar` | `common.dart:167` |
| 빈 상태 | `EmptyState` | `common.dart:220` |
| 로딩/에러 | `AsyncStatus.loading` / `.error` | `common.dart:248` |
| 추가 버튼 | `AddButton` | `lib/core/edit/builtin_crud.dart:55` |
| 카드 수정/삭제 메뉴 | `RecordMenu` | `builtin_crud.dart:81` |
| 반응형 그리드 | `ResponsiveGrid` | `module_page.dart:114` |
| 월별 추이 | `MonthlyTracker` | `lib/core/widgets/monthly_tracker.dart:16` |
| 날짜별 추이 선그래프 | `TrendChart` + `TrendSeries` | `lib/core/widgets/trend_chart.dart` |
| 탭 안 하위 탭·필터 칩 | `ChoicePill` (큰 탭은 `ModuleTab`) | `common.dart` |

**포맷:** 금액 표시는 `Won.compact` (`lib/core/format/formatters.dart:4`), D-day는 `Dates.dday` (`formatters.dart:41`), "4.5억"·"45,000만"·"760800000" 파싱은 `parseWon` (`lib/core/format/won_parse.dart`).

**금액 «입력»은 `MoneyField` 만 쓴다** (`lib/core/widgets/money_field.dart`). `TextField`를 직접 쓰지 않는다 — 콤마 자동 삽입과 오른쪽 한글 환산(«1,000만원»)이 앱 전체에서 같아야 한다. 촘촘한 곳은 `dense: true`.

## 데이터

- Riverpod. 프로바이더는 `lib/core/data/data_providers.dart`. **쓰기 후 `invalidateAll(ref)`** (`data_providers.dart:544`).
- 모델은 `lib/models/models.dart`. Supabase 컬럼은 snake_case, Dart는 camelCase — `fromMap`에서 변환.
- **편집 폼은 화면에 직접 만들지 않는다.** `BuiltinSpec`에 필드를 선언하고(`lib/core/edit/builtin_specs.dart:6`) `editBuiltinRecord(context, ref, spec)` / `deleteBuiltinRecord(...)`를 호출한다. 필드 타입은 `FieldSpec`(`lib/core/edit/field_spec.dart:63`) — `text·longtext·number·money·percent·date·boolean·select`.
- 새 테이블은 RLS 필수. 기존 마이그레이션의 `own - select/insert/update/delete` 정책을 복사한다.

## Flutter 웹 함정 (실제로 물린 것들)

- `launchUrl`에 **`webOnlyWindowName: '_blank'`** 를 넣지 않으면 새 탭이 안 열린다.
- **가로 스크롤을 쓰지 않는다.** 스와이프가 브라우저 뒤로가기로 먹힌다. 칩·태그·필터는 `Wrap`.
- `PopupMenuButton`은 `icon`과 `child`를 **동시에** 줄 수 없다 (assert).
- 한글은 `main.dart.js`에서 `\uXXXX`로 나온다 — 배포 검증 시 문자열 grep이 안 된다.
- 브라우저가 이전 JS 모듈을 캐시해서 "안 고쳐졌다"로 보일 수 있다. 원인은 Flutter 서비스워커(offline-first)였다 — `build.sh`에서 `--pwa-strategy=none` + 자폭 워커로 껐다(2026-09-29). 그래도 이상하면 캐시 삭제 후 새로고침으로 확인한다.
- 미리보기 브라우저는 팝업을 막는다 — **링크 열림은 검증할 수 없다.** 확인 못 했다고 말한다.

## 배포

`vercel.json` → `bash build.sh`. **`buildCommand`는 256자 제한**이라 인라인 금지, 반드시 스크립트에 위임한다.
`main`에 푸시하면 Vercel이 자동 배포한다. `build.sh`가 Flutter를 클론하고 `--dart-define`으로 시크릿을 주입한다.

배포·검증 절차는 `/hy-ship` 스킬을 쓴다.

## 도메인 (사용자 맥락)

`knowledge/*.json` = 자료실 원본. **화면 방향을 정하기 전에 여기를 먼저 읽는다** — 사용자가 확정해둔 투자 전략과 자금 조건이 여기 있고, 앱이 그것과 어긋나 있는 경우가 실제로 있었다. 앱에서는 **경매 → 자료실** 탭.

새 자료를 넣을 때는 `/hy-knowledge`, 메뉴 방향을 잡을 때는 `/hy-plan`.
경매 DB(행크옥션)는 맥 launchd가 매시 20분에 조금씩 받는다. 다른 맥으로 옮기기, 확인, 멈췄을 때는 `/hy-auction-sync`.

## 부동산 (옛 `~/orca/projects/부동산`, 2026-12-23 합침)

- 경매 물건 DB 조회·권리분석·바토너 대리입찰은 `auction-db`, 임장대시보드(imjang-dashboard.vercel.app) 채우기와 코칭권 메일은 `imjang-dashboard` 스킬로 한다.
- 구역 사진·지도·엑셀·메모는 `realestate/`(이 맥에만, gitignore). 개인정보가 섞여 있어 git에 올리지 않는다. 메일 주소는 `realestate/연락처.md`.
- 브라우저는 부동산 Orca 프로필을 그대로 쓴다: «부동산 (Supabase hy-capital)» `f150d0d1-5d71-4315-b1ce-d887b59e2a53`(Supabase, 임장대시보드, 지메일, 정부24), «부동산 (행복재테크 카페)» `11c4de40-33a7-4586-b347-bbc76bf6a6b9`, «부동산 (온비드 오르테라)» `28eeb858-a23a-4bae-936e-7c8db9f626f1`. 행크옥션은 Default 프로필(사용자 카카오 로그인).
- 사람이 보는 글자(엑셀, 대시보드 입력, 메일, 보고)도 공시가 말고 공주가로 쓴다.
