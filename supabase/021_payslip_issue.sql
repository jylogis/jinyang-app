-- 021: 정산 파일 → 기사별 정산서 발행 (관리자가 확인 후 발행)
-- 정산서에 무엇을 보여줄지(체크박스) 업체별로 저장
create table if not exists public.payslip_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  opts jsonb not null default '{"fee": true, "runs": false, "days": true, "deds": true}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.payslip_settings enable row level security;
drop policy if exists pset_admin on public.payslip_settings;
create policy pset_admin on public.payslip_settings for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.payslip_settings to authenticated;
grant all on public.payslip_settings to service_role;

alter table public.payslips
  add column if not exists opts jsonb,               -- 발행할 때 고른 표시 항목
  add column if not exists issued_at timestamptz,    -- 발행 시각
  add column if not exists issued_by uuid;

-- 정산서는 본인 것만, 금액이라 관리 권한 받은 기사(관리자 모드)도 남의 것은 못 봄 — 관리자 계정만 전체
drop policy if exists pay_read on public.payslips;
drop policy if exists pay_admin on public.payslips;
create policy pay_read on public.payslips for select to authenticated using (driver_id = auth.uid() or public.is_admin());
create policy pay_admin on public.payslips for all to authenticated using (public.is_admin()) with check (public.is_admin());

do $$ begin
  execute 'drop trigger if exists zz_log_change on public.payslip_settings';
  execute 'create trigger zz_log_change after insert or update or delete on public.payslip_settings for each row execute function public.log_change()';
end $$;
select 'ok 021' as result;
