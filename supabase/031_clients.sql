-- 031: 거래처 정보 (직원용 업체 — 진양로지스틱스)
-- 거래처(clients) 1곳에 담당자(client_contacts) 여러 명. 보기 = 관리자 + 그 업체 활성 직원 / 추가·수정·삭제 = 관리자 계정만
create table if not exists public.clients (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  memo text not null default '',
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists clients_co on public.clients(company_id, name);

create table if not exists public.client_contacts (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete cascade,
  name text not null default '',
  rank text not null default '',
  phone text not null default '',
  sort integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists client_contacts_client on public.client_contacts(client_id, sort);

alter table public.clients enable row level security;
alter table public.client_contacts enable row level security;
drop policy if exists clients_read on public.clients;
drop policy if exists clients_admin on public.clients;
drop policy if exists ccont_read on public.client_contacts;
drop policy if exists ccont_admin on public.client_contacts;

create policy clients_read on public.clients for select to authenticated
  using (public.is_admin() or exists (select 1 from public.drivers d where d.id = auth.uid() and d.company_id = clients.company_id and d.status = '활성'));
create policy clients_admin on public.clients for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy ccont_read on public.client_contacts for select to authenticated
  using (public.is_admin() or exists (select 1 from public.clients c join public.drivers d on d.company_id = c.company_id
    where c.id = client_contacts.client_id and d.id = auth.uid() and d.status = '활성'));
create policy ccont_admin on public.client_contacts for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

grant select, insert, update, delete on public.clients, public.client_contacts to authenticated;
grant all on public.clients, public.client_contacts to service_role;
do $$ begin
  execute 'drop trigger if exists zz_log_change on public.clients';
  execute 'create trigger zz_log_change after insert or update or delete on public.clients for each row execute function public.log_change()';
  execute 'drop trigger if exists zz_log_change on public.client_contacts';
  execute 'create trigger zz_log_change after insert or update or delete on public.client_contacts for each row execute function public.log_change()';
end $$;
select 'ok 031' as result;
