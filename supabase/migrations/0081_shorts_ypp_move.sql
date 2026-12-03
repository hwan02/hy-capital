-- 유튜브 수익화 숫자를 Goals 에서 Shorts 채널(shorts_channels)로 옮긴다.
--
-- 3a14ecd 가 구독자·Shorts 조회수(90일)를 goals 에 채널마다 두 줄로 넣고 Shorts 화면이
-- 그걸 읽게 했다. 사용자: «goals에 있는거 지워», Shorts 숫자는 Shorts 에 둔다(2026-12-03).
--
-- shorts_channels.views    = 유효 Shorts 조회수(최근 90일) — 스튜디오 «수익 창출» 화면 값
-- shorts_channels.subscribers = 구독자
-- shorts_channels.stats_at = 위 두 값을 스튜디오에서 읽은 날(updated_at 은 트리거가 고친 시각이라 따로 둔다)

alter table public.shorts_channels
  add column if not exists subscribers int not null default 0,
  add column if not exists stats_at date;

update public.shorts_channels s
   set subscribers = g.current_value::int,
       stats_at = (g.updated_at at time zone 'Asia/Seoul')::date
  from public.goals g
 where g.user_id = s.user_id and g.unit = 'subs'
   and g.title = s.name || ' · 구독자';

update public.shorts_channels s
   set views = g.current_value::bigint,
       stats_at = greatest(s.stats_at, (g.updated_at at time zone 'Asia/Seoul')::date)
  from public.goals g
 where g.user_id = s.user_id and g.unit = 'views'
   and g.title = s.name || ' · Shorts 조회수(90일)';

delete from public.goals where unit in ('subs', 'views');

-- 확인용
--   select name, subscribers, views, stats_at from public.shorts_channels order by created_at;
--   select count(*) from public.goals where unit in ('subs', 'views');  -- 0
