-- 콘텐츠 «유튜브 채널»에 사실은요·포커스온을 넣는다(2026-12-16 주인: «사실은요랑 포커스온 hy-capital 컨텐츠에서 나오도록»).
-- 카드는 shorts_channels(platform='YouTube')를 읽는다. 구독자는 새로고침 때 scripts/yt_public.py 가 채운다.
-- 순서는 0080처럼 만든 순서 — 앱 순서는 shorts_ypp.dart kYppChannels.

insert into public.shorts_channels (user_id, name, platform, link, created_at)
select u.id, v.name, 'YouTube', v.link, now() + v.ord * interval '1 second'
  from (select id from auth.users order by created_at limit 1) u,
       (values (0, '사실은요', 'https://www.youtube.com/@sasileunyo'),
               (1, '포커스온', 'https://www.youtube.com/@focuson_kr')) v(ord, name, link)
 where not exists (
   select 1 from public.shorts_channels s
    where s.user_id = u.id and replace(s.name, ' ', '') = replace(v.name, ' ', ''));

-- 확인용
--   select name, platform, link, created_at from public.shorts_channels order by created_at;
