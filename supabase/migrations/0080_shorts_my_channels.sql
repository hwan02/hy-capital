-- Shorts «내 채널» — 유튜브 3채널을 채널 목록(shorts_channels)에 넣는다.
--
-- 맨 위 «유튜브 수익화» 카드는 goals(«<채널> · 구독자» 줄)를 읽고, 그 아래 목록·매출 칸은
-- shorts_channels 를 읽는다. 수익화 목표만 만들고(3a14ecd) 이 테이블은 비어 있어서
-- 카드에 3채널이 보이는데 아래에는 «등록된 채널이 없습니다»가 떴다(2026-12-03).
-- 순서는 수익화 카드와 같게(scripts/ypp_goals.py CHANNELS) — 매출이 같으면 만든 순서로 놓인다.
-- 링크·업로드 수·매출은 앱에서 카드 메뉴 → 수정으로 채운다.

insert into public.shorts_channels (user_id, name, platform, created_at)
select u.id, v.name, 'YouTube', now() + v.ord * interval '1 second'
  from (select id from auth.users order by created_at limit 1) u,
       (values (0, '생명의 순간'), (1, '요정다이어리'), (2, '정치실검')) v(ord, name)
 where not exists (
   select 1 from public.shorts_channels s
    where s.user_id = u.id and replace(s.name, ' ', '') = replace(v.name, ' ', ''));

-- 확인용
--   select name, platform, created_at from public.shorts_channels order by created_at;
