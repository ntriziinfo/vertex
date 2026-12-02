begin;
create or replace function vertex_debug.customer_register(p_user_id text,p_password_hash text,p_display_name text) returns jsonb language plpgsql security definer set search_path=vertex_debug,pg_temp as $$
begin
 if p_user_id !~ '^[-_a-z0-9]{3,32}$' or p_password_hash !~ '^scrypt:[a-f0-9]{32}:[a-f0-9]{128}$' or length(trim(p_display_name)) not between 1 and 100 then return jsonb_build_object('error','invalid'); end if;
 if exists(select 1 from customer_sheet_reserved_ids where user_id=p_user_id) then return jsonb_build_object('error','duplicate'); end if;
 insert into customer_accounts(user_id,password_hash,enabled,display_name) values(p_user_id,p_password_hash,false,p_display_name);
 insert into customer_web_registrations(user_id) values(p_user_id);
 return jsonb_build_object('ok',true,'userId',p_user_id);
exception when unique_violation then return jsonb_build_object('error','duplicate');
end $$;
notify pgrst,'reload schema';
commit;
