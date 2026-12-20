BEGIN;

-- Consulta de auditoría sobre el libro existente, sin identidad del operador.
CREATE FUNCTION public.agro_listar_movimientos_inventario(
  p_producto uuid,
  p_tipos text[] DEFAULT NULL,
  p_desde timestamptz DEFAULT NULL,
  p_hasta timestamptz DEFAULT NULL,
  p_antes_de bigint DEFAULT NULL,
  p_limite integer DEFAULT 25
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  resultado jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true
    OR NOT EXISTS (SELECT 1 FROM public.productos p
      WHERE p.id_producto = p_producto AND p.id_productor = actor) THEN
    RAISE EXCEPTION 'Historial de inventario no autorizado.' USING ERRCODE = '42501';
  END IF;

  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_antes_de <= 0
    OR (p_desde IS NOT NULL AND NOT pg_catalog.isfinite(p_desde))
    OR (p_hasta IS NOT NULL AND NOT pg_catalog.isfinite(p_hasta))
    OR p_desde >= p_hasta
    OR (p_tipos IS NOT NULL AND (
      pg_catalog.cardinality(p_tipos) NOT BETWEEN 1 AND 7 OR NOT (p_tipos <@
        ARRAY['apertura','entrada','ajuste_positivo','ajuste_negativo',
              'perdida','regularizacion_cosecha','destino_organico']::text[])
    )) THEN
    RAISE EXCEPTION 'Filtros de historial inválidos.' USING ERRCODE = '22023';
  END IF;

  -- Un registro adicional indica si existe otra página con estos filtros.
  WITH ventana AS MATERIALIZED (
    SELECT m.id_movimiento, m.tipo, m.unidad_medida, m.cantidad,
      m.saldo_anterior, m.saldo_posterior, m.registrado_en, m.motivo
    FROM public.movimientos_inventario m
    WHERE m.id_producto = p_producto
      AND (p_antes_de IS NULL OR m.id_movimiento < p_antes_de)
      AND (p_tipos IS NULL OR m.tipo = ANY(p_tipos))
      AND (p_desde IS NULL OR m.registrado_en >= p_desde)
      AND (p_hasta IS NULL OR m.registrado_en < p_hasta)
    ORDER BY m.id_movimiento DESC LIMIT p_limite + 1
  ), pagina AS (
    SELECT * FROM ventana ORDER BY id_movimiento DESC LIMIT p_limite
  )
  SELECT pg_catalog.jsonb_build_object(
    'movimientos', coalesce(pg_catalog.jsonb_agg(
      pg_catalog.to_jsonb(p) || pg_catalog.jsonb_build_object('id_movimiento',p.id_movimiento::text)
      ORDER BY p.id_movimiento DESC), '[]'::jsonb),
    'cursor', CASE WHEN (SELECT count(*) FROM ventana) > p_limite
      THEN min(p.id_movimiento)::text END
  ) INTO resultado FROM pagina p;
  RETURN resultado;
END;
$fn$;

REVOKE ALL ON FUNCTION public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)
  TO authenticated;

-- Abortar si el dueño difiere del libro o existen vías heredadas no previstas.
DO $acl$
DECLARE
  rutina regprocedure := 'public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)'::regprocedure;
  dueno oid;
BEGIN
  SELECT proowner INTO STRICT dueno FROM pg_catalog.pg_proc WHERE oid = rutina;
  IF dueno <> (SELECT relowner FROM pg_catalog.pg_class
      WHERE oid = 'public.movimientos_inventario'::regclass)
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_roles r
      WHERE r.rolname IN ('anon','authenticated','service_role','agro_direct_sale_executor')
        AND (pg_catalog.pg_has_role(r.oid,dueno,'SET')
          OR (r.rolname <> 'authenticated' AND (
            pg_catalog.has_function_privilege(r.oid,rutina,'EXECUTE')
            OR pg_catalog.pg_has_role(r.oid,'authenticated','SET')))
          OR pg_catalog.has_table_privilege(r.oid,'public.movimientos_inventario',
            'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
          OR pg_catalog.has_any_column_privilege(r.oid,'public.movimientos_inventario',
            'SELECT,INSERT,UPDATE,REFERENCES'))
    ) THEN
    RAISE EXCEPTION 'Privilegios incompatibles con el historial de inventario.' USING ERRCODE = '42501';
  END IF;
END;
$acl$;

COMMIT;
