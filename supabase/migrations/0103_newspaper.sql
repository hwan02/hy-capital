-- 신문 메뉴 (2026-12-22).
--
-- 해외 신문·경제 매체의 주요 기사를 한국어 제목·요약으로 모아 두고(news_items),
-- 매체마다 마지막으로 가져왔는지(news_sources), 지표 숫자(market_indicators:
-- 공포탐욕지수·달러 인덱스·브렌트유)를 날짜별로 쌓는다.
-- 넣는 쪽은 scripts/newspaper.py (GitHub Actions newspaper.yml, 매일).

create table if not exists public.news_items (
  id           bigint generated always as identity primary key,
  user_id      uuid not null references auth.users(id) on delete cascade,
  source       text not null,           -- 매체 id (newspaper.py SOURCES)
  rank         int  not null default 0, -- 매체 안 순서
  title        text not null,           -- 한국어 제목
  summary      text,                    -- 한국어 요약(없으면 null)
  title_orig   text,                    -- 원문 제목
  url          text not null,
  published_at timestamptz,
  fetched_at   timestamptz not null default now()
);
create index if not exists news_items_user_source on public.news_items (user_id, source, rank);

create table if not exists public.news_sources (
  user_id    uuid not null references auth.users(id) on delete cascade,
  source     text not null,
  section    text not null,             -- world | econ
  grp        text not null,             -- 나라 또는 경제 묶음
  name       text not null,             -- 화면 이름
  sort       int  not null default 0,
  ok         boolean not null default false,
  items      int  not null default 0,
  note       text,                      -- 대체 경로·실패 이유
  checked_at timestamptz not null default now(),
  ok_at      timestamptz,               -- 마지막으로 성공한 때
  primary key (user_id, source)
);

create table if not exists public.market_indicators (
  user_id uuid not null references auth.users(id) on delete cascade,
  key     text not null,                -- fear_greed | dxy | brent
  day     date not null,
  value   numeric not null,
  note    text,                         -- 공포탐욕 등급(fear, greed …)
  primary key (user_id, key, day)
);

do $$
declare t text;
begin
  foreach t in array array['news_items', 'news_sources', 'market_indicators'] loop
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

-- 확인용
--   select grp, name, ok, items, note, checked_at from public.news_sources order by section, sort;
--   select key, day, value, note from public.market_indicators order by key, day desc limit 10;
