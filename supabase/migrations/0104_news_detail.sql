-- 신문 › 기사 팝업용 자세한 요약 (2026-12-22).
-- 주인: 원문으로 가면 유료 안내가 뜬다 — 앱 안 팝업에 공개 설명·공개 본문으로 만든 요약을 띄운다.
alter table public.news_items add column if not exists detail text;
