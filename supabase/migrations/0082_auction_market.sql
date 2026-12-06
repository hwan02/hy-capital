-- 서울 경매 «시장 전체» 표 — 행크옥션 목록을 통째로 넣어 두고 SQL 로 고른다.
--
-- 왜
--   물건을 고를 때마다 행크옥션 목록을 새로 받고, 서울도시공간포털 지도에
--   번지를 하나씩 대조했다. 한 번에 수십 분 걸렸다.
--   사용자: «hy-capital에 데이터 다 넣어놓고 내가 필요한거 있을때마다 select 할 수 있게» (2026-12-05)
--   «다세대 빌라 신통모아 또는 신통 또는 모아 3룸 공주가 1억이하 또는 2억이하 이런식으로 다 될수 있게»
--
-- 무엇이 어디에
--   auction_market  : 행크옥션 서울 진행 경매 한 줄 = 물건 하나(행크 id 가 키). scripts/sync_auction_market.py 가 채운다.
--   parcel_zones    : 필지(PNU 19자리)별 서울도시공간포털 정비구역 판정 캐시. 한 번 본 필지는 다시 안 묻는다.
--   auction_market_v: 둘을 붙여 평·비율·구역 종류를 계산한 «고르는 용» 뷰. select 는 여기에 한다.
--
-- 출처별 칸
--   목록      → 감정가·최저가·유찰·대지권·전용·연식·특이사항·KB시세
--   시세 API  → 공시가(official_price, 해당 호), 같은 건물 공시가 범위, 반경 1km 정비사업(nearby_projects)
--   감정평가서 → rooms(방 수). 내부를 못 본 감정평가서는 방 수가 없다 → rooms_est(전용면적 추정)로 보완
--
-- auction_properties(0015)는 «관심 물건의 투자판단» 표라 따로 둔다. 이건 시장 전체 원장이다.

create table if not exists public.auction_market (
  id               bigint primary key,                 -- 행크옥션 물건 id
  user_id          uuid not null default auth.uid() references auth.users(id) on delete cascade,
  auction_type     text,                                -- 경매
  case_no          text,                                -- 사건번호 2026-5021(2)
  court            text,                                -- 법원
  status           text,                                -- 신건·유찰 등 (행크 표기)
  category         text,                                -- 다세대/빌라, 아파트, 오피스텔 …
  address          text,
  address_key      text,                                -- 서울 양천구 목동 231-99 (시세 API 키)
  gu               text,
  dong             text,
  building_name    text,
  pnu              text,                                -- 필지 19자리 (parcel_zones 키)
  bid_at           timestamptz,                         -- 매각기일
  appraisal        bigint,                              -- 감정가
  min_price        bigint,                              -- 최저가
  fail_count       int,                                 -- 유찰 횟수
  land_sqm         numeric(12,4),                       -- 대지권(㎡)
  bldg_sqm         numeric(12,4),                       -- 전용(㎡)
  built_year       int,                                 -- 사용승인 연도
  hank_price       bigint,                              -- 행크 추정 시세
  kb_price         bigint,                              -- KB 매매 평균
  special          text,                                -- 특이사항(대항력 있는 임차인 …)
  procedure        text,                                -- 강제경매·임의경매
  develop_plan     text,
  redev_special    boolean,
  redev_planned    boolean,
  visible_dev_area boolean,
  use_location     text,                                -- 용도지역·규제 원문
  official_price   bigint,                              -- 공시가(공동주택가격) — 해당 호
  official_base    date,                                -- 공시 기준일
  official_min     bigint,                              -- 같은 건물 공시가 최저
  official_max     bigint,                              -- 같은 건물 공시가 최고
  hhld_count       text,                                -- 세대수 («8세대»)
  nearby_projects  jsonb,                               -- 반경 1km 정비사업 [{name, step, category, distance}]
  rooms            int,                                 -- 방 수 (감정평가서)
  baths            int,                                 -- 욕실 수 (감정평가서)
  rooms_note       text,                                -- 감정평가서 원문 한 줄
  rooms_checked_at timestamptz,                         -- 감정평가서를 읽은 시각(방 수가 없어도 다시 안 읽는다)
  raw              jsonb,                               -- 목록 원본 한 줄
  detail_at        timestamptz,                         -- 시세 API 를 읽은 시각
  fetched_at       timestamptz not null default now(), -- 마지막으로 목록에서 본 시각
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index if not exists auction_market_gu_idx  on public.auction_market (gu, dong);
create index if not exists auction_market_bid_idx on public.auction_market (bid_at);
create index if not exists auction_market_pnu_idx on public.auction_market (pnu);

create trigger set_updated_at before update on public.auction_market
  for each row execute function public.set_updated_at();

alter table public.auction_market enable row level security;
create policy "own - select" on public.auction_market for select using (auth.uid() = user_id);
create policy "own - insert" on public.auction_market for insert with check (auth.uid() = user_id);
create policy "own - update" on public.auction_market for update using (auth.uid() = user_id);
create policy "own - delete" on public.auction_market for delete using (auth.uid() = user_id);

-- 서울도시공간포털 layer12 사업 구분 (SCLAS_CL)
--   BZ101 신속통합기획 · BZ102 재개발(도시정비형) · BZ103 재개발(주택정비형) · BZ104 재건축(단독)
--   BZ105 재건축(공동) · BZ107 주거환경개선(관리형) · BZ201 모아타운 · BZ202 가로주택 · BZ203 자율주택
--   BZ301 역세권 장기전세 · BZ302 역세권 활성화 · BZ401 재정비촉진지구 · BZ402 재정비촉진구역
--   BZ502 도심 공공주택 복합사업 · BZ604 도시재생활성화지역
create table if not exists public.parcel_zones (
  pnu         text primary key,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  zone_names  text[] not null default '{}',            -- 구역 이름 (layer12 전부)
  zone_codes  text[] not null default '{}',            -- 같은 순서의 SCLAS_CL
  zone_kinds  text[] not null default '{}',            -- 같은 순서의 사업 구분 이름 (모아타운, 신속통합기획 …)
  zone_stages text[] not null default '{}',            -- 같은 순서의 추진단계 (관리지역고시, 대상지선정 …)
  mgmt_area   text[] not null default '{}',            -- layer64 관리지역 고시 이름
  zones       jsonb,                                   -- layer 12·64 원본
  error       text,                                    -- 지도 조회 실패 이유 (다음 동기화 때 다시 본다)
  checked_at  timestamptz not null default now()
);
alter table public.parcel_zones enable row level security;
create policy "own - select" on public.parcel_zones for select using (auth.uid() = user_id);
create policy "own - insert" on public.parcel_zones for insert with check (auth.uid() = user_id);
create policy "own - update" on public.parcel_zones for update using (auth.uid() = user_id);
create policy "own - delete" on public.parcel_zones for delete using (auth.uid() = user_id);

create or replace view public.auction_market_v with (security_invoker = true) as
select m.id, m.case_no, m.court, m.status, m.category, m.gu, m.dong, m.building_name, m.address,
       (m.bid_at at time zone 'Asia/Seoul')::date            as bid_date,
       m.appraisal, m.min_price, m.fail_count,
       round(m.min_price::numeric / nullif(m.appraisal, 0) * 100) as min_pct,       -- 최저가/감정가 %
       m.official_price,                                                            -- 공시가
       round(m.min_price::numeric / nullif(m.official_price, 0), 2) as min_to_official, -- 최저가÷공시가
       m.land_sqm, round(m.land_sqm / 3.3058, 2)              as land_py,           -- 대지 평
       m.bldg_sqm, round(m.bldg_sqm / 3.3058, 2)              as bldg_py,           -- 전용 평
       round(m.min_price / nullif(m.land_sqm / 3.3058, 0))    as min_per_land_py,   -- 최저가 기준 대지 평당가
       m.rooms, m.baths,
       case when m.bldg_sqm is null then null
            when m.bldg_sqm < 26 then 1 when m.bldg_sqm < 36 then 2 else 3 end as rooms_est, -- 전용으로 추정
       coalesce(m.rooms, case when m.bldg_sqm < 26 then 1 when m.bldg_sqm < 36 then 2
                              when m.bldg_sqm >= 36 then 3 end) as rooms_any,     -- 감정평가서 → 없으면 추정
       m.built_year, m.hhld_count, m.hank_price, m.kb_price, m.special, m.procedure,
       'BZ201' = any(z.zone_codes)                            as is_moa,            -- 모아타운
       'BZ101' = any(z.zone_codes)                            as is_sintong,        -- 신속통합기획
       z.zone_codes && array['BZ102','BZ103','BZ401','BZ402'] as is_redev,          -- 재개발·재정비촉진
       z.zone_codes && array['BZ104','BZ105']                 as is_rebuild,        -- 재건축
       z.zone_codes && array['BZ202','BZ203']                 as is_garo,           -- 가로주택·자율주택
       coalesce(z.zone_codes && array['BZ101','BZ102','BZ103','BZ104','BZ105','BZ201','BZ202','BZ203',
                                      'BZ301','BZ302','BZ401','BZ402','BZ502'], false) as in_zone, -- 정비구역 안
       z.zone_names, z.zone_kinds, z.zone_stages, z.zone_codes, z.mgmt_area, z.error as zone_error,
       m.nearby_projects, m.use_location, m.pnu, m.fetched_at,
       'https://www.hauction.co.kr/search/auction/' || m.id   as hank_url
  from public.auction_market m
  left join public.parcel_zones z on z.pnu = m.pnu;

-- 예시
--   빌라 · 신통 또는 모아 · 3룸 · 공시가 1억 이하 · 앞으로 입찰
--   select case_no, gu, dong, building_name, bid_date, min_price, official_price, rooms_any, land_py, built_year, zone_names
--     from auction_market_v
--    where category = '다세대/빌라' and (is_moa or is_sintong) and rooms_any >= 3
--      and official_price <= 1e8 and bid_date >= current_date
--    order by bid_date;
--
--   모아만: is_moa · 신통만: is_sintong · 공시가 2억 이하: official_price <= 2e8
--   특이사항 없음: coalesce(special,'') = ''   · 감정평가서로 확인된 3룸만: rooms >= 3
--   구별 건수: select gu, count(*) from auction_market_v where bid_date >= current_date group by 1 order by 2 desc;
