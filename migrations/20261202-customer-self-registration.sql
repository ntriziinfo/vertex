begin;
create table vertex_debug.customer_web_registrations(user_id text primary key references vertex_debug.customer_accounts(user_id) on delete cascade,created_at timestamptz not null default now(),exported_at timestamptz);
create table vertex_debug.customer_sheet_reserved_ids(user_id text primary key);
alter table vertex_debug.customer_web_registrations enable row level security;
alter table vertex_debug.customer_sheet_reserved_ids enable row level security;
revoke all on vertex_debug.customer_web_registrations,vertex_debug.customer_sheet_reserved_ids from public,anon,authenticated;
grant all on vertex_debug.customer_web_registrations,vertex_debug.customer_sheet_reserved_ids to service_role;
create function vertex_debug.customer_register(p_user_id text,p_password_hash text,p_display_name text) returns jsonb language plpgsql security definer set search_path=vertex_debug,pg_temp as $$
begin
 if p_user_id !~ '^[-_a-z0-9]{3,32}$' or p_password_hash !~ '^scrypt:[a-f0-9]{32}:[a-f0-9]{128}$' or length(trim(p_display_name)) not between 1 and 100 then return jsonb_build_object('error','invalid'); end if;
 if exists(select 1 from customer_sheet_reserved_ids where user_id=p_user_id) then return jsonb_build_object('error','duplicate'); end if;
 insert into customer_accounts(user_id,password_hash,enabled,display_name) values(p_user_id,p_password_hash,true,p_display_name);
 insert into customer_web_registrations(user_id) values(p_user_id);
 return jsonb_build_object('ok',true,'userId',p_user_id);
exception when unique_violation then return jsonb_build_object('error','duplicate');
end $$;
revoke all on function vertex_debug.customer_register(text,text,text) from public,anon,authenticated;grant execute on function vertex_debug.customer_register(text,text,text) to service_role;
create function public.customer_register(p_user_id text,p_password_hash text,p_display_name text) returns jsonb language sql security definer set search_path=public,pg_temp as $$ select vertex_debug.customer_register(p_user_id,p_password_hash,p_display_name) $$;
create function vertex_las_vegas.customer_register(p_user_id text,p_password_hash text,p_display_name text) returns jsonb language sql security definer set search_path=vertex_las_vegas,pg_temp as $$ select vertex_debug.customer_register(p_user_id,p_password_hash,p_display_name) $$;
revoke all on function public.customer_register(text,text,text),vertex_las_vegas.customer_register(text,text,text) from public,anon,authenticated;
grant execute on function public.customer_register(text,text,text),vertex_las_vegas.customer_register(text,text,text) to service_role;
create function vertex_debug.customer_reserve_sheet_ids(p_ids jsonb) returns jsonb language plpgsql security definer set search_path=vertex_debug,pg_temp as $$
begin
 if jsonb_typeof(p_ids)<>'array' or jsonb_array_length(p_ids)>10000 then raise exception 'invalid ids'; end if;
 lock table customer_sheet_reserved_ids in exclusive mode;
 delete from customer_sheet_reserved_ids where user_id not in (select lower(trim(value)) from jsonb_array_elements_text(p_ids));
 insert into customer_sheet_reserved_ids select distinct lower(trim(value)) from jsonb_array_elements_text(p_ids) where lower(trim(value)) ~ '^[-_a-z0-9]{3,32}$' on conflict do nothing;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function vertex_debug.customer_reserve_sheet_ids(jsonb) from public,anon,authenticated;grant execute on function vertex_debug.customer_reserve_sheet_ids(jsonb) to service_role;
notify pgrst,'reload schema';
commit;
