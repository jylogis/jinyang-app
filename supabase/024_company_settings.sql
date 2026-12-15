-- 024: 업체 종류 설정 — 넘버 임대 전용 업체(예: 미수금기사)
-- lease_only = true 인 업체: 배차·급여·팀즈 탭을 숨기고 공지 + 미수금(넘버 임대료)만 사용
create table if not exists public.company_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  lease_only boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.company_settings enable row level security;
drop policy if exists coset_read on public.company_settings;
drop policy if exists coset_admin on public.company_settings;
-- 기사도 자기 업체가 어떤 종류인지 알아야 화면을 맞출 수 있음 (금액 없음)
create policy coset_read on public.company_settings for select to authenticated using (true);
create policy coset_admin on public.company_settings for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.company_settings to authenticated;
grant all on public.company_settings to service_role;

do $$ begin
  execute 'drop trigger if exists zz_log_change on public.company_settings';
  execute 'create trigger zz_log_change after insert or update or delete on public.company_settings for each row execute function public.log_change()';
end $$;

-- '미수금기사' 업체를 넘버 임대 업체로
insert into public.company_settings (company_id, lease_only)
select id, true from public.companies where name = '미수금기사'
on conflict (company_id) do update set lease_only = true, updated_at = now();
select 'ok 024' as result;
