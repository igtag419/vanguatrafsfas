-- PORTAL VANGUARDIA — MIGRACIÓN SEGURA DE RANGOS INDEPENDIENTES
-- Ejecutar UNA SOLA VEZ en Supabase > SQL Editor, sobre la base de datos actual.
-- NO elimina cuentas, perfiles, puntos, rangos de soldados, solicitudes ni mensajes.
-- Los soldados (ranker/soldier) conservan soldier_rank_thresholds sin cambios.
-- Solo se reemplazan los umbrales y funciones del escalafón de oficiales.

begin;

-- 1) Asegurar el campo persistente de congelación sin tocar los perfiles existentes.
alter table public.profiles
  add column if not exists rank_frozen boolean not null default false;

-- 2) Tabla exclusiva de oficiales. No se modifica soldier_rank_thresholds.
create table if not exists public.officer_rank_thresholds (
  rank_order integer primary key,
  rank_name text unique not null,
  min_points integer not null unique check (min_points >= 0)
);

-- Esta tabla pertenece únicamente a oficiales; se reemplazan sus filas antiguas.
delete from public.officer_rank_thresholds;
insert into public.officer_rank_thresholds(rank_order, rank_name, min_points) values
  (1, 'Subcomisario', 0),
  (2, 'Comisario adjunto', 10),
  (3, 'Comisario', 35),
  (4, 'Comisario en jefe', 70);

-- 3) Seguridad de lectura de la tabla de umbrales.
alter table public.officer_rank_thresholds enable row level security;
drop policy if exists "officer thresholds direction only" on public.officer_rank_thresholds;
create policy "officer thresholds direction only"
  on public.officer_rank_thresholds for select to authenticated
  using (public.is_officer());
revoke all on public.officer_rank_thresholds from anon;
grant select on public.officer_rank_thresholds to authenticated;

-- 4) Función de soldados: conserva exactamente su tabla y sus umbrales actuales.
create or replace function public.set_soldier_rank(p_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare p public.profiles%rowtype; r text;
begin
  select * into p from public.profiles where id=p_id for update;
  if not found or p.role not in ('ranker','soldier') then return; end if;
  select rank_name into r
    from public.soldier_rank_thresholds
   where branch=p.branch and min_points<=p.points
   order by min_points desc limit 1;
  if r is not null then
    update public.profiles set rank_name=r, updated_at=now() where id=p_id;
  end if;
end;
$$;

-- 5) Función exclusiva de oficiales. Un rango congelado nunca se recalcula.
create or replace function public.set_officer_rank(p_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare p public.profiles%rowtype; r text;
begin
  select * into p from public.profiles where id=p_id for update;
  if not found or p.role not in ('officer','director','subdirector','unit_director') then return; end if;
  if p.rank_frozen then return; end if;
  select rank_name into r
    from public.officer_rank_thresholds
   where min_points<=p.points
   order by min_points desc limit 1;
  if r is not null then
    update public.profiles set rank_name=r, updated_at=now() where id=p_id;
  end if;
end;
$$;

-- 6) En cada alta/cambio de puntos/rol/rama/congelación, elegir sistema por rol.
create or replace function public.recalculate_profile_rank()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.role in ('ranker','soldier') then
    perform public.set_soldier_rank(new.id);
  elsif new.role in ('officer','director','subdirector','unit_director') then
    if not new.rank_frozen then
      perform public.set_officer_rank(new.id);
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists profile_rank_init on public.profiles;
create trigger profile_rank_init
after insert on public.profiles
for each row execute function public.recalculate_profile_rank();

drop trigger if exists profile_rank_auto_update on public.profiles;
create trigger profile_rank_auto_update
after update of points, role, branch, rank_frozen on public.profiles
for each row
when (
  old.points is distinct from new.points
  or old.role is distinct from new.role
  or old.branch is distinct from new.branch
  or old.rank_frozen is distinct from new.rank_frozen
)
execute function public.recalculate_profile_rank();

-- 7) Congelar/descongelar solo oficiales y por personal de Dirección.
-- Al descongelar, el trigger anterior recalcula inmediatamente según puntos actuales.
create or replace function public.set_officer_rank_frozen(p_member_id uuid, p_frozen boolean)
returns void language plpgsql security definer set search_path=public
as $$
declare target public.profiles%rowtype;
begin
  if not public.is_direction() then
    raise exception 'Solo Dirección puede congelar rangos';
  end if;
  select * into target from public.profiles where id=p_member_id for update;
  if not found or target.role not in ('officer','director','subdirector','unit_director') then
    raise exception 'El objetivo no es un oficial';
  end if;
  update public.profiles
     set rank_frozen=coalesce(p_frozen,false), updated_at=now()
   where id=p_member_id;
  insert into public.admin_audit(actor_id,target_id,action,details)
  values(auth.uid(),p_member_id,'officer_rank_freeze',
         jsonb_build_object('frozen',coalesce(p_frozen,false)));
end;
$$;
revoke all on function public.set_officer_rank_frozen(uuid,boolean) from public, anon;
grant execute on function public.set_officer_rank_frozen(uuid,boolean) to authenticated;

-- 8) Recalcular SOLO perfiles oficiales no congelados. No se actualiza ningún soldado.
do $$
declare rec record;
begin
  for rec in
    select id from public.profiles
     where role in ('officer','director','subdirector','unit_director')
       and coalesce(rank_frozen,false)=false
  loop
    perform public.set_officer_rank(rec.id);
  end loop;
end;
$$;

-- 9) Activar Realtime para que cada miembro vea su propio rango al instante.
-- El cliente se suscribe a profiles; las políticas RLS limitan lo que puede leer.
do $$
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime')
     and not exists(
       select 1 from pg_publication_tables
        where pubname='supabase_realtime'
          and schemaname='public' and tablename='profiles'
     ) then
    alter publication supabase_realtime add table public.profiles;
  end if;
end;
$$;

notify pgrst, 'reload schema';
commit;
