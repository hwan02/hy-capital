-- 공매 물건의 «공매재산명세서» 내용 — 부동산 › 공매분석 탭이 공매 물건을 열 때 읽는다 (2026-12-16).
--
-- 사용자: «공매 물건이면 공매분석으로 가기 버튼이 있어서 그거 누르면 그 물건에 해당하는 권리분석 되도록 해줘».
-- 행크옥션 공매 상세(/v3/auction/onbid/{id})가 명세서의 표를 그대로 준다 — 앱은 행크를 직접 못 부르므로
-- (로그인 쿠키) 이 맥의 매일 동기화(scripts/sync_auction_market.py «onbid» 단계)가 받아 둔다.
--   base  처분청·관리번호·주소·용도·배분요구 종기·점유 설명(etcDtl)
--   dstb  배분요구 및 채권신고 현황 [{dvsnNm 권리종류, irpsNm 권리자, rgstDt 등기일, stupAmt 설정금액,
--         rqrAmt 배분요구 채권액, lglDt 법정기일 «a ~ b», rqrDt 배분요구일}]
--   rg    건물 등기부 [{rgNm, rcDt, prsn, cAmt, note «말소기준등기», take 소멸·인수}]
--   leas  임대차 [{irpsNm, mvnDt 전입, fixDt 확정, tdpsAmt 보증금, mthrAmt 월세, rqrDt 배분요구일, opwr 대항력}]
--   ocpy  점유(전입세대) [{nm, mvnDt, rltnNm}]
alter table public.auction_market
  add column if not exists onbid_spec    jsonb,
  add column if not exists onbid_spec_at timestamptz;
