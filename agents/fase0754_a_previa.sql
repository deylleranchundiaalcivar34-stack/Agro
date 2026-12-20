-- FASE-07.5.4.A. Ejecutar manualmente como responsable con visibilidad completa.
-- Solo lectura. No mostrar comandos Cron, cuerpos, personas ni identificadores de negocio.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, public;
-- Comparar la misma huella versión:nombre de FASE-07.5.2.D, incluso ante bajas.
WITH anterior(version,nombre) AS (VALUES
  ('20261030210826','security_foundation'),
  ('20261030211840','phase0_preorders'),
  ('20261030213802','registration_profiles'),
  ('20261030220422','remove_public_admin_requests'),
  ('20261107160013','public_producer_locations'),
  ('20261107161259','chat_unique_realtime'),
  ('20261108133128','allow_producer_interest'),
  ('20261108180000','chat_authenticated_marketplace_initiation'),
  ('20261108180259','restore_chat_participant_roles'),
  ('20261108190919','public_chat_contact_profiles_and_typing'),
  ('20261117120000','add_legumbres_category'),
  ('20261118032308','contact_requests_and_notifications'),
  ('20261118033120','show_contact_request_message_in_chat'),
  ('20261118035024','product_favorites'),
  ('20261118041109','chat_read_receipts_and_images'),
  ('20261118135349','unified_profile_private_phone'),
  ('20261121204148','add_public_location_admin_fields'),
  ('20261122040126','fcm_device_tokens_and_message_notifications'),
  ('20261202000000','admin_gestionar_categorias'),
  ('20261202000001','admin_eliminar_categoria'),
  ('20261204000000','base_inventario'),
  ('20261204000001','historial_inventario'),
  ('20261204000002','recibo_inventario'),
  ('20261204182954','notification_created_at'),
  ('20261205000001','ventas_externas'),
  ('20261205223622','catalogo_agricola_referencia'),
  ('20261206221926','admin_actualizar_mi_perfil'),
  ('20261206221936','admin_catalogo_agricola'),
  ('20261206221939','admin_estadisticas'),
  ('20261208000000','piloto_inventario_basico'),
  ('20261208000001','piloto_ventas_externas'),
  ('20261208000002','chat_conversaciones_unificadas'),
  ('20261208000003','chat_lecturas_y_escritura'),
  ('20261208000004','chat_realtime_y_push'),
  ('20261208000005','negociacion_canonica'),
  ('20261208184643','recorridos_privados'),
  ('20261209000000','compra_directa_canonica'),
  ('20261209000001','pedidos_reservas'),
  ('20261209000002','resolucion_reservas'),
  ('20261209000003','pedidos_lectura_chat'),
  ('20261209000004','mis_pedidos'),
  ('20261210000100','revocar_truncate_roles_aplicacion'),
  ('20261210001317','reintentos_push_por_dispositivo'),
  ('20261210001320','avisos_comerciales_y_navegacion'),
  ('20261210002458','limitar_consultas_openrouteservice'),
  ('20261210035127','indices_consultas_frecuentes'),
  ('20261210203228','ampliar_puntos_y_guardar_borradores_privados'),
  ('20261212150327','guardar_calculo_recorridos_privados'),
  ('20261212171109','programar_recorridos_semanales_privados'),
  ('20261212175710','ejecutar_recorridos_privados'),
  ('20261212194322','compartir_visitas_comerciales_privadas'),
  ('20261212221824','solicitudes_visita_comercial'),
  ('20261214000000','inventario_automatico'),
  ('20261214000001','autorizacion_comercial_general'),
  ('20261215000000','hab031_resumen_publicaciones'),
  ('20261216170405','limitar_reconocimiento_producto'),
  ('20261216175927','validar_fotos_y_presupuesto_gemini'),
  ('20261216220439','preservar_precision_incorporacion_visitas'),
  ('20261216221007','conservar_coordenadas_visitas_al_guardar'),
  ('20261218000001','fase021_motor_evaluacion'),
  ('20261218000002','fase022_cosecha_periodos'),
  ('20261218000003','fase023_propuestas_asistidas'),
  ('20261218000004','fase024_programacion_control'),
  ('20261218000005','fase025_notificaciones_avisos')
), actual AS (
 SELECT version::text AS version, coalesce(name::text,'') AS nombre
 FROM supabase_migrations.schema_migrations
), cambios AS (
 SELECT version, a.nombre AS antes, b.nombre AS ahora
 FROM anterior a FULL JOIN actual b USING(version)
 WHERE a.nombre IS DISTINCT FROM b.nombre
), candidatas(version) AS (VALUES ('20261219000001'),('20261219000002'),('20261219000003')),
-- Comparar cuerpos normalizados y definiciones capturadas. El motor usa referencia local.
objetivos(firma,fuente,esperado) AS (VALUES
 ('private.agro_inventario_validar_solicitud()','cuerpo','19981d8cb95891547f447158dec3f6d967a7dbeb90be0de7ca10bc02211a60e8'),
 ('private.neg01_contexto(uuid)','cuerpo','162cbe9a609a90ce5c31c251f234ec5dfe07db40fde9cd207621521ec638d665'),
 ('private.notify_contact_request()','cuerpo','7e111fda68249b6d0903353e1a2d5928e181634feefb5e6dec49cbefca39d579'),
 ('public.agro_impedir_venta_organica()','cuerpo','a151d25595d3a89046e588306ccc15bec2a6732baf7f06045eeb13cb71d41ba9'),
 ('private.chat03_enviar_solicitud(uuid,uuid,numeric,text)','ddl','0d0be7bec4ce666cae1a26536d99306f7cdb8bfe1a72d7863e4e53510ca10862'),
 ('private.ped01_comprometido(uuid,uuid)','ddl','de357647aceb9121169493e9882400964c9e359c4de95d93ef40f5509618b73b'),
 ('public.chat03_enviar_solicitud(uuid,uuid,numeric,text)','ddl','5e482c078b3e56d704b38485b9d50582e0dd61dc16df4f2d1a6d4f36ac7fa00f'),
 ('private.fase021_evaluar(date,uuid,uuid,integer)','local','c53660ab18b38e88479a644600297f1857ddd9f4ce304c2d098080b9c3317115')
), funciones AS (
 SELECT o.*, pg_get_userbyid(p.proowner) AS propietario, p.prosecdef AS definidor,
   has_function_privilege('anon',p.oid,'EXECUTE') AS anon,
   has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated,
   encode(sha256(convert_to(replace(CASE WHEN fuente='ddl' THEN pg_get_functiondef(p.oid)
     ELSE p.prosrc END,E'\r\n',E'\n'),'UTF8')),'hex') AS huella
 FROM objetivos o LEFT JOIN pg_proc p ON p.oid=to_regprocedure(o.firma)
), previos(tabla,nombre,modo,huella) AS (VALUES
('public.movimientos_inventario','ped01_guardar_capacidad','O','e02d4c1fbb7b4f922c8a6ca6a0e2ace5686a88c33b61ce02f63ef788b7a9019f'),
('public.productos','agro_impedir_venta_organica','O','267a4c1c4c1d0df07c766cfefeade05ca63d5ffc4d10552910c29a79927cbd60'),
('public.productos','agro_inventario_alta','O','4f8d54bd03bfb7aa7d4ac5f110ee99c3ec40edf1cc0aa036c9713f73fe4a1cd9'),
('public.productos','agro_inventario_cambio_fase','O','86bcd686e84a755dda7d73b4f0f4182503052935b8cdd8ae27301c7da97e2b14'),
('public.productos','agro_inventario_proteger_saldo','O','7ffc99392fbf87824f03cbe880fa69ad324a09b56290a16b1dcb3b8d3e3e327d'),
('public.productos','chat03_proteger_producto','O','3e201852373ea508e1c88cff88e6ba72d8224086a370028ae156163335c0c889'),
('public.productos','ped01_proteger_producto_borrado','O','48b6ef3b4afd4d2cb65ae2ff6a63518531d2f1a8bf8a4e811e6e884a102494f3'),
('public.productos','ped01_proteger_producto_edicion','O','7e5913930f0c684a35fb5f3cc4960d357c890eb7be735981dd61970176e049c9'),
('public.productos','productos_proteger_eliminacion','O','bd999ad8c8c0757eac04e2b07b668b4729ccbbc62135a51438c4ef873626f5f3'),
('public.productos','productos_record_initial_phase','O','c3121142c06920ecc9665b28da1dd1870fcb3b03154e21b2700c47e2533d61a3'),
('public.productos','productos_set_updated_at','O','d8ef297f356d9e086aac643d0156612313fbb0bde259c2942046775301ca7e44'),
('public.solicitudes_contacto','agro_inventario_validar_solicitud','O','b2267b6941677e8f85b959a23ce7c49503afbd5a1dabbcef3ffe295f6f3a6c68'),
('public.solicitudes_contacto','solicitudes_contacto_notify_insert','O','8eb64b0c6e9c2cec4868fc9eab030d9ae2c6fb1238b54aff5f50ad2cd4c2d9b4'),
('public.solicitudes_contacto','solicitudes_contacto_notify_response','O','eb6ccaffab05a8e6576c350ffa4867e95f43f70d12d06a082e55701019d2729b')
), actuales AS (
 SELECT 'public.'||c.relname AS tabla,t.tgname::text AS nombre,t.tgenabled::text AS modo,
 encode(sha256(convert_to(replace(pg_get_triggerdef(t.oid,true),E'\r\n',E'\n'),'UTF8')),'hex') AS huella
 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
 WHERE NOT t.tgisinternal AND c.relnamespace='public'::regnamespace
 AND c.relname IN ('productos','solicitudes_contacto','movimientos_inventario')
), diferencias AS (
 SELECT tabla,nombre,p.modo AS antes,a.modo AS ahora,p.huella AS previa,a.huella AS nueva
 FROM previos p FULL JOIN actuales a USING(tabla,nombre)
 WHERE (p.modo,p.huella) IS DISTINCT FROM (a.modo,a.huella)
),
-- Mismo criterio de reserva abierta y anomalías de la inspección final D.
reservas AS (
 -- Reproducir el cálculo capturado de ped01_comprometido sin ejecutar una RPC mutable.
 SELECT (SELECT coalesce(sum(CASE WHEN m.tipo='reserva' THEN m.cantidad ELSE -m.cantidad END),0)
         FROM public.movimientos_inventario m WHERE m.id_producto=r.id_producto
         AND m.id_reserva=r.id_reserva) AS saldo,
 p.estado_pedido AS estado,d.id_detalle IS NULL AS sin_detalle,
 (SELECT count(*) FROM public.movimientos_inventario m
   WHERE m.id_producto=r.id_producto AND m.id_reserva=r.id_reserva AND m.tipo='reserva') AS aperturas
 FROM private.reservas_pedido r LEFT JOIN public.pedidos p USING(id_pedido)
 LEFT JOIN public.detalles_pedido d ON d.id_detalle=r.id_detalle
 AND d.id_pedido=r.id_pedido AND d.id_producto=r.id_producto
), inventario AS (
 SELECT p.cantidad_disponible AS cantidad,p.unidad_medida AS unidad,m.saldo_posterior AS saldo,
 m.id_movimiento IS NULL AS sin_libro, lower(btrim(f.nombre_fase)) AS fase
 FROM public.productos p LEFT JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
 LEFT JOIN LATERAL (SELECT id_movimiento,saldo_posterior FROM public.movimientos_inventario
 WHERE id_producto=p.id_producto ORDER BY id_movimiento DESC LIMIT 1) m ON true
),
-- Detectar tareas ausentes o duplicadas sin invocar sus funciones ni leer mensajes.
tareas(nombre,patron,horario) AS (VALUES
 ('agro_fase024_evaluacion_periodica','fase024_ejecutar_programado','0 5,11,17,23 * * *'),
 ('agro_fase025_despacho_push','fase052_despachar_push_programado','*/2 * * * *')
), trabajos AS (
 SELECT t.nombre,t.horario,count(j.jobid) AS encontrados,
 count(*) FILTER (WHERE j.active AND j.jobname=t.nombre AND j.schedule=t.horario
 AND strpos(lower(j.command),t.patron)>0) AS activos_esperados,
 max(u.start_time) AS ultimo_inicio, max(u.status) AS ultimo_estado
 FROM tareas t LEFT JOIN cron.job j ON j.jobname=t.nombre OR strpos(lower(j.command),t.patron)>0
 LEFT JOIN LATERAL (SELECT start_time,status FROM cron.job_run_details
 WHERE jobid=j.jobid ORDER BY runid DESC LIMIT 1) u ON true
 GROUP BY t.nombre,t.horario
)
-- Una fila por bloque para exportar en CSV desde el editor SQL o psql.
SELECT '01_historial' AS seccion,jsonb_build_object('captura',transaction_timestamp(),
 'total',count(*),'ultima',max(version),'huella_md5',md5(string_agg(version||':'||nombre,'|' ORDER BY version)),
 'cambios',coalesce((SELECT jsonb_agg(c ORDER BY version) FROM cambios c),'[]'::jsonb),
 'libres',(SELECT jsonb_object_agg(version,NOT EXISTS(SELECT FROM actual a WHERE a.version=v.version)) FROM candidatas v),
 'objetos_previos',jsonb_build_array(to_regclass('private.fase073_control'),to_regclass('private.org03_control'),
 to_regprocedure('public.agro_contexto_consulta(uuid)'),to_regclass('private.fase073_mapa'),
 to_regclass('private.org03_lotes')), 'dependencias',jsonb_build_array(
 to_regclass('private.fase021_reglas'),to_regclass('private.fase023_propuestas'),
 to_regclass('public.productos_referencia'),to_regclass('public.fotografias_producto'),
 to_regclass('public.ubicaciones_productores_publicas'),
 to_regclass('public.solicitudes_contacto_unica_pendiente_idx'),
 to_regprocedure('private.fase023_evaluar_producto(date,uuid)'))) AS detalle FROM actual
UNION ALL SELECT '02_funciones',jsonb_agg(to_jsonb(f)||jsonb_build_object('coincide',huella IS NOT DISTINCT FROM esperado) ORDER BY firma) FROM funciones f
UNION ALL SELECT '03_triggers_vista',jsonb_build_object('total',(SELECT count(*) FROM actuales),
 'diferencias',coalesce((SELECT jsonb_agg(d ORDER BY tabla,nombre) FROM diferencias d),'[]'::jsonb),
 'vista_igual',encode(sha256(convert_to(replace(pg_get_viewdef(to_regclass('public.chat03_tarjetas_solicitud'),true),E'\r\n',E'\n'),'UTF8')),'hex')='ec63c32910a08d09311132a4637d0ec22c1638d7a201372925d0143b3c9f565a')
UNION ALL SELECT '04_inventario',jsonb_agg(i ORDER BY fase,unidad) FROM (
 SELECT fase,unidad,count(*) AS productos,sum(cantidad) AS cantidad,sum(saldo) AS saldo_libro,
 count(*) FILTER(WHERE sin_libro) AS sin_libro,
 count(*) FILTER(WHERE saldo<0 OR cantidad<0) AS negativos,
 count(*) FILTER(WHERE NOT sin_libro AND fase IN ('venta directa','canales alternativos')
 AND cantidad IS DISTINCT FROM saldo) AS revisar_saldo FROM inventario GROUP BY fase,unidad) i
UNION ALL SELECT '05_comercio',jsonb_build_object(
 'controles',(SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales),
 'pedidos',(SELECT jsonb_object_agg(estado,n) FROM (SELECT coalesce(estado_pedido,'(nulo)') estado,count(*) n FROM public.pedidos GROUP BY 1) q),
 'movimientos',(SELECT count(*) FROM public.movimientos_inventario),
 'reservas',count(*),'abiertas',count(*) FILTER(WHERE saldo>0),
 'anomalias',count(*) FILTER(WHERE saldo IS NULL OR saldo<0 OR aperturas<>1 OR estado IS NULL OR sin_detalle
 OR (saldo=0) IS DISTINCT FROM (estado IN ('entregado','cancelado')))) FROM reservas
UNION ALL SELECT '06_cron',jsonb_agg(t ORDER BY nombre) FROM trabajos t
ORDER BY 1;
ROLLBACK;
