-- 0105 — 앱 새로고침·버튼 요청(upload_commands INSERT)을 맥이 바로 받게 Realtime 에 올린다.
-- 2026-12-28 주인: 1분마다 확인·5분마다 정리를 없애고 새로고침을 눌렀을 때만. 맥 scripts/upload_watch.py 가 구독한다.
-- 누가 받을 수 있는지는 기존 RLS «own - select» 가 그대로 막는다(자기 줄만).
do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'upload_commands') then
    alter publication supabase_realtime add table public.upload_commands;
  end if;
end $$;
