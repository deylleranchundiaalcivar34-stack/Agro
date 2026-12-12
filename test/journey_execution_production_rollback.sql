-- QA transaccional: no confirma datos ni modifica recorridos existentes.
begin;
set local statement_timeout='30s';
set local lock_timeout='5s';
do $$
declare
 producer_id uuid; other_id uuid; buyer_id uuid;
 route_id uuid:=gen_random_uuid(); schedule_id uuid:=gen_random_uuid();
 start_key uuid:=gen_random_uuid(); key1 uuid:=gen_random_uuid();
 finish_key uuid:=gen_random_uuid(); scheduled_key uuid:=gen_random_uuid();
 execution_id uuid; scheduled_id uuid;
 result jsonb; e jsonb; historic jsonb; snapshot jsonb; planned jsonb;
 revision integer;
 stops jsonb:='[{"nombre":"QA ORIGEN","latitud":-1.67,"longitud":-78.65,"duracion_visita_minutos":0},{"nombre":"QA VISITA","latitud":-1.68,"longitud":-78.65,"duracion_visita_minutos":10},{"nombre":"QA DESTINO","latitud":-1.69,"longitud":-78.65,"duracion_visita_minutos":15}]';
 geometry jsonb:='{"type":"LineString","coordinates":[[-78.65,-1.67],[-78.65,-1.68],[-78.65,-1.69]],"waypoints":[[-78.65,-1.67],[-78.65,-1.68],[-78.65,-1.69]],"distanceMeters":2000,"durationSeconds":1200,"segments":[{"distanceMeters":1000,"durationSeconds":600},{"distanceMeters":1000,"durationSeconds":600}]}';
begin
 select u.id_usuario into producer_id from public.usuarios u join public.tipos_usuario t using(id_tipo_usuario) where t.nombre_tipo='producer' order by u.id_usuario limit 1;
 select u.id_usuario into other_id from public.usuarios u join public.tipos_usuario t using(id_tipo_usuario) where t.nombre_tipo='producer' and u.id_usuario<>producer_id order by u.id_usuario limit 1;
 select u.id_usuario into buyer_id from public.usuarios u join public.tipos_usuario t using(id_tipo_usuario) where t.nombre_tipo='buyer' order by u.id_usuario limit 1;
 assert producer_id is not null and other_id is not null and buyer_id is not null,'Faltan roles para verificar';
 perform set_config('request.jwt.claim.sub',producer_id::text,true);
 perform set_config('role','authenticated',true);
 perform public.rec02_guardar_plan(route_id,'QA EJECUCIÓN TRANSACCIONAL',stops,null,geometry);
 result:=public.rec03_guardar_programacion(schedule_id,route_id,'unico',(now() at time zone 'America/Guayaquil')::date+30,null,'{}'::smallint[],'08:00',null,false);
 assert result->>'saved'='true','Programación compatible';
 select id_ejecucion,plan into scheduled_id,planned from public.recorrido_ejecuciones where id_programacion=schedule_id;
 result:=public.rec04_iniciar_ejecucion(start_key,route_id,null);e:=result->'ejecucion';execution_id:=(e->>'id_ejecucion')::uuid;snapshot:=e->'plan';
 assert e->>'estado'='en_curso' and e->>'inicio_real_at' is not null,'Inicio real';
 assert jsonb_array_length(e->'paradas_reales')=3,'Copia de paradas';
 assert (public.rec04_iniciar_ejecucion(start_key,route_id,null)->'ejecucion'->>'revision')::integer=1,'Reintento de inicio';
 assert public.rec04_consultar_ejecucion()->'ejecucion'->>'id_ejecucion'=execution_id::text,'Recuperación de activo';
 begin
  perform public.rec04_iniciar_ejecucion(gen_random_uuid(),route_id,null);
  raise exception 'Permitió dos activos';
 exception when unique_violation then null; end;
 -- Comprueba también la restricción física, independientemente de las RPC.
 perform set_config('role','none',true);
 begin
  insert into public.recorrido_ejecuciones(id_ejecucion,id_productor,version,salida_at,fin_estimado_at,estado,plan,inicio_real_at)
   select gen_random_uuid(),id_productor,version,salida_at,fin_estimado_at,estado,plan,inicio_real_at from public.recorrido_ejecuciones where id_ejecucion=execution_id;
  raise exception 'El índice permitió dos activos';
 exception when unique_violation then null; end;
 perform set_config('role','authenticated',true);
 begin
  perform public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),1,'salir',0,null);
  raise exception 'Salida sin llegada';
 exception when check_violation then null; end;
 begin
  perform public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),1,'llegar',1,null);
  raise exception 'Salto de orden';
 exception when check_violation then null; end;
 begin
  perform public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),1,'finalizar',null,null);
  raise exception 'Finalización con pendientes';
 exception when check_violation then null; end;
 result:=public.rec04_operar_ejecucion(execution_id,key1,1,'llegar',0,null);e:=result->'ejecucion';
 assert e->'paradas_reales'->0->>'estado'='en_visita','Llegada';
 assert (public.rec04_operar_ejecucion(execution_id,key1,1,'llegar',0,null)->'ejecucion')=e,'Reintento exacto no duplica';
 begin
  perform public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),1,'salir',0,null);
  raise exception 'Permitió revisión antigua';
 exception when serialization_failure then null; end;
 result:=public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),2,'salir',0,null);e:=result->'ejecucion';
 assert (e->'paradas_reales'->0->>'permanencia_segundos')::numeric>=0,'Permanencia real';
 result:=public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),3,'omitir',1,'QA cerrado');
 assert result->'ejecucion'->'paradas_reales'->1->>'motivo'='QA cerrado','Omisión con motivo';
 perform public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),4,'llegar',2,null);
 perform public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),5,'salir',2,null);
 result:=public.rec04_operar_ejecucion(execution_id,finish_key,6,'finalizar',null,null);historic:=result->'ejecucion';
 assert historic->>'estado'='finalizada' and (historic->>'fin_real_at')::timestamptz>=(historic->>'inicio_real_at')::timestamptz,'Finalización real';
 assert historic->'plan'=snapshot,'El plan no cambia al ejecutar';
 assert public.rec04_consultar_ejecucion()->'ejecucion'='null'::jsonb,'Libera activo';
 assert public.rec04_operar_ejecucion(execution_id,finish_key,6,'finalizar',null,null)->'ejecucion'=historic,'Finalización idempotente';
 begin
  perform public.rec04_operar_ejecucion(execution_id,gen_random_uuid(),7,'llegar',0,null);
  raise exception 'Reabrió ejecución finalizada';
 exception when serialization_failure then null; end;
 result:=public.rec04_iniciar_ejecucion(scheduled_key,null,scheduled_id);e:=result->'ejecucion';
 assert e->'plan'=planned,'Inicio programado conserva snapshot';
 perform public.rec03_estado_programacion(schedule_id,'suspendida',1);
 assert public.rec04_consultar_ejecucion()->'ejecucion'->>'estado'='en_curso','Suspender no altera activo';
 perform public.rec02_guardar_plan(route_id,'QA PLANTILLA EDITADA',stops,null,geometry);
 assert public.rec04_consultar_ejecucion(execution_id)->'ejecucion'=historic,'Historial independiente de plantilla';
 result:=public.rec04_operar_ejecucion(scheduled_id,gen_random_uuid(),1,'llegar',0,null);revision:=(result->'ejecucion'->>'revision')::integer;
 result:=public.rec04_operar_ejecucion(scheduled_id,gen_random_uuid(),revision,'cancelar',null,'QA fin anticipado');e:=result->'ejecucion';
 assert e->>'estado'='cancelada' and e->>'fin_real_at' is not null and e->'paradas_reales'->0->>'estado'='interrumpida','Cancela visita activa sin borrar tiempos';
 assert e->'plan'=planned,'Cancelación conserva cálculos';
 assert public.rec03_listar_programaciones()->'ejecuciones' @> jsonb_build_array(jsonb_build_object('id_ejecucion',execution_id)),'Historial existente incluye salida real';
 begin
  update public.recorrido_ejecuciones set estado='en_curso' where id_ejecucion=execution_id;
  raise exception 'Permitió escritura directa';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',other_id::text,true);
 assert not exists(select 1 from public.recorrido_ejecuciones where id_ejecucion in(execution_id,scheduled_id)),'RLS otro productor';
 begin
  perform public.rec04_consultar_ejecucion(execution_id);
  raise exception 'RPC lee historial ajeno';
 exception when insufficient_privilege then null; end;
 begin
  perform public.rec04_operar_ejecucion(scheduled_id,gen_random_uuid(),3,'cancelar',null,null);
  raise exception 'RPC altera historial ajeno';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',buyer_id::text,true);
 assert not exists(select 1 from public.recorrido_ejecuciones where id_ejecucion in(execution_id,scheduled_id)),'RLS comprador';
 begin
  perform public.rec04_consultar_ejecucion();
  raise exception 'RPC permite comprador';
 exception when insufficient_privilege then null; end;
 perform set_config('role','anon',true);
 begin
  perform public.rec04_consultar_ejecucion();
  raise exception 'RPC permite anon';
 exception when insufficient_privilege then null; end;
 perform set_config('role','none',true);
end $$;
rollback;
select 'APROBADO: inicio único por RPC e índice, transiciones, tiempos, idempotencia, revisiones, snapshots, recuperación y RLS. QA revertido íntegramente.' resultado;
