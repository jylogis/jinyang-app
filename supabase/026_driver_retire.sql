-- 026: 기사 퇴사 처리 (삭제 대신) — 배차·정산 기록은 그대로 두고 목록·배차·로그인에서만 빠짐
alter table public.drivers drop constraint if exists drivers_status_check;
alter table public.drivers add constraint drivers_status_check check (status in ('승인 대기', '활성', '퇴사'));
alter table public.drivers add column if not exists retired_at timestamptz;
-- 퇴사·복직은 관리자 계정만 (관리 권한 받은 기사는 상태를 '퇴사'로 바꾸거나 되돌릴 수 없음)
create or replace function public.guard_driver_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() then return new; end if;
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
select 'ok 026' as result;
