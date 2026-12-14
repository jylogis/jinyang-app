-- 020: 기사 임시 로그인 아이디 (휴대폰 번호 대신 이름 등으로 로그인) — 기존 휴대폰 번호 로그인도 그대로 됨
create table if not exists public.driver_login_ids (
  login_id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  memo text not null default '',
  created_at timestamptz not null default now()
);
alter table public.driver_login_ids enable row level security;
drop policy if exists dlid_admin on public.driver_login_ids;
create policy dlid_admin on public.driver_login_ids for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.driver_login_ids to authenticated;
grant all on public.driver_login_ids to service_role;

-- 로그인 화면의 아이디 → 이메일 찾기: 관리자 아이디 먼저, 없으면 기사 임시 아이디
create or replace function public.admin_login_email(p_login text) returns text
language sql stable security definer set search_path = public, auth as $$
  select coalesce(
    (select u.email from public.admin_accounts a join auth.users u on u.id = a.user_id where lower(a.login_id) = lower(trim(p_login)) limit 1),
    (select u.email from public.driver_login_ids d join auth.users u on u.id = d.user_id where lower(d.login_id) = lower(trim(p_login)) limit 1)
  );
$$;
grant execute on function public.admin_login_email(text) to anon, authenticated;

-- 다이소 정용덕 기사: 임시 아이디 '정용덕', 비밀번호 123456 (사용자 요청)
insert into public.driver_login_ids (login_id, user_id, memo)
select '정용덕', d.id, '기사 앱 상태 확인용 임시 아이디'
from public.drivers d join public.companies c on c.id = d.company_id
where d.name = '정용덕' and c.name = '다이소'
on conflict (login_id) do update set user_id = excluded.user_id;
update auth.users set encrypted_password = extensions.crypt('123456', extensions.gen_salt('bf')), updated_at = now()
where id = (select user_id from public.driver_login_ids where login_id = '정용덕');

select d.name, d.phone, u.email, (select count(*) from public.driver_login_ids where login_id='정용덕') as id_set
from public.drivers d join auth.users u on u.id = d.id where d.name = '정용덕';
