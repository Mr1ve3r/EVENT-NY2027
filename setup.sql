begin;
create schema if not exists dinner27v3;
revoke all on schema dinner27v3 from public, anon, authenticated;
create table if not exists dinner27v3.guests (
 id uuid primary key default gen_random_uuid(), guest_name text unique not null, answer jsonb
);
alter table dinner27v3.guests enable row level security;
revoke all on dinner27v3.guests from public,anon,authenticated;
insert into dinner27v3.guests(guest_name) values ('Влад'),('Ваня'),('Максим'),('Артемий') on conflict do nothing;
create or replace function public.ny27v3(ticket uuid, ballot jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare person text; voted boolean; tally jsonb;
begin
 select guest_name,answer is not null into person,voted from dinner27v3.guests where id=ticket;
 if not found then raise exception 'Invalid invitation'; end if;
 if ballot is not null then
  if (jsonb_typeof(ballot)='object' and ballot ?& array['v','j','s','note']
    and jsonb_typeof(ballot->'v')='array' and jsonb_array_length(ballot->'v')=31
    and not exists(select 1 from jsonb_array_elements(ballot->'v') x(val) where val::text !~ '^[0-4]$')
    and jsonb_typeof(ballot->'j')='array' and jsonb_array_length(ballot->'j') between 1 and 7
    and not exists(select 1 from jsonb_array_elements(ballot->'j') x(val) where val::text !~ '^[0-6]$')
    and (ballot->'s')::text ~ '^[0-2]$'
    and jsonb_typeof(ballot->'note')='string' and length(ballot->>'note')<=400
    and length(ballot::text)<4000) is not true then raise exception 'Invalid vote'; end if;
  update dinner27v3.guests set answer=jsonb_build_object('v',ballot->'v','j',ballot->'j','s',ballot->'s','note',ballot->'note') where id=ticket;
  voted:=true;
 end if;
 if voted then
  select jsonb_object_agg(guest_name,answer) into tally from dinner27v3.guests where answer is not null;
 end if;
 return jsonb_build_object('guest',person,'votes',tally);
end;
$$;
revoke all on function public.ny27v3(uuid,jsonb) from public,authenticated,anon;
grant execute on function public.ny27v3(uuid,jsonb) to anon;
create table if not exists dinner27v3.shared (id int primary key check(id=1), state jsonb not null default '{}', rev int not null default 0);
insert into dinner27v3.shared(id) values(1) on conflict do nothing;
revoke all on dinner27v3.shared from public,anon,authenticated;
revoke execute on function public.ny27v3(uuid,jsonb) from anon;
create or replace function public.ny27v4(ticket uuid,ballot jsonb,changes jsonb,expected int)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s jsonb; r int; a jsonb;
begin
 select state,rev into s,r from dinner27v3.shared where id=1 for update;
 if changes is not null or ballot is not null then
  if expected is distinct from r then raise exception 'Conflict'; end if;
  if ballot is not null and jsonb_typeof(s->'plan')='array' then raise exception 'Closed';end if;
  r:=r+1;
 end if;
 a:=public.ny27v3(ticket,ballot);
 if changes is not null then
  if a->>'votes' is null or jsonb_typeof(changes)<>'object' or length(changes::text)>24000 then raise exception 'Denied';end if;
  if changes->>'plan' is not null then
   if (select count(*) from dinner27v3.guests where answer is not null)<>4 or jsonb_array_length(changes->'plan')<>11 or exists(
    select 1 from jsonb_array_elements(changes->'plan') with ordinality as x(v,k)
    where v::text !~ '^-?[0-9]+$' or not ((jsonb_build_array('[0,1,2]'::jsonb,'[3,4,5]'::jsonb,'[6,7,8,9]'::jsonb,'[6,7,8,9,-1]'::jsonb,'[10,11,12]'::jsonb,'[13,14,15]'::jsonb,'[16,17,18]'::jsonb,'[19,20,21,22]'::jsonb,'[23,24]'::jsonb,'[25,26,27]'::jsonb,'[28,29,30]'::jsonb)->(k::int-1)) @> jsonb_build_array(v))) then raise exception 'Bad plan';end if;
  end if;
  if exists(select from jsonb_each(changes) x where x.key not in ('roles','buy','done','plan') or (x.key<>'plan' and jsonb_typeof(x.value)<>'object')) or exists(select from jsonb_each(changes->'roles') x where x.value::text !~ '^(-1|[0-3])$') then raise exception 'Bad state';end if;
  s:=changes;
 end if;
 if changes is not null or ballot is not null then update dinner27v3.shared set state=s,rev=r where id=1;end if;
 return a||jsonb_build_object('rev',r,'state',case when a->>'votes' is not null then s else '{}'::jsonb end);
end;
$$;
revoke all on function public.ny27v4(uuid,jsonb,jsonb,int) from public,anon,authenticated;
grant execute on function public.ny27v4(uuid,jsonb,jsonb,int) to anon;
commit;
select guest_name,id from dinner27v3.guests order by guest_name;
