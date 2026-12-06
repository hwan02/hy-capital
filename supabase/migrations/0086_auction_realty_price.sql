-- 공시가를 부동산공시가격알리미(정부 원본)에서 «해당 호»로 받아 넣는다 — scripts/realty_price.py
--
-- 왜 (2026-12-07 사용자: «백련산파크타운 나동 203호가 공시가 1억 이하라고? 제대로 체크 안 한 거 같은데»)
--   행크 시세 API 에 해당 호 공시가가 없는 빌라(600건쯤)를 같은 건물 «최저» 공시가로 채웠더니
--   큰 평형이 1억 이하로 잘못 걸렸다. 그 호는 알리미에서 1.51억이었다.
--   알리미 단지·동·호 코드(rp_*)도 남긴다 → 앱 «공시가격알리미» 버튼이 그 호 화면을 바로 연다(web/gongsi.html).
--   official_price 는 이제 «알리미 → 행크» 순서다.

alter table public.auction_market
  add column if not exists rp_apt_code    bigint,
  add column if not exists rp_dong_code   int,
  add column if not exists rp_ho_code     int,
  add column if not exists rp_notice_date text,         -- 공시 기준(예: 20260626 = 2026.1.1 공시)
  add column if not exists rp_price       bigint,       -- 해당 호 공동주택가격(원)
  add column if not exists rp_area        numeric,      -- 전용면적(㎡)
  add column if not exists rp_checked_at  timestamptz,  -- 알리미를 본 때(못 찾아도 찍는다)
  add column if not exists rp_error       text;         -- 못 찾은 이유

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
       coalesce(m.rp_price, m.official_price)                 as official_price,   -- 공시가(해당 호): 공시가격알리미 → 행크
       coalesce(m.rp_price, m.official_price, m.official_min)             as official_est,     -- 없으면 같은 건물 최저 공시가
       coalesce(m.rp_price, m.official_price) is not null as official_known,
       m.official_min, m.official_max,
       round(m.min_price::numeric / nullif(coalesce(m.rp_price, m.official_price, m.official_min), 0), 2) as min_to_official,
       m.hank_price,
       round(m.min_price::numeric / nullif(m.hank_price, 0) * 100) as min_to_hank_pct, -- 최저가/행크 추정시세 %
       m.kb_price,
       -- 권리 ─────────────────────────────────────────
       m.special,
       m.sp = ''                                              as no_special,
       m.sp like '%대항력 있는 임차인%'                       as has_senior_tenant,
       m.hug_waive,
       m.sp ~ '지분'                                          as is_share,
       m.sp ~ '대지권없음|대지권미등기|건물만 매각'           as no_land_right,
       m.sp like '%위반건축물%' or coalesce(m.illegal_bldg, false) as is_illegal_bldg,
       m.sp ~ '유치권|법정지상권|선순위|가등기|가처분'        as has_senior_rights,
       m.sp like '%토지별도등기%'                             as land_separate_reg,
       m.tenant_count, m.tenant_assume_amt, m.tenant_full_assume,
       jsonb_array_length(jsonb_path_query_array(m.tenants, '$[*] ? (@.opwr == "있음")')) as opwr_tenants,
       -- 떠안을 보증금(최악). null = 상세 안 읽음 또는 대항력 임차인 보증금 «미상». HUG 면제는 0.
       case when m.rights_at is null then null when m.hug_waive then 0 else m.tenant_assume_amt end as assume_est,
       m.min_price + case when m.rights_at is null then null when m.hug_waive then 0
                          else m.tenant_assume_amt end        as total_cost_est,
       m.base_right, m.assumed_regs, m.lease_note, m.tenants,
       -- 면적·방 ────────────────────────────────────────
       nullif(m.land_sqm, 0) as land_sqm, round(nullif(m.land_sqm, 0) / 3.3058, 2) as land_py,
       m.bldg_sqm, round(m.bldg_sqm / 3.3058, 2)              as bldg_py,
       round(m.min_price / nullif(m.land_sqm / 3.3058, 0))    as min_per_land_py,
       m.rooms, m.baths,
       case when m.bldg_sqm is null or m.bldg_sqm = 0 then null
            when m.bldg_sqm < 26 then 1 when m.bldg_sqm < 36 then 2 else 3 end as rooms_est,
       coalesce(m.rooms, case when m.bldg_sqm is null or m.bldg_sqm = 0 then null
                              when m.bldg_sqm < 26 then 1 when m.bldg_sqm < 36 then 2 else 3 end) as rooms_any,
       m.rooms is not null                                    as rooms_known,
       m.bldg_state,
       -- 건물 ──────────────────────────────────────────
       m.built_year, coalesce(m.hhld_cnt::text, m.hhld_count) as hhld_count, m.hhld_cnt,
       m.parking_cnt, round(m.parking_cnt::numeric / nullif(m.hhld_cnt, 0), 2) as parking_per_hhld,
       m.elevator_cnt, m.floor_no, m.total_floors, m.floor_area_ratio, m.plat_sqm,
       -- 시장 ──────────────────────────────────────────
       m.area_sucb_pct, m.area_bidders, m.area_sucb_cnt,
       round(m.appraisal * m.area_sucb_pct / 100)              as expected_sucb,
       m.procedure,
       -- 정비구역 (지도) ─────────────────────────────────
       coalesce('BZ201' = any(z.zone_codes), false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false) as map_moa,
       coalesce('BZ101' = any(z.zone_codes), false)           as map_sintong,
       coalesce(z.zone_codes && array['BZ102','BZ103','BZ401','BZ402'], false) as is_redev,
       coalesce(z.zone_codes && array['BZ104','BZ105'], false) as is_rebuild,
       coalesce(z.zone_codes && array['BZ202','BZ203'], false) as is_garo,
       -- 앱 구역(zones) 1km 안, 가까운 순 — 대표 번지까지 거리라 «근처»다. 화면에서 반경(300m·500m·1km)을 고른다.
       az.app_zone_names, az.app_zone_kinds, az.app_zone_dist, az.app_zone_stages,
       coalesce(az.moa300, false)                             as near_moa,         -- 앱 모아타운 300m 안
       coalesce(az.st300, false)                              as near_sintong,     -- 앱 신통기획 300m 안
       coalesce(z.zone_codes && array['BZ101','BZ102','BZ103','BZ104','BZ105','BZ201','BZ202','BZ203',
                                      'BZ301','BZ302','BZ401','BZ402','BZ502'], false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false) as map_in_zone,
       -- SQL 로 고를 때 쓰는 기본값: 지도 또는 앱 구역 300m
       coalesce('BZ201' = any(z.zone_codes), false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false)
         or coalesce(az.moa300, false)                       as is_moa,
       coalesce('BZ101' = any(z.zone_codes), false) or coalesce(az.st300, false) as is_sintong,
       coalesce(z.zone_codes && array['BZ101','BZ102','BZ103','BZ104','BZ105','BZ201','BZ202','BZ203',
                                      'BZ301','BZ302','BZ401','BZ402','BZ502'], false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false)
         or coalesce(az.moa300 or az.st300, false)           as in_zone,
       z.zone_names, z.zone_kinds, z.zone_stages, z.zone_codes, z.mgmt_area, z.error as zone_error,
       z.lat, z.lng,
       m.nearby_projects, m.use_location, m.pnu, m.fetched_at, m.rights_at,
       'https://www.hauction.co.kr/search/auction/' || m.id   as hank_url,
       m.court_url, m.appraisal_pdf,
       m.rp_apt_code, m.rp_dong_code, m.rp_ho_code, m.rp_notice_date, m.rp_price, m.rp_area,
       m.rp_checked_at, m.rp_error
  from b m
  left join public.parcel_zones z on z.pnu = m.pnu
  left join lateral (
    select array_agg(q.name order by q.d) as app_zone_names, array_agg(q.kind order by q.d) as app_zone_kinds,
           array_agg(q.d order by q.d) as app_zone_dist, array_agg(q.stage order by q.d) as app_zone_stages,
           bool_or(q.kind = '모아타운' and q.d <= 300) as moa300, bool_or(q.kind = '신통기획' and q.d <= 300) as st300
      from (select zz.name, zz.kind, zz.stage,
                   round(6371000 * 2 * asin(sqrt(
                     power(sin(radians(zz.lat - z.lat) / 2), 2)
                     + cos(radians(z.lat)) * cos(radians(zz.lat)) * power(sin(radians(zz.lng - z.lng) / 2), 2))))::int as d
              from public.zones zz
             where z.lat is not null and zz.lat is not null
               and zz.kind in ('모아타운', '신통기획')
               and zz.lat between z.lat - 0.01 and z.lat + 0.01
               and zz.lng between z.lng - 0.012 and z.lng + 0.012) q
     where q.d <= 1000
  ) az on true;
