-- 017: 변경 기록이 새 표(배송료 표 등)의 키를 몰라 저장 자체가 막히던 문제 수정
-- 기록용 키를 못 찾아도 '?'로 남기고 저장은 항상 되게 함
create or replace function public.log_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  r jsonb; o jsonb; rid text; who uuid := auth.uid(); nm text; ch text[] := '{}'; k text;
begin
  if tg_op = 'DELETE' then r := to_jsonb(old); else r := to_jsonb(new); end if;
  if tg_table_name = 'driver_docs' then rid := (r->>'driver_id') || ':' || (r->>'kind');
  else rid := coalesce(r->>'id', r->>'driver_id', r->>'user_id', r->>'dispatch_id', r->>'route_id', r->>'tab', r->>'rank', '?'); end if;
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
select 'ok 017' as result;
