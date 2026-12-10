-- Portal Vanguardia: eliminación de perfiles autorizada y con archivo histórico.
-- Ejecutar una sola vez en Supabase SQL Editor.
-- No elimina historiales: los copia a profile_deletion_archive antes de borrar la cuenta.

create table if not exists public.profile_deletion_archive (
  id uuid primary key default gen_random_uuid(),
  target_user_id uuid not null,
  target_username text not null,
  target_display_name text not null,
  deleted_by_user_id uuid not null,
  deleted_by_username text not null,
  deleted_at timestamptz not null default now(),
  snapshot jsonb not null
);

alter table public.profile_deletion_archive enable row level security;
revoke all on public.profile_deletion_archive from anon, authenticated;
grant all on public.profile_deletion_archive to service_role;

-- Las referencias históricas que antes bloqueaban el borrado pasan a ser anulables.
-- El registro original queda preservado íntegramente en profile_deletion_archive.snapshot.
alter table public.point_ledger alter column changed_by drop not null;
alter table public.officer_notes alter column author_id drop not null;
alter table public.admin_audit alter column actor_id drop not null;

create or replace function public.delete_profile_with_archive(
  p_actor_id uuid,
  p_target_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_actor public.profiles%rowtype;
  v_target public.profiles%rowtype;
  v_snapshot jsonb;
begin
  if p_actor_id is null or p_target_id is null then
    raise exception 'Faltan los identificadores de usuario.';
  end if;
  if p_actor_id = p_target_id then
    raise exception 'No puedes eliminar tu propia cuenta.';
  end if;

  select * into v_actor from public.profiles where id = p_actor_id;
  if not found or v_actor.role::text not in ('unit_director','director','subdirector','maintenance') then
    raise exception 'No tienes permisos para eliminar perfiles.';
  end if;

  select * into v_target from public.profiles where id = p_target_id for update;
  if not found then
    raise exception 'El perfil seleccionado ya no existe.';
  end if;

  -- Cuenta protegida por instrucción expresa del propietario del portal.
  if lower(v_target.username) = 'elpana46_t' then
    raise exception 'Esta cuenta está protegida y no puede eliminarse desde el portal.';
  end if;

  select jsonb_build_object(
    'profile', to_jsonb(v_target),
    'training_requests', coalesce((
      select jsonb_agg(to_jsonb(t)) from public.training_requests t
      where t.recruit_id = p_target_id or t.assigned_officer_id = p_target_id
    ), '[]'::jsonb),
    'point_ledger', coalesce((
      select jsonb_agg(to_jsonb(l)) from public.point_ledger l
      where l.member_id = p_target_id or l.changed_by = p_target_id
    ), '[]'::jsonb),
    'officer_notes', coalesce((
      select jsonb_agg(to_jsonb(n)) from public.officer_notes n
      where n.officer_id = p_target_id or n.author_id = p_target_id
    ), '[]'::jsonb),
    'private_messages', coalesce((
      select jsonb_agg(to_jsonb(m)) from public.private_messages m
      where m.sender_id = p_target_id or m.recipient_id = p_target_id
    ), '[]'::jsonb),
    'admin_audit', coalesce((
      select jsonb_agg(to_jsonb(a)) from public.admin_audit a
      where a.actor_id = p_target_id or a.target_id = p_target_id
    ), '[]'::jsonb)
  ) into v_snapshot;

  insert into public.profile_deletion_archive(
    target_user_id, target_username, target_display_name,
    deleted_by_user_id, deleted_by_username, snapshot
  ) values (
    v_target.id, v_target.username, v_target.display_name,
    v_actor.id, v_actor.username, v_snapshot
  );

  -- Desvincula referencias que no tienen ON DELETE CASCADE.
  update public.training_requests set assigned_officer_id = null where assigned_officer_id = p_target_id;
  update public.point_ledger set changed_by = null where changed_by = p_target_id;
  update public.officer_notes set author_id = null where author_id = p_target_id;
  update public.admin_audit set actor_id = null where actor_id = p_target_id;
  update public.admin_audit set target_id = null where target_id = p_target_id;

  -- El borrado de Auth elimina el perfil por su FK ON DELETE CASCADE.
  delete from auth.users where id = p_target_id;
  if not found then
    raise exception 'No se encontró la cuenta de acceso asociada al perfil.';
  end if;

  return jsonb_build_object(
    'success', true,
    'username', v_target.username,
    'display_name', v_target.display_name,
    'archive_saved', true
  );
end;
$$;

revoke all on function public.delete_profile_with_archive(uuid, uuid) from public, anon, authenticated;
grant execute on function public.delete_profile_with_archive(uuid, uuid) to service_role;
