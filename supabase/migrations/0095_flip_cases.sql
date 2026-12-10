-- 단타 사례 — 서울 재개발·모아·신통 빌라를 사서 짧게 판 실제 사례를 한 줄씩 모은다.
--
-- 2026-12-10 사용자: «자료실에 정리해주지 말고 따로 탭을 파서 정리해줘»,
-- «이 사례들 수업 내용이랑 책에 있거든 자세한 건 넣어둘게».
-- 자료실(knowledge)은 글 묶음이라 사례끼리 숫자(보유 기간·세전 수익)를 나란히 못 본다 → 칸이 있는 표로 따로 둔다.
-- 핵심은 «어느 단계에서 사서 어느 단계 직전에 팔았나»(stage_at_buy → exit_point).
-- 내용은 앱에서 채운다(공개 저장소라 여기 넣지 않는다).

create table if not exists public.flip_cases (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users(id) on delete cascade,

  title         text not null,
  who           text,            -- 카페 닉네임 등
  course        text,            -- 들은 강의·기수 (서투반, 서투스 5·6기)
  source        text,            -- 카페 · 수업 · 책
  url           text,            -- 원문 링크

  zone          text,            -- 지역·구역
  zone_kind     text,            -- 모아타운 · 신통 · 재개발 · 가로주택 · 기타
  stage_at_buy  text,            -- 살 때 단계
  exit_point    text,            -- 판 시점 (예: 조합설립인가 전)
  buy_way       text,            -- 경매 · 공매 · 일반매매
  owner         text,            -- 법인 · 개인 · 공투

  official_price bigint,         -- 공시가
  buy_price     bigint,          -- 낙찰가·매수가
  sell_price    bigint,          -- 매도가
  profit        bigint,          -- 세전 수익
  hold_months   numeric,         -- 보유 개월
  bought_on     date,
  sold_on       date,

  lesson        text,            -- 배울 점
  detail        text,            -- 수업·책의 자세한 내용

  sort_order    int not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create index if not exists flip_cases_user_idx on public.flip_cases (user_id, sort_order);

create trigger set_updated_at before update on public.flip_cases
  for each row execute function public.set_updated_at();

alter table public.flip_cases enable row level security;
create policy "own - select" on public.flip_cases for select using (auth.uid() = user_id);
create policy "own - insert" on public.flip_cases for insert with check (auth.uid() = user_id);
create policy "own - update" on public.flip_cases for update using (auth.uid() = user_id);
create policy "own - delete" on public.flip_cases for delete using (auth.uid() = user_id);

-- 실행 기록 (0053 이 만든 표).
insert into public.hy_migrations (name) values ('0095_flip_cases')
  on conflict (name) do nothing;
