begin;
alter table vertex_debug.customer_web_registrations add column registration_password text;
create function vertex_debug.customer_register_with_export(p_user_id text,p_password_hash text,p_display_name text,p_export_password text) returns jsonb language plpgsql security definer set search_path=vertex_debug,pg_temp as $$
declare result jsonb;
begin
 if p_export_password is null or length(p_export_password) not between 4 and 128 then return jsonb_build_object('error','invalid'); end if;
 result:=customer_register(p_user_id,p_password_hash,p_display_name);
 if result->>'ok'='true' then update customer_web_registrations set registration_password=p_export_password where user_id=p_user_id; end if;
 return result;
end $$;
create function public.customer_register_with_export(p_user_id text,p_password_hash text,p_display_name text,p_export_password text) returns jsonb language sql security definer set search_path=public,pg_temp as $$ select vertex_debug.customer_register_with_export(p_user_id,p_password_hash,p_display_name,p_export_password) $$;
create function vertex_las_vegas.customer_register_with_export(p_user_id text,p_password_hash text,p_display_name text,p_export_password text) returns jsonb language sql security definer set search_path=vertex_las_vegas,pg_temp as $$ select vertex_debug.customer_register_with_export(p_user_id,p_password_hash,p_display_name,p_export_password) $$;
revoke all on function vertex_debug.customer_register_with_export(text,text,text,text) from public,anon,authenticated;grant execute on function vertex_debug.customer_register_with_export(text,text,text,text) to service_role;
revoke all on function public.customer_register_with_export(text,text,text,text) from public,anon,authenticated;grant execute on function public.customer_register_with_export(text,text,text,text) to service_role;
revoke all on function vertex_las_vegas.customer_register_with_export(text,text,text,text) from public,anon,authenticated;grant execute on function vertex_las_vegas.customer_register_with_export(text,text,text,text) to service_role;
notify pgrst,'reload schema';
commit;
