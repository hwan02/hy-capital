-- 경매 찾기: 물건마다 내 상태(입찰예정·관심·패스)와 메모를 단다.
--
-- 왜 (2026-12-06 사용자: «상태값 넣어줘 입찰예정 관심 패스 … 입찰예정만 볼 수 있게 관심만 볼 수 있게»)
--   auction_market 은 sync 스크립트가 매일 덮어쓰는 원장이라 내 판단을 따로 둔다(행크 id 로 잇는다).
--   물건이 목록에서 빠져도(gone_at) 표시는 남긴다.

create table if not exists public.auction_marks (
  id          bigint primary key,                    -- auction_market.id (행크 물건 id)
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  status      text not null check (status in ('입찰예정', '관심', '패스')),
  memo        text,
  updated_at  timestamptz not null default now()
);

alter table public.auction_marks enable row level security;
drop policy if exists "own - select" on public.auction_marks;
drop policy if exists "own - insert" on public.auction_marks;
drop policy if exists "own - update" on public.auction_marks;
drop policy if exists "own - delete" on public.auction_marks;
create policy "own - select" on public.auction_marks for select using ((select auth.uid()) = user_id);
create policy "own - insert" on public.auction_marks for insert with check ((select auth.uid()) = user_id);
create policy "own - update" on public.auction_marks for update using ((select auth.uid()) = user_id);
create policy "own - delete" on public.auction_marks for delete using ((select auth.uid()) = user_id);

-- 예시: 입찰예정만
--   select v.case_no, v.gu, v.building_name, v.bid_date, v.min_price, k.memo
--     from auction_marks k join auction_market_v v on v.id = k.id
--    where k.status = '입찰예정' order by v.bid_date;
