-- 019: 근무일자별 차감 (1일당 금액 × 근무일수) — 관리자만 (settle_deductions 보안 규칙 그대로: is_admin)
alter table public.settle_deductions
  add column if not exists per_day bigint,          -- 1일당 금액 (근무일자별 차감일 때만)
  add column if not exists days int,                -- 근무일수
  add column if not exists work_dates date[];       -- 계산에 쓴 근무 날짜들
select 'ok 019' as result;
