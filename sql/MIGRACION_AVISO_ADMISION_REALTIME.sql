-- Portal Vanguardia: datos privados del oficial que admitió al recluta.
-- La función sólo devuelve información si el usuario autenticado es el recluta
-- propietario de una solicitud que ya fue aceptada (o completada).

create or replace function public.get_my_training_acceptance(p_request_id uuid)
returns table(officer_name text, officer_photo_url text)
language sql
security definer
set search_path = public
as $$
  select p.display_name, p.photo_url
  from public.training_requests r
  join public.profiles p on p.id = r.assigned_officer_id
  where r.id = p_request_id
    and r.recruit_id = auth.uid()
    and r.accepted_at is not null
    and r.assigned_officer_id is not null
  limit 1;
$$;

revoke all on function public.get_my_training_acceptance(uuid) from public, anon;
grant execute on function public.get_my_training_acceptance(uuid) to authenticated;

-- El portal utiliza getPublicUrl() para mostrar los avatares a otros miembros.
-- Este bucket contiene únicamente imágenes de representación del personal.
insert into storage.buckets (id, name, public)
values ('officer-avatars', 'officer-avatars', true)
on conflict (id) do update set public = true;

notify pgrst, 'reload schema';
