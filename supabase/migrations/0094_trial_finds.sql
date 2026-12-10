-- 콘텐츠 › 체험단 › 체험단 탐색 (0094)
-- 2026-12-10 사용자: «체험단 탐색 누르면 할 수 있는거 뿌려주고 선택선택해서 하게».
-- 앱 «탐색» 버튼 → upload_commands(channel_key '체험단', action 'explore') → 맥 scripts/trial_board.py 가
--   쇼핑몰(카카오·무신사·29CM·11번가·롯데ON·SSG·아모레)과 클립 사이트(레뷰·서울오빠·여왕 3사·클라우드리뷰 …)를 읽어 trial_finds 에 채운다.
-- 고른 것 «신청» → upload_commands(action 'apply', ref '<사이트>:<id>') → 맥이 신청하고 trial_finds.state 를 바꾼다.
create table if not exists public.trial_finds (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  site        text not null,
  site_name   text,
  item_id     text not null,
  title       text not null,
  url         text,
  kind        text,          -- 배송형 · 방문형 · 구매형 · 기자단
  channel     text,          -- 클립 · 블로그+클립 · 쇼핑몰 후기 …
  offer       text,
  price       integer,
  deadline    date,          -- 신청 마감
  region      text,
  quota       integer,
  applicants  integer,
  note        text,
  image       text,
  how         text,          -- auto(맥 도구) · claude(Claude가 화면으로) · iphone(밤 10시 아이폰 자동)
  state       text not null default '새로', -- 새로 · 신청 요청 · 신청 중 · 신청완료 · 멈춤 · 실패 · 건너뜀
  result      text,
  scan_at     timestamptz,
  created_at  timestamptz not null default now(),
  unique (user_id, site, item_id)
);
create index if not exists trial_finds_user_idx on public.trial_finds (user_id, deadline);

alter table public.trial_finds enable row level security;
create policy "own - select" on public.trial_finds for select using (auth.uid() = user_id);
create policy "own - insert" on public.trial_finds for insert with check (auth.uid() = user_id);
create policy "own - update" on public.trial_finds for update using (auth.uid() = user_id);
create policy "own - delete" on public.trial_finds for delete using (auth.uid() = user_id);

alter table public.upload_commands drop constraint if exists upload_commands_action_check;
alter table public.upload_commands add constraint upload_commands_action_check
  check (action in ('publish_now', 'confirm', 'move', 'sync', 'explore', 'apply'));
