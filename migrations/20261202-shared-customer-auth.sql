-- Shared read-only customer registry; gameplay and settlement remain store-scoped.
-- Apply only after both stores have finished all play. No rate/speed changes.
begin;
do $cutover$ begin
 if exists(select 1 from public.machine_states where store_id='store-jag-one' and (locked or current_session_id<>'')) or exists(select 1 from vertex_las_vegas.machine_states where locked or current_session_id<>'') then raise exception 'ACTIVE_PLAY_CUTOVER_BLOCKED'; end if;
end $cutover$;
create view public.customer_accounts as select user_id,password_hash,enabled,updated_at,display_name from vertex_debug.customer_accounts;
revoke all on public.customer_accounts from public,anon,authenticated;
grant select on public.customer_accounts to service_role;
create table public.customer_sessions(session_id text primary key references public.sessions(session_id),user_id text not null references vertex_debug.customer_accounts(user_id));
create index on public.customer_sessions(user_id);
create table public.customer_login_limits(key text primary key,started_at timestamptz not null,attempts integer not null);
alter table public.customer_sessions enable row level security; revoke all on public.customer_sessions from public,anon,authenticated; grant all on public.customer_sessions to service_role;
alter table public.customer_login_limits enable row level security; revoke all on public.customer_login_limits from public,anon,authenticated; grant all on public.customer_login_limits to service_role;
CREATE OR REPLACE FUNCTION public.customer_claim(p_user_id text, p_password_hash text, p_machine_id text, p_session_id text, p_token text, p_reset integer, p_snapshot jsonb, p_start_snapshot jsonb, p_now bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare a customer_accounts%rowtype; m machine_states%rowtype; s sessions%rowtype;
begin
 select * into a from customer_accounts where user_id=p_user_id for update;
 if not found or not a.enabled or a.password_hash<>p_password_hash then return jsonb_build_object('error','credentials'); end if;
 select * into m from machine_states where machine_id=p_machine_id and store_id='store-jag-one' for update;
 if not found or p_machine_id !~ '^rising-(0[1-9]|1[0-2])$' then return jsonb_build_object('error','machine'); end if;
 -- One account cannot play multiple machines concurrently.
 select ss.* into s from customer_sessions cs join sessions ss using(session_id)
 join machine_states mm on mm.machine_id=ss.machine_id and mm.current_session_id=ss.session_id
 where cs.user_id=p_user_id and ss.status='active' and mm.reset_serial=ss.reset_serial_at_start limit 1;
 if found then
  if s.machine_id<>p_machine_id then return jsonb_build_object('error','other-seat'); end if;
  update sessions set token=p_token where session_id=s.session_id returning * into s;
  return jsonb_build_object('ok',true,'resumed',true,'session',to_jsonb(s),'machine',to_jsonb(m));
 end if;
 if m.current_session_id<>'' or m.locked then return jsonb_build_object('error','busy'); end if;
 -- Old unused tickets cannot reserve seats after customer-login cutover.
 if m.reset_serial<>p_reset or m.last_snapshot is distinct from p_snapshot then return jsonb_build_object('error','changed'); end if;
 insert into sessions(session_id,token,password,machine_id,player_name,status,started_at_ms,reset_serial_at_start,start_snapshot)
 values(p_session_id,p_token,'',p_machine_id,p_user_id,'active',p_now,m.reset_serial,p_start_snapshot) returning * into s;
 insert into customer_sessions(session_id,user_id) values(s.session_id,p_user_id);
 update machine_states set locked=true,current_session_id=s.session_id,current_player_name=p_user_id,
  updated_at_ms=p_now where machine_id=p_machine_id returning * into m;
 return jsonb_build_object('ok',true,'resumed',false,'session',to_jsonb(s),'machine',to_jsonb(m));
end $function$
;
revoke all on function public.customer_claim(text,text,text,text,text,integer,jsonb,jsonb,bigint) from public,anon,authenticated; grant execute on function public.customer_claim(text,text,text,text,text,integer,jsonb,jsonb,bigint) to service_role;
CREATE OR REPLACE FUNCTION public.customer_login_attempt(p_key text, p_limit integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare n integer;
begin
 delete from customer_login_limits where started_at<now()-interval '1 day';
 insert into customer_login_limits(key,started_at,attempts) values(p_key,now(),1)
 on conflict(key) do update set
  attempts=case when customer_login_limits.started_at<now()-interval '15 minutes' then 1 else customer_login_limits.attempts+1 end,
  started_at=case when customer_login_limits.started_at<now()-interval '15 minutes' then now() else customer_login_limits.started_at end
 returning attempts into n;
 return n<=p_limit;
end $function$
;
revoke all on function public.customer_login_attempt(text,integer) from public,anon,authenticated; grant execute on function public.customer_login_attempt(text,integer) to service_role;
create view vertex_las_vegas.customer_accounts as select user_id,password_hash,enabled,updated_at,display_name from vertex_debug.customer_accounts;
revoke all on vertex_las_vegas.customer_accounts from public,anon,authenticated;
grant select on vertex_las_vegas.customer_accounts to service_role;
create table vertex_las_vegas.customer_sessions(session_id text primary key references vertex_las_vegas.sessions(session_id),user_id text not null references vertex_debug.customer_accounts(user_id));
create index on vertex_las_vegas.customer_sessions(user_id);
create table vertex_las_vegas.customer_login_limits(key text primary key,started_at timestamptz not null,attempts integer not null);
alter table vertex_las_vegas.customer_sessions enable row level security; revoke all on vertex_las_vegas.customer_sessions from public,anon,authenticated; grant all on vertex_las_vegas.customer_sessions to service_role;
alter table vertex_las_vegas.customer_login_limits enable row level security; revoke all on vertex_las_vegas.customer_login_limits from public,anon,authenticated; grant all on vertex_las_vegas.customer_login_limits to service_role;
CREATE OR REPLACE FUNCTION vertex_las_vegas.customer_claim(p_user_id text, p_password_hash text, p_machine_id text, p_session_id text, p_token text, p_reset integer, p_snapshot jsonb, p_start_snapshot jsonb, p_now bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'vertex_las_vegas', 'pg_temp'
AS $function$
declare a customer_accounts%rowtype; m machine_states%rowtype; s sessions%rowtype;
begin
 select * into a from customer_accounts where user_id=p_user_id for update;
 if not found or not a.enabled or a.password_hash<>p_password_hash then return jsonb_build_object('error','credentials'); end if;
 select * into m from machine_states where machine_id=p_machine_id and store_id='store-las-vegas' for update;
 if not found or p_machine_id !~ '^jackspot-0[1-5]$' then return jsonb_build_object('error','machine'); end if;
 -- One account cannot play multiple machines concurrently.
 select ss.* into s from customer_sessions cs join sessions ss using(session_id)
 join machine_states mm on mm.machine_id=ss.machine_id and mm.current_session_id=ss.session_id
 where cs.user_id=p_user_id and ss.status='active' and mm.reset_serial=ss.reset_serial_at_start limit 1;
 if found then
  if s.machine_id<>p_machine_id then return jsonb_build_object('error','other-seat'); end if;
  update sessions set token=p_token where session_id=s.session_id returning * into s;
  return jsonb_build_object('ok',true,'resumed',true,'session',to_jsonb(s),'machine',to_jsonb(m));
 end if;
 if m.current_session_id<>'' or m.locked then return jsonb_build_object('error','busy'); end if;
 -- Old unused tickets cannot reserve seats after customer-login cutover.
 if m.reset_serial<>p_reset or m.last_snapshot is distinct from p_snapshot then return jsonb_build_object('error','changed'); end if;
 insert into sessions(session_id,token,password,machine_id,player_name,status,started_at_ms,reset_serial_at_start,start_snapshot)
 values(p_session_id,p_token,'',p_machine_id,p_user_id,'active',p_now,m.reset_serial,p_start_snapshot) returning * into s;
 insert into customer_sessions(session_id,user_id) values(s.session_id,p_user_id);
 update machine_states set locked=true,current_session_id=s.session_id,current_player_name=p_user_id,
  capabilities=capabilities||'{"superSpeedAllowed":false}'::jsonb where machine_id=p_machine_id returning * into m;
 return jsonb_build_object('ok',true,'resumed',false,'session',to_jsonb(s),'machine',to_jsonb(m));
end $function$
;
revoke all on function vertex_las_vegas.customer_claim(text,text,text,text,text,integer,jsonb,jsonb,bigint) from public,anon,authenticated; grant execute on function vertex_las_vegas.customer_claim(text,text,text,text,text,integer,jsonb,jsonb,bigint) to service_role;
CREATE OR REPLACE FUNCTION vertex_las_vegas.customer_login_attempt(p_key text, p_limit integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'vertex_las_vegas', 'pg_temp'
AS $function$
declare n integer;
begin
 delete from customer_login_limits where started_at<now()-interval '1 day';
 insert into customer_login_limits(key,started_at,attempts) values(p_key,now(),1)
 on conflict(key) do update set
  attempts=case when customer_login_limits.started_at<now()-interval '15 minutes' then 1 else customer_login_limits.attempts+1 end,
  started_at=case when customer_login_limits.started_at<now()-interval '15 minutes' then now() else customer_login_limits.started_at end
 returning attempts into n;
 return n<=p_limit;
end $function$
;
revoke all on function vertex_las_vegas.customer_login_attempt(text,integer) from public,anon,authenticated; grant execute on function vertex_las_vegas.customer_login_attempt(text,integer) to service_role;
notify pgrst,'reload schema';
commit;
