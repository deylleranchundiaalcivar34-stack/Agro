-- FASE-07.6: Lectura pública acotada de fecha_real_cosecha para compradores en fases comerciales.
-- Expone exclusivamente fecha_real_cosecha (date o NULL) para publicaciones comerciales visibles
-- (Preventa, Venta directa, Canales alternativos), sin filtrar borradores, observaciones,
-- revisiones ni lotes en aprovechamiento orgánico.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
BEGIN
  IF pg_catalog.to_regnamespace('private') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.fases_comercializacion') IS NULL
     OR pg_catalog.to_regclass('private.fase021_cosechas') IS NULL THEN
    RAISE EXCEPTION 'FASE-07.6 requiere esquema base y fase021_cosechas.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regprocedure('public.agro_consultar_fecha_cosecha_publica(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'La función public.agro_consultar_fecha_cosecha_publica(uuid) ya existe.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

CREATE FUNCTION public.agro_consultar_fecha_cosecha_publica(p_producto uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_actor uuid := auth.uid();
  v_fecha date;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF p_producto IS NULL THEN
    RAISE EXCEPTION 'Producto inválido' USING ERRCODE = '22023';
  END IF;

  SELECT c.fecha_real_cosecha
  INTO v_fecha
  FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  JOIN private.fase021_cosechas c
    ON c.id_producto = p.id_producto
   AND c.confirmado_por = p.id_productor
  WHERE p.id_producto = p_producto
    AND pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) IN (
      'preventa', 'venta directa', 'canales alternativos'
    )
    AND (
      p.estado_publicacion IS TRUE
      OR p.id_productor = v_actor
    );

  RETURN pg_catalog.jsonb_build_object('fecha_real_cosecha', v_fecha);
END;
$fn$;

REVOKE ALL ON FUNCTION public.agro_consultar_fecha_cosecha_publica(uuid)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_consultar_fecha_cosecha_publica(uuid) TO authenticated;

DO $postcheck$
DECLARE
  v_oid regprocedure := 'public.agro_consultar_fecha_cosecha_publica(uuid)'::pg_catalog.regprocedure;
  v_secdef boolean;
  v_config text[];
BEGIN
  SELECT p.prosecdef, p.proconfig
  INTO STRICT v_secdef, v_config
  FROM pg_catalog.pg_proc p
  WHERE p.oid = v_oid;

  IF v_secdef IS DISTINCT FROM true
     OR v_config IS DISTINCT FROM ARRAY['search_path=""']
     OR NOT pg_catalog.has_function_privilege('authenticated', v_oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon', v_oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege('public', v_oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege('service_role', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'Postcheck de seguridad fallido en public.agro_consultar_fecha_cosecha_publica(uuid).'
      USING ERRCODE = '55000';
  END IF;
END;
$postcheck$;

COMMIT;
