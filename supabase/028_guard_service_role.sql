-- 028: 서버(서비스 키)에서 하는 기사 정보 변경은 guard 를 통과 (driver-accounts 가 관리자 등록 기사를 바로 '활성'으로)
create or replace function public.guard_driver_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() then return new; end if;
  if coalesce(auth.role(), '') = 'service_role' then return new; end if;
  new.id := old.id; new.rank := old.rank; new.retired_at := old.retired_at;
  if public.can_manage(old.company_id) then
    if not public.can_manage(new.company_id) then new.company_id := old.company_id; end if;
    if new.status = '퇴사' or old.status = '퇴사' then new.status := old.status; end if;
  else
    new.status := old.status; new.company_id := old.company_id; new.name := old.name;
  end if;
  return new;
end;
$$;
select 'ok 028' as result;
