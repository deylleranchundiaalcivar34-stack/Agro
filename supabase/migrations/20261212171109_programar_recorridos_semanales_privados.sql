-- PROPUESTA LOCAL. No aplicar en producción sin autorización.
begin;
set local lock_timeout='5s';
create table public.recorrido_programaciones (
 id_programacion uuid primary key,
 id_productor uuid not null references public.usuarios(id_usuario),
 id_recorrido uuid not null,
 tipo text not null check(tipo in ('unico','semanal')),
 fecha_inicio date not null check(isfinite(fecha_inicio)),
 fecha_fin date check(isfinite(fecha_fin) and fecha_fin>=fecha_inicio),
 dias smallint[] not null default '{}',
 hora_salida time not null,
 zona_horaria text not null default 'America/Guayaquil' check(zona_horaria='America/Guayaquil'),
 estado text not null default 'activa' check(estado in ('activa','suspendida','cancelada')),
 version integer not null default 1 check(version>0),
 plan jsonb not null check(jsonb_typeof(plan)='object'),
 creado_at timestamptz not null default now(),
 unique(id_programacion,id_productor),
 foreign key(id_recorrido,id_productor) references public.recorridos(id_recorrido,id_productor),
 check((tipo='unico' and cardinality(dias)=0 and fecha_fin is null) or
       (tipo='semanal' and cardinality(dias) between 1 and 7 and dias<@array[1,2,3,4,5,6,7]::smallint[]))
);
create table public.recorrido_ejecuciones (
 id_ejecucion uuid primary key default gen_random_uuid(),
 id_programacion uuid not null,
 id_productor uuid not null,
 version integer not null,
 salida_at timestamptz not null check(isfinite(salida_at)),
 fin_estimado_at timestamptz not null check(isfinite(fin_estimado_at) and fin_estimado_at>salida_at),
 estado text not null default 'programada' check(estado in ('programada','cancelada')),
 plan jsonb not null check(jsonb_typeof(plan)='object'),
 creado_at timestamptz not null default now(),
 foreign key(id_programacion,id_productor) references public.recorrido_programaciones(id_programacion,id_productor),
 unique(id_programacion,version,salida_at)
);
create index recorrido_programaciones_owner_estado on public.recorrido_programaciones(id_productor,estado);
create index recorrido_programaciones_recorrido on public.recorrido_programaciones(id_recorrido,id_productor);
create index recorrido_ejecuciones_owner_salida on public.recorrido_ejecuciones(id_productor,salida_at);
alter table public.recorrido_programaciones enable row level security;
alter table public.recorrido_ejecuciones enable row level security;
revoke all on public.recorrido_programaciones,public.recorrido_ejecuciones from public,anon,authenticated;
grant select on public.recorrido_programaciones,public.recorrido_ejecuciones to authenticated;
create policy programaciones_privadas on public.recorrido_programaciones for select to authenticated
 using(id_productor=(select auth.uid()) and (select private.has_role('producer')));
create policy ejecuciones_privadas on public.recorrido_ejecuciones for select to authenticated
 using(id_productor=(select auth.uid()) and (select private.has_role('producer')));

-- Funciones puras: fechas locales del continente, independientes de TimeZone de conexión.
create function private.rec03_ocurre(p jsonb,d date) returns boolean language sql immutable set search_path='' as $$
 select d>=(p->>'fecha_inicio')::date and
  case when p->>'tipo'='unico' then d=(p->>'fecha_inicio')::date else
   ((p->>'fecha_fin') is null or d<=(p->>'fecha_fin')::date) and
   (p->'dias') @> to_jsonb(array[extract(isodow from d)::integer]) end;
$$;
create function private.rec03_proxima(p jsonb,desde timestamptz) returns timestamptz
 language sql stable set search_path='' as $$
 select min((d::date+(p->>'hora_salida')::time) at time zone 'America/Guayaquil')
 from generate_series(greatest((p->>'fecha_inicio')::date,(desde at time zone 'America/Guayaquil')::date)::timestamp,
 greatest((p->>'fecha_inicio')::date,(desde at time zone 'America/Guayaquil')::date)::timestamp+interval '7 days',interval '1 day') d
 where private.rec03_ocurre(p,d::date) and ((d::date+(p->>'hora_salida')::time) at time zone 'America/Guayaquil')>=desde;
$$;

-- Helpers de escritura privados: necesarios porque authenticated no puede cambiar
-- snapshots ni historial directamente. Todas las entradas verifican Auth y dueño.
create function private.rec03_materializar() returns void language plpgsql security definer set search_path='' as $$
declare s public.recorrido_programaciones; v_salida timestamptz; v_paradas jsonb; v_stop jsonb;
 v_elapsed double precision; v_i integer; v_plan jsonb;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 for s in select * from public.recorrido_programaciones where id_productor=auth.uid() and estado='activa' loop
  v_salida:=private.rec03_proxima(to_jsonb(s),now());
  if v_salida is null then continue; end if;
  if exists(select 1 from public.recorrido_ejecuciones where id_programacion=s.id_programacion and version=s.version and salida_at=v_salida) then continue; end if;
  v_paradas:='[]'; v_elapsed:=0; v_i:=0;
  for v_stop in select value from jsonb_array_elements(s.plan->'recorrido_paradas') loop
   if v_i>0 then v_elapsed:=v_elapsed+(s.plan->'geometria'->'segments'->(v_i-1)->>'durationSeconds')::double precision; end if;
   v_paradas:=v_paradas||jsonb_build_array(v_stop||jsonb_build_object('llegada_estimada_at',v_salida+v_elapsed*interval '1 second'));
   if v_i>0 then v_elapsed:=v_elapsed+(v_stop->>'duracion_visita_minutos')::integer*60; end if;
   v_i:=v_i+1;
  end loop;
  v_plan:=s.plan||jsonb_build_object('salida_at',v_salida,'recorrido_paradas',v_paradas);
  insert into public.recorrido_ejecuciones(id_programacion,id_productor,version,salida_at,fin_estimado_at,plan)
   values(s.id_programacion,s.id_productor,s.version,v_salida,v_salida+(s.plan->>'duracion_segundos')::integer*interval '1 second',v_plan)
   on conflict(id_programacion,version,salida_at) do nothing;
 end loop;
end $$;

create function private.rec03_guardar(p_id uuid,p_recorrido uuid,p_tipo text,p_inicio date,p_fin date,p_dias smallint[],p_hora time,p_version integer,p_aceptar_conflictos boolean)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare old public.recorrido_programaciones; other public.recorrido_programaciones;
 v_plan jsonb; v_paradas jsonb; v_dias smallint[]; candidate jsonb; v_next timestamptz;
 v_conflictos jsonb:='[]'; v_day date; v_a timestamptz; v_b timestamptz;
 v_first date; v_last date; v_duplicate boolean; v_overlap boolean; v_version integer;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 select * into old from public.recorrido_programaciones where id_programacion=p_id for update;
 if found and old.id_productor<>auth.uid() then raise exception 'Programación ajena.' using errcode='42501'; end if;
 if old.estado='cancelada' then raise exception 'Una programación cancelada no se puede editar.' using errcode='23514'; end if;
 select to_jsonb(r) into v_plan from public.recorridos r where id_recorrido=p_recorrido and id_productor=auth.uid() for share;
 select jsonb_agg(to_jsonb(t) order by t.orden) into v_paradas from (select * from public.recorrido_paradas where id_recorrido=p_recorrido and id_productor=auth.uid() for share) t;
 if v_plan is null or jsonb_array_length(coalesce(v_paradas,'[]')) not between 2 and 12 or
   v_plan->'geometria' is null or v_plan->'geometria'='null' or
   jsonb_array_length(coalesce(v_plan->'geometria'->'segments','[]'))<>jsonb_array_length(v_paradas)-1 or
   coalesce((v_plan->>'duracion_segundos')::integer,0)<=0 then
  raise exception 'Guarda primero un recorrido calculado con al menos dos paradas.' using errcode='23514';
 end if;
 v_plan:=v_plan||jsonb_build_object('recorrido_paradas',v_paradas);
 select coalesce(array_agg(x order by x),'{}'::smallint[]) into v_dias from (select distinct unnest(p_dias) x) d;
 if p_tipo not in ('unico','semanal') or p_tipo is null or p_id is null or p_inicio is null or not isfinite(p_inicio) or p_hora is null or p_hora>='24:00'::time or
 (p_fin is not null and (not isfinite(p_fin) or p_fin<p_inicio)) or
 (p_tipo='unico' and (cardinality(v_dias)<>0 or p_fin is not null)) or
 (p_tipo='semanal' and (cardinality(v_dias) not between 1 and 7 or not(v_dias<@array[1,2,3,4,5,6,7]::smallint[]))) then
  raise exception 'Revisa fecha, hora y días seleccionados.' using errcode='23514';
 end if;
 candidate:=jsonb_build_object('tipo',p_tipo,'fecha_inicio',p_inicio,'fecha_fin',p_fin,'dias',v_dias,'hora_salida',p_hora);
 v_next:=private.rec03_proxima(candidate,now());
 if v_next is null then raise exception 'No hay una próxima salida en el período seleccionado.' using errcode='23514'; end if;
 if old.estado='activa' and old.id_programacion is not null and old.id_recorrido=p_recorrido and old.tipo=p_tipo and old.fecha_inicio=p_inicio and old.fecha_fin is not distinct from p_fin and old.dias=v_dias and old.hora_salida=p_hora and old.plan=v_plan then
  return jsonb_build_object('saved',true,'id',p_id); -- reintento sin duplicados
 end if;
 if old.id_programacion is not null and (p_version is null or old.version<>p_version) then raise exception 'La programación cambió. Actualiza la lista.' using errcode='40001'; end if;
 for other in select * from public.recorrido_programaciones where id_productor=auth.uid() and id_programacion<>p_id and estado='activa' loop
  v_first:=greatest(p_inicio,other.fecha_inicio,(now() at time zone 'America/Guayaquil')::date);
  v_last:=v_first+14;
  -- Comprueba cruces con salidas en días distintos, incluso pasando medianoche.
  select coalesce(bool_or(a=b and p_recorrido=other.id_recorrido),false),coalesce(bool_or(a < b+(other.plan->>'duracion_segundos')::integer*interval '1 second' and b < a+(v_plan->>'duracion_segundos')::integer*interval '1 second'),false)
  into v_duplicate,v_overlap from
   (select ((d::date+p_hora) at time zone 'America/Guayaquil') a from generate_series((v_first-7)::timestamp,v_last::timestamp,interval '1 day') d where private.rec03_ocurre(candidate,d::date)) aa cross join
   (select ((d::date+other.hora_salida) at time zone 'America/Guayaquil') b from generate_series((v_first-7)::timestamp,v_last::timestamp,interval '1 day') d where private.rec03_ocurre(to_jsonb(other),d::date)) bb
  where a+(v_plan->>'duracion_segundos')::integer*interval '1 second'>now() and b+(other.plan->>'duracion_segundos')::integer*interval '1 second'>now();
  if v_duplicate then raise exception 'Ya existe una salida de este recorrido en ese horario.' using errcode='23505'; end if;
  if v_overlap then v_conflictos:=v_conflictos||jsonb_build_array(jsonb_build_object('id',other.id_programacion,'titulo',other.plan->>'titulo')); end if;
 end loop;
 if p_tipo='semanal' and private.rec03_proxima(candidate,v_next+interval '1 second') < v_next+(v_plan->>'duracion_segundos')::integer*interval '1 second' then
  v_conflictos:=v_conflictos||jsonb_build_array(jsonb_build_object('id',p_id,'titulo','La siguiente repetición de este recorrido'));
 end if;
 if jsonb_array_length(v_conflictos)>0 and not coalesce(p_aceptar_conflictos,false) then return jsonb_build_object('saved',false,'conflicts',v_conflictos); end if;
 v_version:=coalesce(old.version,0)+1;
 update public.recorrido_ejecuciones set estado='cancelada' where id_programacion=p_id and id_productor=auth.uid() and salida_at>now() and estado='programada';
 insert into public.recorrido_programaciones(id_programacion,id_productor,id_recorrido,tipo,fecha_inicio,fecha_fin,dias,hora_salida,version,plan)
 values(p_id,auth.uid(),p_recorrido,p_tipo,p_inicio,p_fin,v_dias,p_hora,v_version,v_plan)
 on conflict(id_programacion) do update set id_recorrido=excluded.id_recorrido,tipo=excluded.tipo,fecha_inicio=excluded.fecha_inicio,fecha_fin=excluded.fecha_fin,dias=excluded.dias,hora_salida=excluded.hora_salida,version=excluded.version,plan=excluded.plan,estado='activa';
 perform private.rec03_materializar();
 return jsonb_build_object('saved',true,'id',p_id);
end $$;

create function private.rec03_estado(p_id uuid,p_estado text,p_version integer) returns void language plpgsql security definer set search_path='' as $$
declare s public.recorrido_programaciones;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 select * into s from public.recorrido_programaciones where id_programacion=p_id and id_productor=auth.uid() for update;
 if not found then raise exception 'Programación no disponible.' using errcode='42501'; end if;
 if p_estado not in ('activa','suspendida','cancelada') or p_estado is null then raise exception 'Estado inválido.' using errcode='23514'; end if;
 if s.estado=p_estado then return; end if;
 if s.estado='cancelada' or p_version is null or s.version<>p_version then raise exception 'Actualiza la programación.' using errcode='40001'; end if;
 if p_estado='activa' then
  -- Reactivar también valida duplicados y conflictos: se utiliza la RPC de guardado.
  raise exception 'Para reactivar confirma los datos mediante Guardar programación.' using errcode='23514';
 end if;
 update public.recorrido_programaciones set estado=p_estado,version=version+1 where id_programacion=p_id;
 update public.recorrido_ejecuciones set estado='cancelada' where id_programacion=p_id and salida_at>now() and estado='programada';
end $$;
create function private.rec03_listar() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform private.rec03_materializar();
 return jsonb_build_object('programaciones',coalesce((select jsonb_agg(to_jsonb(s)||jsonb_build_object('proxima_salida',case when estado='activa' then private.rec03_proxima(to_jsonb(s),now()) else null end) order by creado_at desc) from public.recorrido_programaciones s where id_productor=auth.uid()),'[]'),
 'ejecuciones',coalesce((select jsonb_agg(to_jsonb(e) order by salida_at desc) from (select * from public.recorrido_ejecuciones where id_productor=auth.uid() order by salida_at desc limit 200) e),'[]'));
end $$;
-- Frontera pública invoker; la escritura autorizada y los snapshots quedan privados.
create function public.rec03_guardar_programacion(p_id uuid,p_recorrido uuid,p_tipo text,p_inicio date,p_fin date,p_dias smallint[],p_hora time,p_version integer,p_aceptar_conflictos boolean default false) returns jsonb language sql security invoker set search_path='' as $$ select private.rec03_guardar(p_id,p_recorrido,p_tipo,p_inicio,p_fin,p_dias,p_hora,p_version,p_aceptar_conflictos) $$;
create function public.rec03_estado_programacion(p_id uuid,p_estado text,p_version integer) returns void language sql security invoker set search_path='' as $$ select private.rec03_estado(p_id,p_estado,p_version) $$;
create function public.rec03_listar_programaciones() returns jsonb language sql security invoker set search_path='' as $$ select private.rec03_listar() $$;
revoke all on function private.rec03_ocurre(jsonb,date),private.rec03_proxima(jsonb,timestamptz),private.rec03_materializar(),private.rec03_guardar(uuid,uuid,text,date,date,smallint[],time,integer,boolean),private.rec03_estado(uuid,text,integer),private.rec03_listar() from public,anon,authenticated;
grant execute on function private.rec03_guardar(uuid,uuid,text,date,date,smallint[],time,integer,boolean),private.rec03_estado(uuid,text,integer),private.rec03_listar() to authenticated;
revoke all on function public.rec03_guardar_programacion(uuid,uuid,text,date,date,smallint[],time,integer,boolean),public.rec03_estado_programacion(uuid,text,integer),public.rec03_listar_programaciones() from public,anon;
grant execute on function public.rec03_guardar_programacion(uuid,uuid,text,date,date,smallint[],time,integer,boolean),public.rec03_estado_programacion(uuid,text,integer),public.rec03_listar_programaciones() to authenticated;
commit;
