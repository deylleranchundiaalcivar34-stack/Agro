-- AGRO+ · FASE-05.2: Activación segura del despacho push para propuestas de fase.
-- Requisitos previos:
--   1. Edge Function send-push desplegada con AGRO_PHASE_PUSH_INTERNAL_SECRET.
--   2. Secretos en Supabase Vault: agro_fase052_edge_url, agro_fase052_push_hmac_secret (y opcional agro_fase052_gateway_jwt).
--   3. pg_net y pg_cron instaladas y fase052_instalar_despacho_push.sql ejecutado.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $activar$
DECLARE
  v_url text;
  v_secret text;
  v_gateway_jwt text;
  v_controles jsonb;
  v_sync jsonb;
  v_jobs integer := 0;
BEGIN
  IF pg_catalog.to_regnamespace('net') IS NULL
     OR pg_catalog.to_regnamespace('cron') IS NULL
     OR pg_catalog.to_regclass('private.fase025_push_config') IS NULL
     OR pg_catalog.to_regprocedure('private.fase052_sincronizar_pg_cron()') IS NULL THEN
    RAISE EXCEPTION 'Falta pg_net, pg_cron o fase052_instalar_despacho_push.sql.' USING ERRCODE = '55000';
  END IF;

  SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) INTO v_controles
  FROM private.agro_operaciones_comerciales;
  IF v_controles IS DISTINCT FROM '{"inventario":true,"ventas_externas":true,"confirmar_pedidos":false}'::jsonb THEN
    RAISE EXCEPTION 'Controles comerciales inesperados (%). Detener activación push.', v_controles USING ERRCODE = '55000';
  END IF;

  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = ''agro_fase052_edge_url'' LIMIT 1' INTO v_url;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = ''agro_fase052_push_hmac_secret'' LIMIT 1' INTO v_secret;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = ''agro_fase052_gateway_jwt'' LIMIT 1' INTO v_gateway_jwt;

  IF coalesce(v_url, '') !~ '^https://[a-z0-9.-]+/functions/v1/send-push$' THEN
    RAISE EXCEPTION 'Secreto agro_fase052_edge_url faltante o inválido.' USING ERRCODE = '22023';
  END IF;
  IF pg_catalog.char_length(coalesce(v_secret, '')) < 32 THEN
    RAISE EXCEPTION 'Secreto agro_fase052_push_hmac_secret faltante o menor a 32 caracteres.' USING ERRCODE = '22023';
  END IF;
  IF coalesce(v_gateway_jwt, '') !~ '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$' THEN
    RAISE EXCEPTION 'Secreto agro_fase052_gateway_jwt faltante o inválido (send-push tiene verify_jwt=true).' USING ERRCODE = '22023';
  END IF;

  -- Cancelar en cola elementos antiguos que ya fueron resueltos, pospuestos o anulados antes de activar push.
  UPDATE private.fase025_cola_push q
  SET estado = 'cancelado',
      cancelado_en = coalesce(q.cancelado_en, pg_catalog.clock_timestamp()),
      ultimo_error = 'cerrada_antes_de_activar_push'
  FROM private.fase025_notificaciones n, private.fase023_propuestas pr, public.productos p
  WHERE q.id_notificacion = n.id_notificacion
    AND q.id_propuesta = pr.id_propuesta
    AND p.id_producto = pr.id_producto
    AND q.estado = 'pendiente_configuracion_remota'
    AND (pr.estado <> 'pendiente' OR n.estado_aviso <> 'activo' OR p.id_productor IS DISTINCT FROM q.id_productor);

  -- Promover únicamente avisos activos cuya propuesta sigue pendiente y conserva propietario.
  UPDATE private.fase025_cola_push q
  SET estado = 'pendiente_envio'
  FROM private.fase025_notificaciones n, private.fase023_propuestas pr, public.productos p
  WHERE q.id_notificacion = n.id_notificacion
    AND q.id_propuesta = pr.id_propuesta
    AND p.id_producto = pr.id_producto
    AND q.estado = 'pendiente_configuracion_remota'
    AND pr.estado = 'pendiente'
    AND n.estado_aviso = 'activo'
    AND p.id_productor = q.id_productor;

  UPDATE private.fase025_push_config
  SET habilitado = true,
      fallos_consecutivos = 0,
      ultimo_error = NULL,
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id IS TRUE;

  v_sync := private.fase052_sincronizar_pg_cron();
  IF (v_sync ->> 'accion') <> 'programada' THEN
    RAISE EXCEPTION 'No se pudo programar el job push: %', v_sync USING ERRCODE = '55000';
  END IF;

  SELECT count(*) INTO v_jobs FROM cron.job WHERE jobname = 'agro_fase025_despacho_push' AND active IS TRUE;
  IF v_jobs <> 1 THEN
    RAISE EXCEPTION 'Se esperaba 1 trabajo activo agro_fase025_despacho_push y hay %.', v_jobs USING ERRCODE = '55000';
  END IF;
END;
$activar$;

SELECT
  c.habilitado,
  c.cron_expresion,
  j.jobid,
  j.jobname,
  j.schedule,
  j.active,
  (SELECT count(*) FROM private.fase025_cola_push WHERE estado = 'pendiente_envio') AS en_cola_pendientes,
  (SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS controles_comerciales
FROM private.fase025_push_config c
JOIN cron.job j ON j.jobname = c.nombre_tarea
WHERE c.id IS TRUE;

COMMIT;
