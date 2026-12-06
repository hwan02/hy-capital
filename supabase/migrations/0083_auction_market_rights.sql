-- auction_market 에 «권리·임차인·건물» 칸을 더하고, 뷰에서 위험 신호를 바로 거를 수 있게 한다.
--
-- 왜 (2026-12-06 점검)
--   0082 만으로는 «싼 물건»은 고를 수 있어도 «사도 되는 물건»은 못 골랐다.
--   빌라 2,071건 중 대항력 있는 임차인 1,491건 — 보증금을 떠안는지가 가격보다 중요한데 금액 칸이 없었다.
--   행크 상세(v3/auction/realestate/{id})에 임차인별 대항력·보증금·배당 분석, 말소기준등기, 인수·소멸,
--   건물(세대수·주차·승강기·위반) 정보와 그 지역 낙찰가율이 다 있다 → step_detail 이 채운다.
--
--   · 방 수: 건물현황 글(«다세대주택(방2, 거실…)»)에서 먼저 읽는다 — PDF 없이 된다.
--   · 목록에서 빠진 물건(낙찰·취하·변경)은 지우지 않고 gone_at 을 찍는다 → 뷰의 is_live 로 거른다.
--   · RLS 는 auth.uid() 를 줄마다 부르지 않게 (select auth.uid()) 로 바꾼다.

alter table public.auction_market
  add column if not exists gone_at           timestamptz,   -- 목록에서 사라진 시각(낙찰·취하·변경 …). null = 진행 중
  add column if not exists tenants           jsonb,         -- [{name, opwr, deposit, monthly, move_in, fixed, dividend, analy, note}]
  add column if not exists tenant_assume_amt bigint,        -- 대항력 있고 «매수인 인수» 분석인 보증금 합(같은 전입일은 한 번만) = 최악 인수액
  add column if not exists tenant_full_assume boolean,      -- «보증금 전액 매수인 인수»(배당 못 받음)가 하나라도 있음
  add column if not exists tenant_count      int,
  add column if not exists base_right        text,          -- 말소기준등기 «가압류 2024-01-17 주택도시보증공사»
  add column if not exists assumed_regs      text[],        -- 등기 중 take='인수' 인 것 «가처분 2020-01-02»
  add column if not exists lease_note        text,          -- 현황조사 메모(점유 미상 등)
  add column if not exists hhld_cnt          int,           -- 건물 세대수
  add column if not exists parking_cnt       int,           -- 총 주차대수
  add column if not exists elevator_cnt      int,           -- 승용 승강기
  add column if not exists floor_area_ratio  numeric(8,2),  -- 용적률 %
  add column if not exists plat_sqm          numeric(12,2), -- 대지면적(건물 전체) ㎡
  add column if not exists floor_no          text,          -- 해당 호 층 «4층»
  add column if not exists total_floors      int,
  add column if not exists bldg_state        text,          -- 건물현황 원문(방 수 근거)
  add column if not exists illegal_bldg      boolean,       -- 건축물대장 위반건축물 표시
  add column if not exists area_sucb_pct     numeric(6,2),  -- 같은 지역·종류 최근 6개월 평균 낙찰가율 %
  add column if not exists area_bidders      numeric(6,2),  -- 같은 지역·종류 최근 6개월 평균 응찰자 수
  add column if not exists area_sucb_cnt     int,           -- 그 평균의 표본 수
  add column if not exists appraisal_pdf     text,          -- 감정평가서 PDF 주소(rooms 단계가 쓴다)
  add column if not exists court_url         text,          -- 법원경매정보 사건 링크
  add column if not exists rights_at         timestamptz;   -- 상세를 읽은 시각

create index if not exists auction_market_live_idx on public.auction_market (category, bid_at) where gone_at is null;

-- 특이사항이 «a, b» «a,b» 섞여 있었다 → «a,b» 로 맞춘다(스크립트도 이제 이렇게 넣는다)
update public.auction_market
   set special = regexp_replace(btrim(special), '\s*,\s*', ',', 'g')
 where special ~ '\s,|,\s';

-- RLS: auth.uid() 를 줄마다 다시 부르지 않게 한 번만 계산한다(Supabase 권장)
do $$
declare t text;
begin
  foreach t in array array['auction_market', 'parcel_zones'] loop
    execute format('drop policy if exists "own - select" on public.%I', t);
    execute format('drop policy if exists "own - insert" on public.%I', t);
    execute format('drop policy if exists "own - update" on public.%I', t);
    execute format('drop policy if exists "own - delete" on public.%I', t);
    execute format('create policy "own - select" on public.%I for select using ((select auth.uid()) = user_id)', t);
    execute format('create policy "own - insert" on public.%I for insert with check ((select auth.uid()) = user_id)', t);
    execute format('create policy "own - update" on public.%I for update using ((select auth.uid()) = user_id)', t);
    execute format('create policy "own - delete" on public.%I for delete using ((select auth.uid()) = user_id)', t);
  end loop;
end $$;

drop view if exists public.auction_market_v;
create view public.auction_market_v with (security_invoker = true) as
with b as (
  select m.*, coalesce(m.special, '') as sp,
         coalesce(m.special, '') like '%HUG 임차권 인수조건변경%' as hug_waive
    from public.auction_market m
)
select m.id, m.case_no, m.court, m.status, m.category, m.gu, m.dong, m.building_name, m.address,
       (m.bid_at at time zone 'Asia/Seoul')::date            as bid_date,
       m.gone_at is null                                     as is_live,          -- 목록에 아직 있음
       m.appraisal, m.min_price, m.fail_count,
       round(m.min_price::numeric / nullif(m.appraisal, 0) * 100) as min_pct,       -- 최저가/감정가 %
       m.official_price,                                                            -- 공시가
       round(m.min_price::numeric / nullif(m.official_price, 0), 2) as min_to_official, -- 최저가÷공시가
       m.hank_price,
       round(m.min_price::numeric / nullif(m.hank_price, 0) * 100) as min_to_hank_pct, -- 최저가/행크 추정시세 %
       m.kb_price,
       -- 권리 ─────────────────────────────────────────
       m.special,
       m.sp = ''                                              as no_special,       -- 특이사항 없음
       m.sp like '%대항력 있는 임차인%'                       as has_senior_tenant, -- 대항력 임차인(금액은 아래)
       m.hug_waive,                                                                 -- HUG 가 매수인에게 보증금 안 받기로 함
       m.sp ~ '지분'                                          as is_share,         -- 지분 매각
       m.sp ~ '대지권없음|대지권미등기|건물만 매각'           as no_land_right,
       m.sp like '%위반건축물%' or coalesce(m.illegal_bldg, false)            as is_illegal_bldg,
       m.sp ~ '유치권|법정지상권|선순위|가등기|가처분'        as has_senior_rights, -- 선순위 가등기·가처분·전세권, 유치권 …
       m.sp like '%토지별도등기%'                             as land_separate_reg,
       m.tenant_count, m.tenant_assume_amt, m.tenant_full_assume,
       -- 대항력 «있음» 임차인 수(분석이 인수 없음이라도 배당이 모자라면 남을 수 있다 → 0 이 아니면 tenants 를 본다).
       -- 특이사항 글(has_senior_tenant)보다 정확하다: 글엔 없는데 상세엔 대항력 임차인이 있는 물건이 있었다.
       jsonb_array_length(jsonb_path_query_array(m.tenants, '$[*] ? (@.opwr == "있음")')) as opwr_tenants,
       -- 떠안을 보증금(최악): 대항력 임차인 보증금 전부. 순위배당으로 일부 받으면 실제론 줄어든다.
       -- null = 상세를 아직 안 읽었거나 대항력 임차인 보증금이 «미상» → 직접 봐야 한다. HUG 면제는 0.
       case when m.rights_at is null then null
            when m.hug_waive then 0
            else m.tenant_assume_amt end                      as assume_est,
       m.min_price + case when m.rights_at is null then null when m.hug_waive then 0
                          else m.tenant_assume_amt end        as total_cost_est,   -- 최저가 + 인수 추정(세금·명도비 뺌)
       m.base_right, m.assumed_regs, m.lease_note, m.tenants,
       -- 면적·방 ────────────────────────────────────────
       nullif(m.land_sqm, 0) as land_sqm, round(nullif(m.land_sqm, 0) / 3.3058, 2) as land_py, -- 대지권 평
       m.bldg_sqm, round(m.bldg_sqm / 3.3058, 2)              as bldg_py,           -- 전용 평
       round(m.min_price / nullif(m.land_sqm / 3.3058, 0))    as min_per_land_py,   -- 최저가 기준 대지 평당가
       m.rooms, m.baths,
       case when m.bldg_sqm is null or m.bldg_sqm = 0 then null
            when m.bldg_sqm < 26 then 1 when m.bldg_sqm < 36 then 2 else 3 end as rooms_est, -- 전용으로 추정
       coalesce(m.rooms, case when m.bldg_sqm is null or m.bldg_sqm = 0 then null
                              when m.bldg_sqm < 26 then 1 when m.bldg_sqm < 36 then 2 else 3 end) as rooms_any,
       m.rooms is not null                                    as rooms_known,      -- 방 수가 문서로 확인됨
       m.bldg_state,
       -- 건물 ──────────────────────────────────────────
       m.built_year, coalesce(m.hhld_cnt::text, m.hhld_count) as hhld_count, m.hhld_cnt,
       m.parking_cnt, round(m.parking_cnt::numeric / nullif(m.hhld_cnt, 0), 2) as parking_per_hhld,
       m.elevator_cnt, m.floor_no, m.total_floors, m.floor_area_ratio, m.plat_sqm,
       -- 시장 ──────────────────────────────────────────
       m.area_sucb_pct, m.area_bidders, m.area_sucb_cnt,
       round(m.appraisal * m.area_sucb_pct / 100)              as expected_sucb,    -- 감정가 × 지역 평균 낙찰가율
       m.procedure,
       -- 정비구역 ──────────────────────────────────────
       'BZ201' = any(z.zone_codes)                            as is_moa,            -- 모아타운
       'BZ101' = any(z.zone_codes)                            as is_sintong,        -- 신속통합기획
       z.zone_codes && array['BZ102','BZ103','BZ401','BZ402'] as is_redev,          -- 재개발·재정비촉진
       z.zone_codes && array['BZ104','BZ105']                 as is_rebuild,        -- 재건축
       z.zone_codes && array['BZ202','BZ203']                 as is_garo,           -- 가로주택·자율주택
       coalesce(z.zone_codes && array['BZ101','BZ102','BZ103','BZ104','BZ105','BZ201','BZ202','BZ203',
                                      'BZ301','BZ302','BZ401','BZ402','BZ502'], false) as in_zone, -- 정비구역 안
       z.zone_names, z.zone_kinds, z.zone_stages, z.zone_codes, z.mgmt_area, z.error as zone_error,
       m.nearby_projects, m.use_location, m.pnu, m.fetched_at, m.rights_at,
       'https://www.hauction.co.kr/search/auction/' || m.id   as hank_url,
       m.court_url, m.appraisal_pdf
  from b m
  left join public.parcel_zones z on z.pnu = m.pnu;

-- 예시 (기본은 is_live 만)
--   빌라 · 신통 또는 모아 · 3룸 · 공시가 2억 이하 · 인수 보증금 없음 · 지분·선순위 없음
--   select case_no, gu, dong, building_name, bid_date, min_price, assume_est, total_cost_est,
--          official_price, rooms_any, rooms_known, land_py, area_sucb_pct, zone_names, hank_url
--     from auction_market_v
--    where is_live and category = '다세대/빌라' and (is_moa or is_sintong) and rooms_any >= 3
--      and official_price <= 2e8 and assume_est = 0
--      and not is_share and not has_senior_rights and not no_land_right
--    order by bid_date;
