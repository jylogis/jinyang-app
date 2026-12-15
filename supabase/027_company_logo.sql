-- 027: 업체 로고 (첫 화면 업체 카드에 표시) — 공개 저장소 company-logos, 주소는 company_settings.logo_url
alter table public.company_settings add column if not exists logo_url text;
insert into storage.buckets (id, name, public) values ('company-logos', 'company-logos', true)
on conflict (id) do update set public = true;
drop policy if exists colog_read on storage.objects;
drop policy if exists colog_admin_ins on storage.objects;
drop policy if exists colog_admin_upd on storage.objects;
drop policy if exists colog_admin_del on storage.objects;
create policy colog_read on storage.objects for select using (bucket_id = 'company-logos');
create policy colog_admin_ins on storage.objects for insert to authenticated with check (bucket_id = 'company-logos' and public.is_admin());
create policy colog_admin_upd on storage.objects for update to authenticated using (bucket_id = 'company-logos' and public.is_admin());
create policy colog_admin_del on storage.objects for delete to authenticated using (bucket_id = 'company-logos' and public.is_admin());
-- 진양로지스틱스 = 앱에 들어 있는 진양 로고
insert into public.company_settings (company_id, logo_url)
select id, 'logo.png' from public.companies where name = '진양로지스틱스'
on conflict (company_id) do update set logo_url = 'logo.png', updated_at = now();
select 'ok 027' as result;
-- 다이소 = 사용자에게 받은 다이소 로고(앱 파일 co-daiso.png)
insert into public.company_settings (company_id, logo_url)
select id, 'co-daiso.png' from public.companies where name = '다이소'
on conflict (company_id) do update set logo_url = 'co-daiso.png', updated_at = now();
