-- 025: 자동이체 신청 (넘버 임대 기사 → 관리자 확인)
-- 계좌번호가 들어가므로: 기사는 본인 것만 쓰고·보고, 관리자 계정만 전체를 봄. 관리 권한 받은 기사(관리자 모드)도 못 봄.
create table if not exists public.autopay_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  driver_id uuid not null references public.drivers(id) on delete cascade,
  bank text not null check (length(trim(bank)) > 0),
  holder text not null check (length(trim(holder)) > 0),
  account_no text not null check (length(regexp_replace(account_no, '[^0-9]', '', 'g')) between 6 and 20),
  status text not null default '신청' check (status in ('신청', '확인 완료', '반려')),
  admin_memo text not null default '',
  checked_at timestamptz,
  checked_by uuid,
  created_at timestamptz not null default now()
);
create index if not exists autopay_co_idx on public.autopay_requests(company_id, created_at desc);
create index if not exists autopay_drv_idx on public.autopay_requests(driver_id, created_at desc);
alter table public.autopay_requests enable row level security;
drop policy if exists autopay_read on public.autopay_requests;
drop policy if exists autopay_driver_insert on public.autopay_requests;
drop policy if exists autopay_admin on public.autopay_requests;
create policy autopay_read on public.autopay_requests for select to authenticated using (driver_id = auth.uid() or public.is_admin());
-- 기사는 본인 이름으로, 본인 소속 업체로만, '신청' 상태로만 넣을 수 있음
create policy autopay_driver_insert on public.autopay_requests for insert to authenticated
  with check (driver_id = auth.uid() and status = '신청'
    and exists (select 1 from public.drivers d where d.id = auth.uid() and d.company_id = autopay_requests.company_id));
create policy autopay_admin on public.autopay_requests for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.autopay_requests to authenticated;
grant all on public.autopay_requests to service_role;

do $$ begin
  execute 'drop trigger if exists zz_log_change on public.autopay_requests';
  execute 'create trigger zz_log_change after insert or update or delete on public.autopay_requests for each row execute function public.log_change()';
end $$;
select 'ok 025' as result;
