-- 030: 회원가입 화면(로그인 전)에서도 업체 종류(직원용·넘버 임대)를 알 수 있게 company_settings 읽기 허용
-- 들어 있는 값: 업체 종류 표시·로고 주소뿐 (개인정보·금액 없음)
drop policy if exists coset_read_anon on public.company_settings;
create policy coset_read_anon on public.company_settings for select to anon using (true);
grant select on public.company_settings to anon;
select 'ok 030' as result;
