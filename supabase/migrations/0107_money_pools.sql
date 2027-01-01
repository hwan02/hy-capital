-- 돈 관리 — 월급 화면(0047)의 표를 «주머니 셋»으로 넓힌다: 내 월급(me) · 부부공동(couple) · 사업(biz).
--
-- 사용자가 시트로 하던 «들어온 돈 나누기»를 그대로 담는다(2027-01-01).
--   시트 한 줄       → budget_items 한 줄 (묶음 category, 항목 name, 금액 amount 또는 percent, 어디로 place)
--   주머니 월 수입    → salary_months (주머니마다 달마다 한 줄)
--   시트의 «확인»    → budget_spends (그 달 그 항목에 실제로 보낸 돈)
--
-- 표를 새로 만들지 않는다. 할부(시작월·개월 수)·쉬는 항목·잠금이 이미 0047 에 있어서
-- 주머니 칸만 붙이면 셋 다 같은 화면으로 쓸 수 있다. 금액은 넣지 않는다(공개 저장소).
-- 두 번 돌려도 괜찮다.

-- ── 나누기 항목 ──────────────────────────────────────────────
alter table public.budget_items
  add column if not exists pool text not null default 'me'
    check (pool in ('me', 'couple', 'biz')),
  -- 어디로 보내나 — 계좌·통장 이름
  add column if not exists place text,
  -- 들어온 돈의 몇 % 로 나눌 때. 있으면 amount 대신 «그 달 들어온 돈 × %» 를 쓴다.
  add column if not exists percent numeric(6, 3),
  -- 할부가 «이미 나눈 항목 안에서» 나갈 때 그 항목(예: 강의 할부 → 교육).
  -- 있으면 합계에 다시 더하지 않는다.
  add column if not exists parent_id uuid references public.budget_items(id) on delete set null;

comment on column public.budget_items.pool is '주머니 — me 내 월급, couple 부부공동, biz 사업';

-- ── 주머니마다 달마다 들어온 돈 ───────────────────────────────
alter table public.salary_months
  add column if not exists pool text not null default 'me'
    check (pool in ('me', 'couple', 'biz'));

-- 한 달에 한 줄이던 것을 «주머니마다» 한 줄로.
alter table public.salary_months drop constraint if exists salary_months_user_id_month_key;
alter table public.salary_months drop constraint if exists salary_months_user_pool_month_key;
alter table public.salary_months
  add constraint salary_months_user_pool_month_key unique (user_id, pool, month);

-- ── 빚 — 언제까지, 한 달에 얼마, 금리 ─────────────────────────
-- 빚은 자산 표(assets)의 «부채» 줄이다. 기한이 있어야 «언제까지»를 셀 수 있다.
alter table public.assets
  add column if not exists due_on date,
  add column if not exists pay_monthly numeric(16, 0),
  add column if not exists rate numeric(5, 2);

insert into public.hy_migrations (name) values ('0107_money_pools')
  on conflict (name) do nothing;
