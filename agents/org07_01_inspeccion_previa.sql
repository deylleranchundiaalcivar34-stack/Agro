-- FASE-07.6 + ORG-07 · Inspección previa READ ONLY sobre línea base de 69 migraciones.
-- Verifica que 20261221000001 y 20261221000002 no colisionen y que FASE073 + ORG03 + comercio estén activos.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

WITH registro AS (
  SELECT
    count(*) AS total,
    count(DISTINCT version::text) AS distintas,
    max(version::text) AS ultima,
    md5(string_agg(version::text || ':' || coalesce(name::text, ''), '|' ORDER BY version)) AS h69,
    bool_or(version::text IN ('20261221000001', '20261221000002')) AS versiones_ocupadas
  FROM supabase_migrations.schema_migrations
),
colisiones AS (
  SELECT count(*) AS objetos
  FROM (VALUES
    ('private.org07_control'),
    ('private.org07_entregas'),
    ('private.org07_eventos'),
    ('public.org07_actualizaciones')
  ) t(nombre)
  WHERE to_regclass(t.nombre) IS NOT NULL
  UNION ALL
  SELECT count(*)
  FROM (VALUES
    ('public.agro_consultar_fecha_cosecha_publica(uuid)'),
    ('public.agro_organico_entrega_operar(text,uuid,uuid,bigint,numeric,text)'),
    ('public.agro_listar_entregas_organicas(uuid,uuid)'),
    ('private.org07_habilitada()'),
    ('private.org07_requerir_activa()'),
    ('private.org07_proyectar_entrega(private.org07_entregas,text,numeric,boolean)')
  ) f(firma)
  WHERE to_regprocedure(f.firma) IS NOT NULL
),
controles AS (
  SELECT
    (SELECT habilitada FROM private.fase073_control WHERE id) AS fase073,
    (SELECT habilitada FROM private.org03_control WHERE id) AS org03,
    (SELECT count(*) = 3 AND bool_and(habilitada) FROM private.agro_operaciones_comerciales
      WHERE operacion IN ('inventario', 'ventas_externas', 'confirmar_pedidos')) AS comercios,
    (SELECT habilitada AND fallos_consecutivos = 0 FROM private.fase024_configuracion WHERE id) AS evaluador,
    (SELECT count(*) = 2 AND bool_and(active) FROM cron.job
      WHERE jobname IN ('agro_fase024_evaluacion_periodica', 'agro_fase025_despacho_push')) AS cron
),
pruebas(nombre, ok, detalle) AS (
  SELECT
    '01_linea_base_69',
    r.total = 69 AND r.distintas = 69 AND r.ultima = '20261220050000'
      AND r.h69 = 'e6b6c344a8249eff07755ae64296166d' AND NOT coalesce(r.versiones_ocupadas, false),
    jsonb_build_object('total', r.total, 'ultima', r.ultima, 'h69', r.h69, 'versiones_ocupadas', r.versiones_ocupadas)
  FROM registro r
  UNION ALL
  SELECT
    '02_objetos_libres',
    (SELECT sum(objetos) = 0 FROM colisiones),
    jsonb_build_object('colisiones', (SELECT sum(objetos) FROM colisiones))
  UNION ALL
  SELECT
    '03_controles_previos',
    c.fase073 IS TRUE AND c.org03 IS TRUE AND c.comercios IS TRUE AND c.evaluador IS TRUE AND c.cron IS TRUE,
    to_jsonb(c)
  FROM controles c
  UNION ALL
  SELECT
    '04_lotes_y_reservas',
    (SELECT count(*) FILTER (WHERE EXISTS (
      SELECT 1 FROM private.reservas_pedido rp
      WHERE rp.id_producto = p.id_producto AND private.ped01_comprometido(p.id_producto, rp.id_reserva) > 0
    )) = 0
     FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
     WHERE lower(btrim(f.nombre_fase)) = 'aprovechamiento orgánico'),
    jsonb_build_object(
      'lotes_organicos', (SELECT count(*) FROM private.org03_lotes),
      'ofertas_activas', (SELECT count(*) FROM private.org03_lotes WHERE activa),
      'solicitudes_organicas', (SELECT count(*) FROM public.solicitudes_contacto WHERE contexto = 'organico')
    )
)
SELECT '00_RESUMEN_GLOBAL' AS seccion,
  CASE WHEN bool_and(ok) THEN 'OK_PREVIA_ORG07' ELSE 'ALERTA_PREVIA' END AS estado,
  jsonb_build_object('aprobadas', count(*) FILTER (WHERE ok), 'total', count(*)) AS detalle
FROM pruebas
UNION ALL
SELECT nombre, CASE WHEN ok THEN 'OK' ELSE 'ALERTA' END, detalle
FROM pruebas
ORDER BY seccion;

ROLLBACK;
