-- 배당 계좌 «연금·IRP»를 «연금»과 «IRP» 두 칸으로 나눈다(2026-12-17 주인: «연금 IRP는 각각 칸을 나누어줘»).
-- 이미 «연금·IRP»에 있던 종목은 «연금»으로 — 남편 코플배 한 줄(주인: «연금»).

alter table public.dividend_holdings
  drop constraint if exists dividend_holdings_account_check;

update public.dividend_holdings set account = '연금' where account = '연금·IRP';

alter table public.dividend_holdings
  add constraint dividend_holdings_account_check check (account in ('일반', '연금', 'IRP', 'ISA'));

-- 확인용
--   select ticker, owner, account from public.dividend_holdings order by created_at;
