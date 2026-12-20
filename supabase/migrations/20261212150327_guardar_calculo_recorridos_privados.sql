-- PROPUESTA LOCAL: requiere aprobación antes de aplicar en producción.
begin;
set local lock_timeout='5s';
create function public.rec02_guardar_plan(
  p_id_recorrido uuid,p_titulo text,p_paradas jsonb,p_salida timestamptz,p_calculo jsonb
) returns uuid language plpgsql security invoker set search_path='' as $$
declare
  v_id uuid; v_count integer; v_item jsonb; v_i integer;
  v_dist double precision:=0; v_travel double precision:=0; v_visits integer:=0;
  v_elapsed double precision:=0; v_arrival timestamptz;
begin
  if auth.uid() is null or not coalesce(private.has_role('producer'),false) then
    raise exception 'Acceso exclusivo del productor.' using errcode='42501';
  end if;
  if p_salida is not null and not isfinite(p_salida) then
    raise exception 'Fecha inválida.' using errcode='23514';
  end if;
  if p_paradas is null or jsonb_typeof(p_paradas)<>'array' then
    raise exception 'Paradas inválidas.' using errcode='23514';
  end if;
  v_count:=jsonb_array_length(p_paradas);
  if p_calculo is not null then
    if v_count not between 2 and 12 or jsonb_typeof(p_calculo)<>'object'
      or (p_calculo->>'type') is distinct from 'LineString'
      or jsonb_typeof(p_calculo->'coordinates') is distinct from 'array'
      or jsonb_typeof(p_calculo->'segments') is distinct from 'array'
      or jsonb_typeof(p_calculo->'waypoints') is distinct from 'array' then
      raise exception 'Cálculo incompleto.' using errcode='23514';
    end if;
    if jsonb_array_length(p_calculo->'coordinates') not between 2 and 100000
      or jsonb_array_length(p_calculo->'segments')<>v_count-1
      or jsonb_array_length(p_calculo->'waypoints')<>v_count
      or octet_length(p_calculo::text)>8000000 then
      raise exception 'Cálculo fuera de límites.' using errcode='23514';
    end if;
    for v_item in select value from jsonb_array_elements(p_calculo->'coordinates') loop
      if jsonb_typeof(v_item)<>'array' or jsonb_array_length(v_item)<>2
        or jsonb_typeof(v_item->0) is distinct from 'number' or jsonb_typeof(v_item->1) is distinct from 'number'
        or not ((v_item->>0)::numeric between -180 and 180) or not ((v_item->>1)::numeric between -90 and 90) then
        raise exception 'Geometría inválida.' using errcode='23514';
      end if;
    end loop;
    for v_i in 0..v_count-1 loop
      if (p_calculo->'waypoints'->v_i->>0)::numeric is distinct from (p_paradas->v_i->>'longitud')::numeric
        or (p_calculo->'waypoints'->v_i->>1)::numeric is distinct from (p_paradas->v_i->>'latitud')::numeric then
        raise exception 'El cálculo no corresponde al orden de las paradas.' using errcode='23514';
      end if;
      if v_i>0 then v_visits:=v_visits+coalesce((p_paradas->v_i->>'duracion_visita_minutos')::integer,0)*60; end if;
    end loop;
    for v_item in select value from jsonb_array_elements(p_calculo->'segments') loop
      if jsonb_typeof(v_item->'distanceMeters') is distinct from 'number'
        or jsonb_typeof(v_item->'durationSeconds') is distinct from 'number'
        or not ((v_item->>'distanceMeters')::float8>=0 and (v_item->>'distanceMeters')::float8<'Infinity'::float8)
        or not ((v_item->>'durationSeconds')::float8>=0 and (v_item->>'durationSeconds')::float8<10000000) then
        raise exception 'Tramo inválido.' using errcode='23514';
      end if;
      v_dist:=v_dist+(v_item->>'distanceMeters')::float8;
      v_travel:=v_travel+(v_item->>'durationSeconds')::float8;
    end loop;
    if jsonb_typeof(p_calculo->'distanceMeters') is distinct from 'number'
      or jsonb_typeof(p_calculo->'durationSeconds') is distinct from 'number'
      or v_dist<=0 or v_travel<=0
      or abs(v_dist-(p_calculo->>'distanceMeters')::float8)>2
      or abs(v_travel-(p_calculo->>'durationSeconds')::float8)>2 then
      raise exception 'Totales inconsistentes.' using errcode='23514';
    end if;
  end if;
  -- rec01 conserva IDs, orden, validaciones de puntos privados y bloqueo por UUID.
  v_id:=public.rec01_guardar_borrador(p_id_recorrido,p_titulo,p_paradas);
  update public.recorridos set salida_at=p_salida,geometria=p_calculo,
    distancia_metros=case when p_calculo is null then null else (p_calculo->>'distanceMeters')::float8 end,
    duracion_segundos=case when p_calculo is null then null else round((p_calculo->>'durationSeconds')::numeric)::integer+v_visits end
    where id_recorrido=v_id and id_productor=auth.uid();
  if p_calculo is not null then
    for v_i in 0..v_count-1 loop
      if v_i>0 then
        if v_i>1 then v_elapsed:=v_elapsed+(p_paradas->(v_i-1)->>'duracion_visita_minutos')::integer*60; end if;
        v_elapsed:=v_elapsed+(p_calculo->'segments'->(v_i-1)->>'durationSeconds')::float8;
      end if;
      v_arrival:=case when p_salida is null then null else p_salida+v_elapsed*interval '1 second' end;
      update public.recorrido_paradas set llegada_estimada_at=v_arrival
        where id_recorrido=v_id and id_productor=auth.uid() and orden=v_i;
    end loop;
  end if;
  return v_id;
end $$;
revoke all on function public.rec02_guardar_plan(uuid,text,jsonb,timestamptz,jsonb) from public,anon;
grant execute on function public.rec02_guardar_plan(uuid,text,jsonb,timestamptz,jsonb) to authenticated;
commit;
