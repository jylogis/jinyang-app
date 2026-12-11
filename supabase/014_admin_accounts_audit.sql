-- 014: 관리자 계정(아이디로 로그인) + 총관리자 + 변경 기록

-- 1) 관리자 계정 (아이디·이름·총관리자 여부) — 따로 저장
create table if not exists public.admin_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  login_id text not null,
  name text not null default '관리자',
  is_super boolean not null default false,       -- 총관리자 (변경 기록 보기·관리자 계정 관리)
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists admin_accounts_login_idx on public.admin_accounts (lower(login_id));
alter table public.admin_accounts enable row level security;
drop policy if exists adm_acc_read on public.admin_accounts;
create policy adm_acc_read on public.admin_accounts for select to authenticated using (public.is_admin());
grant select on public.admin_accounts to authenticated;
grant all on public.admin_accounts to service_role;

create or replace function public.is_super() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admin_accounts where user_id = auth.uid() and is_super);
$$;
grant execute on function public.is_super() to authenticated;

-- 로그인 화면: 관리자 아이디 → 로그인용 이메일 (비밀번호는 Supabase가 따로 확인)
create or replace function public.admin_login_email(p_login text) returns text
language sql stable security definer set search_path = public, auth as $$
  select u.email from public.admin_accounts a join auth.users u on u.id = a.user_id
  where lower(a.login_id) = lower(trim(p_login)) limit 1;
$$;
grant execute on function public.admin_login_email(text) to anon, authenticated;

-- 기존 admin001 을 총관리자로 등록
insert into public.admin_accounts (user_id, login_id, name, is_super)
select u.id, 'admin001', 'admin001', true from auth.users u
join public.admins a on a.user_id = u.id
where u.email = 'admin001@jinyang.app'
on conflict (user_id) do update set is_super = true, name = 'admin001';

-- 관리자 계정을 만들 때는 '기사'로 자동 등록되지 않게 (메타데이터 jy_admin)
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  ph text := coalesce(m->>'phone', '');
begin
  if coalesce(m->>'jy_admin', '') = 'true' then
    return new;   -- 관리자 계정은 Edge Function 이 admins·admin_accounts 에 직접 넣음
  end if;
  if exists (select 1 from public.admin_phones where phone = ph) then
    insert into public.admins(user_id, name, phone) values (new.id, coalesce(nullif(m->>'name',''), '관리자'), ph)
    on conflict do nothing;
  else
    insert into public.drivers(id, company_id, name, phone, sub_phone, address)
    values (new.id, nullif(m->>'company_id','')::uuid, coalesce(m->>'name',''), ph,
            coalesce(m->>'sub_phone',''), coalesce(m->>'address',''))
    on conflict do nothing;
  end if;
  return new;
end;
$$;

-- 2) 변경 기록: 누가·언제·무엇을 등록/수정/삭제했는지 (총관리자만 봄)
create table if not exists public.change_logs (
  id bigserial primary key,
  table_name text not null,
  row_id text not null,
  action text not null,                -- INSERT | UPDATE | DELETE
  actor uuid,
  actor_name text not null default '',
  changed text[] not null default '{}',  -- 수정된 항목(칸) 이름
  at timestamptz not null default now()
);
create index if not exists change_logs_row_idx on public.change_logs (table_name, row_id, at desc);
alter table public.change_logs enable row level security;
drop policy if exists chg_read on public.change_logs;
create policy chg_read on public.change_logs for select to authenticated using (public.is_super());
grant select on public.change_logs to authenticated;
grant all on public.change_logs to service_role;
grant usage, select on sequence public.change_logs_id_seq to service_role;

create or replace function public.log_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  r jsonb; o jsonb; rid text; who uuid := auth.uid(); nm text; ch text[] := '{}'; k text;
begin
  if tg_op = 'DELETE' then r := to_jsonb(old); else r := to_jsonb(new); end if;
  if tg_table_name = 'driver_docs' then rid := (r->>'driver_id') || ':' || (r->>'kind');
  else rid := coalesce(r->>'id', r->>'driver_id', r->>'user_id', r->>'tab', r->>'rank'); end if;
  if tg_op = 'UPDATE' then
    o := to_jsonb(old);
    for k in select jsonb_object_keys(r) loop
      if k not in ('updated_at') and (o->k) is distinct from (r->k) then ch := ch || k; end if;
    end loop;
    if array_length(ch, 1) is null then return null; end if;   -- 바뀐 게 없으면 기록 안 함
  end if;
  nm := coalesce(
    (select a.name from public.admin_accounts a where a.user_id = who),
    (select a.name from public.admins a where a.user_id = who),
    (select d.name || ' ' || coalesce(d.rank, '기사') from public.drivers d where d.id = who),
    case when who is null then '시스템' else '알 수 없음' end);
  insert into public.change_logs(table_name, row_id, action, actor, actor_name, changed)
  values (tg_table_name, rid, tg_op, who, nm, ch);
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['companies','drivers','driver_private','driver_docs','driver_licenses','driver_vehicles','driver_contracts',
    'notices','payslips','reduce_requests','leases','routes','dispatches','dispatch_requests','rank_perms','tab_settings','managers','admin_accounts']
  loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists zz_log_change on public.%I', t);
      execute format('create trigger zz_log_change after insert or update or delete on public.%I for each row execute function public.log_change()', t);
    end if;
  end loop;
end $$;

-- 항목별 '처음 등록'과 '마지막 수정' 한 줄 요약 (총관리자만)
create or replace function public.audit_latest()
returns table(table_name text, row_id text, c_name text, c_at timestamptz, u_name text, u_at timestamptz, u_fields text[])
language sql stable security definer set search_path = public as $$
  with c as (select distinct on (l.table_name, l.row_id) l.table_name, l.row_id, l.actor_name, l.at
             from public.change_logs l where l.action = 'INSERT' order by l.table_name, l.row_id, l.at),
       u as (select distinct on (l.table_name, l.row_id) l.table_name, l.row_id, l.actor_name, l.at, l.changed
             from public.change_logs l where l.action = 'UPDATE' order by l.table_name, l.row_id, l.at desc)
  select coalesce(c.table_name, u.table_name), coalesce(c.row_id, u.row_id), c.actor_name, c.at, u.actor_name, u.at, u.changed
  from c full join u on c.table_name = u.table_name and c.row_id = u.row_id
  where public.is_super();
$$;
grant execute on function public.audit_latest() to authenticated;

select 'ok 014' as result;
