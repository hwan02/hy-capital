-- 성공사례 — 카페·수업에서 본 투자 성공 경험담을 분류별로 모아 참고한다.
--
-- 2026-12-29 사용자: «공주가 1억이하 임반장 그리고 금강작가님꺼도 찾아서 성공사례 탭 만들어서 분류별로 넣어줘 참고하게».
-- 단타 사례(flip_cases, 0095)는 재개발 빌라를 «어느 단계에서 사서 언제 팔았나»만 보는 표라,
-- 다가구 월세·공주가 1억 이하 같은 다른 유형은 칸이 맞지 않는다 → 분류(category)가 있는 표를 따로 둔다.
-- 내용은 앱·맥 스크립트에서 채운다(공개 저장소라 여기 넣지 않는다).

create table if not exists public.success_cases (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references auth.users(id) on delete cascade,

  category         text not null,   -- 공주가 1억 이하 · 다가구 현금흐름 · 임반장 · 금강작가 …
  title            text not null,
  who              text,            -- 카페 닉네임
  url              text,            -- 원문 링크
  posted_on        date,

  region           text,
  property_type    text,            -- 빌라 · 아파트 · 다가구 …
  buy_way          text,            -- 경매 · 공매 · 일반매매
  strategy         text,            -- 단타 매도 · 월세 현금흐름 · 갭투자 …

  official_price   bigint,          -- 공주가
  buy_price        bigint,          -- 낙찰가·매수가
  invest           bigint,          -- 실투자
  sell_price       bigint,          -- 매도가
  monthly_cashflow bigint,          -- 월 순수익
  profit           bigint,          -- 세전 수익
  hold_months      numeric,

  summary          text,            -- 핵심 3~5줄
  lesson           text,            -- 배울 점

  sort_order       int not null default 0,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index if not exists success_cases_user_idx on public.success_cases (user_id, category, sort_order);
-- 같은 글을 두 번 넣지 않는다(맥 스크립트가 url 로 덮어쓴다).
-- 부분 색인은 PostgREST on_conflict 가 못 쓴다. url 이 null 인 줄은 Postgres 가 서로 다르게 보니 여러 개 둘 수 있다.
alter table public.success_cases add constraint success_cases_user_url_key unique (user_id, url);

create trigger set_updated_at before update on public.success_cases
  for each row execute function public.set_updated_at();

alter table public.success_cases enable row level security;
create policy "own - select" on public.success_cases for select using (auth.uid() = user_id);
create policy "own - insert" on public.success_cases for insert with check (auth.uid() = user_id);
create policy "own - update" on public.success_cases for update using (auth.uid() = user_id);
create policy "own - delete" on public.success_cases for delete using (auth.uid() = user_id);

insert into public.hy_migrations (name) values ('0106_success_cases')
  on conflict (name) do nothing;
