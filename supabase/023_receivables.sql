-- 023: 미수금 (기사가 회사에 낼 돈) + 입금 날짜 알림
-- 금액 자료라 관리자 계정만 전체를 보고 고칠 수 있음. 기사는 본인 미수금만 봄.

-- 1) 미수금 항목 (관리자가 직접 입력)
create table if not exists public.receivables (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  driver_id uuid not null references public.drivers(id) on delete cascade,
  item text not null default '',          -- 지입료 · 임대료 · 보험료 · 사고처리 · 기타
  amount bigint not null check (amount > 0),
  due date,                               -- 입금 기한
  memo text not null default '',
  status text not null default '미납' check (status in ('미납', '입금 확인 중', '완납')),
  paid_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists receivables_co_idx on public.receivables(company_id, status);
create index if not exists receivables_drv_idx on public.receivables(driver_id, status);
alter table public.receivables enable row level security;
drop policy if exists recv_read on public.receivables;
drop policy if exists recv_admin on public.receivables;
create policy recv_read on public.receivables for select to authenticated using (driver_id = auth.uid() or public.is_admin());
create policy recv_admin on public.receivables for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.receivables to authenticated;
grant all on public.receivables to service_role;

-- 기사가 "입금했어요"를 누르면 본인 미납 건만 '입금 확인 중'으로 (금액·기한은 못 바꿈)
create or replace function public.receivable_report_paid() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.receivables set status = '입금 확인 중'
   where driver_id = auth.uid() and status = '미납';
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.receivable_report_paid() from public;
grant execute on function public.receivable_report_paid() to authenticated;

-- 2) 입금 날짜 알림 발송 기록 (기사 앱 홈의 '입금 날짜'로도 쓰임)
create table if not exists public.receivable_alerts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  pay_date date not null,                 -- 입금 날짜
  message text not null default '',
  drivers int not null default 0,         -- 보낸 기사 수
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists recv_alerts_co_idx on public.receivable_alerts(company_id, created_at desc);
alter table public.receivable_alerts enable row level security;
drop policy if exists ralert_read on public.receivable_alerts;
drop policy if exists ralert_admin on public.receivable_alerts;
-- 기사는 자기 업체 알림만 (자기 미수금이 있을 때 홈에서 입금 날짜를 보여주려고)
create policy ralert_read on public.receivable_alerts for select to authenticated
  using (public.is_admin() or exists (select 1 from public.drivers d where d.id = auth.uid() and d.company_id = receivable_alerts.company_id));
create policy ralert_admin on public.receivable_alerts for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.receivable_alerts to authenticated;
grant all on public.receivable_alerts to service_role;

do $$ begin
  execute 'drop trigger if exists zz_log_change on public.receivables';
  execute 'create trigger zz_log_change after insert or update or delete on public.receivables for each row execute function public.log_change()';
  execute 'drop trigger if exists zz_log_change on public.receivable_alerts';
  execute 'create trigger zz_log_change after insert or update or delete on public.receivable_alerts for each row execute function public.log_change()';
end $$;
select 'ok 023' as result;
