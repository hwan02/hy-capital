-- 콘텐츠 «유튜브 채널»에 버블망고를 넣는다(2026-12-21 주인: «컨텐츠에 버블망고 추가해줘 bubblemango_kr»).
-- 0097과 같은 방식. 구독자와 최근 영상은 새로고침 때(api/yt-channels.js) 채운다. 앱 순서는 shorts_ypp.dart kYppChannels.
-- 2026-12-21 사용자 토큰으로 REST 로 이미 넣었다. 다시 돌려도 중복되지 않는다.

insert into public.shorts_channels (user_id, name, platform, link, created_at)
select u.id, '버블망고', 'YouTube', 'https://www.youtube.com/@bubblemango_kr', now()
  from (select id from auth.users order by created_at limit 1) u
 where not exists (
   select 1 from public.shorts_channels s
    where s.user_id = u.id and replace(s.name, ' ', '') = '버블망고');
