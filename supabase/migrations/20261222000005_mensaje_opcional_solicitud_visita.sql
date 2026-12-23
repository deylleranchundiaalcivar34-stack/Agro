-- SOLO LOCAL. Requiere despliegue autorizado; el cliente detecta soporte antes de adjuntar.
begin;
set local lock_timeout = '5s';

alter table public.solicitudes_visita add column if not exists mensaje text
  check (mensaje is null or char_length(btrim(mensaje)) between 1 and 1000);

create or replace function public.rec06_capacidades() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object('mensaje', auth.uid() is not null and coalesce(private.has_role('buyer'), false)
    and has_function_privilege('authenticated', 'public.rec06_crear(uuid,uuid,text,double precision,double precision,timestamptz,integer)', 'EXECUTE'))
$$;

-- El mensaje se adjunta en la misma transacción; no es otra transición comercial.
create or replace function private.rec06_aviso() returns trigger
language plpgsql security definer set search_path = '' as $$
declare receptor uuid; actor uuid := auth.uid();
begin
  if tg_op = 'UPDATE' then
    if new.mensaje is distinct from old.mensaje and
       (to_jsonb(new) - 'mensaje') = (to_jsonb(old) - 'mensaje') then return new; end if;
  end if;
  receptor := case when actor = new.id_comprador then new.id_productor else new.id_comprador end;
  insert into private.rec06_eventos(id_solicitud,version,actor,receptor)
    values(new.id_solicitud,new.version,actor,receptor);
  insert into public.alertas_notificaciones(id_usuario_receptor,titulo,mensaje_cuerpo,referencia_tipo,referencia_id)
    values(receptor,'Solicitud de visita comercial','Hay una novedad en tu solicitud de visita.','visita_comercial',new.id_solicitud);
  begin
    perform realtime.send(jsonb_build_object('id',new.id_solicitud),'cambio','agro-visitas:'||new.id_comprador::text,true);
    perform realtime.send(jsonb_build_object('id',new.id_solicitud),'cambio','agro-visitas:'||new.id_productor::text,true);
  exception when others then raise warning 'Invalidación de visitas no disponible (%).',sqlstate;
  end;
  return new;
end $$;

create or replace function public.rec06_crear_con_mensaje(
  p_id uuid, p_compartido uuid, p_nombre text, p_lat double precision,
  p_lon double precision, p_horario timestamptz, p_minutos integer, p_mensaje text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.solicitudes_visita; result jsonb; existed boolean;
begin
  if auth.uid() is null or not coalesce(private.has_role('buyer'), false) or
     not has_function_privilege('authenticated', 'public.rec06_crear(uuid,uuid,text,double precision,double precision,timestamptz,integer)', 'EXECUTE') then
    raise exception 'Solo compradores.' using errcode = '42501';
  end if;
  if p_mensaje is null or char_length(btrim(p_mensaje)) not between 1 and 1000 then
    raise exception 'Revisa el mensaje: entre 1 y 1000 caracteres.' using errcode = '23514';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_id::text,306));
  select * into s from public.solicitudes_visita where id_solicitud = p_id;
  existed := found;
  if existed then
    if s.id_comprador <> auth.uid() then
      raise exception 'Solicitud no disponible.' using errcode = '42501';
    end if;
    if s.mensaje is distinct from btrim(p_mensaje) then
      raise exception 'La solicitud ya se guardó con otro mensaje. Consulta su estado.' using errcode = '23514';
    end if;
  end if;
  -- Mantiene disponibilidad, permisos, idempotencia y validación de la solicitud original.
  result := public.rec06_crear(p_id,p_compartido,p_nombre,p_lat,p_lon,p_horario,p_minutos);
  if not existed then
    update public.solicitudes_visita set mensaje = btrim(p_mensaje)
      where id_solicitud = p_id returning * into s;
    result := jsonb_set(result, '{solicitud}', to_jsonb(s));
  end if;
  return result;
end $$;

revoke all on function public.rec06_capacidades(),
  public.rec06_crear_con_mensaje(uuid,uuid,text,double precision,double precision,timestamptz,integer,text)
  from public,anon,authenticated;
grant execute on function public.rec06_capacidades(),
  public.rec06_crear_con_mensaje(uuid,uuid,text,double precision,double precision,timestamptz,integer,text)
  to authenticated;
commit;
