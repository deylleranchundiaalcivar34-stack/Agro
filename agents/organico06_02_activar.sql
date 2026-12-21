-- ORG-06 · Primera activación global. Solo después de OK_PREVIA y Bloque A aprobado.
-- Requiere autorización expresa. Cambiar solo la confirmación en una copia de ejecución.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';
DO $control$
DECLARE
  confirmacion CONSTANT text := 'PENDIENTE';
  anterior boolean;
  evento_previo bigint;
  alertas text;
BEGIN
  IF confirmacion <> 'ACTIVAR_SOLO_ORG03' THEN
    RAISE EXCEPTION 'Falta confirmación expresa';
  END IF;
  -- Serializar cambios del único control y evitar eventos duplicados.
  SELECT habilitada INTO STRICT anterior FROM private.org03_control WHERE id IS TRUE FOR UPDATE;
  IF anterior IS true THEN
    RAISE NOTICE 'Control ya en el estado solicitado. Sin cambios.';
    RETURN;
  END IF;
  -- Volver a comprobar todos los requisitos de primera activación bajo la misma instantánea.
  PERFORM 1 FROM private.fase073_control WHERE id FOR SHARE;
  PERFORM 1 FROM private.agro_operaciones_comerciales ORDER BY operacion FOR SHARE;
  -- Registro conocido y permisos efectivos de la superficie pública.
WITH firmas(firma) AS (VALUES
 ('public.agro_consultar_mi_disponibilidad_organica(uuid)'),
 ('public.agro_conciliar_organico_historico(uuid,uuid,bigint,numeric)'),
 ('public.agro_ofrecer_organico(uuid,uuid,bigint)'),
 ('public.agro_retirar_oferta_organica(uuid,uuid,bigint)'),
 ('public.agro_listar_ofertas_organicas(uuid,integer)'),
 ('public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)'),
 ('public.agro_contexto_consulta(uuid)')
), rpc AS (
 SELECT f.firma, (p.oid IS NOT NULL AND p.prosecdef
  AND p.proconfig && ARRAY['search_path=""','search_path=']
  AND has_function_privilege('authenticated',p.oid,'EXECUTE')
  AND NOT has_function_privilege('anon',p.oid,'EXECUTE')
  AND NOT has_function_privilege('service_role',p.oid,'EXECUTE')
  AND NOT EXISTS (SELECT FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                  WHERE a.grantee=0 AND a.privilege_type='EXECUTE')) IS TRUE AS ok
 FROM firmas f LEFT JOIN pg_proc p ON p.oid=to_regprocedure(f.firma)
), tablas AS (
 SELECT c.relname, c.relrowsecurity AND NOT EXISTS (
  SELECT FROM (VALUES ('anon'),('authenticated'),('service_role')) r(rol)
  WHERE has_table_privilege(r.rol,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
     OR has_any_column_privilege(r.rol,c.oid,'SELECT,INSERT,UPDATE,REFERENCES')
 ) AS ok FROM pg_class c WHERE c.relnamespace='private'::regnamespace
 AND c.relname IN ('org03_control','org03_lotes','org03_historia','org03_recibos')
), internas(firma) AS (VALUES
 ('private.org03_auditar_control()'),('private.org03_habilitada()'),('private.org03_proteger()'),
 ('private.org04_validar()'),('private.notify_contact_request()'),
 ('private.org03_operar(uuid,text,uuid,bigint,numeric)'),('private.org03_saldo(public.productos)'),
 ('private.org03_libre(uuid)'),('private.org03_requerir_activa()'),
 ('private.org04_enviar(uuid,uuid,numeric,text,text)'),('private.org04_ciclo(public.productos)'),
 ('private.neg01_contexto(uuid)')
), protecciones(tabla,nombre) AS (VALUES
 ('public.productos','agro_impedir_venta_organica'),('public.productos','org03_proteger'),
 ('public.solicitudes_contacto','org04_validar'),('public.solicitudes_contacto','agro_inventario_validar_solicitud'),
 ('private.org03_control','org03_control_auditoria')
), disparadores AS (
 SELECT x.nombre,t.oid IS NOT NULL AND t.tgenabled='O' AND
 (x.nombre<>'agro_inventario_validar_solicitud' OR pg_get_triggerdef(t.oid,true) LIKE '%WHEN%comercial%') AS ok
 FROM protecciones x LEFT JOIN pg_trigger t ON t.tgrelid=to_regclass(x.tabla) AND t.tgname=x.nombre
),
-- No atribuir a la consulta orgánica los pedidos de otra solicitud de una sala mixta.
consultas AS (SELECT id_solicitud,estado_solicitud FROM public.solicitudes_contacto WHERE contexto='organico'),
vinculos AS (
 SELECT count(DISTINCT n.id_negociacion) negociaciones,count(DISTINCT p.id_pedido) pedidos,
 count(DISTINCT r.id_reserva) reservas
 FROM consultas s JOIN private.negociaciones_comerciales n USING(id_solicitud)
 LEFT JOIN public.pedidos p ON p.id_negociacion=n.id_negociacion
 LEFT JOIN private.reservas_pedido r ON r.id_pedido=p.id_pedido
), organicos AS (
 SELECT p.id_producto,p.estado_publicacion,p.cantidad_disponible,p.unidad_medida
 FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
 WHERE lower(btrim(f.nombre_fase))='aprovechamiento orgánico'
), resumen AS (
 SELECT count(*) productos, count(*) FILTER(WHERE estado_publicacion IS DISTINCT FROM false) publicados,
 count(*) FILTER(WHERE EXISTS (SELECT FROM private.reservas_pedido r WHERE r.id_producto=o.id_producto
 AND private.ped01_comprometido(o.id_producto,r.id_reserva)>0)) con_reserva,
 md5(coalesce(string_agg(o.id_producto::text||':'||coalesce(o.cantidad_disponible::text,'?')||':'||
 coalesce(o.unidad_medida::text,'?'),'|' ORDER BY o.id_producto),'')) huella_stock FROM organicos o
), controles AS (
 SELECT (SELECT habilitada FROM private.fase073_control WHERE id) fase073,
 (SELECT habilitada FROM private.org03_control WHERE id) org03,
 (SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales) comerciales,
 (SELECT habilitada AND fallos_consecutivos=0 FROM private.fase024_configuracion WHERE id) evaluador,
 (SELECT count(*)=2 AND count(DISTINCT jobname)=2 AND bool_and(active) FROM cron.job
 WHERE jobname IN ('agro_fase024_evaluacion_periodica','agro_fase025_despacho_push')) cron
), pruebas(nombre,ok,detalle) AS (
 SELECT '01_registro',count(*)=69 AND count(DISTINCT version::text)=69
 AND max(version::text)='20261220050000'
 AND count(*) FILTER(WHERE version::text<='20261218000005')=64
 AND md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version)
 FILTER(WHERE version::text<='20261218000005'))='91ed275c37adf1b6e1d72e0c5d36daf1'
 AND count(*) FILTER(WHERE version::text<='20261219000003')=67
 AND md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version)
 FILTER(WHERE version::text<='20261219000003'))='b42fc1eade6c74756dd1d010b783b73d'
 AND count(*) FILTER(WHERE (version::text,name::text) IN (
 ('20261219000001','fase073_tipos_agricolas_relojes'),
 ('20261219000002','org03_ofertas_aprovechamiento_organico'),
 ('20261219000003','org04_chat_consultas_organicas')))=3
 AND count(*) FILTER(WHERE (version::text,coalesce(name::text,''))=('20261220045051','comp01_contraofertas_versionadas'))=1
 AND count(*) FILTER(WHERE version::text<='20261220045051')=68
 AND md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version)
 FILTER(WHERE version::text<='20261220045051'))='8b262902c2ef9c8b22c898818c83bfdd'
 AND count(*) FILTER(WHERE (version::text,coalesce(name::text,''))=('20261220050000','ped01_compatibilidad_contraofertas_comp01'))=1
 AND md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version))='e6b6c344a8249eff07755ae64296166d',
 jsonb_build_object(
  'total',count(*),'ultima',max(version),
  'h64',md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version) FILTER(WHERE version::text<='20261218000005')),
  'h67',md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version) FILTER(WHERE version::text<='20261219000003')),
  'h68',md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version) FILTER(WHERE version::text<='20261220045051')),
  'h69',md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version))
 ) FROM supabase_migrations.schema_migrations
 UNION ALL SELECT '02_controles',fase073 AND org03 IS false AND evaluador AND cron
 AND comerciales @> '{"inventario":true,"ventas_externas":true,"confirmar_pedidos":true}'::jsonb,to_jsonb(c) FROM controles c
 UNION ALL SELECT '03_rpc',count(*)=7 AND bool_and(ok),jsonb_object_agg(firma,ok) FROM rpc
 UNION ALL SELECT '04_rls',count(*)=4 AND bool_and(ok),jsonb_object_agg(relname,ok) FROM tablas
 UNION ALL SELECT '05_internas',bool_and((to_regprocedure(firma) IS NOT NULL AND NOT EXISTS (
 SELECT FROM (VALUES ('anon'),('authenticated'),('service_role')) r(rol)
 WHERE has_function_privilege(r.rol,to_regprocedure(firma),'EXECUTE'))) IS TRUE),
 jsonb_build_object('firmas',count(*)) FROM internas
 UNION ALL SELECT '06_triggers',count(*)=5 AND bool_and(ok),jsonb_object_agg(nombre,ok) FROM disparadores
 UNION ALL SELECT '07_catalogo',publicados=0 AND con_reserva=0 AND productos>0
 AND (SELECT proargnames[3:8]=ARRAY['id_producto','nombre','fotografia','cantidad','unidad','zona']
 AND cardinality(proargnames)=8 FROM pg_proc WHERE oid=to_regprocedure('public.agro_listar_ofertas_organicas(uuid,integer)')),to_jsonb(o) FROM resumen o
 UNION ALL SELECT '08_chat',EXISTS (SELECT FROM pg_class c WHERE c.oid=to_regclass('public.chat03_tarjetas_solicitud')
 AND 'security_invoker=true'=ANY(c.reloptions) AND has_table_privilege('authenticated',c.oid,'SELECT')
 AND NOT has_table_privilege('anon',c.oid,'SELECT'))
 AND (SELECT relrowsecurity FROM pg_class WHERE oid='public.solicitudes_contacto'::regclass)
 AND (SELECT prosrc LIKE '%s.contexto = ''comercial''%' FROM pg_proc WHERE oid=to_regprocedure('private.neg01_contexto(uuid)'))
 AND to_regclass('public.org04_pendiente_comercial') IS NOT NULL
 AND to_regclass('public.org04_consulta_vigente') IS NOT NULL
 AND NOT EXISTS (SELECT FROM public.solicitudes_contacto WHERE contexto IS NULL OR contexto NOT IN ('organico','comercial')),
 jsonb_build_object('organicas',(SELECT count(*) FROM consultas),'aceptadas',(SELECT count(*) FROM consultas WHERE estado_solicitud='aceptada'))
 UNION ALL SELECT '09_aislamiento',negociaciones=0 AND pedidos=0 AND reservas=0,to_jsonb(v) FROM vinculos v
 UNION ALL SELECT '10_historico',count(*) FILTER(WHERE historico AND unidad='lb' AND registrada=5
 AND confirmada IS NULL AND NOT activa)=1 AND NOT bool_or(activa OR (historico AND confirmada IS NOT NULL)),
 jsonb_build_object('historicos',count(*) FILTER(WHERE historico),'activas',count(*) FILTER(WHERE activa),
 'recibos',(SELECT count(*) FROM private.org03_recibos)) FROM private.org03_lotes
 UNION ALL SELECT '11_inicio',NOT EXISTS (SELECT FROM consultas) AND NOT EXISTS (SELECT FROM private.org03_recibos),
 jsonb_build_object('consultas_previas',(SELECT count(*) FROM consultas))
)
  SELECT string_agg(nombre,', ' ORDER BY nombre) INTO alertas FROM pruebas WHERE ok IS NOT TRUE;
  IF alertas IS NOT NULL THEN RAISE EXCEPTION 'Precondiciones fallidas: %',alertas; END IF;
  SELECT coalesce(max(evento),0) INTO evento_previo FROM private.org03_historia;
  UPDATE private.org03_control SET habilitada=true,actualizado_en=statement_timestamp(),actualizado_por=auth.uid()
  WHERE id IS TRUE AND habilitada IS false;
  IF NOT FOUND OR NOT EXISTS (SELECT FROM private.org03_control WHERE id AND habilitada IS true)
     OR NOT EXISTS (SELECT FROM private.org03_historia WHERE evento>evento_previo
       AND entidad='org03_control' AND operacion='UPDATE' AND posterior->>'habilitada'='true') THEN
    RAISE EXCEPTION 'No se confirmó el cambio auditado de ORG03';
  END IF;
END;
$control$;
-- Leer el estado resultante sin cambiar FASE073, comercio ni programación.
SELECT habilitada AS org03, actualizado_en FROM private.org03_control WHERE id;
COMMIT;
