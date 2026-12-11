-- 018: 기사는 자기 배차만 볼 수 있음 (다른 기사 배차·미배정 배차는 서버에서도 못 읽음)
-- 관리자, 그리고 '업체 관리 권한'을 받은 사람(관리자 모드)은 지금처럼 전부 볼 수 있음
drop policy if exists dispatch_open_read on public.dispatches;
drop policy if exists dispatch_editor_read on public.dispatches;
select 'ok 018' as result;
