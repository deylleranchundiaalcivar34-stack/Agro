-- Verificación reversible: no confirma escrituras ni altera registros existentes.
begin;
set local statement_timeout='30s';
set local lock_timeout='5s';
do $$
declare
 producer_id uuid; other_id uuid; buyer_id uuid;
 route_id uuid:=gen_random_uuid(); schedule_id uuid:=gen_random_uuid();
 duplicate_id uuid:=gen_random_uuid(); weekly_id uuid:=gen_random_uuid();
 start_day date:=(now() at time zone 'America/Guayaquil')::date+30;
 result jsonb; snapshot jsonb; next_at timestamptz; execution_id uuid;
 stops jsonb:='[{"nombre":"QA ORIGEN","latitud":-1.67,"longitud":-78.65,"duracion_visita_minutos":0},{"nombre":"QA VISITA","latitud":-1.68,"longitud":-78.65,"duracion_visita_minutos":10},{"nombre":"QA DESTINO","latitud":-1.69,"longitud":-78.65,"duracion_visita_minutos":15}]';
 geometry jsonb:='{"type":"LineString","coordinates":[[-78.65,-1.67],[-78.65,-1.68],[-78.65,-1.69]],"waypoints":[[-78.65,-1.67],[-78.65,-1.68],[-78.65,-1.69]],"distanceMeters":2000,"durationSeconds":1200,"segments":[{"distanceMeters":1000,"durationSeconds":600},{"distanceMeters":1000,"durationSeconds":600}]}';
begin
 select u.id_usuario into producer_id from public.usuarios u join public.tipos_usuario t using(id_tipo_usuario) where t.nombre_tipo='producer' order by u.id_usuario limit 1;
 select u.id_usuario into other_id from public.usuarios u join public.tipos_usuario t using(id_tipo_usuario) where t.nombre_tipo='producer' and u.id_usuario<>producer_id order by u.id_usuario limit 1;
 select u.id_usuario into buyer_id from public.usuarios u join public.tipos_usuario t using(id_tipo_usuario) where t.nombre_tipo='buyer' order by u.id_usuario limit 1;
 assert producer_id is not null and other_id is not null and buyer_id is not null,'Faltan roles reales para verificar';
 perform set_config('request.jwt.claim.sub',producer_id::text,true);
 perform set_config('role','authenticated',true);
 assert private.has_role('producer'),'El rol real debe ser productor';
 perform public.rec02_guardar_plan(route_id,'QA TRANSACCIONAL NO PERSISTIR',stops,null,geometry);
 result:=public.rec03_guardar_programacion(schedule_id,route_id,'unico',start_day,null,'{}'::smallint[],'08:00',null,false);
 assert (result->>'saved')::boolean,'Guardar salida única';
 perform public.rec03_guardar_programacion(schedule_id,route_id,'unico',start_day,null,'{}'::smallint[],'08:00',null,false);
 assert (select count(*)=1 from public.recorrido_ejecuciones where id_programacion=schedule_id),'Reintento idempotente';
 select e.id_ejecucion,e.plan into execution_id,snapshot from public.recorrido_ejecuciones e where id_programacion=schedule_id;
 assert (snapshot->'recorrido_paradas'->2->>'llegada_estimada_at')::timestamptz=(start_day+time '08:30') at time zone 'America/Guayaquil','Llegada incluye permanencia intermedia';
 assert (select fin_estimado_at-salida_at=interval '45 minutes' from public.recorrido_ejecuciones where id_ejecucion=execution_id),'Total incluye visitas';
 begin
  perform public.rec03_guardar_programacion(duplicate_id,route_id,'unico',start_day,null,'{}'::smallint[],'08:00',null,false);
  raise exception 'No rechazó duplicado';
 exception when unique_violation then null; end;
 result:=public.rec03_guardar_programacion(duplicate_id,route_id,'unico',start_day,null,'{}'::smallint[],'08:10',null,false);
 assert result->>'saved'='false' and jsonb_array_length(result->'conflicts')>0,'Advierte conflicto sin guardar';
 assert not exists(select 1 from public.recorrido_programaciones where id_programacion=duplicate_id),'Conflicto no guarda';
 perform public.rec03_guardar_programacion(weekly_id,route_id,'semanal',start_day+2,start_day+30,array[1,3]::smallint[],'10:00',null,false);
 result:=public.rec03_listar_programaciones();
 select (s->>'proxima_salida')::timestamptz into next_at from jsonb_array_elements(result->'programaciones') s where s->>'id_programacion'=weekly_id::text;
 assert next_at is not null and extract(isodow from next_at at time zone 'America/Guayaquil') in (1,3),'Día semanal';
 assert (next_at at time zone 'America/Guayaquil')::time='10:00'::time,'Hora UTC-5';
 perform public.rec02_guardar_plan(route_id,'QA PLANTILLA EDITADA',stops,null,geometry);
 assert (select plan=snapshot from public.recorrido_ejecuciones where id_ejecucion=execution_id),'Editar plantilla no altera ejecución';
 perform public.rec03_guardar_programacion(schedule_id,route_id,'unico',start_day,null,'{}'::smallint[],'12:00',1,false);
 assert (select count(*)=2 from public.recorrido_ejecuciones where id_programacion=schedule_id),'Versiones independientes';
 assert (select plan=snapshot and estado='cancelada' from public.recorrido_ejecuciones where id_ejecucion=execution_id),'Historial inmutable al reprogramar';
 perform public.rec03_estado_programacion(schedule_id,'suspendida',2);
 assert (select estado='suspendida' from public.recorrido_programaciones where id_programacion=schedule_id),'Suspensión persistida';
 perform public.rec03_guardar_programacion(schedule_id,route_id,'unico',start_day,null,'{}'::smallint[],'12:00',3,false);
 assert (select estado='activa' and version=4 from public.recorrido_programaciones where id_programacion=schedule_id),'Reactivación';
 perform public.rec03_estado_programacion(schedule_id,'cancelada',4);
 assert (select estado='cancelada' from public.recorrido_programaciones where id_programacion=schedule_id),'Cancelación';
 begin
  insert into public.recorrido_programaciones default values;
  raise exception 'Escritura directa permitida';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',other_id::text,true);
 assert not exists(select 1 from public.recorrido_programaciones where id_programacion in (schedule_id,weekly_id)),'RLS otro productor';
 assert not exists(select 1 from public.recorrido_ejecuciones where id_programacion in (schedule_id,weekly_id)),'RLS ejecuciones';
 begin
  perform public.rec03_guardar_programacion(gen_random_uuid(),route_id,'unico',start_day,null,'{}'::smallint[],'14:00',null,false);
  raise exception 'Acceso a recorrido ajeno';
 exception when check_violation or insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',buyer_id::text,true);
 assert not exists(select 1 from public.recorrido_programaciones where id_programacion in (schedule_id,weekly_id)),'RLS comprador';
 begin
  perform public.rec03_listar_programaciones();
  raise exception 'RPC permitida a comprador';
 exception when insufficient_privilege then null; end;
 perform set_config('role','anon',true);
 begin
  perform public.rec03_listar_programaciones();
  raise exception 'RPC permitida a anon';
 exception when insufficient_privilege then null; end;
 perform set_config('role','none',true);
end $$;
rollback;
select 'APROBADO: persistencia SQL, semana UTC-5, conflictos, idempotencia, visitas, snapshots y RLS; pruebas revertidas íntegramente' as resultado;
