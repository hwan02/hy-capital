-- 앱 «콘텐츠 › 체험단» 새로고침 → 맥이 드라이브 «쇼츠/체험단_관리_리스트.xlsx» 를 다시 읽어 campaigns 를 맞춘다.
-- 2026-12-09 사용자: «체험단 새로고침하면 드라이브 체험단 스프레드시트보고 수정좀 해라».
-- 요청은 upload_commands 한 줄(channel_key '체험단', action 'sync'). 맥 scripts/upload_board.py 가 1분마다 집는다.
alter table public.upload_commands drop constraint if exists upload_commands_action_check;
alter table public.upload_commands add constraint upload_commands_action_check
  check (action in ('publish_now', 'confirm', 'move', 'sync'));
