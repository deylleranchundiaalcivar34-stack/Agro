-- PROPUESTA LOCAL. No aplicar sin aprobacion expresa.
begin;
set local lock_timeout='5s';
alter table public.puntos_frecuentes
  add column tipo_lugar text not null default 'otro'
    check(tipo_lugar in ('tienda','mercado','finca','cliente','otro')),
  add column referencia text check(char_length(referencia)<=240),
  add column duracion_visita_minutos integer not null default 0
    check(duracion_visita_minutos between 0 and 1440),
  add column provincia_codigo text check(provincia_codigo ~ '^EC(0[1-9]|1[0-9]|2[0-4])$'),
  add column canton_codigo text check(canton_codigo ~ '^EC[0-9]{4}$'),
  add constraint punto_canton_provincia check(
    canton_codigo is null or (provincia_codigo is not null and left(canton_codigo,4)=provincia_codigo));
alter table public.recorridos alter column salida_at drop not null;
alter table public.recorridos add constraint recorrido_fecha_segun_estado
  check(estado='borrador' or salida_at is not null);

create function public.rec01_capacidades() returns boolean
language plpgsql stable security invoker set search_path='' as $$
begin
  if auth.uid() is null or not coalesce(private.has_role('producer'),false) then
    raise exception 'Acceso exclusivo del productor.' using errcode='42501';
  end if;
  return true;
end $$;

-- Una llamada = una transaccion. Se reusa el UUID cliente para reintentos.
create function public.rec01_guardar_borrador(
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
      id_punto_frecuente=nullif(v_stop->>'id_punto_frecuente','')::uuid,
      duracion_visita_minutos=coalesce((v_stop->>'duracion_visita_minutos')::integer,0),
      llegada_estimada_at=null,es_publica=false,etiqueta_publica=null
      where id_recorrido=p_id_recorrido and id_productor=v_owner and orden=v_order;
    if not found then
      insert into public.recorrido_paradas(id_recorrido,id_productor,orden,nombre,latitud,longitud,
        id_punto_frecuente,duracion_visita_minutos,es_publica)
      values(p_id_recorrido,v_owner,v_order,btrim(v_stop->>'nombre'),
        (v_stop->>'latitud')::float8,(v_stop->>'longitud')::float8,
        nullif(v_stop->>'id_punto_frecuente','')::uuid,
        coalesce((v_stop->>'duracion_visita_minutos')::integer,0),false);
    end if;
    v_order:=v_order+1;
  end loop;
  -- Solo quita paradas retiradas por el propietario de este borrador.
  delete from public.recorrido_paradas where id_recorrido=p_id_recorrido
    and id_productor=v_owner and orden>=v_order;
  return p_id_recorrido;
end $$;
revoke all on function public.rec01_capacidades() from public,anon;
revoke all on function public.rec01_guardar_borrador(uuid,text,jsonb) from public,anon;
grant execute on function public.rec01_capacidades() to authenticated;
grant execute on function public.rec01_guardar_borrador(uuid,text,jsonb) to authenticated;
commit;
