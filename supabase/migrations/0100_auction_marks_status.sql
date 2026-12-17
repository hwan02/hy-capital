-- 물건 상태 통일: 경매 찾기·공주가 1억 이하(auction_marks)도 달력(sale_items.tag)과 같은
-- 관심·임장·입찰예정·추적·패스 다섯 가지를 쓴다.
--
-- 왜 (2026-12-17 사용자: «어디는 추적이 있는데 어디는 없고 하나로 통일해 상태는 그리고 공용으로다가 적용되게»)
--   찾기는 입찰예정·관심·패스만 받아서 «임장»·«추적»을 달 수 없었다. 앱 목록은 lib/core/data/mark_status.dart.
--
-- 아래 두 번째 문장은 달력에만 달려 있던 태그를 찾기 표시로 한 번 옮긴다.
--   행크 링크(/search/auction/<id>)가 있는 칸만, 같은 물건이면 가장 최근에 고친 칸의 태그,
--   찾기 표시가 없거나 그보다 오래됐을 때만 덮는다. 12/11 «자동 패스» 일괄 거르기는 옮기지 않는다.
--   공매·직접 넣은 칸은 앞으로 앱에서 태그를 바꿀 때 넘어간다.

alter table public.auction_marks drop constraint if exists auction_marks_status_check;
alter table public.auction_marks add constraint auction_marks_status_check
  check (status in ('관심', '임장', '입찰예정', '추적', '패스'));

insert into public.auction_marks (id, user_id, status, memo, updated_at)
select distinct on (hid)
       hid, s.user_id, s.tag, null, s.updated_at
  from (select substring(url from '/search/auction/(\d+)')::bigint as hid, *
          from public.sale_items
         where tag in ('관심', '임장', '입찰예정', '추적', '패스')
           and url ~ '/search/auction/\d+'
           and coalesce(memo, '') not like '%자동 패스%') s
 where exists (select 1 from public.auction_market m where m.id = s.hid)
 order by hid, s.updated_at desc
on conflict (id) do update
   set status = excluded.status, updated_at = excluded.updated_at
 where auction_marks.updated_at < excluded.updated_at;

-- 확인: 상태별 개수
--   select status, count(*) from auction_marks group by 1 order by 1;
