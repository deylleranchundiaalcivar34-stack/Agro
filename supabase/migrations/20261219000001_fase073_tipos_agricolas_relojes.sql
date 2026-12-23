-- FASE-07.3: Tipos agrícolas, clasificación de publicaciones y relojes independientes por fase.
-- Instalación pasiva en servidor: private.fase073_control inicia con habilitada = false.
-- Mientras esté desactivada, private.fase021_evaluar conserva exactamente el evaluador FASE-02.1
-- y las seis RPC nuevas rechazan invocaciones con SQLSTATE 55000 (DETAIL: FASE073_DESHABILITADA).
-- No altera trabajos pg_cron, controles comerciales, reservas, pedidos ni inventario.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  v_num_checks integer;
BEGIN
  IF pg_catalog.to_regnamespace('private') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.categorias_agricolas') IS NULL
     OR pg_catalog.to_regclass('public.productos_referencia') IS NULL
     OR pg_catalog.to_regclass('public.alias_producto_referencia') IS NULL
     OR pg_catalog.to_regclass('public.fases_comercializacion') IS NULL
     OR pg_catalog.to_regclass('public.historial_fases_producto') IS NULL
     OR pg_catalog.to_regclass('public.movimientos_inventario') IS NULL
     OR pg_catalog.to_regclass('public.detalles_pedido') IS NULL
     OR pg_catalog.to_regclass('public.pedidos') IS NULL
     OR pg_catalog.to_regclass('private.reservas_pedido') IS NULL
     OR pg_catalog.to_regclass('private.negociaciones_comerciales') IS NULL
     OR pg_catalog.to_regclass('private.fase021_reglas') IS NULL
     OR pg_catalog.to_regclass('private.fase021_cosechas') IS NULL
     OR pg_catalog.to_regclass('private.fase023_propuestas') IS NULL
     OR pg_catalog.to_regprocedure('private.has_role(text)') IS NULL
     OR pg_catalog.to_regprocedure('private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario)') IS NULL
     OR pg_catalog.to_regprocedure('private.ped01_comprometido(uuid,uuid)') IS NULL
     OR pg_catalog.to_regprocedure('private.fase021_evaluar(date,uuid,uuid,integer)') IS NULL
     OR pg_catalog.to_regprocedure('private.fase023_evaluar_producto(date,uuid)') IS NULL THEN
    RAISE EXCEPTION 'FASE-07.3 requiere esquema base, catálogo de referencia, inventario, PED-01 y FASE-02.1..02.3.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('private.fase073_control') IS NOT NULL
     OR pg_catalog.to_regclass('private.fase073_mapa') IS NOT NULL
     OR pg_catalog.to_regclass('private.fase073_clasificacion') IS NOT NULL
     OR pg_catalog.to_regclass('private.fase073_recibos') IS NOT NULL
     OR pg_catalog.to_regclass('private.fase073_historia') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_admin_agrupar_referencia(uuid,bigint,bigint,boolean,bigint)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_clasificar_publicacion(uuid,uuid,bigint,bigint)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_listar_tipos_agricolas(integer)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_admin_configurar_periodos_tipo(uuid,bigint,date,integer,integer,bigint,boolean)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_admin_listar_periodos_tipo(bigint)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_consultar_periodo_publicacion(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'Ya existen objetos de FASE-07.3 instalados en el esquema.'
      USING ERRCODE = '55000';
  END IF;

  SELECT count(*)::integer INTO v_num_checks
  FROM pg_catalog.pg_constraint
  WHERE conrelid = 'private.fase021_reglas'::regclass
    AND contype = 'c'
    AND pg_catalog.pg_get_constraintdef(oid) LIKE '%num_nonnulls(id_producto, id_categoria)%';
  IF v_num_checks <> 1 THEN
    RAISE EXCEPTION 'La tabla private.fase021_reglas debe tener exactamente una restricción num_nonnulls(id_producto, id_categoria) (encontradas: %).', v_num_checks
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Control privado de activación en servidor. Inicia apagado por defecto y nadie externo puede alterarlo.
CREATE TABLE private.fase073_control (
  id boolean PRIMARY KEY DEFAULT true CHECK (id IS TRUE),
  habilitada boolean NOT NULL DEFAULT false,
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  actualizado_por uuid
);
INSERT INTO private.fase073_control (id, habilitada) VALUES (true, false);

-- La referencia canónica se apunta a sí misma. Una variedad conserva su ID y alias.
CREATE TABLE private.fase073_mapa (
  referencia bigint PRIMARY KEY REFERENCES public.productos_referencia(id) ON DELETE RESTRICT,
  tipo bigint NOT NULL REFERENCES private.fase073_mapa(referencia) ON DELETE RESTRICT,
  habilitada boolean NOT NULL,
  revision bigint NOT NULL
);
CREATE INDEX fase073_grupo ON private.fase073_mapa(tipo);

CREATE TABLE private.fase073_clasificacion (
  producto uuid PRIMARY KEY REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  referencia bigint REFERENCES private.fase073_mapa(referencia),
  revision bigint NOT NULL
);
CREATE INDEX fase073_asociados ON private.fase073_clasificacion(referencia);

CREATE TABLE private.fase073_recibos (
  actor uuid NOT NULL,
  clave uuid NOT NULL,
  argumentos jsonb NOT NULL,
  resultado jsonb NOT NULL,
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (actor, clave)
);

CREATE TABLE private.fase073_historia (
  evento bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entidad text NOT NULL,
  operacion text NOT NULL,
  actor uuid,
  anterior jsonb,
  posterior jsonb,
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE private.fase073_control ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase073_mapa ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase073_clasificacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase073_recibos ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.fase073_historia ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.fase073_control, private.fase073_mapa, private.fase073_clasificacion,
  private.fase073_recibos, private.fase073_historia
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE private.fase073_historia_evento_seq
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

-- Ampliar el ámbito sin reescribir identificadores, vigencias ni duraciones anteriores.
ALTER TABLE private.fase021_reglas ADD COLUMN id_tipo bigint REFERENCES private.fase073_mapa(referencia);
DO $reglas$
DECLARE
  nombre name;
BEGIN
  SELECT conname INTO STRICT nombre
  FROM pg_catalog.pg_constraint
  WHERE conrelid = 'private.fase021_reglas'::regclass
    AND contype = 'c'
    AND pg_catalog.pg_get_constraintdef(oid) LIKE '%num_nonnulls(id_producto, id_categoria)%';
  EXECUTE pg_catalog.format('ALTER TABLE private.fase021_reglas DROP CONSTRAINT %I', nombre);
END;
$reglas$;
ALTER TABLE private.fase021_reglas
  ADD CONSTRAINT fase073_ambito CHECK (num_nonnulls(id_producto, id_categoria, id_tipo) = 1),
  ADD UNIQUE (id_tipo, vigente_desde);

INSERT INTO private.fase073_historia (entidad, operacion, posterior)
SELECT 'fase021_reglas', 'BASE', pg_catalog.to_jsonb(r) FROM private.fase021_reglas r;

-- Archivar también los reemplazos efectuados por clientes anteriores y cambios de control.
CREATE FUNCTION private.fase073_auditar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO private.fase073_historia (entidad, operacion, actor, anterior, posterior)
  VALUES (TG_TABLE_NAME, TG_OP, auth.uid(), pg_catalog.to_jsonb(OLD), pg_catalog.to_jsonb(NEW));
  RETURN NULL;
END;
$$;

CREATE TRIGGER fase073_control_auditoria AFTER INSERT OR UPDATE OR DELETE ON private.fase073_control
  FOR EACH ROW EXECUTE FUNCTION private.fase073_auditar();
CREATE TRIGGER fase073_version AFTER INSERT OR UPDATE OR DELETE ON private.fase021_reglas
  FOR EACH ROW EXECUTE FUNCTION private.fase073_auditar();
CREATE TRIGGER fase073_tipo AFTER INSERT OR UPDATE OR DELETE ON private.fase073_mapa
  FOR EACH ROW EXECUTE FUNCTION private.fase073_auditar();
CREATE TRIGGER fase073_asignacion AFTER INSERT OR UPDATE OR DELETE ON private.fase073_clasificacion
  FOR EACH ROW EXECUTE FUNCTION private.fase073_auditar();

-- Una edición antigua conserva la asociación salvo cambio incompatible de categoría o titular.
CREATE FUNCTION private.fase073_coherencia()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF TG_TABLE_NAME = 'productos' THEN
    UPDATE private.fase073_clasificacion
    SET referencia = NULL, revision = revision + 1
    WHERE producto = OLD.id_producto AND referencia IS NOT NULL;
  ELSIF EXISTS (SELECT 1 FROM private.fase073_mapa WHERE referencia = OLD.id) THEN
    RAISE EXCEPTION 'Revisar agrupación antes de cambiar categoría' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER fase073_edicion AFTER UPDATE ON public.productos
  FOR EACH ROW WHEN (OLD.id_categoria IS DISTINCT FROM NEW.id_categoria OR OLD.id_productor IS DISTINCT FROM NEW.id_productor)
  EXECUTE FUNCTION private.fase073_coherencia();
CREATE TRIGGER fase073_catalogo BEFORE UPDATE ON public.productos_referencia
  FOR EACH ROW WHEN (OLD.id_categoria IS DISTINCT FROM NEW.id_categoria)
  EXECUTE FUNCTION private.fase073_coherencia();

-- Puerta única de activación en servidor para las seis RPC nuevas y el selector del evaluador.
CREATE FUNCTION private.fase073_requerir_activa()
RETURNS void LANGUAGE plpgsql STABLE SET search_path = ''
AS $$
BEGIN
  IF NOT COALESCE((SELECT c.habilitada FROM private.fase073_control c WHERE c.id IS TRUE), false) THEN
    RAISE EXCEPTION 'La automatización por tipos agrícolas está desactivada.'
      USING ERRCODE = '55000', DETAIL = 'FASE073_DESHABILITADA';
  END IF;
END;
$$;

-- Comprobación de alcance y reintentos. Solo las RPC de esta etapa usan este diario.
CREATE FUNCTION private.fase073_recibo(k uuid, a jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
  r private.fase073_recibos;
BEGIN
  IF k IS NULL OR auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Falta clave o sesión' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text || k::text, 730));
  SELECT * INTO r FROM private.fase073_recibos WHERE actor = auth.uid() AND clave = k;
  IF FOUND AND r.argumentos IS DISTINCT FROM a THEN
    RAISE EXCEPTION 'Clave reutilizada' USING ERRCODE = '22023';
  END IF;
  RETURN r.resultado;
END;
$$;

-- Primero registrar la canónica con p_tipo=p_referencia. Después asociar variedades explícitas.
CREATE FUNCTION public.agro_admin_agrupar_referencia(
  p_clave uuid, p_referencia bigint, p_tipo bigint, p_habilitada boolean, p_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  args jsonb := pg_catalog.jsonb_build_array('mapa', p_referencia, p_tipo, p_habilitada, p_revision);
  res jsonb;
  ref public.productos_referencia;
  prev private.fase073_mapa;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Solo administrador' USING ERRCODE = '42501';
  END IF;
  PERFORM private.fase073_requerir_activa();
  res := private.fase073_recibo(p_clave, args);
  IF res IS NOT NULL THEN RETURN res; END IF;
  PERFORM 1 FROM public.productos_referencia WHERE id IN (p_tipo, p_referencia) ORDER BY id FOR UPDATE;
  SELECT * INTO ref FROM public.productos_referencia WHERE id = p_referencia;
  SELECT * INTO prev FROM private.fase073_mapa WHERE referencia = p_referencia FOR UPDATE;
  IF p_revision IS DISTINCT FROM COALESCE(prev.revision, 0) THEN
    RAISE EXCEPTION 'Releer referencia' USING ERRCODE = '40001';
  END IF;
  IF ref.id IS NULL OR p_habilitada IS NULL OR p_tipo IS NULL
     OR (prev.tipo IS NOT NULL AND prev.tipo <> p_tipo)
     OR (p_habilitada AND ref.estado <> 'aprobado')
     OR (p_tipo <> p_referencia AND NOT EXISTS (
       SELECT 1 FROM private.fase073_mapa m
       JOIN public.productos_referencia r ON r.id = m.referencia
       WHERE m.referencia = p_tipo AND m.tipo = p_tipo
         AND r.id_categoria = ref.id_categoria
         AND (NOT p_habilitada OR (m.habilitada AND r.estado = 'aprobado'))
     )) THEN
    RAISE EXCEPTION 'Agrupación incompatible' USING ERRCODE = '23514';
  END IF;
  INSERT INTO private.fase073_mapa AS m VALUES (p_referencia, p_tipo, p_habilitada, p_revision + 1)
  ON CONFLICT (referencia) DO UPDATE SET habilitada = excluded.habilitada, revision = excluded.revision
  RETURNING pg_catalog.to_jsonb(m) INTO res;
  INSERT INTO private.fase073_recibos (actor, clave, argumentos, resultado)
  VALUES (auth.uid(), p_clave, args, res);
  RETURN res;
END;
$$;

-- Solo el titular selecciona una referencia. NULL permite retirar la clasificación.
CREATE FUNCTION public.agro_clasificar_publicacion(
  p_clave uuid, p_producto uuid, p_referencia bigint, p_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  args jsonb := pg_catalog.jsonb_build_array('clasificar', p_producto, p_referencia, p_revision);
  res jsonb;
  cat integer;
  rev bigint;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('producer') IS NOT TRUE THEN
    RAISE EXCEPTION 'Solo productor' USING ERRCODE = '42501';
  END IF;
  SELECT id_categoria INTO cat FROM public.productos
  WHERE id_producto = p_producto AND id_productor = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Publicación ajena' USING ERRCODE = '42501';
  END IF;
  PERFORM private.fase073_requerir_activa();
  res := private.fase073_recibo(p_clave, args);
  IF res IS NOT NULL THEN RETURN res; END IF;
  SELECT revision INTO rev FROM private.fase073_clasificacion WHERE producto = p_producto;
  IF p_revision IS DISTINCT FROM COALESCE(rev, 0) THEN
    RAISE EXCEPTION 'Releer publicación' USING ERRCODE = '40001';
  END IF;
  IF p_referencia IS NOT NULL THEN
    PERFORM 1 FROM private.fase073_mapa m
    JOIN private.fase073_mapa t ON t.referencia = m.tipo
    JOIN public.productos_referencia r ON r.id = m.referencia
    JOIN public.productos_referencia c ON c.id = t.referencia
    WHERE m.referencia = p_referencia AND m.habilitada AND t.habilitada
      AND r.estado = 'aprobado' AND c.estado = 'aprobado'
      AND r.id_categoria = cat AND c.id_categoria = cat
    FOR SHARE OF r, c, m, t;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Referencia no asignable' USING ERRCODE = '23514';
    END IF;
  END IF;
  INSERT INTO private.fase073_clasificacion AS x VALUES (p_producto, p_referencia, p_revision + 1)
  ON CONFLICT (producto) DO UPDATE SET referencia = excluded.referencia, revision = excluded.revision
  RETURNING pg_catalog.to_jsonb(x) INTO res;
  INSERT INTO private.fase073_recibos (actor, clave, argumentos, resultado)
  VALUES (auth.uid(), p_clave, args, res);
  RETURN res;
END;
$$;

-- Los alias orientan la selección. Nunca se clasifican productos mediante texto.
CREATE FUNCTION public.agro_listar_tipos_agricolas(p_categoria integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  admin_ok boolean := COALESCE(private.has_role('admin'), false);
BEGIN
  IF auth.uid() IS NULL OR (NOT admin_ok AND private.has_role('producer') IS NOT TRUE) THEN
    RAISE EXCEPTION 'Sin permiso' USING ERRCODE = '42501';
  END IF;
  PERFORM private.fase073_requerir_activa();
  RETURN (
    SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'referencia', r.id,
      'nombre', r.nombre,
      'variedad', r.variedad,
      'tipo', m.tipo,
      'nombre_tipo', c.nombre,
      'habilitada', m.habilitada,
      'revision', COALESCE(m.revision, 0),
      'asignable', COALESCE(m.habilitada AND t.habilitada AND r.estado = 'aprobado' AND c.estado = 'aprobado', false),
      'alias', ARRAY(
        SELECT a.nombre FROM public.alias_producto_referencia a
        WHERE a.id_producto_referencia = r.id ORDER BY a.nombre
      )
    ) ORDER BY r.nombre, r.id), '[]'::jsonb)
    FROM public.productos_referencia r
    LEFT JOIN private.fase073_mapa m ON m.referencia = r.id
    LEFT JOIN private.fase073_mapa t ON t.referencia = m.tipo
    LEFT JOIN public.productos_referencia c ON c.id = t.referencia
    WHERE r.id_categoria = p_categoria
      AND (admin_ok OR (m.habilitada AND t.habilitada AND r.estado = 'aprobado' AND c.estado = 'aprobado'))
  );
END;
$$;

-- Reglas de tipo con la misma codificación y control de versión de FASE-02.2.
CREATE FUNCTION public.agro_admin_configurar_periodos_tipo(
  p_clave uuid, p_tipo bigint, p_desde date, p_dias_venta_directa integer,
  p_dias_canales_alternativos integer, p_regla_esperada bigint DEFAULT NULL, p_retirar boolean DEFAULT false
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  args jsonb := pg_catalog.jsonb_build_array('periodos_tipo', p_tipo, p_desde, p_dias_venta_directa,
    p_dias_canales_alternativos, p_regla_esperada, p_retirar);
  res jsonb;
  previa bigint;
  total bigint := p_dias_venta_directa::bigint + p_dias_canales_alternativos;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Solo administrador' USING ERRCODE = '42501';
  END IF;
  PERFORM private.fase073_requerir_activa();
  res := private.fase073_recibo(p_clave, args);
  IF res IS NOT NULL THEN RETURN res; END IF;
  PERFORM 1 FROM private.fase073_mapa WHERE referencia = p_tipo AND tipo = p_tipo FOR UPDATE;
  IF NOT FOUND OR p_desde IS NULL OR NOT isfinite(p_desde) OR p_retirar IS NULL
     OR (p_retirar AND (p_regla_esperada IS NULL OR num_nonnulls(p_dias_venta_directa, p_dias_canales_alternativos) > 0))
     OR (NOT p_retirar AND (total IS NULL OR total NOT BETWEEN 1 AND 2147483647
       OR p_dias_venta_directa < 0 OR p_dias_canales_alternativos < 0)) THEN
    RAISE EXCEPTION 'Tipo o periodos inválidos' USING ERRCODE = '22023';
  END IF;
  SELECT id_regla INTO previa FROM private.fase021_reglas
  WHERE id_tipo = p_tipo AND vigente_desde = p_desde FOR UPDATE;
  IF previa IS DISTINCT FROM p_regla_esperada THEN
    RAISE EXCEPTION 'Releer regla' USING ERRCODE = '40001';
  END IF;
  IF previa IS NOT NULL THEN
    DELETE FROM private.fase021_reglas WHERE id_regla = previa;
  END IF;
  IF p_retirar THEN
    res := pg_catalog.jsonb_build_object('retirada', previa);
  ELSE
    INSERT INTO private.fase021_reglas AS r (id_tipo, vigente_desde, dias_alternativos, dias_revision_organica)
    VALUES (p_tipo, p_desde, p_dias_venta_directa, total::integer)
    RETURNING pg_catalog.to_jsonb(r) INTO res;
  END IF;
  INSERT INTO private.fase073_recibos (actor, clave, argumentos, resultado)
  VALUES (auth.uid(), p_clave, args, res);
  RETURN res;
END;
$$;

CREATE FUNCTION public.agro_admin_listar_periodos_tipo(p_tipo bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Solo administrador' USING ERRCODE = '42501';
  END IF;
  PERFORM private.fase073_requerir_activa();
  RETURN (
    SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id_regla', id_regla,
      'id_tipo', id_tipo,
      'vigente_desde', vigente_desde,
      'dias_venta_directa', dias_alternativos,
      'dias_canales_alternativos', dias_revision_organica - dias_alternativos
    ) ORDER BY vigente_desde DESC), '[]'::jsonb)
    FROM private.fase021_reglas WHERE id_tipo = p_tipo
  );
END;
$$;

-- Una sola resolución para detalle y evaluador. El historial sin zona se grabó en UTC.
CREATE FUNCTION private.fase073_reloj(p public.productos, d date)
RETURNS TABLE (
  fase text, id_historial uuid, ingreso date, error_historial text,
  referencia bigint, tipo bigint, revision bigint, id_regla bigint,
  origen text, vigente_desde date, duracion integer
) LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH eventos AS (
    SELECT h.id_historial, h.id_fase_nueva,
      CASE WHEN pg_catalog.pg_typeof(h.fecha_transicion) = 'timestamp without time zone'::regtype
        THEN h.fecha_transicion::timestamp AT TIME ZONE 'UTC'
        ELSE h.fecha_transicion::timestamptz END AS instante,
      pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS destino,
      lag(pg_catalog.lower(pg_catalog.btrim(f.nombre_fase))) OVER w AS anterior,
      count(*) OVER (PARTITION BY h.fecha_transicion) AS iguales
    FROM public.historial_fases_producto h
    LEFT JOIN public.fases_comercializacion f ON f.id_fase = h.id_fase_nueva
    WHERE h.id_producto = p.id_producto
    WINDOW w AS (ORDER BY h.fecha_transicion, h.id_historial)
  ), ultimo AS (
    SELECT e.*, bool_or(
      iguales > 1 OR instante IS NULL OR NOT isfinite(instante) OR destino IS NULL
      OR (anterior IS NOT NULL AND (anterior, destino) NOT IN (
        ('preventa', 'venta directa'),
        ('venta directa', 'canales alternativos'),
        ('canales alternativos', 'aprovechamiento orgánico')
      ))
    ) OVER () AS inconsistente
    FROM eventos e ORDER BY instante DESC NULLS FIRST, id_historial DESC LIMIT 1
  ), base AS (
    SELECT pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase, h.id_historial,
      (h.instante AT TIME ZONE 'America/Guayaquil')::date AS fecha,
      CASE WHEN h.id_historial IS NULL THEN 'historial_ausente'
        WHEN h.inconsistente OR h.instante > pg_catalog.statement_timestamp()
          OR h.id_fase_nueva IS DISTINCT FROM p.id_fase_actual
          OR (h.instante AT TIME ZONE 'America/Guayaquil')::date > d
        THEN 'historial_inconsistente' END AS error,
      x.referencia, m.tipo, COALESCE(x.revision, 0) AS revision
    FROM public.fases_comercializacion f
    LEFT JOIN ultimo h ON true
    LEFT JOIN private.fase073_clasificacion x ON x.producto = p.id_producto
    LEFT JOIN private.fase073_mapa m ON m.referencia = x.referencia
    WHERE f.id_fase = p.id_fase_actual
  )
  SELECT b.fase, b.id_historial,
    CASE WHEN b.error IS NULL THEN b.fecha END,
    b.error, b.referencia, b.tipo, b.revision, r.id_regla,
    CASE WHEN b.fase NOT IN ('venta directa', 'canales alternativos') THEN 'no_aplica'
      WHEN r.id_producto IS NOT NULL THEN 'publicacion'
      WHEN r.id_tipo IS NOT NULL THEN 'tipo'
      WHEN r.id_categoria IS NOT NULL THEN 'categoria'
      ELSE 'sin_regla' END,
    r.vigente_desde,
    CASE b.fase WHEN 'venta directa' THEN r.dias_alternativos
      WHEN 'canales alternativos' THEN r.dias_revision_organica - r.dias_alternativos END
  FROM base b
  LEFT JOIN LATERAL (
    SELECT v.* FROM private.fase021_reglas v
    WHERE b.fase IN ('venta directa', 'canales alternativos')
      AND v.vigente_desde <= d
      AND (v.id_producto = p.id_producto OR v.id_tipo = b.tipo OR v.id_categoria = p.id_categoria)
    ORDER BY (v.id_producto IS NOT NULL) DESC, (v.id_tipo IS NOT NULL) DESC, v.vigente_desde DESC LIMIT 1
  ) r ON true
$$;

-- Motor anterior conservado exactamente (FASE-02.1) para cuando el control esté desactivado.
CREATE FUNCTION private.fase073_evaluar_legado(
  p_fecha date, p_productor uuid DEFAULT NULL, p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS TABLE (
  id_producto uuid, id_productor uuid, fase_actual text, fase_sugerida text,
  es_candidato boolean, motivo text, fecha_evaluacion date, stock_disponible numeric,
  cantidad_estimada numeric, unidad_medida text, reservado numeric, bloqueos text[],
  fecha_estimada_cosecha date, fecha_real_cosecha date, id_regla bigint, dias_umbral integer,
  id_historial uuid, id_movimiento bigint
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $legado$
#variable_conflict use_column
BEGIN
  IF p_fecha IS NULL OR NOT isfinite(p_fecha) OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Fecha o tamaño de lote inválido' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  WITH lote AS MATERIALIZED (
    SELECT p AS producto, p.id_producto, p.id_productor, p.id_categoria, p.id_fase_actual,
      p.estado_publicacion, p.fecha_estimada_cosecha::date AS estimada,
      p.unidad_medida::text AS unidad, p.cantidad_disponible AS cantidad,
      pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase, t.nombre_tipo AS rol
    FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    LEFT JOIN public.usuarios u ON u.id_usuario = p.id_productor
    LEFT JOIN public.tipos_usuario t ON t.id_tipo_usuario = u.id_tipo_usuario
    WHERE (p_productor IS NULL OR p.id_productor = p_productor)
      AND (p_despues IS NULL OR p.id_producto > p_despues)
      AND pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) IN ('preventa', 'venta directa', 'canales alternativos')
    ORDER BY p.id_producto LIMIT p_limite
  ), datos AS (
    SELECT l.*, h.id_historial, h.fecha_cambio, h.id_fase_nueva, h.empates,
      c.fecha_real_cosecha AS real_confirmada, c.confirmado_en, r.id_regla,
      CASE WHEN l.fase = 'venta directa' THEN r.dias_alternativos
           WHEN l.fase = 'canales alternativos' THEN r.dias_revision_organica END AS umbral,
      (m.ultimo).id_movimiento AS movimiento,
      CASE WHEN l.fase <> 'preventa' THEN private.agro_motivo_inventario(l.producto, l.fase, m.ultimo) END AS error_libro,
      libro.discontinuo, private.ped01_comprometido(l.id_producto) AS comprometido,
      pedidos.abierto, pedidos.sin_reserva, reservas.activa, reservas.anomala,
      EXISTS (SELECT 1 FROM private.negociaciones_comerciales n
        WHERE n.id_producto = l.id_producto AND n.estado IN ('pendiente', 'aceptada')
        AND NOT EXISTS (SELECT 1 FROM public.pedidos o WHERE o.id_negociacion = n.id_negociacion)) AS negociacion
    FROM lote l
    LEFT JOIN private.fase021_cosechas c ON c.id_producto = l.id_producto AND c.confirmado_por = l.id_productor
    LEFT JOIN LATERAL (
      SELECT v.* FROM private.fase021_reglas v
      WHERE l.fase <> 'preventa' AND v.vigente_desde <= p_fecha
        AND (v.id_producto = l.id_producto OR v.id_categoria = l.id_categoria)
      ORDER BY (v.id_producto IS NOT NULL) DESC, v.vigente_desde DESC LIMIT 1
    ) r ON true
    LEFT JOIN LATERAL (
      SELECT a.id_historial, a.id_fase_nueva, a.fecha_transicion AT TIME ZONE 'UTC' AS fecha_cambio,
        count(*) OVER (PARTITION BY a.fecha_transicion) AS empates
      FROM public.historial_fases_producto a WHERE a.id_producto = l.id_producto
      ORDER BY a.fecha_transicion DESC NULLS FIRST, a.id_historial DESC LIMIT 1
    ) h ON true
    LEFT JOIN LATERAL (
      SELECT a AS ultimo FROM public.movimientos_inventario a
      WHERE a.id_producto = l.id_producto ORDER BY a.id_movimiento DESC LIMIT 1
    ) m ON true
    CROSS JOIN LATERAL (
      SELECT bool_or(a.unidad_medida IS DISTINCT FROM l.unidad OR
        CASE WHEN a.previo IS NULL THEN a.tipo <> 'apertura'
             ELSE a.tipo = 'apertura' OR a.saldo_anterior IS DISTINCT FROM a.previo END) AS discontinuo
      FROM (SELECT b.*, lag(b.saldo_posterior) OVER (ORDER BY b.id_movimiento) AS previo
            FROM public.movimientos_inventario b WHERE b.id_producto = l.id_producto) a
    ) libro
    CROSS JOIN LATERAL (
      SELECT bool_or(CASE WHEN o.id_negociacion IS NULL
        THEN pg_catalog.lower(pg_catalog.btrim(COALESCE(o.estado_pedido, ''))) NOT IN
          ('entregado', 'entregada', 'completado', 'completada', 'cancelado', 'cancelada')
        ELSE COALESCE(o.estado_pedido, '') NOT IN ('entregado', 'cancelado') END) AS abierto,
        bool_or(o.id_negociacion IS NOT NULL AND b.id_reserva IS NULL) AS sin_reserva
      FROM public.detalles_pedido d LEFT JOIN public.pedidos o USING (id_pedido)
      LEFT JOIN private.reservas_pedido b ON b.id_detalle = d.id_detalle AND b.id_pedido = d.id_pedido
        AND b.id_producto = d.id_producto
      WHERE d.id_producto = l.id_producto
    ) pedidos
    CROSS JOIN LATERAL (
      SELECT bool_or(s.saldo > 0) AS activa,
        bool_or(s.saldo < 0 OR s.inicios <> 1 OR s.estado IS NULL OR s.sin_detalle
          OR (s.saldo = 0) IS DISTINCT FROM (s.estado IN ('entregado', 'cancelado'))) AS anomala
      FROM (
        SELECT o.estado_pedido AS estado, d.id_detalle IS NULL AS sin_detalle,
          private.ped01_comprometido(b.id_producto, b.id_reserva) AS saldo,
          (SELECT count(*) FROM public.movimientos_inventario a WHERE a.id_reserva = b.id_reserva
            AND a.id_producto = b.id_producto AND a.tipo = 'reserva') AS inicios
        FROM private.reservas_pedido b LEFT JOIN public.pedidos o USING (id_pedido)
        LEFT JOIN public.detalles_pedido d ON d.id_detalle = b.id_detalle AND d.id_producto = b.id_producto
          AND d.id_pedido = b.id_pedido
        WHERE b.id_producto = l.id_producto
      ) s
    ) reservas
  ), evaluacion AS (
    SELECT d.*,
      CASE WHEN fase = 'preventa' THEN ((real_confirmada IS NOT NULL AND real_confirmada <= p_fecha) OR estimada <= p_fecha)
           WHEN isfinite(real_confirmada) THEN p_fecha - real_confirmada >= umbral END AS vencida,
      pg_catalog.array_remove(ARRAY[
        CASE WHEN rol IS DISTINCT FROM 'producer' THEN 'titular_invalido' END,
        CASE WHEN estado_publicacion IS NOT TRUE THEN 'producto_oculto' END,
        CASE WHEN id_historial IS NULL THEN 'historial_ausente'
             WHEN fecha_cambio IS NULL OR NOT isfinite(fecha_cambio) OR fecha_cambio > pg_catalog.statement_timestamp()
               OR (fecha_cambio AT TIME ZONE 'America/Guayaquil')::date > p_fecha
               OR empates <> 1 OR id_fase_nueva IS DISTINCT FROM id_fase_actual THEN 'historial_inconsistente' END,
        CASE WHEN fase = 'preventa' AND estimada IS NULL AND real_confirmada IS NULL THEN 'sin_fecha_estimada'
             WHEN fase = 'preventa' AND estimada IS NOT NULL AND NOT isfinite(estimada) THEN 'fechas_inconsistentes'
             WHEN fase <> 'preventa' AND real_confirmada IS NULL THEN 'sin_cosecha_confirmada'
             WHEN real_confirmada > p_fecha OR (confirmado_en AT TIME ZONE 'America/Guayaquil')::date > p_fecha
               THEN 'fechas_inconsistentes' END,
        CASE WHEN fase <> 'preventa' AND id_regla IS NULL THEN 'sin_regla_vigente' END,
        CASE WHEN unidad IS NULL OR unidad NOT IN ('kg', 'lb', 'unidad')
          OR cantidad IS NULL OR cantidad NOT BETWEEN 0 AND 99999999.99
          OR cantidad <> pg_catalog.round(cantidad, 2) OR (unidad = 'unidad' AND cantidad <> pg_catalog.trunc(cantidad))
          THEN 'cantidad_o_unidad_invalida'
          WHEN cantidad = 0 THEN 'sin_stock' END,
        CASE WHEN fase = 'preventa' AND movimiento IS NOT NULL THEN 'preventa_con_libro'
             WHEN discontinuo THEN 'libro_discontinuo' ELSE error_libro END,
        CASE WHEN abierto THEN 'pedido_abierto' END,
        CASE WHEN activa OR comprometido > 0 THEN 'reserva_abierta' END,
        CASE WHEN sin_reserva OR anomala OR comprometido < 0 OR comprometido + cantidad > 99999999.99
             THEN 'compromisos_inconsistentes' END,
        CASE WHEN negociacion THEN 'negociacion_pendiente' END
      ], NULL) AS motivos
    FROM datos d
  ), decision AS (
    SELECT e.*, pg_catalog.cardinality(motivos) = 0 AND vencida IS TRUE AS proponer FROM evaluacion e
  )
  SELECT d.id_producto, d.id_productor, d.fase,
    CASE WHEN proponer THEN CASE fase WHEN 'preventa' THEN 'venta directa'
      WHEN 'venta directa' THEN 'canales alternativos' ELSE 'aprovechamiento orgánico' END END,
    proponer, CASE WHEN pg_catalog.cardinality(motivos) > 0 THEN 'bloqueado'
      WHEN NOT proponer THEN 'antes_del_umbral'
      WHEN fase = 'preventa' AND real_confirmada IS NOT NULL THEN 'cosecha_real_confirmada'
      WHEN fase = 'preventa' THEN 'confirmar_cosecha_estimada'
      WHEN fase = 'venta directa' THEN 'periodo_venta_directa_cumplido'
      ELSE 'revision_organica_manual' END,
    p_fecha, CASE WHEN fase <> 'preventa' AND error_libro IS NULL AND NOT COALESCE(discontinuo, false)
      AND NOT ('cantidad_o_unidad_invalida' = ANY(motivos)) THEN cantidad END,
    CASE WHEN fase = 'preventa' THEN cantidad END, unidad, comprometido, motivos,
    estimada, real_confirmada, d.id_regla, umbral, d.id_historial, movimiento::bigint
  FROM decision d ORDER BY d.id_producto;
END;
$legado$;

-- Nuevo motor FASE-07.3 con relojes independientes y tipos agrícolas (solo activo con control encendido).
CREATE FUNCTION private.fase073_evaluar_nuevo(
  p_fecha date, p_productor uuid DEFAULT NULL, p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS TABLE (
  id_producto uuid, id_productor uuid, fase_actual text, fase_sugerida text,
  es_candidato boolean, motivo text, fecha_evaluacion date, stock_disponible numeric,
  cantidad_estimada numeric, unidad_medida text, reservado numeric, bloqueos text[],
  fecha_estimada_cosecha date, fecha_real_cosecha date, id_regla bigint, dias_umbral integer,
  id_historial uuid, id_movimiento bigint
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $motor$
#variable_conflict use_column
BEGIN
  IF p_fecha IS NULL OR NOT isfinite(p_fecha) OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Fecha o tamaño de lote inválido' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  WITH lote AS MATERIALIZED (
    SELECT p AS producto, p.id_producto, p.id_productor, p.id_categoria, p.id_fase_actual,
      p.estado_publicacion, p.fecha_estimada_cosecha::date AS estimada,
      p.unidad_medida::text AS unidad, p.cantidad_disponible AS cantidad,
      pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) AS fase, t.nombre_tipo AS rol
    FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    LEFT JOIN public.usuarios u ON u.id_usuario = p.id_productor
    LEFT JOIN public.tipos_usuario t ON t.id_tipo_usuario = u.id_tipo_usuario
    WHERE (p_productor IS NULL OR p.id_productor = p_productor)
      AND (p_despues IS NULL OR p.id_producto > p_despues)
      AND pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) IN ('preventa', 'venta directa', 'canales alternativos')
    ORDER BY p.id_producto LIMIT p_limite
  ), datos AS (
    SELECT l.*, r.id_historial, r.ingreso, r.error_historial,
      c.fecha_real_cosecha AS real_confirmada, c.confirmado_en, r.id_regla,
      r.duracion AS umbral,
      (m.ultimo).id_movimiento AS movimiento,
      CASE WHEN l.fase <> 'preventa' THEN private.agro_motivo_inventario(l.producto, l.fase, m.ultimo) END AS error_libro,
      libro.discontinuo, private.ped01_comprometido(l.id_producto) AS comprometido,
      pedidos.abierto, pedidos.sin_reserva, reservas.activa, reservas.anomala,
      EXISTS (SELECT 1 FROM private.negociaciones_comerciales n
        WHERE n.id_producto = l.id_producto AND n.estado IN ('pendiente', 'aceptada')
        AND NOT EXISTS (SELECT 1 FROM public.pedidos o WHERE o.id_negociacion = n.id_negociacion)) AS negociacion
    FROM lote l
    LEFT JOIN private.fase021_cosechas c ON c.id_producto = l.id_producto AND c.confirmado_por = l.id_productor
    CROSS JOIN LATERAL private.fase073_reloj(l.producto, p_fecha) r
    LEFT JOIN LATERAL (
      SELECT a AS ultimo FROM public.movimientos_inventario a
      WHERE a.id_producto = l.id_producto ORDER BY a.id_movimiento DESC LIMIT 1
    ) m ON true
    CROSS JOIN LATERAL (
      SELECT bool_or(a.unidad_medida IS DISTINCT FROM l.unidad OR
        CASE WHEN a.previo IS NULL THEN a.tipo <> 'apertura'
             ELSE a.tipo = 'apertura' OR a.saldo_anterior IS DISTINCT FROM a.previo END) AS discontinuo
      FROM (SELECT b.*, lag(b.saldo_posterior) OVER (ORDER BY b.id_movimiento) AS previo
            FROM public.movimientos_inventario b WHERE b.id_producto = l.id_producto) a
    ) libro
    CROSS JOIN LATERAL (
      SELECT bool_or(CASE WHEN o.id_negociacion IS NULL
        THEN pg_catalog.lower(pg_catalog.btrim(COALESCE(o.estado_pedido, ''))) NOT IN
          ('entregado', 'entregada', 'completado', 'completada', 'cancelado', 'cancelada')
        ELSE COALESCE(o.estado_pedido, '') NOT IN ('entregado', 'cancelado') END) AS abierto,
        bool_or(o.id_negociacion IS NOT NULL AND b.id_reserva IS NULL) AS sin_reserva
      FROM public.detalles_pedido d LEFT JOIN public.pedidos o USING (id_pedido)
      LEFT JOIN private.reservas_pedido b ON b.id_detalle = d.id_detalle AND b.id_pedido = d.id_pedido
        AND b.id_producto = d.id_producto
      WHERE d.id_producto = l.id_producto
    ) pedidos
    CROSS JOIN LATERAL (
      SELECT bool_or(s.saldo > 0) AS activa,
        bool_or(s.saldo < 0 OR s.inicios <> 1 OR s.estado IS NULL OR s.sin_detalle
          OR (s.saldo = 0) IS DISTINCT FROM (s.estado IN ('entregado', 'cancelado'))) AS anomala
      FROM (
        SELECT o.estado_pedido AS estado, d.id_detalle IS NULL AS sin_detalle,
          private.ped01_comprometido(b.id_producto, b.id_reserva) AS saldo,
          (SELECT count(*) FROM public.movimientos_inventario a WHERE a.id_reserva = b.id_reserva
            AND a.id_producto = b.id_producto AND a.tipo = 'reserva') AS inicios
        FROM private.reservas_pedido b LEFT JOIN public.pedidos o USING (id_pedido)
        LEFT JOIN public.detalles_pedido d ON d.id_detalle = b.id_detalle AND d.id_producto = b.id_producto
          AND d.id_pedido = b.id_pedido
        WHERE b.id_producto = l.id_producto
      ) s
    ) reservas
  ), evaluacion AS (
    SELECT d.*,
      CASE WHEN fase = 'preventa' THEN ((real_confirmada IS NOT NULL AND real_confirmada <= p_fecha) OR estimada <= p_fecha)
           ELSE p_fecha - ingreso >= umbral END AS vencida,
      pg_catalog.array_remove(ARRAY[
        CASE WHEN rol IS DISTINCT FROM 'producer' THEN 'titular_invalido' END,
        CASE WHEN estado_publicacion IS NOT TRUE THEN 'producto_oculto' END,
        error_historial,
        CASE WHEN fase = 'preventa' AND estimada IS NULL AND real_confirmada IS NULL THEN 'sin_fecha_estimada'
             WHEN fase = 'preventa' AND estimada IS NOT NULL AND NOT isfinite(estimada) THEN 'fechas_inconsistentes'
             WHEN fase <> 'preventa' AND real_confirmada IS NULL THEN 'sin_cosecha_confirmada'
             WHEN real_confirmada > p_fecha OR (confirmado_en AT TIME ZONE 'America/Guayaquil')::date > p_fecha
               THEN 'fechas_inconsistentes' END,
        CASE WHEN fase <> 'preventa' AND id_regla IS NULL THEN 'sin_regla_vigente' END,
        CASE WHEN unidad IS NULL OR unidad NOT IN ('kg', 'lb', 'unidad')
          OR cantidad IS NULL OR cantidad NOT BETWEEN 0 AND 99999999.99
          OR cantidad <> pg_catalog.round(cantidad, 2) OR (unidad = 'unidad' AND cantidad <> pg_catalog.trunc(cantidad))
          THEN 'cantidad_o_unidad_invalida'
          WHEN cantidad = 0 THEN 'sin_stock' END,
        CASE WHEN fase = 'preventa' AND movimiento IS NOT NULL THEN 'preventa_con_libro'
             WHEN discontinuo THEN 'libro_discontinuo' ELSE error_libro END,
        CASE WHEN abierto THEN 'pedido_abierto' END,
        CASE WHEN activa OR comprometido > 0 THEN 'reserva_abierta' END,
        CASE WHEN sin_reserva OR anomala OR comprometido < 0 OR comprometido + cantidad > 99999999.99
             THEN 'compromisos_inconsistentes' END,
        CASE WHEN negociacion THEN 'negociacion_pendiente' END
      ], NULL) AS motivos
    FROM datos d
  ), decision AS (
    SELECT e.*, pg_catalog.cardinality(motivos) = 0 AND vencida IS TRUE AS proponer FROM evaluacion e
  )
  SELECT d.id_producto, d.id_productor, d.fase,
    CASE WHEN proponer THEN CASE fase WHEN 'preventa' THEN 'venta directa'
      WHEN 'venta directa' THEN 'canales alternativos' ELSE 'aprovechamiento orgánico' END END,
    proponer, CASE WHEN pg_catalog.cardinality(motivos) > 0 THEN 'bloqueado'
      WHEN NOT proponer THEN 'antes_del_umbral'
      WHEN fase = 'preventa' AND real_confirmada IS NOT NULL THEN 'cosecha_real_confirmada'
      WHEN fase = 'preventa' THEN 'confirmar_cosecha_estimada'
      WHEN fase = 'venta directa' THEN 'periodo_venta_directa_cumplido'
      ELSE 'revision_organica_manual' END,
    p_fecha, CASE WHEN fase <> 'preventa' AND error_libro IS NULL AND NOT COALESCE(discontinuo, false)
      AND NOT ('cantidad_o_unidad_invalida' = ANY(motivos)) THEN cantidad END,
    CASE WHEN fase = 'preventa' THEN cantidad END, unidad, comprometido, motivos,
    estimada, real_confirmada, d.id_regla, umbral, d.id_historial, movimiento::bigint
  FROM decision d ORDER BY d.id_producto;
END;
$motor$;

-- Selector sin cambios de firma, propietario, permisos ni contrato externo.
CREATE OR REPLACE FUNCTION private.fase021_evaluar(
  p_fecha date, p_productor uuid DEFAULT NULL, p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100
) RETURNS TABLE (
  id_producto uuid, id_productor uuid, fase_actual text, fase_sugerida text,
  es_candidato boolean, motivo text, fecha_evaluacion date, stock_disponible numeric,
  cantidad_estimada numeric, unidad_medida text, reservado numeric, bloqueos text[],
  fecha_estimada_cosecha date, fecha_real_cosecha date, id_regla bigint, dias_umbral integer,
  id_historial uuid, id_movimiento bigint
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $selector$
BEGIN
  IF COALESCE((SELECT c.habilitada FROM private.fase073_control c WHERE c.id IS TRUE), false) THEN
    RETURN QUERY SELECT * FROM private.fase073_evaluar_nuevo(p_fecha, p_productor, p_despues, p_limite);
  ELSE
    RETURN QUERY SELECT * FROM private.fase073_evaluar_legado(p_fecha, p_productor, p_despues, p_limite);
  END IF;
END;
$selector$;

-- No generar un nuevo aviso antes de la espera acordada mientras el nuevo motor esté activo.
CREATE FUNCTION private.fase073_espera()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF COALESCE((SELECT c.habilitada FROM private.fase073_control c WHERE c.id IS TRUE), false)
     AND EXISTS (
       SELECT 1 FROM private.fase023_propuestas q
       WHERE q.id_producto = NEW.id_producto
         AND q.id_productor = NEW.id_productor
         AND q.id_historial_origen = NEW.id_historial_origen
         AND q.fase_destino = NEW.fase_destino
         AND q.estado = 'obsoleta'
         AND q.pospuesta_en IS NOT NULL
         AND q.proxima_evaluacion_en > NEW.fecha_evaluacion
     ) THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER fase073_espera BEFORE INSERT ON private.fase023_propuestas
  FOR EACH ROW EXECUTE FUNCTION private.fase073_espera();

-- Preservar el vínculo anterior aunque la FK de FASE-02.3 ponga id_regla a NULL.
CREATE TRIGGER fase073_vinculo AFTER UPDATE ON private.fase023_propuestas
  FOR EACH ROW WHEN (OLD.id_regla IS DISTINCT FROM NEW.id_regla)
  EXECUTE FUNCTION private.fase073_auditar();

-- El contador sigue visible con cosecha ausente. La evaluación conserva todos sus bloqueos.
CREATE FUNCTION public.agro_consultar_periodo_publicacion(p_producto uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  prod public.productos;
  reloj record;
  cosecha date;
  revision_cosecha integer;
  eval record;
  revision_fecha date;
BEGIN
  SELECT * INTO prod FROM public.productos WHERE id_producto = p_producto;
  IF auth.uid() IS NULL OR NOT FOUND OR (
    private.has_role('admin') IS NOT TRUE AND (
      private.has_role('producer') IS NOT TRUE OR prod.id_productor IS DISTINCT FROM auth.uid()
    )
  ) THEN
    RAISE EXCEPTION 'Sin acceso al periodo' USING ERRCODE = '42501';
  END IF;
  PERFORM private.fase073_requerir_activa();
  SELECT * INTO STRICT reloj FROM private.fase073_reloj(prod, hoy);
  SELECT c.fecha_real_cosecha, c.revision INTO cosecha, revision_cosecha
  FROM private.fase021_cosechas c
  WHERE c.id_producto = p_producto AND c.confirmado_por = prod.id_productor;
  SELECT * INTO eval FROM private.fase023_evaluar_producto(hoy, p_producto);
  BEGIN
    revision_fecha := reloj.ingreso + reloj.duracion;
  EXCEPTION WHEN datetime_field_overflow OR numeric_value_out_of_range THEN
    revision_fecha := NULL;
  END;
  RETURN pg_catalog.to_jsonb(reloj) || pg_catalog.jsonb_build_object(
    'id_producto', p_producto,
    'hoy', hoy,
    'fecha_estimada_cosecha', prod.fecha_estimada_cosecha,
    'fecha_real_cosecha', cosecha,
    'revision_cosecha', COALESCE(revision_cosecha, 0),
    'dias_desde_cosecha', hoy - cosecha,
    'dias_en_fase', hoy - reloj.ingreso,
    'dias_restantes', CASE WHEN reloj.ingreso IS NOT NULL AND reloj.duracion IS NOT NULL
      THEN GREATEST(0, reloj.duracion - (hoy - reloj.ingreso)) END,
    'fecha_revision', revision_fecha,
    'bloqueos', COALESCE(eval.bloqueos, ARRAY[]::text[]),
    'es_candidato', COALESCE(eval.es_candidato, false)
  );
END;
$$;

-- Permisos explícitos. Los auxiliares y evaluadores privados no son RPC de aplicación.
REVOKE ALL ON FUNCTION
  private.fase073_auditar(),
  private.fase073_coherencia(),
  private.fase073_requerir_activa(),
  private.fase073_recibo(uuid, jsonb),
  private.fase073_reloj(public.productos, date),
  private.fase073_evaluar_legado(date, uuid, uuid, integer),
  private.fase073_evaluar_nuevo(date, uuid, uuid, integer),
  private.fase021_evaluar(date, uuid, uuid, integer),
  private.fase073_espera()
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

REVOKE ALL ON FUNCTION
  public.agro_admin_agrupar_referencia(uuid, bigint, bigint, boolean, bigint),
  public.agro_clasificar_publicacion(uuid, uuid, bigint, bigint),
  public.agro_listar_tipos_agricolas(integer),
  public.agro_admin_configurar_periodos_tipo(uuid, bigint, date, integer, integer, bigint, boolean),
  public.agro_admin_listar_periodos_tipo(bigint),
  public.agro_consultar_periodo_publicacion(uuid)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION
  public.agro_admin_agrupar_referencia(uuid, bigint, bigint, boolean, bigint),
  public.agro_clasificar_publicacion(uuid, uuid, bigint, bigint),
  public.agro_listar_tipos_agricolas(integer),
  public.agro_admin_configurar_periodos_tipo(uuid, bigint, date, integer, integer, bigint, boolean),
  public.agro_admin_listar_periodos_tipo(bigint),
  public.agro_consultar_periodo_publicacion(uuid)
  TO authenticated;

DO $postcheck$
DECLARE
  v_habilitada boolean;
  v_secdef boolean;
  v_perm boolean;
  v_rls_count integer;
  v_base_count bigint;
  v_reglas_count bigint;
BEGIN
  SELECT c.habilitada INTO STRICT v_habilitada FROM private.fase073_control c WHERE c.id IS TRUE;
  IF v_habilitada IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'private.fase073_control debe quedar desactivado tras instalar.' USING ERRCODE = '55000';
  END IF;

  SELECT p.prosecdef,
    (pg_catalog.has_function_privilege('public', p.oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE'))
    INTO STRICT v_secdef, v_perm
  FROM pg_catalog.pg_proc p
  WHERE p.oid = pg_catalog.to_regprocedure('private.fase021_evaluar(date,uuid,uuid,integer)');
  IF v_secdef IS TRUE OR v_perm IS TRUE THEN
    RAISE EXCEPTION 'private.fase021_evaluar perdió invariantes de seguridad.' USING ERRCODE = '55000';
  END IF;

  SELECT count(*)::integer INTO v_rls_count
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'private'
    AND c.relname IN ('fase073_control', 'fase073_mapa', 'fase073_clasificacion', 'fase073_recibos', 'fase073_historia')
    AND c.relrowsecurity IS TRUE;
  IF v_rls_count <> 5 THEN
    RAISE EXCEPTION 'Falta RLS en tablas privadas de FASE-07.3 (% de 5).', v_rls_count USING ERRCODE = '55000';
  END IF;

  SELECT count(*) INTO v_base_count FROM private.fase073_historia WHERE entidad = 'fase021_reglas' AND operacion = 'BASE';
  SELECT count(*) INTO v_reglas_count FROM private.fase021_reglas;
  IF v_base_count IS DISTINCT FROM v_reglas_count THEN
    RAISE EXCEPTION 'El respaldo BASE de fase021_reglas no coincide (% vs %).', v_base_count, v_reglas_count USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
