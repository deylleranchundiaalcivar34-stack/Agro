-- FASE-07.5.5.A — Activación progresiva exclusiva del control FASE073 en servidor.
-- Mantiene private.org03_control.habilitada = false (ORG-03 y ORG-04 apagados).
-- Transaccional, protegido con preflight/postcheck e idempotente.
-- NO modifica fases, cantidades, precios, publicaciones, inventario, reservas, pedidos ni Cron.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  v_total bigint;
  v_ultima text;
  v_prev_count bigint;
  v_prev_md5 text;
  v_f073 boolean;
  v_org03 boolean;
  v_comercio_ok boolean;
  v_cron_ok boolean;
  v_anomalias bigint;
  v_no_comerciales bigint;
BEGIN
  -- 1. Verificar historial completo (67 migraciones, última 20261219000003, 64 previas intactas).
  SELECT count(*), max(version::text) INTO v_total, v_ultima
  FROM supabase_migrations.schema_migrations;

  SELECT count(*), pg_catalog.md5(pg_catalog.string_agg(version::text || ':' || COALESCE(name::text, ''), '|' ORDER BY version::text))
  INTO v_prev_count, v_prev_md5
  FROM supabase_migrations.schema_migrations
  WHERE version::text <= '20261218000005';

  IF v_total < 67 OR v_ultima < '20261219000003'
     OR v_prev_count <> 64 OR v_prev_md5 IS DISTINCT FROM '91ed275c37adf1b6e1d72e0c5d36daf1'
     OR NOT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version::text = '20261219000001')
     OR NOT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version::text = '20261219000002')
     OR NOT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version::text = '20261219000003') THEN
    RAISE EXCEPTION 'Historial de migraciones inconsistente (total=%, ultima=%, prev=%, md5=%).',
      v_total, v_ultima, v_prev_count, v_prev_md5 USING ERRCODE = '55000';
  END IF;

  -- 2. Verificar presencia de controles y exigir que ORG03 permanezca apagado.
  IF pg_catalog.to_regclass('private.fase073_control') IS NULL
     OR pg_catalog.to_regclass('private.org03_control') IS NULL THEN
    RAISE EXCEPTION 'Faltan tablas de control FASE073/ORG03.' USING ERRCODE = '55000';
  END IF;

  SELECT habilitada INTO v_f073 FROM private.fase073_control WHERE id IS TRUE;
  SELECT habilitada INTO v_org03 FROM private.org03_control WHERE id IS TRUE;
  IF v_f073 IS NULL OR v_org03 IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Precondición incumplida (fase073=%, org03=%). ORG03 debe estar en false.',
      v_f073, v_org03 USING ERRCODE = '55000';
  END IF;

  -- 3. Proteger controles comerciales, reservas abiertas, Cron y chat comercial.
  SELECT count(*) = 3 AND bool_and(habilitada) INTO v_comercio_ok
  FROM private.agro_operaciones_comerciales
  WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos');

  SELECT count(*) = 2 INTO v_cron_ok
  FROM cron.job
  WHERE active AND jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push');

  SELECT count(*) INTO v_anomalias
  FROM private.reservas_pedido r
  LEFT JOIN public.pedidos p USING (id_pedido)
  WHERE COALESCE((
    SELECT sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END)
    FROM public.movimientos_inventario m
    WHERE m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
  ), 0) < 0 OR p.estado_pedido IS NULL;

  SELECT count(*) INTO v_no_comerciales
  FROM public.solicitudes_contacto WHERE contexto IS DISTINCT FROM 'comercial';

  IF NOT v_comercio_ok OR NOT v_cron_ok OR v_anomalias > 0 OR v_no_comerciales > 0 THEN
    RAISE EXCEPTION 'Integridad operativa incompleta (comercio=%, cron=%, anomalias=%, no_comerciales=%).',
      v_comercio_ok, v_cron_ok, v_anomalias, v_no_comerciales USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Activación exclusiva e idempotente de FASE073 (registrada por fase073_control_auditoria).
UPDATE private.fase073_control
SET habilitada = true,
    actualizado_en = statement_timestamp()
WHERE id IS TRUE
  AND habilitada IS DISTINCT FROM true;

DO $postcheck$
DECLARE
  v_f073 boolean;
  v_org03 boolean;
BEGIN
  SELECT habilitada INTO STRICT v_f073 FROM private.fase073_control WHERE id IS TRUE;
  SELECT habilitada INTO STRICT v_org03 FROM private.org03_control WHERE id IS TRUE;
  IF v_f073 IS DISTINCT FROM true OR v_org03 IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Estado final inesperado (fase073=%, org03=%).', v_f073, v_org03 USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
