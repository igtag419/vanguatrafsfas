-- PORTAL VANGUARDIA
-- Ejecutar en el SQL Editor de un proyecto Supabase NUEVO o revisado.
-- No contiene contraseñas ni claves privadas.
create extension if not exists pgcrypto;

do $$ begin
  create type public.portal_role as enum ('ranker','soldier','officer','director','subdirector');
exception when duplicate_object then null; end $$;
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

alter table public.profiles add column if not exists officer_request_status text not null default 'none';
do $$ begin
  alter table public.profiles add constraint profiles_officer_request_status_check
  check (officer_request_status in ('none','pending','approved','rejected'));
exception when duplicate_object then null; end $$;

-- Los umbrales de oficiales no se han definido todavía. Se deja una tabla preparada,
-- sin inventar rangos ni puntos.
create table if not exists public.officer_rank_thresholds (
  rank_order integer primary key,
  rank_name text unique not null,
  min_points integer not null unique
);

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
as $$ select coalesce(public.current_role() in ('officer','director','subdirector'),false) $$;

create or replace function public.is_direction()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_role() in ('director','subdirector'),false) $$;

create or replace function public.set_soldier_rank(p_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare p public.profiles%rowtype; r text;
begin
 select * into p from public.profiles where id=p_id for update;
 if not found or p.role not in ('ranker','soldier') then return; end if;
 select rank_name into r from public.soldier_rank_thresholds
 where branch=p.branch and min_points<=p.points order by min_points desc limit 1;
 update public.profiles set rank_name=r,updated_at=now() where id=p_id;
end $$;

create or replace function public.profile_after_insert()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
 perform public.set_soldier_rank(new.id);
 return new;
end $$;
drop trigger if exists profile_rank_init on public.profiles;
create trigger profile_rank_init after insert on public.profiles
for each row execute function public.profile_after_insert();

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public
as $$
declare requested text;
begin
 requested := coalesce(new.raw_user_meta_data->>'requested_role','ranker');
 insert into public.profiles(id,username,display_name,branch,role,training_completed,officer_request_status)
 values(new.id,
   coalesce(nullif(trim(new.raw_user_meta_data->>'username'),''),'miembro_'||substr(new.id::text,1,8)),
   coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''),'Nuevo miembro'),
   'seguridad','ranker',false,
   case when requested='officer' then 'pending' else 'none' end)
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
 if not found or target.role not in ('officer','director','subdirector') then raise exception 'El objetivo no es un oficial'; end if;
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
 if not found or target.role not in ('officer','director','subdirector') then raise exception 'El objetivo no es un oficial'; end if;
 update public.profiles set rank_frozen=p_frozen where id=p_member_id;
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

drop policy if exists "profiles visible to authenticated" on public.profiles;
create policy "profiles visible to authenticated" on public.profiles for select to authenticated using (true);
-- No se habilita UPDATE directo de perfiles desde el cliente.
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
create policy "send private messages to officers" on public.private_messages for insert to authenticated with check(sender_id=auth.uid() and exists(select 1 from public.profiles p where p.id=recipient_id and p.role in ('officer','director','subdirector')) and (public.is_officer() or exists(select 1 from public.profiles me where me.id=auth.uid() and me.training_completed=true)));
drop policy if exists "recipient marks message read" on public.private_messages;
create policy "recipient marks message read" on public.private_messages for update to authenticated using(recipient_id=auth.uid()) with check(recipient_id=auth.uid());

-- Realtime: activar INSERT de training_requests desde Dashboard > Database > Publications.
-- El sonido requiere que el oficial haya interactuado una vez con la página; limitación del navegador.

-- IMPORTANTE: después de crear la primera cuenta, promoverla manualmente a director desde SQL Editor.
-- Sustituye el correo por el correo real de la cuenta:
-- update public.profiles set role='director' where id=(select id from auth.users where email='correo-director@ejemplo.com');
