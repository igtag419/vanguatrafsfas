-- PORTAL VANGUARDIA — MIGRACIÓN DE CUATRO CÓDIGOS Y ROL DE MANTENIMIENTO
-- Compatible con la instalación previa de Portal Vanguardia.
-- NO borra perfiles, usuarios Auth ni datos. Ejecutar UNA SOLA VEZ.

-- Los valores nuevos del ENUM requieren confirmarse antes de usarlos en funciones.
alter type public.portal_role add value if not exists 'unit_director';
alter type public.portal_role add value if not exists 'subinspector';
alter type public.portal_role add value if not exists 'maintenance';
commit;
begin;

create table if not exists public.portal_signup_codes (
  role_key text primary key check (role_key in ('officer','unit_director','subinspector','maintenance')),
  code_hash text not null,
  updated_at timestamptz not null default now()
);
alter table public.portal_signup_codes enable row level security;
revoke all on public.portal_signup_codes from public, anon, authenticated;

-- Códigos iniciales acordados. Se insertan/actualizan como hashes bcrypt, nunca en claro.
insert into public.portal_signup_codes(role_key,code_hash) values
 ('officer', crypt('42093026', gen_salt('bf',12))),
 ('unit_director', crypt('420930267', gen_salt('bf',12))),
 ('subinspector', crypt('42880281', gen_salt('bf',12))),
 ('maintenance', crypt('penefresa', gen_salt('bf',12)))
on conflict(role_key) do update set code_hash=excluded.code_hash,updated_at=now();

-- Reutiliza la tabla de tokens anterior y añade el rol que se asignará al crear la cuenta.
alter table public.officer_signup_tokens add column if not exists assigned_role public.portal_role;

create or replace function public.is_officer()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_role() in ('officer','director','subdirector','unit_director','subinspector','maintenance'),false) $$;

create or replace function public.is_direction()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_role() in ('director','subdirector','unit_director','subinspector','maintenance'),false) $$;

create or replace function public.set_signup_code(p_role text,p_new_code text)
returns void language plpgsql security definer set search_path=public,extensions
as $$
declare v_hash text;
begin
 if not public.is_direction() then raise exception 'No tienes permisos para cambiar códigos'; end if;
 if p_role not in ('officer','unit_director','subinspector','maintenance') then raise exception 'Tipo de código no válido'; end if;
 if p_new_code is null or length(p_new_code)<4 or length(p_new_code)>128 then raise exception 'El código debe tener entre 4 y 128 caracteres'; end if;
 v_hash:=crypt(p_new_code,gen_salt('bf',12));
 insert into public.portal_signup_codes(role_key,code_hash,updated_at) values(p_role,v_hash,now())
 on conflict(role_key) do update set code_hash=excluded.code_hash,updated_at=now();
 insert into public.admin_audit(actor_id,action,details) values(auth.uid(),'signup_code_changed',jsonb_build_object('role',p_role,'changed_at',now()));
end $$;
revoke all on function public.set_signup_code(text,text) from public;
grant execute on function public.set_signup_code(text,text) to authenticated;

create or replace function public.create_signup_token(p_code text)
returns text language plpgsql security definer set search_path=public,extensions
as $$
declare v_role text; v_hash text; v_token text; v_enum public.portal_role;
begin
 if p_code is null or length(p_code)>128 then raise exception 'Código incorrecto'; end if;
 -- Buscar coincidencia por código sin revelar qué tipo existe.
 select role_key,code_hash into v_role,v_hash from public.portal_signup_codes c where crypt(p_code,c.code_hash)=c.code_hash limit 1;
 if v_role is null then raise exception 'Código incorrecto'; end if;
 v_enum:=v_role::public.portal_role;
 v_token:=gen_random_uuid()::text||gen_random_uuid()::text;
 insert into public.officer_signup_tokens(token_hash,expires_at,consumed_at,assigned_role)
 values(encode(digest(v_token,'sha256'),'hex'),now()+interval '10 minutes',null,v_enum);
 return v_token;
end $$;
revoke all on function public.create_signup_token(text) from public;
grant execute on function public.create_signup_token(text) to anon,authenticated;

-- El trigger ignora roles enviados por el navegador. El rol solo procede del token firmado por la base de datos.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public,extensions
as $$
declare raw_token text; v_role public.portal_role; v_hash text;
begin
 raw_token:=new.raw_user_meta_data->>'officer_signup_token';
 v_role:='ranker';
 if raw_token is not null and raw_token<>'' then
   update public.officer_signup_tokens set consumed_at=now()
    where token_hash=encode(digest(raw_token,'sha256'),'hex') and consumed_at is null and expires_at>now()
    returning assigned_role into v_role;
   if v_role is null then raise exception 'Código inválido, caducado o ya utilizado'; end if;
 end if;
 insert into public.profiles(id,username,display_name,branch,role,training_completed,officer_request_status)
 values(new.id,coalesce(nullif(trim(new.raw_user_meta_data->>'username'),''),'miembro_'||substr(new.id::text,1,8)),
 coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''),'Nuevo miembro'),'seguridad',v_role,false,'none')
 on conflict(id) do nothing;
 return new;
end $$;

-- Mantenimiento: el perfil solo es visible para su propio titular; nadie más puede leerlo.
-- Los perfiles normales siguen visibles para usuarios autenticados como antes.
drop policy if exists "profiles visible to authenticated" on public.profiles;
create policy "profiles visible to authenticated" on public.profiles
 for select to authenticated using (role <> 'maintenance'::public.portal_role or id=auth.uid());

-- Vista pública: nunca incluye mantenimiento.
create or replace view public.public_rankings with (security_barrier=true) as
select display_name,rank_name,coalesce(points,0)::integer as points,branch,role::text as role
from public.profiles
where role in ('ranker','soldier','officer','director','subdirector','unit_director','subinspector');
revoke all on public.public_rankings from public;
grant select on public.public_rankings to anon,authenticated;

-- Evita que mantenimiento aparezca como destinatario de reportes o como oficial disponible.
-- Las funciones administrativas existentes reconocen mantenimiento a través de is_officer/is_direction.

commit;

-- Actualiza el esquema que utiliza la API REST de Supabase para que reconozca create_signup_token.
notify pgrst, 'reload schema';
