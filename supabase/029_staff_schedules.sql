-- 029: 직원용 업체(진양로지스틱스) + 업무 일정 캘린더
-- company_settings.staff_only = true 인 업체: 하단 탭 없이 캘린더만, 첫 화면 인원 표시는 '직원'
alter table public.company_settings add column if not exists staff_only boolean not null default false;
insert into public.company_settings (company_id, staff_only)
select id, true from public.companies where name = '진양로지스틱스'
on conflict (company_id) do update set staff_only = true, updated_at = now();

create table if not exists public.schedules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null default '회의' check (kind in ('회의', '교육', '업체방문', '기타')),
  title text not null check (length(trim(title)) > 0),
  date date not null,
  start_time text not null default '',
  end_time text not null default '',
  place text not null default '',
  memo text not null default '',
  created_by uuid default auth.uid(),
  created_name text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists schedules_co_date on public.schedules(company_id, date);
alter table public.schedules enable row level security;
drop policy if exists sched_read on public.schedules;
drop policy if exists sched_insert on public.schedules;
drop policy if exists sched_update on public.schedules;
drop policy if exists sched_delete on public.schedules;
-- 보기·쓰기: 관리자 계정 또는 그 업체의 활성 직원 / 고치기·지우기: 관리자 계정 또는 쓴 사람
create policy sched_read on public.schedules for select to authenticated
  using (public.is_admin() or exists (select 1 from public.drivers d where d.id = auth.uid() and d.company_id = schedules.company_id and d.status = '활성'));
create policy sched_insert on public.schedules for insert to authenticated
  with check (created_by = auth.uid() and (public.is_admin() or exists (select 1 from public.drivers d where d.id = auth.uid() and d.company_id = schedules.company_id and d.status = '활성')));
create policy sched_update on public.schedules for update to authenticated
  using (public.is_admin() or created_by = auth.uid()) with check (public.is_admin() or created_by = auth.uid());
create policy sched_delete on public.schedules for delete to authenticated using (public.is_admin() or created_by = auth.uid());
grant select, insert, update, delete on public.schedules to authenticated;
grant all on public.schedules to service_role;
do $$ begin
  execute 'drop trigger if exists zz_log_change on public.schedules';
  execute 'create trigger zz_log_change after insert or update or delete on public.schedules for each row execute function public.log_change()';
end $$;
select 'ok 029' as result;
