-- PROPUESTA LOCAL: no aplicar sin aprobación. No cambia ejecuciones ni stock.
begin;
set local lock_timeout='5s';
create table public.solicitudes_visita (
 id_solicitud uuid primary key,
 id_comprador uuid not null references public.usuarios(id_usuario),
 id_productor uuid not null references public.usuarios(id_usuario),
 id_proponente uuid not null references public.usuarios(id_usuario),
 nombre_lugar text not null check(char_length(btrim(nombre_lugar)) between 1 and 80),
 latitud double precision not null check(latitud between -90 and 90),
 longitud double precision not null check(longitud between -180 and 180),
 horario_at timestamptz not null check(isfinite(horario_at)),
 duracion_minutos integer not null check(duracion_minutos between 0 and 1440),
 estado text not null default 'pendiente' check(estado in ('pendiente','alternativa','aceptada','rechazada','cancelada')),
 version integer not null default 1 check(version>0),
 creado_at timestamptz not null default now(),
 actualizado_at timestamptz not null default now(),
 check(id_comprador<>id_productor and id_proponente in (id_comprador,id_productor))
);
create index solicitudes_visita_productor on public.solicitudes_visita(id_productor,actualizado_at desc);
create index solicitudes_visita_comprador on public.solicitudes_visita(id_comprador,actualizado_at desc);
create unique index solicitudes_visita_sin_duplicados on public.solicitudes_visita
 (id_comprador,id_productor,horario_at,latitud,longitud) where estado in ('pendiente','alternativa','aceptada');
alter table public.solicitudes_visita enable row level security;
revoke all on public.solicitudes_visita from public,anon,authenticated;
grant select on public.solicitudes_visita to authenticated;
create policy rec06_participantes on public.solicitudes_visita for select to authenticated using (
 (id_comprador=(select auth.uid()) and (select private.has_role('buyer'))) or
 (id_productor=(select auth.uid()) and (select private.has_role('producer'))));

alter table public.recorrido_paradas add column id_solicitud_visita uuid references public.solicitudes_visita(id_solicitud);
-- El mismo pedido no puede estar en dos plantillas simultáneamente.
alter table public.recorrido_paradas add constraint recorrido_paradas_visita unique(id_solicitud_visita) deferrable initially deferred;

create table private.rec06_eventos (
 id_evento uuid primary key default gen_random_uuid(),
 id_solicitud uuid not null references public.solicitudes_visita(id_solicitud),
 version integer not null,
 actor uuid not null,
 receptor uuid not null,
 unique(id_solicitud,version)
);
alter table private.rec06_eventos enable row level security;
revoke all on private.rec06_eventos from public,anon,authenticated,service_role;

create function private.rec06_aviso() returns trigger language plpgsql security definer set search_path='' as $$
declare receptor uuid; actor uuid:=auth.uid();
begin
 receptor:=case when actor=new.id_comprador then new.id_productor else new.id_comprador end;
 insert into private.rec06_eventos(id_solicitud,version,actor,receptor) values(new.id_solicitud,new.version,actor,receptor);
 insert into public.alertas_notificaciones(id_usuario_receptor,titulo,mensaje_cuerpo,referencia_tipo,referencia_id)
 values(receptor,'Solicitud de visita comercial','Hay una novedad en tu solicitud de visita.','visita_comercial',new.id_solicitud);
 -- Solo invalidación en canales individuales; ni coordenadas ni nombres en Broadcast.
 begin
  perform realtime.send(jsonb_build_object('id',new.id_solicitud),'cambio','agro-visitas:'||new.id_comprador::text,true);
  perform realtime.send(jsonb_build_object('id',new.id_solicitud),'cambio','agro-visitas:'||new.id_productor::text,true);
 exception when others then raise warning 'Invalidación de visitas no disponible (%).',sqlstate;
 end;
 return new;
end $$;
create trigger rec06_aviso after insert or update on public.solicitudes_visita for each row execute function private.rec06_aviso();
revoke all on function private.rec06_aviso() from public,anon,authenticated;
create policy rec06_realtime on realtime.messages for select to authenticated
 using(topic='agro-visitas:'||(select auth.uid())::text and extension='broadcast');

create function private.rec06_validar_parada() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.id_solicitud_visita is not null and (tg_op='INSERT'
  or new.id_solicitud_visita is distinct from old.id_solicitud_visita
  or new.id_productor is distinct from old.id_productor
  or new.latitud is distinct from old.latitud or new.longitud is distinct from old.longitud) then
  perform 1 from public.solicitudes_visita where id_solicitud=new.id_solicitud_visita
   and id_productor=new.id_productor and id_productor=auth.uid() and estado='aceptada'
   and latitud=new.latitud and longitud=new.longitud for update;
  if not found then raise exception 'La visita debe estar aceptada y conservar su ubicación.' using errcode='23514'; end if;
 end if;
 return new;
end $$;
create trigger rec06_validar_parada before insert or update on public.recorrido_paradas for each row execute function private.rec06_validar_parada();
revoke all on function private.rec06_validar_parada() from public,anon,authenticated;

create function public.rec06_listar(p_id uuid default null) returns jsonb language sql security invoker set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(s)||jsonb_build_object('incorporada',exists(
  select 1 from public.recorrido_paradas p where p.id_solicitud_visita=s.id_solicitud)) order by s.actualizado_at desc),'[]'::jsonb)
 from public.solicitudes_visita s where p_id is null or s.id_solicitud=p_id
$$;

create function public.rec06_crear(p_id uuid,p_compartido uuid,p_nombre text,p_lat double precision,p_lon double precision,p_horario timestamptz,p_minutos integer)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare productor uuid; s public.solicitudes_visita; evento uuid;
begin
 if auth.uid() is null or not coalesce(private.has_role('buyer'),false) then raise exception 'Solo compradores.' using errcode='42501'; end if;
 -- Reintentos usan el mismo UUID; un UUID ajeno nunca puede revelar información.
 perform pg_advisory_xact_lock(hashtextextended(p_id::text,306));
 select * into s from public.solicitudes_visita where id_solicitud=p_id;
 if found then
  if s.id_comprador<>auth.uid() then raise exception 'Solicitud no disponible.' using errcode='42501'; end if;
  if s.nombre_lugar is distinct from btrim(p_nombre) or s.latitud is distinct from p_lat
   or s.longitud is distinct from p_lon or s.duracion_minutos is distinct from p_minutos
   or (s.version=1 and s.horario_at is distinct from p_horario) then
   raise exception 'La solicitud ya se guardó con otros datos. Consulta su estado antes de enviar otra.' using errcode='23514';
  end if;
 else
  select c.id_productor into productor from private.recorridos_compartidos c join public.recorrido_ejecuciones e using(id_ejecucion)
   where c.id_publico=p_compartido and c.activo and e.estado in ('programada','en_curso');
  if productor is null or productor=auth.uid() then raise exception 'El productor ya no comparte esta salida.' using errcode='23514'; end if;
  if p_horario is null or not isfinite(p_horario) or p_horario<=now() then raise exception 'Selecciona un horario futuro.' using errcode='23514'; end if;
  insert into public.solicitudes_visita(id_solicitud,id_comprador,id_productor,id_proponente,nombre_lugar,latitud,longitud,horario_at,duracion_minutos)
   values(p_id,auth.uid(),productor,auth.uid(),btrim(p_nombre),p_lat,p_lon,p_horario,p_minutos) returning * into s;
 end if;
 select id_evento into evento from private.rec06_eventos where id_solicitud=s.id_solicitud and version=s.version and actor=auth.uid();
 return jsonb_build_object('solicitud',to_jsonb(s),'evento_id',evento);
end $$;

create function public.rec06_responder(p_id uuid,p_version integer,p_accion text,p_horario timestamptz default null)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.solicitudes_visita; nuevo text; evento uuid; recorrido uuid;
begin
 select * into s from public.solicitudes_visita where id_solicitud=p_id;
 if auth.uid() is null or not found or not (
  (s.id_comprador=auth.uid() and coalesce(private.has_role('buyer'),false)) or
  (s.id_productor=auth.uid() and coalesce(private.has_role('producer'),false))) then
  raise exception 'Solicitud no disponible.' using errcode='42501'; end if;
 -- Mismo orden de bloqueo que el guardado de borradores y su trigger de validación.
 for recorrido in select id_recorrido from public.recorrido_paradas where id_solicitud_visita=p_id order by id_recorrido loop
  perform pg_advisory_xact_lock(hashtextextended(recorrido::text,0));
 end loop;
 select * into s from public.solicitudes_visita where id_solicitud=p_id for update;
 if p_version is null or s.version<>p_version then raise exception 'La solicitud cambió. Actualiza antes de responder.' using errcode='40001'; end if;
 if p_accion='cancelar' and s.estado in ('pendiente','alternativa','aceptada') then nuevo:='cancelada';
 elsif s.estado in ('pendiente','alternativa') then
  if p_accion in ('aceptar','rechazar') and auth.uid()<>s.id_proponente then nuevo:=case when p_accion='aceptar' then 'aceptada' else 'rechazada' end;
  elsif p_accion='alternativa' and auth.uid()<>s.id_proponente and p_horario is not null and isfinite(p_horario) and p_horario>now() and p_horario<>s.horario_at then nuevo:='alternativa';
  end if;
 end if;
 if nuevo is null or (nuevo='aceptada' and s.horario_at<=now()) then raise exception 'Acción u horario no permitido.' using errcode='23514'; end if;
 if nuevo='cancelada' then
  for recorrido in select id_recorrido from public.recorrido_paradas where id_solicitud_visita=p_id loop
   -- Solo la parada vinculada; nunca se reescriben snapshots de salidas existentes.
   delete from public.recorrido_paradas where id_solicitud_visita=p_id and id_recorrido=recorrido;
   with ordenadas as (select id_parada,row_number() over(order by orden)-1 posicion from public.recorrido_paradas where id_recorrido=recorrido)
    update public.recorrido_paradas p set orden=o.posicion from ordenadas o where p.id_parada=o.id_parada;
   update public.recorridos set geometria=null,distancia_metros=null,duracion_segundos=null where id_recorrido=recorrido;
  end loop;
 end if;
 update public.solicitudes_visita set estado=nuevo,horario_at=case when nuevo='alternativa' then p_horario else horario_at end,
  id_proponente=case when nuevo='alternativa' then auth.uid() else id_proponente end,version=version+1,actualizado_at=clock_timestamp()
  where id_solicitud=p_id returning * into s;
 select id_evento into evento from private.rec06_eventos where id_solicitud=p_id and version=s.version;
 return jsonb_build_object('solicitud',to_jsonb(s),'evento_id',evento);
end $$;

create function public.rec06_incorporar(p_id uuid,p_version integer,p_recorrido uuid) returns uuid
 language plpgsql security invoker set search_path='' as $$
declare s public.solicitudes_visita; r public.recorridos; paradas jsonb;
begin
 if not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_recorrido::text,0));
 select * into r from public.recorridos where id_recorrido=p_recorrido and id_productor=auth.uid() for update;
 if not found or r.estado<>'borrador' then raise exception 'Selecciona un borrador propio.' using errcode='23514'; end if;
 select * into s from public.solicitudes_visita where id_solicitud=p_id and id_productor=auth.uid();
 if not found or s.estado<>'aceptada' or s.version<>p_version or p_version is null then raise exception 'La solicitud debe estar aceptada. Actualiza.' using errcode='23514'; end if;
 if exists(select 1 from public.recorrido_paradas where id_solicitud_visita=p_id and id_recorrido=p_recorrido) then return p_recorrido; end if;
 select coalesce(jsonb_agg(to_jsonb(p) order by orden),'[]'::jsonb) into paradas from public.recorrido_paradas p where id_recorrido=p_recorrido;
 if jsonb_array_length(paradas)>=12 then raise exception 'Máximo 12 paradas.' using errcode='23514'; end if;
 paradas:=paradas||jsonb_build_array(jsonb_build_object('nombre',s.nombre_lugar,'latitud',s.latitud,'longitud',s.longitud,
  'duracion_visita_minutos',s.duracion_minutos,'id_solicitud_visita',s.id_solicitud));
 -- Conserva la salida, invalida geometría y no modifica ejecuciones/programaciones ya generadas.
 perform public.rec02_guardar_plan(p_recorrido,r.titulo,paradas,r.salida_at,null);
 return p_recorrido;
end $$;

create function public.rec06_autorizar_push(p_actor uuid,p_evento text,p_referencia uuid) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare e private.rec06_eventos;
begin
 select * into e from private.rec06_eventos where id_evento=p_referencia and actor=p_actor;
 if not found or p_actor is null or p_evento is distinct from 'visit_request' then raise exception 'Evento no autorizado.' using errcode='42501'; end if;
 return jsonb_build_object('receptor',e.receptor,'titulo','Solicitud de visita comercial','visit_request_id',e.id_solicitud,'delivery_reference',e.id_evento);
end $$;
revoke all on function public.rec06_autorizar_push(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.rec06_autorizar_push(uuid,text,uuid) to service_role;
revoke all on function public.rec06_listar(uuid),public.rec06_crear(uuid,uuid,text,double precision,double precision,timestamptz,integer),public.rec06_responder(uuid,integer,text,timestamptz),public.rec06_incorporar(uuid,integer,uuid) from public,anon,authenticated;
grant execute on function public.rec06_listar(uuid),public.rec06_crear(uuid,uuid,text,double precision,double precision,timestamptz,integer),public.rec06_responder(uuid,integer,text,timestamptz),public.rec06_incorporar(uuid,integer,uuid) to authenticated;
-- Las dos funciones existentes se amplían debajo, conservando su contrato.

create or replace function public.rec01_guardar_borrador(
  p_id_recorrido uuid, p_titulo text, p_paradas jsonb
) returns uuid
language plpgsql security invoker set search_path='' as $$
declare
  v_owner uuid:=auth.uid();
  v_estado text;
  v_stop jsonb;
  v_order integer:=0;
  v_found boolean;
begin
  if v_owner is null or not coalesce(private.has_role('producer'),false) then
    raise exception 'Acceso exclusivo del productor.' using errcode='42501';
  end if;
  if p_id_recorrido is null or p_titulo is null or btrim(p_titulo)='' or char_length(p_titulo)>120
    or p_paradas is null or jsonb_typeof(p_paradas)<>'array' then
    raise exception 'Borrador invalido.' using errcode='23514';
  end if;
  if jsonb_array_length(p_paradas)>12 then
    raise exception 'Maximo 12 paradas.' using errcode='23514';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_id_recorrido::text,0));
  select estado into v_estado from public.recorridos
    where id_recorrido=p_id_recorrido and id_productor=v_owner for update;
  v_found:=found;
  if v_found and v_estado<>'borrador' then
    raise exception 'Solo se pueden editar borradores.' using errcode='23514';
  end if;
  if v_found then
    update public.recorridos set titulo=btrim(p_titulo),geometria=null,
      distancia_metros=null,duracion_segundos=null
      where id_recorrido=p_id_recorrido and id_productor=v_owner;
  else
    insert into public.recorridos(id_recorrido,id_productor,titulo,salida_at,estado)
      values(p_id_recorrido,v_owner,btrim(p_titulo),null,'borrador');
  end if;
  for v_stop in select value from jsonb_array_elements(p_paradas) loop
    if jsonb_typeof(v_stop)<>'object' or nullif(btrim(v_stop->>'nombre'),'') is null
      or (v_stop->>'latitud') is null or (v_stop->>'longitud') is null
      or coalesce((v_stop->>'duracion_visita_minutos')::integer,0) not between 0 and 1440 then
      raise exception 'Parada invalida.' using errcode='23514';
    end if;
    update public.recorrido_paradas set
      nombre=btrim(v_stop->>'nombre'),latitud=(v_stop->>'latitud')::float8,
      longitud=(v_stop->>'longitud')::float8,
      id_solicitud_visita=nullif(v_stop->>'id_solicitud_visita','')::uuid,
      id_punto_frecuente=nullif(v_stop->>'id_punto_frecuente','')::uuid,
      duracion_visita_minutos=coalesce((v_stop->>'duracion_visita_minutos')::integer,0),
      llegada_estimada_at=null,es_publica=false,etiqueta_publica=null
      where id_recorrido=p_id_recorrido and id_productor=v_owner and orden=v_order;
    if not found then
      insert into public.recorrido_paradas(id_recorrido,id_productor,orden,nombre,latitud,longitud,
        id_punto_frecuente,duracion_visita_minutos,es_publica,id_solicitud_visita)
      values(p_id_recorrido,v_owner,v_order,btrim(v_stop->>'nombre'),
        (v_stop->>'latitud')::float8,(v_stop->>'longitud')::float8,
        nullif(v_stop->>'id_punto_frecuente','')::uuid,
        coalesce((v_stop->>'duracion_visita_minutos')::integer,0),false,nullif(v_stop->>'id_solicitud_visita','')::uuid);
    end if;
    v_order:=v_order+1;
  end loop;
  -- Solo quita paradas retiradas por el propietario de este borrador.
  delete from public.recorrido_paradas where id_recorrido=p_id_recorrido
    and id_productor=v_owner and orden>=v_order;
  return p_id_recorrido;
end $$;

CREATE OR REPLACE FUNCTION public.chat05_reservar_dispositivo_v2(p_evento text, p_referencia uuid, p_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  llave uuid := gen_random_uuid();
  resultado uuid;
BEGIN
  IF p_evento IS NULL OR p_hash IS NULL OR p_evento NOT IN ('message','contact_request','contact_response','negotiation','purchase','visit_request') OR
     p_referencia IS NULL OR p_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Parámetros de entrega inválidos' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM private.chat05_push_emitidos WHERE evento=p_evento AND referencia=p_referencia) THEN
    RETURN jsonb_build_object('estado','aceptado');
  END IF;
  INSERT INTO private.chat05_entregas_v2 AS entrega
    (evento,referencia,dispositivo_hash,intento,reservado_hasta)
    VALUES (p_evento,p_referencia,p_hash,llave,clock_timestamp()+interval '2 minutes')
  ON CONFLICT (evento,referencia,dispositivo_hash) DO UPDATE
    SET intento=excluded.intento,reservado_hasta=excluded.reservado_hasta
    WHERE entrega.aceptado_en IS NULL
      AND (entrega.reservado_hasta IS NULL OR entrega.reservado_hasta < clock_timestamp())
  RETURNING intento INTO resultado;
  IF resultado IS NOT NULL THEN
    RETURN jsonb_build_object('estado','reservado','intento',resultado);
  END IF;
  IF EXISTS (SELECT 1 FROM private.chat05_entregas_v2
      WHERE evento=p_evento AND referencia=p_referencia
        AND dispositivo_hash=p_hash AND aceptado_en IS NOT NULL) THEN
    RETURN jsonb_build_object('estado','aceptado');
  END IF;
  RETURN jsonb_build_object('estado','ocupado');
END;
$$;


revoke all on function public.chat05_reservar_dispositivo_v2(text,uuid,text) from public,anon,authenticated;
grant execute on function public.chat05_reservar_dispositivo_v2(text,uuid,text) to service_role;
commit;
