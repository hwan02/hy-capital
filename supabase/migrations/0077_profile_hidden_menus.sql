-- 사이드바 「보여줄 메뉴」를 계정에 남긴다.
--
-- 전에는 이 브라우저(localStorage)에만 두어서, 다른 기기(폰)로 열거나 브라우저 저장소가
-- 지워지면 켜 둔 메뉴가 다시 숨김으로 돌아갔다. 앱은 이 칸이 있으면 여기 값을 쓰고,
-- 없으면(실행 전) 예전처럼 브라우저 사본만 쓴다.
-- 값은 «숨긴 메뉴 경로» 목록 — 예) {'/salary','/shorts'}. null 이면 기본 숨김값.

alter table public.profiles
  add column if not exists hidden_menus text[];
