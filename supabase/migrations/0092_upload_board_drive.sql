-- upload_board.drive_root : 채널 드라이브 폴더 링크.
-- 2026-12-09 사용자: «내가 그 유튜브 계정 아니면 예약은 못 보니까 드라이브 폴더링크까지 걸어줘».
-- 칸마다의 폴더 링크는 items[].drive(+drive_name, drive_guess)에 들어간다(scripts/upload_board.py).
alter table public.upload_board add column if not exists drive_root text;
