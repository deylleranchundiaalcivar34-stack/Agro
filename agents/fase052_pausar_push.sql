-- AGRO+ · FASE-05.2: Pausa segura y no destructiva del despacho push.
-- Mantiene activo pg_cron de evaluación (agro_fase024_evaluacion_periodica), conserva avisos internos,
-- historial, propuestas y controles comerciales, y detiene únicamente el transporte push.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '30s';

DO $pausa$
DECLARE
  v_sync jsonb;
  v_restantes integer := 0;
BEGIN
  UPDATE private.fase025_push_config
  SET habilitado = false,
      actualizado_en = pg_catalog.statement_timestamp()
  WHERE id IS TRUE;

  UPDATE private.fase025_cola_push
  SET estado = 'pendiente_configuracion_remota',
      reservado_hasta = NULL
  WHERE estado = 'pendiente_envio';

  v_sync := private.fase052_sincronizar_pg_cron();

  IF pg_catalog.to_regclass('cron.job') IS NOT NULL THEN
    SELECT count(*) INTO v_restantes
    FROM cron.job
    WHERE jobname = 'agro_fase025_despacho_push' OR command ILIKE '%fase052_despachar_push_programado%';
    IF v_restantes <> 0 THEN
      RAISE EXCEPTION 'No se pudo retirar agro_fase025_despacho_push.' USING ERRCODE = '55000';
    END IF;
  END IF;
END;
$pausa$;

SELECT
  c.habilitado AS push_habilitado,
  (SELECT count(*) FROM private.fase025_notificaciones WHERE estado_aviso = 'activo') AS avisos_internos_activos,
  (SELECT count(*) FROM private.fase025_cola_push WHERE estado = 'pendiente_configuracion_remota') AS cola_en_pausa,
  (SELECT count(*) FROM private.fase025_cola_push WHERE estado = 'enviado') AS cola_enviados_preservados,
  (SELECT pg_catalog.jsonb_object_agg(operacion, habilitada) FROM private.agro_operaciones_comerciales) AS controles_comerciales
FROM private.fase025_push_config c
WHERE c.id IS TRUE;

COMMIT;
