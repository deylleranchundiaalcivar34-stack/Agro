-- FASE-02.2: Cosecha real del productor y administración de periodos comerciales.
-- Extiende FASE-02.1 sin cargar valores agrícolas ni modificar fases existentes.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

DO $preflight$
BEGIN
  IF pg_catalog.to_regclass('private.fase021_reglas') IS NULL
     OR pg_catalog.to_regclass('private.fase021_cosechas') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.categorias_agricolas') IS NULL
     OR pg_catalog.to_regclass('public.fases_comercializacion') IS NULL
     OR pg_catalog.to_regprocedure('private.has_role(text)') IS NULL THEN
    RAISE EXCEPTION 'FASE-02.2 requiere FASE-02.1 y el esquema base instalados.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- La proyección vigente se conserva. Una revisión impide sobrescribir correcciones concurrentes.
ALTER TABLE private.fase021_cosechas ADD COLUMN revision integer NOT NULL DEFAULT 1 CHECK (revision > 0);

-- Asiento privado único de recibos idempotentes y auditoría (sin rutas de edición de clientes).
CREATE TABLE private.fase022_operaciones (
  id_actor uuid NOT NULL,
  clave_operacion uuid NOT NULL,
  operacion text NOT NULL CHECK (operacion IN ('cosecha', 'periodos')),
  registrado_en timestamptz NOT NULL DEFAULT statement_timestamp(),
  argumentos jsonb NOT NULL,
  anterior jsonb,
  resultado jsonb NOT NULL,
  PRIMARY KEY (id_actor, clave_operacion)
);
ALTER TABLE private.fase022_operaciones ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.fase022_operaciones FROM PUBLIC, anon, authenticated,
  authenticator, service_role, agro_direct_sale_executor;

-- Serializar reintentos del mismo actor antes de leer el recibo, incluso entre productos.
CREATE FUNCTION private.fase022_recibo(p_actor uuid, p_clave uuid, p_operacion text, p_argumentos jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $fn$
DECLARE
  previo private.fase022_operaciones%ROWTYPE;
BEGIN
  IF p_clave IS NULL THEN
    RAISE EXCEPTION 'Se requiere una clave de operación' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_actor::text || ':' || p_clave::text, 0));
  SELECT * INTO previo FROM private.fase022_operaciones
    WHERE id_actor = p_actor AND clave_operacion = p_clave;
  IF FOUND AND (previo.operacion <> p_operacion OR previo.argumentos IS DISTINCT FROM p_argumentos) THEN
    RAISE EXCEPTION 'Clave reutilizada con otra operación' USING ERRCODE = '22023';
  END IF;
  RETURN previo.resultado;
END;
$fn$;
REVOKE ALL ON FUNCTION private.fase022_recibo(uuid, uuid, text, jsonb)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

-- Recuperar la revisión actual aunque la respuesta de una escritura anterior se haya perdido.
CREATE FUNCTION public.agro_consultar_cosecha(p_producto uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  ficha jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  SELECT coalesce(to_jsonb(c), jsonb_build_object('id_producto', p.id_producto, 'revision', 0))
    INTO ficha FROM public.productos p LEFT JOIN private.fase021_cosechas c
      ON c.id_producto = p.id_producto AND c.confirmado_por = actor
    WHERE p.id_producto = p_producto AND p.id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  RETURN ficha;
END;
$fn$;

-- Registrar el hecho físico en Preventa o después de entrar en una fase comercial.
CREATE FUNCTION public.agro_confirmar_cosecha(
  p_producto uuid, p_fecha_real date, p_clave uuid, p_revision_esperada integer DEFAULT 0,
  p_motivo text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  hoy date := (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  motivo text := nullif(btrim(p_motivo, E' \t\n\r'), '');
  args jsonb := jsonb_build_object('producto', p_producto, 'fecha_real', p_fecha_real,
    'revision_esperada', p_revision_esperada, 'motivo', motivo);
  fase text;
  previa private.fase021_cosechas%ROWTYPE;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  -- El bloqueo del producto comparte el orden de las transiciones y PED-01.
  SELECT lower(btrim(f.nombre_fase)) INTO fase FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    WHERE p.id_producto = p_producto AND p.id_productor = actor FOR UPDATE OF p;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  respuesta := private.fase022_recibo(actor, p_clave, 'cosecha', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;
  IF fase IS NULL OR fase NOT IN ('preventa', 'venta directa', 'canales alternativos') THEN
    RAISE EXCEPTION 'Fase no apta para registrar cosecha' USING ERRCODE = '23514';
  END IF;
  IF p_fecha_real IS NULL OR NOT isfinite(p_fecha_real) OR p_fecha_real > hoy
    OR p_revision_esperada IS NULL OR p_revision_esperada < 0 OR length(motivo) > 500 THEN
    RAISE EXCEPTION 'Fecha, revisión o motivo inválidos' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO previa FROM private.fase021_cosechas WHERE id_producto = p_producto FOR UPDATE;
  IF FOUND AND previa.confirmado_por <> actor THEN
    RAISE EXCEPTION 'Revisar titularidad de la cosecha' USING ERRCODE = '42501';
  END IF;
  IF coalesce(previa.revision, 0) <> p_revision_esperada THEN
    RAISE EXCEPTION 'Consultar la revisión vigente de la cosecha' USING ERRCODE = '40001';
  END IF;
  IF previa.revision IS NULL THEN
    INSERT INTO private.fase021_cosechas AS c(id_producto, confirmado_por, fecha_real_cosecha)
      VALUES (p_producto, actor, p_fecha_real) RETURNING to_jsonb(c) INTO respuesta;
  ELSE
    IF previa.fecha_real_cosecha = p_fecha_real OR motivo IS NULL OR motivo !~ '[^[:space:]]' THEN
      RAISE EXCEPTION 'La corrección requiere otra fecha y una justificación' USING ERRCODE = '22023';
    END IF;
    UPDATE private.fase021_cosechas AS c SET fecha_real_cosecha = p_fecha_real,
      confirmado_por = actor, confirmado_en = statement_timestamp(), revision = c.revision + 1
      WHERE c.id_producto = p_producto RETURNING to_jsonb(c) INTO respuesta;
  END IF;
  INSERT INTO private.fase022_operaciones(id_actor, clave_operacion, operacion, argumentos, anterior, resultado)
    VALUES (actor, p_clave, 'cosecha', args, CASE WHEN previa.revision IS NOT NULL THEN to_jsonb(previa) END, respuesta);
  RETURN respuesta;
END;
$fn$;

-- Administración exclusiva de periodos comerciales (separada de fechas de caducidad).
CREATE FUNCTION public.agro_admin_configurar_periodos(
  p_clave uuid, p_desde date, p_dias_venta_directa integer, p_dias_canales_alternativos integer,
  p_producto uuid DEFAULT NULL, p_categoria integer DEFAULT NULL,
  p_regla_esperada bigint DEFAULT NULL, p_retirar boolean DEFAULT false
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  total bigint := p_dias_venta_directa::bigint + p_dias_canales_alternativos;
  args jsonb := jsonb_build_object('producto', p_producto, 'categoria', p_categoria, 'desde', p_desde,
    'venta', p_dias_venta_directa, 'alternativos', p_dias_canales_alternativos,
    'regla_esperada', p_regla_esperada, 'retirar', p_retirar);
  anterior private.fase021_reglas%ROWTYPE;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere administrador' USING ERRCODE = '42501';
  END IF;
  IF num_nonnulls(p_producto, p_categoria) <> 1 OR p_desde IS NULL OR NOT isfinite(p_desde)
    OR p_retirar IS NULL OR (p_retirar AND (p_regla_esperada IS NULL OR total IS NOT NULL
      OR num_nonnulls(p_dias_venta_directa, p_dias_canales_alternativos) <> 0))
    OR (NOT p_retirar AND (total IS NULL OR total NOT BETWEEN 1 AND 2147483647
      OR p_dias_venta_directa < 0 OR p_dias_canales_alternativos < 0)) THEN
    RAISE EXCEPTION 'Ámbito, vigencia o periodos inválidos' USING ERRCODE = '22023';
  END IF;
  -- Bloquear el ámbito antes de comprobar el identificador que vio el administrador.
  IF p_producto IS NOT NULL THEN
    PERFORM 1 FROM public.productos WHERE id_producto = p_producto FOR UPDATE;
  ELSE
    PERFORM 1 FROM public.categorias_agricolas WHERE id_categoria = p_categoria FOR UPDATE;
  END IF;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Ámbito inexistente' USING ERRCODE = '22023';
  END IF;
  respuesta := private.fase022_recibo(actor, p_clave, 'periodos', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;
  SELECT * INTO anterior FROM private.fase021_reglas
    WHERE vigente_desde = p_desde AND (id_producto = p_producto OR id_categoria = p_categoria) FOR UPDATE;
  IF anterior.id_regla IS DISTINCT FROM p_regla_esperada THEN
    RAISE EXCEPTION 'Consultar la versión vigente de la regla' USING ERRCODE = '40001';
  END IF;
  -- Reemplazar únicamente la versión elegida. Un identificador nuevo invalida ediciones antiguas.
  IF anterior.id_regla IS NOT NULL THEN
    DELETE FROM private.fase021_reglas WHERE id_regla = anterior.id_regla;
  END IF;
  IF p_retirar THEN
    respuesta := jsonb_build_object('retirada', anterior.id_regla);
  ELSE
    INSERT INTO private.fase021_reglas AS r(id_producto, id_categoria, vigente_desde,
      dias_alternativos, dias_revision_organica)
    VALUES (p_producto, p_categoria, p_desde, p_dias_venta_directa, total::integer)
    RETURNING to_jsonb(r) INTO respuesta;
  END IF;
  INSERT INTO private.fase022_operaciones(id_actor, clave_operacion, operacion, argumentos, anterior, resultado)
    VALUES (actor, p_clave, 'periodos', args, CASE WHEN anterior.id_regla IS NOT NULL THEN to_jsonb(anterior) END, respuesta);
  RETURN respuesta;
END;
$fn$;

-- Mostrar el calendario completo de un único ámbito, incluidas las versiones futuras.
CREATE FUNCTION public.agro_admin_listar_periodos(p_producto uuid DEFAULT NULL, p_categoria integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere administrador' USING ERRCODE = '42501';
  END IF;
  IF num_nonnulls(p_producto, p_categoria) <> 1 THEN
    RAISE EXCEPTION 'Indicar producto o categoría' USING ERRCODE = '22023';
  END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id_regla', r.id_regla,
    'vigente_desde', r.vigente_desde, 'dias_venta_directa', r.dias_alternativos,
    'dias_canales_alternativos', r.dias_revision_organica - r.dias_alternativos)
    ORDER BY r.vigente_desde DESC), '[]'::jsonb)
    FROM private.fase021_reglas r WHERE r.id_producto = p_producto OR r.id_categoria = p_categoria);
END;
$fn$;

REVOKE ALL ON FUNCTION public.agro_consultar_cosecha(uuid),
  public.agro_confirmar_cosecha(uuid, date, uuid, integer, text),
  public.agro_admin_configurar_periodos(uuid, date, integer, integer, uuid, integer, bigint, boolean),
  public.agro_admin_listar_periodos(uuid, integer)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_consultar_cosecha(uuid),
  public.agro_confirmar_cosecha(uuid, date, uuid, integer, text),
  public.agro_admin_configurar_periodos(uuid, date, integer, integer, uuid, integer, bigint, boolean),
  public.agro_admin_listar_periodos(uuid, integer) TO authenticated;

COMMIT;
