-- ────────────────────────────────────────────────────────────
-- upload_board · upload_commands (0091 — 0090은 content_hub) : 채널별 예약 현황과 앱에서 보내는 예약 조작
--
-- 2026-12-09 사용자: «맨날 물어보기 귀찮아 죽겠는데 shorts에 정치실검 상세 클릭해서
-- 예약 뭐뭐 걸려있는지 볼 수 있게 … 바로 갈지 … 예약 시간 옮기게».
--
-- 예약은 맥에만 있다(채널별 업로드_일정.json · launchd 시한 작업 · Orca 자동화).
-- 맥의 scripts/upload_board.py 가 5분마다 채널 하나당 한 줄로 upload_board 에 올리고,
-- 앱에서 누른 버튼은 upload_commands 에 한 줄로 쌓여 맥이 1분마다 집어 실행한 뒤
-- status·result 를 채운다.
-- ────────────────────────────────────────────────────────────
create table if not exists public.upload_board (
  user_id      uuid not null references auth.users(id) on delete cascade,
  channel_key  text not null,               -- 프로젝트 폴더 이름 (기사, 동물 …)
  channel_name text not null,               -- 정치실검, 생명의 순간 …
  plat         text,                        -- 유튜브 · 유튜브·인스타 …
  sort         int  not null default 0,
  today_lines  jsonb not null default '[]', -- 아침 8시 슬랙과 같은 오늘 줄
  items        jsonb not null default '[]', -- 앞으로 걸린 예약 [{at, platform, title, state, label, …, actions}]
  synced_at    timestamptz not null default now(),
  primary key (user_id, channel_key)
);

alter table public.upload_board enable row level security;
create policy "own - select" on public.upload_board for select using (auth.uid() = user_id);
create policy "own - insert" on public.upload_board for insert with check (auth.uid() = user_id);
create policy "own - update" on public.upload_board for update using (auth.uid() = user_id);
create policy "own - delete" on public.upload_board for delete using (auth.uid() = user_id);

create table if not exists public.upload_commands (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  channel_key  text not null,
  action       text not null check (action in ('publish_now', 'confirm', 'move')),
  ref          text not null,               -- 편 번호(n35) 또는 유튜브 영상 id
  title        text,
  old_slot     text,                        -- 'YYYY-MM-DD HH:MM'
  new_slot     text,                        -- move 일 때만
  status       text not null default '대기', -- 대기 · 실행 중 · 완료 · 실패
  result       text,
  created_at   timestamptz not null default now(),
  done_at      timestamptz
);
create index if not exists upload_commands_user_idx
  on public.upload_commands (user_id, created_at desc);

alter table public.upload_commands enable row level security;
create policy "own - select" on public.upload_commands for select using (auth.uid() = user_id);
create policy "own - insert" on public.upload_commands for insert with check (auth.uid() = user_id);
create policy "own - update" on public.upload_commands for update using (auth.uid() = user_id);
create policy "own - delete" on public.upload_commands for delete using (auth.uid() = user_id);
