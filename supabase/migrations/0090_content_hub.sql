-- «콘텐츠» 메뉴(옛 Shorts) — 체험단 · Shorts · 블로그 세 탭이 읽는 표 넷.
--
-- 왜 (2026-12-09 사용자: «shorts탭에 체험단이랑 shorts랑 블로그 각각 탭 하나씩 … 블로그에는
--   fit_check랑 핑펜 … 체험단은 드라이브 체험단리스트 참조 … 블로그 수수료 받는거 자료받아서 …
--   shorts에는 추이 … 블로그에도 추이 볼 수 있게 방문자수 등등»)
--
--   campaigns     체험단. 원본은 드라이브 «쇼츠/체험단_관리_리스트.xlsx»(클립체험단 clip-apply 스킬이 적는다).
--                 scripts/content_sync.py campaigns 가 엑셀과 통째로 맞춘다 — 앱은 읽기만 한다.
--   blog_stats    블로그 하루 한 줄. visitors 는 공개 방문자 그래프(최근 5일), 나머지는 그날 읽은 값.
--   blog_revenue  블로그 수수료 하루 한 줄 — 네이버 브랜드커넥트 쇼핑/여행 커넥트 실적(예상 수익, 주문 기준).
--   shorts_stats  유튜브 채널 하루 한 줄 — 구독자·유효 Shorts 조회수(90일).
--                 scripts/ypp_shorts.py 가 shorts_channels 를 고칠 때 같이 적는다.

create table if not exists public.campaigns (
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  no            int  not null,          -- 엑셀 No.
  platform      text,                   -- 레뷰(REVU)·클라우드리뷰·카카오·무신사 …
  title         text not null,          -- 업체명 / 캠페인명
  offer         text,                   -- 제공 상품 / 서비스 내역
  amount        numeric,                -- 제공 금액(원) — 모르면 null
  kind          text,                   -- 배송형·방문형·서비스 이용권 …
  channel       text,                   -- 리뷰 채널: 클립·블로그·카카오 …
  announced_on  date,                   -- 당첨 발표일
  receipt       text,                   -- 상품 수령 여부: 수령대기·수령완료·방문예정·방문완료
  received_on   date,
  due_on        date,                   -- 후기 마감일
  review        text,                   -- 후기 업로드 여부: 미작성·작성중·검수대기·업로드완료
  uploaded_on   date,
  memo          text,
  url           text,                   -- 캠페인(할 일) 주소
  synced_at     timestamptz not null default now(),
  primary key (user_id, no)
);

create table if not exists public.blog_stats (
  user_id         uuid not null default auth.uid() references auth.users(id) on delete cascade,
  blog            text not null,        -- 네이버 블로그 아이디: fit_check · ssh6582(핑펜)
  day             date not null,
  visitors        int,                  -- 그날 방문자
  total_visitors  int,                  -- 그날 읽은 누적 방문자
  neighbors       int,                  -- 이웃(구독자) 수
  posts           int,                  -- 글 수
  primary key (user_id, blog, day)
);

create table if not exists public.blog_revenue (
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  blog        text not null,
  day         date not null,
  source      text not null,            -- 쇼핑커넥트 · 여행커넥트
  clicks      int     not null default 0,
  orders      int     not null default 0,
  sales       numeric not null default 0, -- 판매·결제 금액
  commission  numeric not null default 0, -- 예상 수익(수수료)
  primary key (user_id, blog, day, source)
);

create table if not exists public.shorts_stats (
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  channel      text not null,           -- shorts_channels.name 과 같은 글자
  day          date not null,
  subscribers  int    not null default 0,
  views        bigint not null default 0, -- 유효 Shorts 조회수(최근 90일)
  primary key (user_id, channel, day)
);

do $$
declare t text;
begin
  foreach t in array array['campaigns', 'blog_stats', 'blog_revenue', 'shorts_stats'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "own - select" on public.%I', t);
    execute format('drop policy if exists "own - insert" on public.%I', t);
    execute format('drop policy if exists "own - update" on public.%I', t);
    execute format('drop policy if exists "own - delete" on public.%I', t);
    execute format('create policy "own - select" on public.%I for select using ((select auth.uid()) = user_id)', t);
    execute format('create policy "own - insert" on public.%I for insert with check ((select auth.uid()) = user_id)', t);
    execute format('create policy "own - update" on public.%I for update using ((select auth.uid()) = user_id)', t);
    execute format('create policy "own - delete" on public.%I for delete using ((select auth.uid()) = user_id)', t);
  end loop;
end $$;

-- Shorts 추이 처음 값 — GitHub Actions «수익화 갱신»(ypp.yml) 실행 로그에 남은 날짜별 값.
-- 11/27 은 Goals 시절(ypp_goals.py) 값이다. 그 사이 날짜는 기록이 없다.
insert into public.shorts_stats (user_id, channel, day, subscribers, views)
select u.id, v.channel, v.day::date, v.subs, v.views
  from (select id from auth.users order by created_at limit 1) u,
       (values
         ('생명의 순간', '2026-11-27', 1219, 170000), ('요정다이어리', '2026-11-27', 51, 100000), ('정치실검', '2026-11-27', 648, 39000),
         ('생명의 순간', '2026-12-04', 1236, 200000), ('요정다이어리', '2026-12-04', 52, 100000), ('정치실검', '2026-12-04', 1072, 41000),
         ('생명의 순간', '2026-12-05', 1240, 220000), ('요정다이어리', '2026-12-05', 56, 110000), ('정치실검', '2026-12-05', 1286, 42000),
         ('생명의 순간', '2026-12-06', 1247, 230000), ('요정다이어리', '2026-12-06', 60, 110000), ('정치실검', '2026-12-06', 1659, 43000),
         ('생명의 순간', '2026-12-07', 1252, 240000), ('요정다이어리', '2026-12-07', 61, 110000), ('정치실검', '2026-12-07', 1812, 49000),
         ('생명의 순간', '2026-12-08', 1253, 240000), ('요정다이어리', '2026-12-08', 78, 120000), ('정치실검', '2026-12-08', 1885, 56000),
         ('생명의 순간', '2026-12-09', 1254, 240000), ('요정다이어리', '2026-12-09', 105, 120000), ('정치실검', '2026-12-09', 2050, 110000)
       ) v(channel, day, subs, views)
on conflict do nothing;

-- 그 뒤 값 — 지금 채널 표에 있는 값(로그보다 새로우면).
insert into public.shorts_stats (user_id, channel, day, subscribers, views)
select user_id, name, stats_at, subscribers, views
  from public.shorts_channels
 where platform = 'YouTube' and stats_at is not null
on conflict (user_id, channel, day) do update
  set subscribers = excluded.subscribers, views = excluded.views;

-- 확인용
--   select channel, day, subscribers, views from public.shorts_stats order by channel, day;
--   select blog, day, visitors, neighbors from public.blog_stats order by blog, day desc limit 20;
