-- 콘텐츠 › Shorts 채널 카드에 «가장 최근에 올린 영상» 조회수(2026-12-18 주인: «각 채널 가장 최근에 올린 조회수도 볼 수 있게»).
-- scripts/yt_public.py 가 새로고침 때 공개 RSS 에서 읽어 채운다: {"id","title","views","at"}.
alter table public.shorts_channels add column if not exists latest_video jsonb;
