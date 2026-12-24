-- 032: 다이소 센터 구분 (남사 / 세종)
-- 용차리스트는 센터마다 따로 (같은 날짜라도 남사 1개 + 세종 1개)
alter table public.yongcha_lists add column if not exists center text not null default '남사';
alter table public.yongcha_lists drop constraint if exists yongcha_lists_company_id_list_date_key;
alter table public.yongcha_lists drop constraint if exists yongcha_lists_company_center_date_key;
alter table public.yongcha_lists add constraint yongcha_lists_company_center_date_key unique (company_id, center, list_date);
-- 기사는 yongcha_lists 를 못 읽으므로 배차에도 센터를 적음. 빈칸 + list_id 있음 = 남사(예전 배차), 빈칸 + list_id 없음 = 직접 추가한 배차
alter table public.dispatches add column if not exists center text not null default '';
-- 기사가 센터를 바꾸지 못하게 (015/018 의 guard 에 center 한 줄 추가)
create or replace function public.guard_dispatch_update()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  if not public.can_manage(old.company_id) then
    new.company_id := old.company_id; new.route_id := old.route_id; new.route_name := old.route_name;
    new.work_date := old.work_date; new.memo := old.memo;
    new.list_id := old.list_id; new.seq := old.seq; new.cha := old.cha; new.shift := old.shift; new.ton := old.ton;
    new.load_note := old.load_note; new.total_cbm := old.total_cbm; new.list_driver := old.list_driver;
    new.out_date := old.out_date; new.ship_date := old.ship_date; new.center := old.center;
    if not (coalesce(current_setting('jy.assign', true), '') = 'on' and old.driver_id is null) then
      new.driver_id := old.driver_id;
    end if;
    if not public.can_clear_times() then
      if old.arrive_at is not null then new.arrive_at := old.arrive_at; end if;
      if old.pickup_at is not null then new.pickup_at := old.pickup_at; end if;
      if old.done_at is not null then new.done_at := old.done_at; end if;
    end if;
  end if;
  return new;
end;
$function$;
