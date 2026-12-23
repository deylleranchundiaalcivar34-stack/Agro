begin;
set local lock_timeout = '5s';
create or replace function private.rec06_esta_incorporada(p_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null
    and exists (
      select 1 from public.solicitudes_visita s
      where s.id_solicitud = p_id
        and auth.uid() in (s.id_comprador, s.id_productor)
    )
    and exists (
      select 1 from public.recorrido_paradas p
      where p.id_solicitud_visita = p_id
    )
$$;
revoke all on function private.rec06_esta_incorporada(uuid) from public, anon, authenticated;
grant execute on function private.rec06_esta_incorporada(uuid) to authenticated;
create or replace function public.rec06_listar(p_id uuid default null)
returns jsonb language sql security invoker set search_path = '' as $$
  select coalesce(jsonb_agg(
    to_jsonb(s) || jsonb_build_object(
      'incorporada', private.rec06_esta_incorporada(s.id_solicitud)
    ) order by s.actualizado_at desc
  ), '[]'::jsonb)
  from public.solicitudes_visita s
  where p_id is null or s.id_solicitud = p_id
$$;
commit;
