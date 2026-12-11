-- 015: 일일 용차리스트 · 매장별 배차 · 월 정산 검토

-- 1) 일자별 용차리스트 (엑셀 파일/시트 1개 = 1개)
create table if not exists public.yongcha_lists (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  list_date date not null,             -- 리스트 날짜 (예: '1103' → 11/03)
  out_date date,                       -- 인출일 (리스트 날짜의 전 근무일, 일요일 건너뜀)
  title text not null default '',
  source text not null default '',     -- 파일 이름 · 시트 이름
  runs int not null default 0,
  stores int not null default 0,
  total_cbm numeric not null default 0,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, list_date)
);
alter table public.yongcha_lists enable row level security;
drop policy if exists ylist_all on public.yongcha_lists;
create policy ylist_all on public.yongcha_lists for all to authenticated using (public.can_manage(company_id)) with check (public.can_manage(company_id));
grant select, insert, update, delete on public.yongcha_lists to authenticated;
grant all on public.yongcha_lists to service_role;

-- 2) 배차(=차량 1대 운행)에 용차리스트 정보
alter table public.dispatches
  add column if not exists list_id uuid references public.yongcha_lists(id) on delete cascade,
  add column if not exists seq int not null default 0,
  add column if not exists cha text not null default '',          -- 1차 / 2차
  add column if not exists shift text not null default '',        -- 주간 / 야간
  add column if not exists ton text not null default '',          -- 차량 톤수 (3.5 등)
  add column if not exists load_note text not null default '',    -- 22시 상차 등
  add column if not exists total_cbm numeric,
  add column if not exists list_driver text not null default '',  -- 리스트에 적힌 기사명
  add column if not exists out_date date,                         -- 인출일
  add column if not exists ship_date date;                        -- 배송일 (야간=인출일, 주간=리스트 날짜)
create index if not exists dispatches_list_idx on public.dispatches(list_id);
create index if not exists dispatches_out_idx on public.dispatches(company_id, out_date);

-- 3) 매장별 배송 (한 배차 안의 매장들, 세로 순서)
create table if not exists public.dispatch_stops (
  id uuid primary key default gen_random_uuid(),
  dispatch_id uuid not null references public.dispatches(id) on delete cascade,
  seq int not null default 0,
  store text not null,
  time_text text not null default '',   -- '당착 17:00', '(9 중 5.6) 07:30' 등 리스트 그대로
  shift text not null default '',
  kind text not null default '',        -- 직영 / 가맹 / 유통
  cbm numeric not null default 0,
  arrive_at timestamptz,
  pickup_at timestamptz,
  done_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists dispatch_stops_d_idx on public.dispatch_stops(dispatch_id, seq);
alter table public.dispatch_stops enable row level security;
drop policy if exists dstop_read on public.dispatch_stops;
drop policy if exists dstop_manage on public.dispatch_stops;
drop policy if exists dstop_driver_time on public.dispatch_stops;
-- 볼 수 있는 배차의 매장만 보임 (배차 권한 규칙을 그대로 따름)
create policy dstop_read on public.dispatch_stops for select to authenticated
  using (exists (select 1 from public.dispatches d where d.id = dispatch_id));
create policy dstop_manage on public.dispatch_stops for all to authenticated
  using (exists (select 1 from public.dispatches d where d.id = dispatch_id and public.can_manage(d.company_id)))
  with check (exists (select 1 from public.dispatches d where d.id = dispatch_id and public.can_manage(d.company_id)));
create policy dstop_driver_time on public.dispatch_stops for update to authenticated
  using (exists (select 1 from public.dispatches d where d.id = dispatch_id and d.driver_id = auth.uid()));
grant select, insert, update, delete on public.dispatch_stops to authenticated;
grant all on public.dispatch_stops to service_role;

-- 기사는 매장의 입차·픽업·완료 시간만 기록 (지우기는 권한 있는 직급만)
create or replace function public.guard_stop_update() returns trigger
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  select company_id into cid from public.dispatches where id = old.dispatch_id;
  if not public.can_manage(cid) then
    new.dispatch_id := old.dispatch_id; new.seq := old.seq; new.store := old.store; new.time_text := old.time_text;
    new.shift := old.shift; new.kind := old.kind; new.cbm := old.cbm;
    if not public.can_clear_times() then
      if old.arrive_at is not null then new.arrive_at := old.arrive_at; end if;
      if old.pickup_at is not null then new.pickup_at := old.pickup_at; end if;
      if old.done_at is not null then new.done_at := old.done_at; end if;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists guard_stop_update on public.dispatch_stops;
create trigger guard_stop_update before update on public.dispatch_stops for each row execute function public.guard_stop_update();

-- 배차 보호 장치에 새 칸도 포함 (관리 권한 없으면 못 바꿈)
create or replace function public.guard_dispatch_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.can_manage(old.company_id) then
    new.company_id := old.company_id; new.route_id := old.route_id; new.route_name := old.route_name;
    new.work_date := old.work_date; new.memo := old.memo;
    new.list_id := old.list_id; new.seq := old.seq; new.cha := old.cha; new.shift := old.shift; new.ton := old.ton;
    new.load_note := old.load_note; new.total_cbm := old.total_cbm; new.list_driver := old.list_driver;
    new.out_date := old.out_date; new.ship_date := old.ship_date;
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
$$;

-- 4) 월 정산 검토 (정산 엑셀 1개 = 1번 검토) — 금액이 있는 표는 관리자 계정만 (관리 권한 받은 기사도 못 봄)
create table if not exists public.settle_batches (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  month text not null,                  -- '2026-11'
  file_name text not null default '',
  row_count int not null default 0,
  total_fare bigint not null default 0,
  summary jsonb not null default '{}'::jsonb,
  fee_applied_at timestamptz,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create table if not exists public.settle_rows (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid not null references public.settle_batches(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  row_no int,
  out_date date,
  ship_date date,
  stores text[] not null default '{}',
  unit int, qty int, next_fee int, fare int,
  ton text not null default '',
  driver_name text not null default '',
  cbm numeric,
  shift text not null default '',
  result text not null default '',      -- 일치 / 기사 다름 / CBM 다름 / 정산에만 있음 ...
  detail text not null default '',
  dispatch_id uuid references public.dispatches(id) on delete set null
);
create index if not exists settle_rows_batch_idx on public.settle_rows(batch_id);
alter table public.settle_batches enable row level security;
alter table public.settle_rows enable row level security;
drop policy if exists sbatch_all on public.settle_batches;
drop policy if exists srow_all on public.settle_rows;
create policy sbatch_all on public.settle_batches for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy srow_all on public.settle_rows for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.settle_batches, public.settle_rows to authenticated;
grant all on public.settle_batches, public.settle_rows to service_role;

-- 변경 기록 대상에 추가 (014 의 log_change 사용)
do $$
declare t text;
begin
  foreach t in array array['yongcha_lists','dispatch_stops','settle_batches'] loop
    execute format('drop trigger if exists zz_log_change on public.%I', t);
    execute format('create trigger zz_log_change after insert or update or delete on public.%I for each row execute function public.log_change()', t);
  end loop;
end $$;

-- 5) 배송료는 기사에게 절대 안 보이게: 관리자 전용 표로 복사 (원래 칸 삭제는 016, 새 앱 배포 직후)
create table if not exists public.dispatch_fees (
  dispatch_id uuid primary key references public.dispatches(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  fee int not null default 0,
  source text not null default '',        -- 관리자 입력 / 정산 자동 기입
  updated_at timestamptz not null default now()
);
create table if not exists public.route_fees (
  route_id uuid primary key references public.routes(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  fee int not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.dispatch_fees enable row level security;
alter table public.route_fees enable row level security;
drop policy if exists dfee_all on public.dispatch_fees;
drop policy if exists rfee_all on public.route_fees;
create policy dfee_all on public.dispatch_fees for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy rfee_all on public.route_fees for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.dispatch_fees, public.route_fees to authenticated;
grant all on public.dispatch_fees, public.route_fees to service_role;

do $$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'dispatches' and column_name = 'fee') then
    insert into public.dispatch_fees(dispatch_id, company_id, fee, source)
      select id, company_id, fee, '관리자 입력' from public.dispatches where coalesce(fee, 0) <> 0
      on conflict (dispatch_id) do nothing;
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'routes' and column_name = 'fee') then
    insert into public.route_fees(route_id, company_id, fee)
      select id, company_id, fee from public.routes where coalesce(fee, 0) <> 0
      on conflict (route_id) do nothing;
  end if;
end $$;

-- 6) 정산 차감 항목 (지입료·임대료 등 선택해서 차감)
create table if not exists public.deduct_types (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null,
  default_amount bigint not null default 0,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create table if not exists public.settle_deductions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  driver_id uuid not null references public.drivers(id) on delete cascade,
  month text not null,                  -- '2026-11'
  name text not null,                   -- 지입료 / 임대료 / ...
  amount bigint not null default 0,
  memo text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists settle_ded_idx on public.settle_deductions(company_id, month);
alter table public.deduct_types enable row level security;
alter table public.settle_deductions enable row level security;
drop policy if exists dtype_all on public.deduct_types;
drop policy if exists sded_all on public.settle_deductions;
create policy dtype_all on public.deduct_types for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy sded_all on public.settle_deductions for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.deduct_types, public.settle_deductions to authenticated;
grant all on public.deduct_types, public.settle_deductions to service_role;
insert into public.deduct_types(company_id, name, sort)
  select c.id, x.n, x.o from public.companies c cross join (values ('지입료',1),('임대료',2),('보험료',3),('사고처리',4)) as x(n,o)
  on conflict (company_id, name) do nothing;

do $$
declare t text;
begin
  foreach t in array array['dispatch_fees','route_fees','deduct_types','settle_deductions'] loop
    execute format('drop trigger if exists zz_log_change on public.%I', t);
    execute format('create trigger zz_log_change after insert or update or delete on public.%I for each row execute function public.log_change()', t);
  end loop;
end $$;

select 'ok 015' as result;
