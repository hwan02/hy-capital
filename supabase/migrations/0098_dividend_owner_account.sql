-- 배당 종목을 «누구 계좌»·«어떤 계좌»로 나눈다(2026-12-17 주인: «공용 와이프 남편 3개로 나눠줘
-- 계좌가 각각 달라서 · 연금계좌 IRP는 하나로 묶고 ISA계좌도 분리»).
--   owner   : 공용 · 와이프 · 남편            (지금 종목은 «공용»으로 들어간다 — 앱에서 고친다)
--   account : 일반 · 연금·IRP · ISA          (공용은 일반만 쓴다)

alter table public.dividend_holdings
  add column if not exists owner   text not null default '공용',
  add column if not exists account text not null default '일반';

alter table public.dividend_holdings
  drop constraint if exists dividend_holdings_owner_check,
  add constraint dividend_holdings_owner_check check (owner in ('공용', '와이프', '남편')),
  drop constraint if exists dividend_holdings_account_check,
  add constraint dividend_holdings_account_check check (account in ('일반', '연금·IRP', 'ISA'));

-- 확인용
--   select ticker, owner, account from public.dividend_holdings order by created_at;
