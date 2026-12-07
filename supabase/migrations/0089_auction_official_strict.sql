-- 공시가: 알리미가 그 호를 «없다»거나 «전용면적이 맞는 호가 없다»고 하면 행크 공시가도 쓰지 않는다 — scripts/realty_price.py
--
-- 왜 (2026-12-08 사용자: «건물 최고값으로 거른다고? 제대로 해라 주소 다 나오는데»)
--   행크 해당 호 공시가가 지하 호에 같은 번호 지상 호 값을 넣은 경우가 있었다
--   (내발산동 672-14 서림빌라7차 지하 102호: 행크 1.02억, 알리미 지층102 4,420만).
--   알리미에서 전용면적까지 맞는 호를 못 찾으면 «해당 호 공시가 모름»으로 두고,
--   앱 «공시가 N억 이하»는 해당 호 공시가로만 거른다(같은 건물 최저·최고로 갈음하지 않음).

create or replace view public.auction_market_v with (security_invoker = true) as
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
       coalesce(m.rp_price, (case when m.rp_price is null and (m.rp_error like '알리미에 이 호 없음%' or m.rp_error like '후보%') then null else m.official_price end)) as official_price,   -- 공시가(해당 호): 알리미 → 행크(알리미가 그 호를 부정하면 행크도 안 씀)
       coalesce(m.rp_price, (case when m.rp_price is null and (m.rp_error like '알리미에 이 호 없음%' or m.rp_error like '후보%') then null else m.official_price end), m.official_min) as official_est,     -- 없으면 같은 건물 최저 공시가
       coalesce(m.rp_price, (case when m.rp_price is null and (m.rp_error like '알리미에 이 호 없음%' or m.rp_error like '후보%') then null else m.official_price end)) is not null as official_known,
       m.official_min, m.official_max,
       round(m.min_price::numeric / nullif(coalesce(m.rp_price, (case when m.rp_price is null and (m.rp_error like '알리미에 이 호 없음%' or m.rp_error like '후보%') then null else m.official_price end), m.official_min), 0), 2) as min_to_official,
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
       -- 정비구역 (지도) ─ 서울시 지도(layer12·64) 또는 행크 지도(hank_*, 0087) ────────
       coalesce('BZ201' = any(z.zone_codes), false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false)
         or coalesce('모아타운' = any(z.hank_zone_kinds), false) as map_moa,
       coalesce('BZ101' = any(z.zone_codes), false)
         or coalesce('신속통합' = any(z.hank_zone_kinds), false) as map_sintong,
       coalesce(z.zone_codes && array['BZ102','BZ103','BZ401','BZ402'], false)
         or coalesce(z.hank_zone_kinds && array['재개발','공공재개발/재건축'], false) as is_redev,
       coalesce(z.zone_codes && array['BZ104','BZ105'], false)
         or coalesce(z.hank_zone_kinds && array['재건축','소규모재건축'], false) as is_rebuild,
       coalesce(z.zone_codes && array['BZ202','BZ203'], false)
         or coalesce('가로주택' = any(z.hank_zone_kinds), false) as is_garo,
       -- 앱 구역(zones) 1km 안, 가까운 순 — 대표 번지까지 거리라 «근처»다. 화면에서 반경(300m·500m·1km)을 고른다.
       az.app_zone_names, az.app_zone_kinds, az.app_zone_dist, az.app_zone_stages,
       coalesce(az.moa300, false)                             as near_moa,         -- 앱 모아타운 300m 안
       coalesce(az.st300, false)                              as near_sintong,     -- 앱 신통기획 300m 안
       coalesce(z.zone_codes && array['BZ101','BZ102','BZ103','BZ104','BZ105','BZ201','BZ202','BZ203',
                                      'BZ301','BZ302','BZ401','BZ402','BZ502'], false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false)
         or coalesce(z.hank_zone_kinds && array['모아타운','신속통합','재개발','공공재개발/재건축','재건축','소규모재건축','가로주택','소규모재개발'], false) as map_in_zone,
       -- SQL 로 고를 때 쓰는 기본값: 지도 또는 앱 구역 300m
       coalesce('BZ201' = any(z.zone_codes), false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false)
         or coalesce('모아타운' = any(z.hank_zone_kinds), false)
         or coalesce(az.moa300, false)                       as is_moa,
       coalesce('BZ101' = any(z.zone_codes), false) or coalesce('신속통합' = any(z.hank_zone_kinds), false)
         or coalesce(az.st300, false) as is_sintong,
       coalesce(z.zone_codes && array['BZ101','BZ102','BZ103','BZ104','BZ105','BZ201','BZ202','BZ203',
                                      'BZ301','BZ302','BZ401','BZ402','BZ502'], false)
         or coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false)
         or coalesce(z.hank_zone_kinds && array['모아타운','신속통합','재개발','공공재개발/재건축','재건축','소규모재건축','가로주택','소규모재개발'], false)
         or coalesce(az.moa300 or az.st300, false)           as in_zone,
       -- 구역 목록: 서울시 지도 + 행크 지도 중 서울시 지도에 없는 종류(이름 뒤 «(행크)»)
       coalesce(z.zone_names, '{}') || coalesce(hz.names, '{}')   as zone_names,
       coalesce(z.zone_kinds, '{}') || coalesce(hz.kinds, '{}')   as zone_kinds,
       coalesce(z.zone_stages, '{}') || coalesce(hz.stages, '{}') as zone_stages,
       z.zone_codes, z.mgmt_area, z.error as zone_error,
       z.lat, z.lng,
       m.nearby_projects, m.use_location, m.pnu, m.fetched_at, m.rights_at,
       'https://www.hauction.co.kr/search/auction/' || m.id   as hank_url,
       m.court_url, m.appraisal_pdf,
       m.rp_apt_code, m.rp_dong_code, m.rp_ho_code, m.rp_notice_date, m.rp_price, m.rp_area,
       m.rp_checked_at, m.rp_error,
       -- 같은 건물 실거래 시세 (0088) ──────────────────────
       m.market_est, m.market_n, m.market_last_date, m.market_last_amount, m.market_last_sqm,
       m.market_est - m.appraisal                            as market_gap,       -- 시세 − 감정가
       m.market_est - m.min_price                            as market_gap_min,   -- 시세 − 최저가
       m.same_tx, m.market_checked_at
  from b m
  left join public.parcel_zones z on z.pnu = m.pnu
  left join lateral (  -- 서울시 지도에 이미 있는 구역 종류(모아·신통·재개발·재건축·가로)
    select coalesce(array_agg(distinct g.grp), '{}') as keys
      from (select case when t.k like '%모아%' then '모아' when t.k like '%신속통합%' then '신통'
                        when t.k like '%재개발%' or t.k like '%재정비촉진%' then '재개발'
                        when t.k like '%재건축%' then '재건축' when t.k like '%가로%' then '가로' end as grp
              from unnest(z.zone_kinds) as t(k)
            union all
            select '모아' where coalesce(array_to_string(z.mgmt_area, '|') like '%소규모주택정비 관리지역%', false)) g
     where g.grp is not null
  ) ug on true
  left join lateral (  -- 행크 지도 구역 중 서울시 지도에 없는 종류만
    select array_agg(h.n || ' (행크)' order by h.o) as names, array_agg(h.k order by h.o) as kinds,
           array_agg(h.s order by h.o) as stages
      from (select t.n, t.k, t.s, t.o, case when t.k like '%모아%' then '모아' when t.k like '%신속통합%' then '신통'
                        when t.k like '%재개발%' or t.k like '%재정비촉진%' then '재개발'
                        when t.k like '%재건축%' then '재건축' when t.k like '%가로%' then '가로' end as grp
              from unnest(z.hank_zone_names, z.hank_zone_kinds, z.hank_zone_stages) with ordinality as t(n, k, s, o)) h
     where h.grp is not null and not (h.grp = any(ug.keys))
  ) hz on true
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
