-- PROPUESTA: pendiente de autorización para producción.
begin;
set local lock_timeout='5s';
-- Una salida espontánea no requiere crear una programación ficticia.
alter table public.recorrido_ejecuciones alter column id_programacion drop not null;
alter table public.recorrido_ejecuciones drop constraint recorrido_ejecuciones_estado_check;
alter table public.recorrido_ejecuciones add constraint recorrido_ejecuciones_estado_check
 check(estado in ('programada','en_curso','finalizada','cancelada'));
alter table public.recorrido_ejecuciones
 add column inicio_real_at timestamptz,
 add column fin_real_at timestamptz,
 add column revision integer not null default 0 check(revision>=0),
 add column paradas_reales jsonb not null default '[]' check(jsonb_typeof(paradas_reales)='array'),
 add column comandos jsonb not null default '{}' check(jsonb_typeof(comandos)='object'),
 add column motivo_cancelacion text check(char_length(motivo_cancelacion)<=240),
 add column actualizado_at timestamptz not null default now(),
 add constraint ejecucion_fechas_reales check(
  (inicio_real_at is null or isfinite(inicio_real_at)) and
  (fin_real_at is null or (isfinite(fin_real_at) and inicio_real_at is not null and fin_real_at>=inicio_real_at)) and
  (estado not in ('en_curso','finalizada') or inicio_real_at is not null) and
  (estado<>'en_curso' or fin_real_at is null) and
  (estado<>'finalizada' or fin_real_at is not null));
create unique index recorrido_unico_activo_por_productor on public.recorrido_ejecuciones(id_productor) where estado='en_curso';

create function private.rec04_consultar(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare e public.recorrido_ejecuciones;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 select * into e from public.recorrido_ejecuciones where id_productor=auth.uid() and
  ((p_id is null and estado='en_curso') or id_ejecucion=p_id);
 if p_id is not null and e.id_ejecucion is null then raise exception 'Ejecución no disponible.' using errcode='42501'; end if;
 return jsonb_build_object('ejecucion',case when e.id_ejecucion is null then null else to_jsonb(e) end,'servidor_at',clock_timestamp());
end $$;

create function private.rec04_iniciar(p_clave uuid,p_recorrido uuid,p_ejecucion uuid) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare e public.recorrido_ejecuciones; v_plan jsonb; v_stops jsonb; v_real jsonb; v_at timestamptz:=clock_timestamp(); v_payload jsonb;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 if p_clave is null or (p_recorrido is null)=(p_ejecucion is null) then raise exception 'Selecciona un recorrido o una salida.' using errcode='23514'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 v_payload:=jsonb_build_object('accion','iniciar','recorrido',p_recorrido,'ejecucion',p_ejecucion);
 select * into e from public.recorrido_ejecuciones where id_productor=auth.uid() and comandos ? p_clave::text;
 if found then
  if e.comandos->p_clave::text->'solicitud'<>v_payload then raise exception 'Clave de solicitud reutilizada.' using errcode='23514'; end if;
  return private.rec04_consultar(e.id_ejecucion);
 end if;
 if exists(select 1 from public.recorrido_ejecuciones where id_productor=auth.uid() and estado='en_curso') then
  raise exception 'Ya tienes un recorrido activo. Ábrelo antes de iniciar otro.' using errcode='23505';
 end if;
 if p_ejecucion is not null then
  select * into e from public.recorrido_ejecuciones where id_ejecucion=p_ejecucion and id_productor=auth.uid() for update;
  if not found then raise exception 'Ejecución no disponible.' using errcode='42501'; end if;
  if e.estado<>'programada' or not exists(select 1 from public.recorrido_programaciones s where s.id_programacion=e.id_programacion and s.id_productor=auth.uid() and s.estado='activa' and s.version=e.version) then
   raise exception 'La salida ya no está disponible. Actualiza la lista.' using errcode='40001';
  end if;
  v_plan:=e.plan;
 else
  select to_jsonb(r) into v_plan from public.recorridos r where id_recorrido=p_recorrido and id_productor=auth.uid() for share;
  if v_plan is null then raise exception 'Recorrido no disponible.' using errcode='42501'; end if;
  if v_plan->>'estado'='cancelado' then raise exception 'El recorrido está cancelado.' using errcode='23514'; end if;
  select jsonb_agg(to_jsonb(s) order by orden) into v_stops from
   (select * from public.recorrido_paradas where id_recorrido=p_recorrido and id_productor=auth.uid() for share)s;
  v_plan:=v_plan||jsonb_build_object('recorrido_paradas',v_stops);
 end if;
 v_stops:=v_plan->'recorrido_paradas';
 if jsonb_array_length(coalesce(v_stops,'[]')) not between 2 and 12 or
  coalesce(jsonb_array_length(v_plan->'geometria'->'segments'),0)<>jsonb_array_length(v_stops)-1 or
  coalesce((v_plan->>'duracion_segundos')::integer,0)<=0 then
  raise exception 'Calcula y guarda primero el recorrido.' using errcode='23514';
 end if;
 select jsonb_agg(jsonb_build_object('orden',i-1,'estado','pendiente') order by i) into v_real from jsonb_array_elements(v_stops) with ordinality s(v,i);
 v_at:=clock_timestamp();
 if p_ejecucion is null then
  insert into public.recorrido_ejecuciones(id_ejecucion,id_productor,version,salida_at,fin_estimado_at,estado,plan,inicio_real_at,paradas_reales,revision,comandos,actualizado_at)
  values(p_clave,auth.uid(),1,coalesce((v_plan->>'salida_at')::timestamptz,v_at),coalesce((v_plan->>'salida_at')::timestamptz,v_at)+(v_plan->>'duracion_segundos')::integer*interval '1 second',
   'en_curso',v_plan,v_at,v_real,1,jsonb_build_object(p_clave::text,jsonb_build_object('solicitud',v_payload,'at',v_at)),v_at) returning * into e;
 else
  update public.recorrido_ejecuciones set estado='en_curso',inicio_real_at=v_at,paradas_reales=v_real,revision=revision+1,
   comandos=jsonb_build_object(p_clave::text,jsonb_build_object('solicitud',v_payload,'at',v_at)),actualizado_at=v_at where id_ejecucion=p_ejecucion returning * into e;
 end if;
 return private.rec04_consultar(e.id_ejecucion);
end $$;

create function private.rec04_operar(p_id uuid,p_clave uuid,p_revision integer,p_accion text,p_orden integer,p_motivo text) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare e public.recorrido_ejecuciones; v_next integer; v_stop jsonb; v_at timestamptz; v_payload jsonb; v_motivo text:=nullif(btrim(p_motivo),'');
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 if p_clave is null or p_accion is null or p_accion not in ('llegar','salir','omitir','finalizar','cancelar') or char_length(v_motivo)>240 then
  raise exception 'Acción inválida.' using errcode='23514';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 select * into e from public.recorrido_ejecuciones where id_ejecucion=p_id and id_productor=auth.uid() for update;
 if not found then raise exception 'Ejecución no disponible.' using errcode='42501'; end if;
 v_payload:=jsonb_build_object('accion',p_accion,'orden',p_orden,'motivo',v_motivo);
 if e.comandos ? p_clave::text then
  if e.comandos->p_clave::text->'solicitud'<>v_payload then raise exception 'Clave de solicitud reutilizada.' using errcode='23514'; end if;
  return private.rec04_consultar(p_id);
 end if;
 if e.estado<>'en_curso' or p_revision is null or e.revision<>p_revision then raise exception 'La ejecución cambió. Actualiza antes de continuar.' using errcode='40001'; end if;
 v_at:=greatest(clock_timestamp(),e.actualizado_at,e.inicio_real_at);
 select (s->>'orden')::integer into v_next from jsonb_array_elements(e.paradas_reales) s where s->>'estado' in ('pendiente','en_visita') order by (s->>'orden')::integer limit 1;
 if p_accion in ('llegar','salir','omitir') then
  if p_orden is null or v_next is null or p_orden<>v_next then raise exception 'Opera únicamente sobre la próxima parada.' using errcode='23514'; end if;
  v_stop:=e.paradas_reales->v_next;
  if p_accion='llegar' then
   if v_stop->>'estado'<>'pendiente' then raise exception 'Ya registraste la llegada.' using errcode='23514'; end if;
   v_stop:=v_stop||jsonb_build_object('estado','en_visita','llegada_real_at',v_at);
  elsif p_accion='salir' then
   if v_stop->>'estado'<>'en_visita' then raise exception 'Registra primero la llegada.' using errcode='23514'; end if;
   v_stop:=v_stop||jsonb_build_object('estado','completada','salida_real_at',v_at,'permanencia_segundos',extract(epoch from v_at-(v_stop->>'llegada_real_at')::timestamptz));
  else
   v_stop:=v_stop||jsonb_build_object('estado','omitida','omitida_at',v_at,'motivo',v_motivo);
   if v_stop->>'llegada_real_at' is not null then v_stop:=v_stop||jsonb_build_object('salida_real_at',v_at,'permanencia_segundos',extract(epoch from v_at-(v_stop->>'llegada_real_at')::timestamptz)); end if;
  end if;
  e.paradas_reales:=jsonb_set(e.paradas_reales,array[v_next::text],v_stop);
 elsif p_accion='finalizar' then
  if p_orden is not null or v_next is not null then raise exception 'Completa u omite las paradas antes de finalizar.' using errcode='23514'; end if;
  e.estado:='finalizada';e.fin_real_at:=v_at;
 else
  if p_orden is not null then raise exception 'Cancelación inválida.' using errcode='23514'; end if;
  e.estado:='cancelada';e.fin_real_at:=v_at;e.motivo_cancelacion:=v_motivo;
  if v_next is not null and e.paradas_reales->v_next->>'estado'='en_visita' then
   v_stop:=e.paradas_reales->v_next;
   e.paradas_reales:=jsonb_set(e.paradas_reales,array[v_next::text],v_stop||jsonb_build_object('estado','interrumpida','salida_real_at',v_at,'permanencia_segundos',extract(epoch from v_at-(v_stop->>'llegada_real_at')::timestamptz)));
  end if;
 end if;
 update public.recorrido_ejecuciones set estado=e.estado,fin_real_at=e.fin_real_at,paradas_reales=e.paradas_reales,motivo_cancelacion=e.motivo_cancelacion,
  revision=revision+1,actualizado_at=v_at,comandos=comandos||jsonb_build_object(p_clave::text,jsonb_build_object('solicitud',v_payload,'at',v_at)) where id_ejecucion=p_id;
 return private.rec04_consultar(p_id);
end $$;

create function public.rec04_consultar_ejecucion(p_id uuid default null) returns jsonb language sql security invoker set search_path='' as $$select private.rec04_consultar(p_id)$$;
create function public.rec04_iniciar_ejecucion(p_clave uuid,p_recorrido uuid default null,p_ejecucion uuid default null) returns jsonb language sql security invoker set search_path='' as $$select private.rec04_iniciar(p_clave,p_recorrido,p_ejecucion)$$;
create function public.rec04_operar_ejecucion(p_id uuid,p_clave uuid,p_revision integer,p_accion text,p_orden integer default null,p_motivo text default null) returns jsonb language sql security invoker set search_path='' as $$select private.rec04_operar(p_id,p_clave,p_revision,p_accion,p_orden,p_motivo)$$;
revoke all on function private.rec04_consultar(uuid),private.rec04_iniciar(uuid,uuid,uuid),private.rec04_operar(uuid,uuid,integer,text,integer,text),public.rec04_consultar_ejecucion(uuid),public.rec04_iniciar_ejecucion(uuid,uuid,uuid),public.rec04_operar_ejecucion(uuid,uuid,integer,text,integer,text) from public,anon,authenticated;
grant execute on function private.rec04_consultar(uuid),private.rec04_iniciar(uuid,uuid,uuid),private.rec04_operar(uuid,uuid,integer,text,integer,text),public.rec04_consultar_ejecucion(uuid),public.rec04_iniciar_ejecucion(uuid,uuid,uuid),public.rec04_operar_ejecucion(uuid,uuid,integer,text,integer,text) to authenticated;
commit;
