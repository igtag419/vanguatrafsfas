-- PORTAL VANGUARDIA — INSTALACIÓN LIMPIA TOTAL
-- ADVERTENCIA: borra cuentas de Auth y todos los datos del portal. Ejecutar solo en un proyecto Supabase dedicado a Portal Vanguardia.
-- Conserva el proyecto Supabase, sus claves, configuración Auth y cualquier objeto que no sea de este portal.
begin;
-- Eliminar trigger Auth del portal antes de reconstruir el esquema.
drop trigger if exists on_auth_user_created on auth.users;
-- IMPORTANTE: primero se eliminan las tablas dependientes del portal.
-- Así se evitan errores FK desde point_ledger, admin_audit, officer_notes, etc.
-- Eliminar vistas y tablas del portal conocidas.
drop view if exists public.available_officers cascade;
drop view if exists public.public_rankings cascade;
drop table if exists public.officer_notes cascade;
drop table if exists public.private_messages cascade;
drop table if exists public.point_ledger cascade;
drop table if exists public.training_requests cascade;
drop table if exists public.admin_audit cascade;
drop table if exists public.officer_rank_thresholds cascade;
drop table if exists public.soldier_rank_thresholds cascade;
drop table if exists public.profiles cascade;
drop table if exists public.officer_signup_tokens cascade;
drop table if exists public.portal_signup_codes cascade;
drop table if exists public.portal_private_settings cascade;
-- Ahora que las tablas del portal ya no referencian profiles, borrar las cuentas
-- Auth para que el registro empiece realmente desde cero.
delete from auth.users;
-- Eliminar tipos del portal para reconstruirlos sin roles antiguos.
drop type if exists public.training_status cascade;
drop type if exists public.portal_branch cascade;
drop type if exists public.portal_role cascade;
commit;

-- PORTAL VANGUARDIA — SQL ÚNICO CONSOLIDADO
-- Incluye el esquema principal, registro de oficiales mediante código compartido,
-- acceso por nombre de usuario y consulta pública de rankings.
--
-- EJECUCIÓN: pegar TODO este archivo en Supabase > SQL Editor y ejecutarlo.
-- Consolida esquema, roles, códigos, autenticación por usuario, permisos y ranking público.
-- No elimina cuentas Auth ni filas de perfiles, puntos, solicitudes o mensajes.
-- No ejecutar borrados manuales antes de usarlo.

begin;

-- ================================================================
-- 1. ESQUEMA PRINCIPAL Y FUNCIONES DEL PORTAL
-- ================================================================
-- PORTAL VANGUARDIA
-- Ejecutar en el SQL Editor de un proyecto Supabase NUEVO o revisado.
-- No contiene contraseñas ni claves privadas.
create extension if not exists pgcrypto;

do $$ begin
  create type public.portal_role as enum ('ranker','soldier','officer','director','subdirector');
exception when duplicate_object then null; end $$;
alter type public.portal_role add value if not exists 'unit_director';
-- Subinspector es un rango normal de soldado, no un rol administrativo.
alter type public.portal_role add value if not exists 'maintenance';
commit;
begin;
do $$ begin
  create type public.portal_branch as enum ('seguridad','ejercito');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.training_status as enum ('pending','accepted','completed','cancelled');
exception when duplicate_object then null; end $$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null,
  display_name text not null,
  branch public.portal_branch not null default 'seguridad',
  role public.portal_role not null default 'ranker',
  training_completed boolean not null default false,
  points integer not null default 0,
  rank_name text,
  photo_url text,
  available boolean not null default false,
  rank_frozen boolean not null default false,
  officer_request_status text not null default 'none' check (officer_request_status in ('none','pending','approved','rejected')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Compatibilidad con instalaciones anteriores: completa columnas sin borrar datos.
alter table public.profiles add column if not exists username text;
alter table public.profiles add column if not exists display_name text;
alter table public.profiles add column if not exists branch public.portal_branch not null default 'seguridad';
alter table public.profiles add column if not exists role public.portal_role not null default 'ranker';
alter table public.profiles add column if not exists training_completed boolean not null default false;
alter table public.profiles add column if not exists points integer not null default 0;
alter table public.profiles add column if not exists rank_name text;
alter table public.profiles add column if not exists photo_url text;
alter table public.profiles add column if not exists available boolean not null default false;
alter table public.profiles add column if not exists rank_frozen boolean not null default false;
alter table public.profiles add column if not exists officer_request_status text not null default 'none';
alter table public.profiles add column if not exists created_at timestamptz not null default now();
alter table public.profiles add column if not exists updated_at timestamptz not null default now();

-- Los usuarios antiguos sin username conservan su cuenta y reciben uno derivado
-- de su UUID, evitando colisiones y sin exponer correos.
update public.profiles
set username = 'usuario_' || replace(id::text,'-','')
where username is null or btrim(username) = '';
with duplicates as (
  select id, row_number() over (partition by lower(username) order by created_at nulls first, id) as rn
  from public.profiles
)
update public.profiles p
set username = left(p.username, 18) || '_' || substr(replace(p.id::text,'-',''),1,8)
from duplicates d where d.id=p.id and d.rn>1;
update public.profiles set display_name=coalesce(nullif(btrim(display_name),''),username) where display_name is null or btrim(display_name)='';
alter table public.profiles alter column username set not null;
create unique index if not exists profiles_username_lower_uidx on public.profiles (lower(username));
update public.profiles set branch='seguridad' where branch is distinct from 'seguridad'::public.portal_branch;

create table if not exists public.soldier_rank_thresholds (
  branch public.portal_branch not null,
  rank_order integer not null,
  rank_name text not null,
  min_points integer not null,
  primary key(branch, rank_order),
  unique(branch, min_points)
);
insert into public.soldier_rank_thresholds(branch,rank_order,rank_name,min_points) values
('seguridad',1,'Cadete',0),('seguridad',2,'Agente',5),('seguridad',3,'Agente Superior',15),
('seguridad',4,'Subinspector',35),('seguridad',5,'Inspector Adjunto',60),('seguridad',6,'Inspector',95),
('seguridad',7,'Inspector Jefe',125),('seguridad',8,'Sargento',225),('seguridad',9,'Sargento Mayor',325),
('ejercito',1,'Soldado',0),('ejercito',2,'Soldado de Primera',5),('ejercito',3,'Cabo',15),
('ejercito',4,'Cabo Primero',35),('ejercito',5,'Sargento',60),('ejercito',6,'Sargento Primero',95),
('ejercito',7,'Brigada',125),('ejercito',8,'Subteniente',225),('ejercito',9,'Suboficial Mayor',325)
on conflict(branch,rank_order) do update set rank_name=excluded.rank_name,min_points=excluded.min_points;

do $$ begin
  alter table public.profiles add constraint profiles_officer_request_status_check
  check (officer_request_status in ('none','pending','approved','rejected'));
exception when duplicate_object then null; end $$;

-- Escalafón EXCLUSIVO de oficiales de la Dirección de Seguridad.
-- No comparte tabla ni reglas con rankers/soldados.
create table if not exists public.officer_rank_thresholds (
  rank_order integer primary key,
  rank_name text unique not null,
  min_points integer not null unique check (min_points >= 0)
);
-- Elimina umbrales antiguos de oficiales para que nunca queden rangos sobrantes.
delete from public.officer_rank_thresholds;
insert into public.officer_rank_thresholds(rank_order,rank_name,min_points) values
 (1,'Subcomisario',0),
 (2,'Comisario adjunto',10),
 (3,'Comisario',35),
 (4,'Comisario en jefe',70);

create table if not exists public.training_requests (
  id uuid primary key default gen_random_uuid(),
  recruit_id uuid not null references public.profiles(id) on delete cascade,
  identity text not null,
  roblox_username text not null,
  status public.training_status not null default 'pending',
  assigned_officer_id uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  completed_at timestamptz,
  points_awarded boolean not null default false
);

create table if not exists public.point_ledger (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.profiles(id) on delete cascade,
  changed_by uuid not null references public.profiles(id),
  delta integer not null,
  old_balance integer not null,
  new_balance integer not null,
  reason text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.officer_notes (
  id uuid primary key default gen_random_uuid(),
  officer_id uuid not null references public.profiles(id) on delete cascade,
  author_id uuid not null references public.profiles(id),
  note text not null,
  point_ledger_id uuid references public.point_ledger(id),
  created_at timestamptz not null default now()
);

create table if not exists public.private_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  subject text not null,
  body text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  constraint different_sender_recipient check(sender_id <> recipient_id)
);

create table if not exists public.admin_audit (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null references public.profiles(id),
  target_id uuid references public.profiles(id),
  action text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.current_role()
returns public.portal_role language sql stable security definer set search_path=public
as $$ select role from public.profiles where id=auth.uid() $$;

create or replace function public.is_officer()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_role() in ('officer','director','subdirector','unit_director','maintenance'),false) $$;

create or replace function public.is_direction()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_role() in ('director','subdirector','unit_director','maintenance'),false) $$;

-- Recalcula automáticamente el rango según puntos. Los oficiales usan
-- sus propios umbrales; si están congelados, no se modifica su rango.
create or replace function public.set_soldier_rank(p_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare p public.profiles%rowtype; r text;
begin
 select * into p from public.profiles where id=p_id for update;
 if not found or p.role not in ('ranker','soldier') then return; end if;
 select rank_name into r from public.soldier_rank_thresholds
 where branch=p.branch and min_points<=p.points order by min_points desc limit 1;
 if r is not null then
   update public.profiles set rank_name=r,updated_at=now() where id=p_id;
 end if;
end $$;

create or replace function public.set_officer_rank(p_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare p public.profiles%rowtype; r text;
begin
 select * into p from public.profiles where id=p_id for update;
 if not found or p.role not in ('officer','director','subdirector','unit_director') then return; end if;
 if p.rank_frozen then return; end if;
 select rank_name into r from public.officer_rank_thresholds
 where min_points<=p.points order by min_points desc limit 1;
 if r is not null then
   update public.profiles set rank_name=r,updated_at=now() where id=p_id;
 end if;
end $$;

create or replace function public.recalculate_profile_rank()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
 if new.role in ('ranker','soldier') then
   perform public.set_soldier_rank(new.id);
 elsif new.role in ('officer','director','subdirector','unit_director') then
   if not new.rank_frozen then perform public.set_officer_rank(new.id); end if;
 end if;
 return new;
end $$;

drop trigger if exists profile_rank_init on public.profiles;
create trigger profile_rank_init after insert on public.profiles
for each row execute function public.recalculate_profile_rank();

drop trigger if exists profile_rank_auto_update on public.profiles;
create trigger profile_rank_auto_update
after update of points, role, branch, rank_frozen on public.profiles
for each row
when (old.points is distinct from new.points
   or old.role is distinct from new.role
   or old.branch is distinct from new.branch
   or old.rank_frozen is distinct from new.rank_frozen)
execute function public.recalculate_profile_rank();

create or replace function public.profile_after_insert()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
 if new.role in ('ranker','soldier') then
   perform public.set_soldier_rank(new.id);
 elsif new.role in ('officer','director','subdirector','unit_director') then
   perform public.set_officer_rank(new.id);
 end if;
 return new;
end $$;
drop trigger if exists profile_rank_init on public.profiles;
create trigger profile_rank_init after insert on public.profiles
for each row execute function public.profile_after_insert();

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public,extensions
as $$
declare raw_token text; v_role public.portal_role; v_username text;
begin
 v_username:=lower(trim(coalesce(new.raw_user_meta_data->>'username','')));
 if v_username !~ '^[a-z0-9._-]{3,30}$' then raise exception 'Nombre de usuario no válido'; end if;
 if exists(select 1 from public.profiles p where lower(p.username)=v_username) then raise exception 'Ese nombre de usuario ya está registrado'; end if;
 raw_token:=new.raw_user_meta_data->>'officer_signup_token';
 v_role:='ranker';
 if raw_token is not null and raw_token<>'' then
   update public.officer_signup_tokens set consumed_at=now()
    where token_hash=encode(digest(raw_token,'sha256'),'hex') and consumed_at is null and expires_at>now()
    returning assigned_role into v_role;
   if v_role is null then raise exception 'Código inválido, caducado o ya utilizado'; end if;
 end if;
 insert into public.profiles(id,username,display_name,branch,role,training_completed,officer_request_status)
 values(new.id,v_username,coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''),v_username),'seguridad',v_role,false,'none')
 on conflict(id) do nothing;
 return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

create or replace function public.accept_training_request(p_request_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
begin
 if not public.is_officer() then raise exception 'Solo los oficiales pueden aceptar solicitudes'; end if;
 if not exists(select 1 from public.profiles where id=auth.uid() and available=true) then raise exception 'Debes estar disponible para aceptar solicitudes'; end if;
 update public.training_requests set status='accepted',assigned_officer_id=auth.uid(),accepted_at=now()
 where id=p_request_id and status='pending';
 if not found then raise exception 'La solicitud ya fue aceptada o no está disponible'; end if;
end $$;

create or replace function public.adjust_member_points(p_member_id uuid,p_delta integer,p_reason text)
returns void language plpgsql security definer set search_path=public
as $$
declare target public.profiles%rowtype; oldp integer; newp integer;
begin
 if not public.is_officer() then raise exception 'No tienes permisos'; end if;
 select * into target from public.profiles where id=p_member_id for update;
 if not found or target.role not in ('ranker','soldier') then raise exception 'El objetivo no es un soldado'; end if;
 oldp=target.points; newp=greatest(0,oldp+p_delta);
 update public.profiles set points=newp where id=p_member_id;
 insert into public.point_ledger(member_id,changed_by,delta,old_balance,new_balance,reason)
 values(p_member_id,auth.uid(),newp-oldp,oldp,newp,p_reason);
 perform public.set_soldier_rank(p_member_id);
 insert into public.admin_audit(actor_id,target_id,action,details)
 values(auth.uid(),p_member_id,'soldier_points',jsonb_build_object('delta',newp-oldp,'reason',p_reason));
end $$;

create or replace function public.adjust_officer_points(p_member_id uuid,p_delta integer,p_reason text,p_note text default null)
returns void language plpgsql security definer set search_path=public
as $$
declare target public.profiles%rowtype; oldp integer; newp integer; ledger_id uuid;
begin
 if not public.is_direction() then raise exception 'Solo Dirección puede modificar puntos de oficiales'; end if;
 select * into target from public.profiles where id=p_member_id for update;
 if not found or target.role not in ('officer','director','subdirector','unit_director') then raise exception 'El objetivo no es un oficial'; end if;
 oldp=target.points; newp=greatest(0,oldp+p_delta);
 update public.profiles set points=newp where id=p_member_id;
 insert into public.point_ledger(member_id,changed_by,delta,old_balance,new_balance,reason)
 values(p_member_id,auth.uid(),newp-oldp,oldp,newp,p_reason) returning id into ledger_id;
 if nullif(trim(p_note),'') is not null then
   insert into public.officer_notes(officer_id,author_id,note,point_ledger_id) values(p_member_id,auth.uid(),p_note,ledger_id);
 end if;
 insert into public.admin_audit(actor_id,target_id,action,details)
 values(auth.uid(),p_member_id,'officer_points',jsonb_build_object('delta',newp-oldp,'reason',p_reason));
end $$;

create or replace function public.set_officer_rank_frozen(p_member_id uuid,p_frozen boolean)
returns void language plpgsql security definer set search_path=public
as $$
declare target public.profiles%rowtype;
begin
 if not public.is_direction() then raise exception 'Solo Dirección puede congelar rangos'; end if;
 select * into target from public.profiles where id=p_member_id for update;
 if not found or target.role not in ('officer','director','subdirector','unit_director') then raise exception 'El objetivo no es un oficial'; end if;
 update public.profiles set rank_frozen=p_frozen where id=p_member_id;
 if not p_frozen then perform public.set_officer_rank(p_member_id); end if;
 insert into public.admin_audit(actor_id,target_id,action,details)
 values(auth.uid(),p_member_id,'officer_rank_freeze',jsonb_build_object('frozen',p_frozen));
end $$;

create or replace function public.complete_training_request(p_request_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare req public.training_requests%rowtype; p public.profiles%rowtype;
begin
 if not public.is_officer() then raise exception 'Solo los oficiales pueden finalizar formación'; end if;
 select * into req from public.training_requests where id=p_request_id for update;
 if not found or req.status<>'accepted' or req.assigned_officer_id<>auth.uid() then raise exception 'Esta solicitud no está asignada a tu cuenta'; end if;
 if req.points_awarded then raise exception 'Los puntos de formación ya fueron concedidos'; end if;
 update public.training_requests set status='completed',completed_at=now(),points_awarded=true where id=p_request_id;
 select * into p from public.profiles where id=req.recruit_id for update;
 update public.profiles set training_completed=true,role='soldier',points=points+5 where id=req.recruit_id;
 insert into public.point_ledger(member_id,changed_by,delta,old_balance,new_balance,reason)
 values(req.recruit_id,auth.uid(),5,p.points,p.points+5,'Formación Básica completada');
 perform public.set_soldier_rank(req.recruit_id);
end $$;

-- RLS
alter table public.profiles enable row level security;
alter table public.soldier_rank_thresholds enable row level security;
alter table public.officer_rank_thresholds enable row level security;
alter table public.training_requests enable row level security;
alter table public.point_ledger enable row level security;
alter table public.officer_notes enable row level security;
alter table public.private_messages enable row level security;
alter table public.admin_audit enable row level security;

-- Elimina cualquier política antigua de profiles: las políticas permisivas se combinan
-- mediante OR en PostgreSQL y podrían volver visible Mantenimiento.
do $$ declare pol record; begin
  for pol in select policyname from pg_policies where schemaname='public' and tablename='profiles'
  loop execute format('drop policy if exists %I on public.profiles', pol.policyname); end loop;
end $$;
create policy "profiles visible to authenticated" on public.profiles
for select to authenticated using (role <> 'maintenance'::public.portal_role or id=auth.uid());
revoke all on public.profiles from anon;
revoke insert, update, delete on public.profiles from authenticated;
-- No se habilita escritura directa de perfiles desde el cliente.
-- Los cambios sensibles se realizan mediante funciones SQL controladas.
drop policy if exists "rank thresholds readable" on public.soldier_rank_thresholds;
create policy "rank thresholds readable" on public.soldier_rank_thresholds for select to authenticated using(true);
drop policy if exists "officer thresholds direction only" on public.officer_rank_thresholds;
create policy "officer thresholds direction only" on public.officer_rank_thresholds for select to authenticated using(public.is_officer());
drop policy if exists "requests recruit or officers read" on public.training_requests;
create policy "requests recruit or officers read" on public.training_requests for select to authenticated using(recruit_id=auth.uid() or public.is_officer());
drop policy if exists "recruits create own request" on public.training_requests;
create policy "recruits create own request" on public.training_requests for insert to authenticated with check(recruit_id=auth.uid() and status='pending' and assigned_officer_id is null and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='ranker' and p.training_completed=false));
drop policy if exists "ledger self or officer" on public.point_ledger;
create policy "ledger self or officer" on public.point_ledger for select to authenticated using(member_id=auth.uid() or public.is_officer());
drop policy if exists "notes officers only" on public.officer_notes;
create policy "notes officers only" on public.officer_notes for select to authenticated using(public.is_officer());
drop policy if exists "messages participants" on public.private_messages;
create policy "messages participants" on public.private_messages for select to authenticated using(sender_id=auth.uid() or recipient_id=auth.uid());
drop policy if exists "send private messages to officers" on public.private_messages;
create policy "send private messages to officers" on public.private_messages for insert to authenticated with check(sender_id=auth.uid() and exists(select 1 from public.profiles p where p.id=recipient_id and p.role in ('officer','director','subdirector','unit_director')) and (public.is_officer() or exists(select 1 from public.profiles me where me.id=auth.uid() and me.training_completed=true)));
drop policy if exists "recipient marks message read" on public.private_messages;
create policy "recipient marks message read" on public.private_messages for update to authenticated using(recipient_id=auth.uid()) with check(recipient_id=auth.uid());
revoke update on public.private_messages from authenticated;
grant update(read_at) on public.private_messages to authenticated;

-- Añade training_requests a Realtime si la publicación estándar de Supabase existe.
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime')
     and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='training_requests') then
    alter publication supabase_realtime add table public.training_requests;
  end if;
end $$;
-- El sonido requiere que el oficial haya interactuado una vez con la página; limitación del navegador.

-- Los roles administrativos existentes se conservan; este SQL no promueve cuentas
-- automáticamente ni cambia roles de usuarios ya registrados.

-- ================================================================
-- 2. REGISTRO DE OFICIALES CON CÓDIGO COMPARTIDO Y LOGIN POR USUARIO
-- ================================================================
-- Portal Vanguardia: registro por código común y acceso por nombre de usuario.
-- Este bloque forma parte del SQL consolidado; no ejecutes migraciones antiguas por separado.
-- No modifica los roles de Director, Subdirector ni oficiales ya existentes.

create extension if not exists pgcrypto;

-- Almacena únicamente el hash del código común. La tabla no es accesible desde el cliente.
create table if not exists public.portal_private_settings (
  setting_key text primary key,
  setting_value text not null,
  updated_at timestamptz not null default now()
);
alter table public.portal_private_settings enable row level security;
revoke all on public.portal_private_settings from anon, authenticated;

-- Tokens de un solo uso, generados tras validar el código y consumidos por el trigger
-- al crear la cuenta Auth. Así no basta con falsificar metadata desde el navegador.
-- La tabla de tokens se define una sola vez en el apartado de registro.

-- El acceso del portal utiliza nombre de usuario y contraseña.
-- No se expone ninguna función pública que resuelva nombres de usuario a correos reales.
-- La función antigua se elimina al final del script, si existe.

-- Cuatro códigos compartidos iniciales. Solo se almacenan hashes bcrypt.
-- Este SQL consolida las migraciones antiguas y establece estos valores iniciales; después pueden cambiarse desde el panel administrativo.
create table if not exists public.portal_signup_codes (
 role_key text primary key check(role_key in ('officer','unit_director','subdirector','maintenance')),
 code_hash text not null, updated_at timestamptz not null default now()
);
alter table public.portal_signup_codes enable row level security;
revoke all on public.portal_signup_codes from public,anon,authenticated;

create table if not exists public.officer_signup_tokens (
 token_hash text primary key, expires_at timestamptz not null, consumed_at timestamptz,
 created_at timestamptz not null default now(), assigned_role public.portal_role
);
alter table public.officer_signup_tokens add column if not exists assigned_role public.portal_role;
alter table public.officer_signup_tokens enable row level security;
revoke all on public.officer_signup_tokens from public,anon,authenticated;

insert into public.portal_signup_codes(role_key,code_hash) values
 ('officer',crypt('42093026',gen_salt('bf',12))),
 ('unit_director',crypt('420930267',gen_salt('bf',12))),
 ('subdirector',crypt('42880281',gen_salt('bf',12))),
 ('maintenance',crypt('penefresa',gen_salt('bf',12)))
on conflict(role_key) do update set code_hash=excluded.code_hash,updated_at=now();

create or replace function public.set_signup_code(p_role text,p_new_code text)
returns void language plpgsql security definer set search_path=public,extensions
as $$ declare v_hash text; begin
 if not public.is_direction() then raise exception 'No tienes permisos para cambiar códigos'; end if;
 if p_role not in ('officer','unit_director','subdirector') then raise exception 'Tipo de código no válido'; end if;
 if p_new_code is null or length(p_new_code)<4 or length(p_new_code)>128 then raise exception 'El código debe tener entre 4 y 128 caracteres'; end if;
 v_hash:=crypt(p_new_code,gen_salt('bf',12));
 insert into public.portal_signup_codes(role_key,code_hash,updated_at) values(p_role,v_hash,now())
 on conflict(role_key) do update set code_hash=excluded.code_hash,updated_at=now();
 insert into public.admin_audit(actor_id,action,details) values(auth.uid(),'signup_code_changed',jsonb_build_object('role',p_role));
end $$;
revoke all on function public.set_signup_code(text,text) from public;
grant execute on function public.set_signup_code(text,text) to authenticated;

create or replace function public.create_signup_token(p_code text)
returns text language plpgsql security definer set search_path=public,extensions
as $$ declare v_role text; v_hash text; v_token text; begin
 if p_code is null or length(p_code)>128 then raise exception 'Código incorrecto'; end if;
 select role_key,code_hash into v_role,v_hash from public.portal_signup_codes c where crypt(p_code,c.code_hash)=c.code_hash limit 1;
 if v_role is null then raise exception 'Código incorrecto'; end if;
 v_token:=gen_random_uuid()::text||gen_random_uuid()::text;
 insert into public.officer_signup_tokens(token_hash,expires_at,assigned_role)
 values(encode(digest(v_token,'sha256'),'hex'),now()+interval '10 minutes',v_role::public.portal_role);
 return v_token;
end $$;
revoke all on function public.create_signup_token(text) from public;
grant execute on function public.create_signup_token(text) to anon,authenticated;

-- Limpia el estado antiguo de solicitudes pendientes: el nuevo sistema ya no usa aprobación manual.
-- No cambia el rol ni los permisos de cuentas que ya sean oficiales, Director o Subdirector.
update public.profiles set officer_request_status='none' where officer_request_status='pending';

-- Funciones antiguas de aprobación, si fueron creadas en una ejecución anterior, dejan de usarse.
drop function if exists public.approve_officer_account(uuid);
drop function if exists public.reject_officer_account(uuid);


-- ================================================================
-- 3. RANKINGS DE CONSULTA PÚBLICA (SIN INICIAR SESIÓN)
-- ================================================================
-- Portal Vanguardia: habilita la consulta pública y anónima de los rankings.
-- Incluido en el SQL consolidado.
-- Expone únicamente nombre visible, rango, puntos, rama y rol.
-- No concede acceso anónimo a la tabla profiles ni a sus columnas privadas.

create or replace view public.public_rankings
with (security_barrier = true)
as
select
  display_name,
  rank_name,
  coalesce(points, 0)::integer as points,
  branch,
  role::text as role
from public.profiles
where role in ('ranker','soldier','officer','director','subdirector','unit_director')
  and role <> 'maintenance'::public.portal_role;

revoke all on public.public_rankings from public;
grant select on public.public_rankings to anon, authenticated;

comment on view public.public_rankings is
  'Vista pública de solo lectura para mostrar las clasificaciones de Portal Vanguardia sin exponer perfiles completos.';


commit;

-- Deshabilita la antigua resolución pública de correos, si existía en versiones previas.
drop function if exists public.resolve_login_email(text);
notify pgrst, 'reload schema';



-- ===== AJUSTES FINALES PORTAL VANGUARDIA =====
-- Subinspector es un rango dentro de soldier_rank_thresholds, no un rol de cuenta.
-- Director, Subdirector, Director de unidad y Mantenimiento tienen permisos administrativos.

alter table public.profiles add column if not exists presence_heartbeat_at timestamptz;

create or replace function public.is_officer()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_role() in ('officer','director','subdirector','unit_director','maintenance'),false) $$;
create or replace function public.is_direction()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_role() in ('director','subdirector','unit_director','maintenance'),false) $$;

-- Mantenimiento nunca puede ver ni cambiar ningún código, tampoco su propio código.
create or replace function public.set_signup_code(p_role text,p_new_code text)
returns void language plpgsql security definer set search_path=public,extensions
as $$ declare v_hash text; begin
 if not public.is_direction() or public.current_role()='maintenance' then raise exception 'No autorizado'; end if;
 if p_role not in ('officer','unit_director','subdirector') then raise exception 'Código no modificable'; end if;
 if p_new_code is null or length(p_new_code)<4 or length(p_new_code)>128 then raise exception 'El código debe tener entre 4 y 128 caracteres'; end if;
 v_hash:=crypt(p_new_code,gen_salt('bf',12));
 insert into public.portal_signup_codes(role_key,code_hash,updated_at) values(p_role,v_hash,now())
 on conflict(role_key) do update set code_hash=excluded.code_hash,updated_at=now();
 insert into public.admin_audit(actor_id,action,details) values(auth.uid(),'signup_code_changed',jsonb_build_object('role',p_role));
end $$;
revoke all on function public.set_signup_code(text,text) from public,anon;
grant execute on function public.set_signup_code(text,text) to authenticated;

-- Reinicia presencia al activar y exige heartbeat cada 20 segundos.
create or replace function public.set_my_availability(p_available boolean)
returns void language plpgsql security definer set search_path=public
as $$ begin
 if not public.is_officer() then raise exception 'Solo oficiales pueden cambiar disponibilidad'; end if;
 update public.profiles set available=coalesce(p_available,false),presence_heartbeat_at=case when p_available then now() else null end,updated_at=now() where id=auth.uid();
end $$;
create or replace function public.heartbeat_presence()
returns void language plpgsql security definer set search_path=public
as $$ begin
 update public.profiles set presence_heartbeat_at=now(),available=true,updated_at=now()
 where id=auth.uid() and public.is_officer() and available=true;
end $$;
revoke all on function public.set_my_availability(boolean) from public,anon;
revoke all on function public.heartbeat_presence() from public,anon;
grant execute on function public.set_my_availability(boolean) to authenticated;
grant execute on function public.heartbeat_presence() to authenticated;

-- La vista aplica caducidad: incluso si el navegador se cierra sin evento pagehide,
-- deja de mostrar al oficial tras 65 segundos sin heartbeat.
drop view if exists public.available_officers;
create view public.available_officers with (security_barrier=true) as
select id,display_name from public.profiles
where role in ('officer','director','subdirector','unit_director')
  and available=true and presence_heartbeat_at > now()-interval '65 seconds';
revoke all on public.available_officers from public;
grant select on public.available_officers to authenticated;

-- Los administradores pueden fijar puntos de cualquier otro integrante, con auditoría.
create or replace function public.admin_set_member_points(p_member_id uuid,p_new_points integer,p_reason text)
returns void language plpgsql security definer set search_path=public
as $$ declare target public.profiles%rowtype; oldp integer; begin
 if not public.is_direction() then raise exception 'No autorizado'; end if;
 if p_member_id=auth.uid() then raise exception 'No puedes modificar tus propios puntos'; end if;
 if p_new_points is null or p_new_points<0 then raise exception 'Puntos no válidos'; end if;
 if p_reason is null or length(trim(p_reason))<3 then raise exception 'Debes indicar un motivo'; end if;
 select * into target from public.profiles where id=p_member_id and role<>'maintenance' for update;
 if not found then raise exception 'Integrante no encontrado'; end if;
 oldp:=target.points;
 update public.profiles set points=p_new_points where id=p_member_id;
 insert into public.point_ledger(member_id,changed_by,delta,old_balance,new_balance,reason)
 values(p_member_id,auth.uid(),p_new_points-oldp,oldp,p_new_points,p_reason);
 if target.role in ('ranker','soldier') then
   perform public.set_soldier_rank(p_member_id);
 elsif target.role in ('officer','director','subdirector','unit_director') then
   perform public.set_officer_rank(p_member_id);
 end if;
 insert into public.admin_audit(actor_id,target_id,action,details)
 values(auth.uid(),p_member_id,'admin_points_set',jsonb_build_object('old',oldp,'new',p_new_points,'reason',p_reason));
end $$;
revoke all on function public.admin_set_member_points(uuid,integer,text) from public,anon;
grant execute on function public.admin_set_member_points(uuid,integer,text) to authenticated;

-- Permite a Dirección cambiar el rango de cualquier otro integrante, con auditoría.
create or replace function public.admin_set_member_rank(p_member_id uuid,p_rank_name text)
returns void language plpgsql security definer set search_path=public
as $$ declare target public.profiles%rowtype; begin
 if not public.is_direction() then raise exception 'No autorizado'; end if;
 if p_member_id=auth.uid() then raise exception 'No puedes modificar tu propio rango'; end if;
 if p_rank_name is null or length(trim(p_rank_name))<2 or length(trim(p_rank_name))>80 then raise exception 'Rango no válido'; end if;
 select * into target from public.profiles where id=p_member_id and role<>'maintenance' for update;
 if not found then raise exception 'Integrante no encontrado'; end if;
 if target.role in ('officer','director','subdirector','unit_director') then
   raise exception 'El rango de oficiales se calcula por puntos; utiliza congelar/descongelar para excepciones autorizadas';
 else
   update public.profiles set rank_name=trim(p_rank_name),updated_at=now() where id=p_member_id;
 end if;
 insert into public.admin_audit(actor_id,target_id,action,details) values(auth.uid(),p_member_id,'admin_rank_set',jsonb_build_object('rank',trim(p_rank_name)));
end $$;
revoke all on function public.admin_set_member_rank(uuid,text) from public,anon;
grant execute on function public.admin_set_member_rank(uuid,text) to authenticated;

-- Concede los permisos SQL necesarios sin abrir RLS.
grant usage on schema public to anon,authenticated;
grant select on public.profiles to authenticated;
grant select,insert on public.training_requests to authenticated;
grant select on public.point_ledger,public.officer_notes,public.soldier_rank_thresholds,public.officer_rank_thresholds to authenticated;
grant select,insert on public.private_messages to authenticated;
grant update(read_at) on public.private_messages to authenticated;
grant select on public.public_rankings to anon,authenticated;

-- RLS sobre códigos: ningún cliente puede leer hashes, incluidos administradores.
revoke all on public.portal_signup_codes,public.officer_signup_tokens,public.portal_private_settings from public,anon,authenticated;

-- Publicación realtime para notificar solicitudes nuevas.
do $$ begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='training_requests') then
  alter publication supabase_realtime add table public.training_requests;
 end if;
end $$;
notify pgrst,'reload schema';

revoke all on function public.accept_training_request(uuid) from public,anon;
grant execute on function public.accept_training_request(uuid) to authenticated;
revoke all on function public.complete_training_request(uuid) from public,anon;
grant execute on function public.complete_training_request(uuid) to authenticated;
revoke all on function public.adjust_member_points(uuid,integer,text) from public,anon;
grant execute on function public.adjust_member_points(uuid,integer,text) to authenticated;
revoke all on function public.adjust_officer_points(uuid,integer,text,text) from public,anon;
grant execute on function public.adjust_officer_points(uuid,integer,text,text) to authenticated;
revoke all on function public.set_officer_rank_frozen(uuid,boolean) from public,anon;
grant execute on function public.set_officer_rank_frozen(uuid,boolean) to authenticated;


-- ================================================================
-- 4. AVATARES, DISPONIBILIDAD EFECTIVA Y NOTIFICACIONES SEGURAS
-- ================================================================
-- Migración idempotente. No modifica cuentas, puntos, rangos ni contraseñas.

alter table public.profiles
  add column if not exists photo_url text,
  add column if not exists presence_heartbeat_at timestamptz;

create or replace function public.set_my_photo_url(p_photo_url text)
returns void language plpgsql security definer set search_path=public
as $$
declare v_url text;
begin
  if auth.uid() is null then raise exception 'Debes iniciar sesión'; end if;
  v_url:=nullif(btrim(p_photo_url),'');
  if v_url is not null then
    if length(v_url)>2048 or v_url !~* '^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?([/?#][^[:space:]]*)?$' then
      raise exception 'La imagen debe utilizar una URL HTTPS válida y pública';
    end if;
  end if;
  update public.profiles set photo_url=v_url,updated_at=now() where id=auth.uid();
  if not found then raise exception 'No se encontró tu perfil'; end if;
end $$;
revoke all on function public.set_my_photo_url(text) from public,anon;
grant execute on function public.set_my_photo_url(text) to authenticated;

create or replace function public.my_availability_effective()
returns boolean language sql stable security definer set search_path=public
as $$
  select exists(
    select 1 from public.profiles p
    where p.id=auth.uid()
      and p.role in ('officer','director','subdirector','unit_director')
      and p.available=true
      and p.presence_heartbeat_at>now()-interval '65 seconds'
  )
$$;
revoke all on function public.my_availability_effective() from public,anon;
grant execute on function public.my_availability_effective() to authenticated;

create or replace function public.set_my_availability(p_available boolean)
returns void language plpgsql security definer set search_path=public
as $$
begin
  if not exists(select 1 from public.profiles where id=auth.uid()
    and role in ('officer','director','subdirector','unit_director')) then
    raise exception 'Solo los oficiales pueden cambiar disponibilidad';
  end if;
  update public.profiles
    set available=coalesce(p_available,false),
        presence_heartbeat_at=case when coalesce(p_available,false) then now() else null end,
        updated_at=now()
    where id=auth.uid();
end $$;
revoke all on function public.set_my_availability(boolean) from public,anon;
grant execute on function public.set_my_availability(boolean) to authenticated;

create or replace function public.heartbeat_presence()
returns void language plpgsql security definer set search_path=public
as $$
begin
  update public.profiles set presence_heartbeat_at=now(),updated_at=now()
  where id=auth.uid()
    and role in ('officer','director','subdirector','unit_director')
    and available=true;
end $$;
revoke all on function public.heartbeat_presence() from public,anon;
grant execute on function public.heartbeat_presence() to authenticated;

drop view if exists public.available_officers;
create view public.available_officers with (security_barrier=true) as
select p.display_name,p.photo_url
from public.profiles p
where p.role in ('officer','director','subdirector','unit_director')
  and p.available=true
  and p.presence_heartbeat_at>now()-interval '65 seconds'
order by lower(p.display_name);
revoke all on public.available_officers from public,anon;
grant select on public.available_officers to authenticated;

create or replace function public.accept_training_request(p_request_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
begin
  if not exists(select 1 from public.profiles where id=auth.uid()
    and role in ('officer','director','subdirector','unit_director')
    and available=true and presence_heartbeat_at>now()-interval '65 seconds') then
    raise exception 'Debes ser un oficial conectado y disponible para aceptar solicitudes';
  end if;
  update public.training_requests
    set status='accepted',assigned_officer_id=auth.uid(),accepted_at=now()
    where id=p_request_id and status='pending';
  if not found then raise exception 'La solicitud ya fue aceptada o no está disponible'; end if;
end $$;
revoke all on function public.accept_training_request(uuid) from public,anon;
grant execute on function public.accept_training_request(uuid) to authenticated;


-- Refuerza la privacidad de profiles: los miembros normales solo leen su propio
-- perfil; el personal autorizado conserva la consulta administrativa necesaria.
alter table public.profiles enable row level security;
grant select on public.profiles to authenticated;
do $$ declare pol record; begin
  for pol in select policyname from pg_policies
    where schemaname='public' and tablename='profiles'
  loop
    execute format('drop policy if exists %I on public.profiles',pol.policyname);
  end loop;
end $$;

create policy "profiles self or staff"
on public.profiles for select to authenticated
using (
  id=auth.uid()
  or (public.is_officer() and role<>'maintenance'::public.portal_role)
);

-- Directorio mínimo para el selector de destinatarios de reportes privados.
-- No incluye Mantenimiento ni columnas privadas de profiles.
drop view if exists public.staff_directory;
create view public.staff_directory with (security_barrier=true) as
select p.id,p.display_name
from public.profiles p
where p.role in ('officer','director','subdirector','unit_director');
revoke all on public.staff_directory from public,anon;
grant select on public.staff_directory to authenticated;

-- El selector de destinatarios usa el directorio mínimo, no la tabla de perfiles.
drop policy if exists "send private messages to officers" on public.private_messages;
create policy "send private messages to officers"
on public.private_messages for insert to authenticated
with check (
  sender_id=auth.uid()
  and exists(select 1 from public.staff_directory s where s.id=recipient_id)
  and (
    public.is_officer()
    or exists(select 1 from public.profiles me where me.id=auth.uid() and me.training_completed=true)
  )
);


-- Asegura que las nuevas solicitudes se publiquen en Realtime.
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime')
     and not exists(select 1 from pg_publication_tables
       where pubname='supabase_realtime' and schemaname='public' and tablename='training_requests') then
    alter publication supabase_realtime add table public.training_requests;
  end if;
end $$;

notify pgrst,'reload schema';
-- PORTAL VANGUARDIA — AVATARES MEDIANTE SUPABASE STORAGE
-- Ejecutar UNA SOLA VEZ en el SQL Editor del proyecto ya existente.
-- No borra usuarios, perfiles, puntos, rangos ni solicitudes.

begin;

-- Bucket público de lectura: las imágenes de representación se muestran en
-- las tarjetas públicas de oficiales disponibles. La escritura queda limitada
-- a la carpeta cuyo nombre coincide con el UUID del usuario autenticado.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'officer-avatars',
  'officer-avatars',
  true,
  5242880,
  array['image/png','image/jpeg','image/webp','image/gif']
)
on conflict (id) do update set
  public = true,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/png','image/jpeg','image/webp','image/gif'];

-- Lectura autenticada de los propios objetos (necesaria para operaciones
-- Storage como upsert). La lectura pública de imágenes la resuelve el bucket.
drop policy if exists "Officer avatars read own folder" on storage.objects;
create policy "Officer avatars read own folder"
on storage.objects for select to authenticated
using (
  bucket_id = 'officer-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "Officer avatars upload own folder" on storage.objects;
create policy "Officer avatars upload own folder"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'officer-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "Officer avatars update own folder" on storage.objects;
create policy "Officer avatars update own folder"
on storage.objects for update to authenticated
using (
  bucket_id = 'officer-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
)
with check (
  bucket_id = 'officer-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "Officer avatars delete own folder" on storage.objects;
create policy "Officer avatars delete own folder"
on storage.objects for delete to authenticated
using (
  bucket_id = 'officer-avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- En profiles.photo_url se guarda ahora una RUTA del Storage, no una URL.
-- Cada miembro solo puede guardar una ruta dentro de su propia carpeta.
create or replace function public.set_my_photo_path(p_photo_path text)
returns void language plpgsql security definer set search_path=public
as $$
declare v_path text;
begin
  if auth.uid() is null then raise exception 'Debes iniciar sesión'; end if;
  v_path := nullif(btrim(p_photo_path), '');
  if v_path is not null then
    if length(v_path) > 512
       or v_path !~ '^[0-9a-fA-F-]{36}/avatar\.(png|jpg|webp|gif)$'
       or split_part(v_path, '/', 1) <> auth.uid()::text then
      raise exception 'La ruta de imagen no es válida para tu cuenta';
    end if;
  end if;
  update public.profiles
    set photo_url = v_path, updated_at = now()
    where id = auth.uid();
  if not found then raise exception 'No se encontró tu perfil'; end if;
end;
$$;
revoke all on function public.set_my_photo_path(text) from public, anon;
grant execute on function public.set_my_photo_path(text) to authenticated;

commit;

notify pgrst, 'reload schema';
