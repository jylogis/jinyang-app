-- 016: 새 앱(v27) 배포 후 실행 — 기사가 볼 수 있는 표에서 배송료 칸 완전 삭제
insert into public.dispatch_fees(dispatch_id, company_id, fee, source)
  select id, company_id, fee, '관리자 입력' from public.dispatches where coalesce(fee, 0) <> 0
  on conflict (dispatch_id) do nothing;
insert into public.route_fees(route_id, company_id, fee)
  select id, company_id, fee from public.routes where coalesce(fee, 0) <> 0
  on conflict (route_id) do nothing;
alter table public.dispatches drop column if exists fee;
alter table public.routes drop column if exists fee;
select 'ok 016' as result;
