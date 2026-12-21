-- ETAPA 1: plazo comercial de Preventa, sin afirmar disponibilidad física.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $$
BEGIN
  IF pg_catalog.to_regprocedure('public.agro_posponer_propuesta_fase(uuid,uuid,date,text)') IS NULL
     OR pg_catalog.to_regprocedure('private.fase023_evaluar_producto(date,uuid)') IS NULL THEN
    RAISE EXCEPTION 'Se requiere el motor FASE-02.3 y sus contratos vigentes';
  END IF;
END;
$$;

CREATE TABLE private.preventa_configuracion (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  max_dias integer NOT NULL DEFAULT 15 CHECK (max_dias BETWEEN 1 AND 365)
);
INSERT INTO private.preventa_configuracion(id) VALUES (true);
ALTER TABLE private.preventa_configuracion ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.preventa_configuracion FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.agro_plazo_preventa()
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  RETURN (SELECT max_dias FROM private.preventa_configuracion WHERE id);
END;
$$;
REVOKE ALL ON FUNCTION public.agro_plazo_preventa() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_plazo_preventa() TO authenticated;

CREATE FUNCTION private.preventa_validar_fecha()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  limite integer := (SELECT max_dias FROM private.preventa_configuracion WHERE id);
BEGIN
  -- No revalidar ni transformar fechas históricas al editar otros datos.
  IF TG_OP = 'UPDATE' THEN
    IF NEW.fecha_estimada_cosecha IS NOT DISTINCT FROM OLD.fecha_estimada_cosecha THEN
      RETURN NEW;
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM public.fases_comercializacion f
             WHERE f.id_fase = NEW.id_fase_actual AND lower(btrim(f.nombre_fase)) = 'preventa') THEN
    IF limite IS NULL THEN
      RAISE EXCEPTION 'Configuración de Preventa no disponible' USING ERRCODE = '55000';
    END IF;
    IF NEW.fecha_estimada_cosecha IS NULL OR NOT isfinite(NEW.fecha_estimada_cosecha::date)
       OR NEW.fecha_estimada_cosecha::date < hoy
       OR NEW.fecha_estimada_cosecha::date > hoy + limite THEN
      RAISE EXCEPTION 'Preventa requiere disponibilidad estimada entre hoy y los próximos % días', limite
        USING ERRCODE = '22023';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.preventa_validar_fecha() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER preventa_validar_fecha BEFORE INSERT OR UPDATE OF fecha_estimada_cosecha
  ON public.productos FOR EACH ROW EXECUTE FUNCTION private.preventa_validar_fecha();

-- Mismo contrato, autorización, orden de bloqueo y recibo de FASE-02.3.
CREATE OR REPLACE FUNCTION public.agro_posponer_propuesta_fase(
  p_propuesta uuid, p_clave uuid, p_proxima_fecha date, p_motivo text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $rpc$
DECLARE
  actor uuid := auth.uid();
  hoy date := (pg_catalog.statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date;
  v_motivo text := nullif(pg_catalog.btrim(p_motivo, E' \t\n\r'), '');
  args jsonb := pg_catalog.jsonb_build_object(
    'propuesta', p_propuesta, 'proxima_fecha', p_proxima_fecha, 'motivo', v_motivo
  );
  v_id_producto uuid;
  prop private.fase023_propuestas%ROWTYPE;
  eval record;
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF p_propuesta IS NULL THEN
    RAISE EXCEPTION 'Identificador de propuesta requerido' USING ERRCODE = '22023';
  END IF;
  respuesta := private.fase023_recibo(actor, p_clave, 'posponer', args);
  IF respuesta IS NOT NULL THEN RETURN respuesta; END IF;
  IF p_proxima_fecha IS NULL OR NOT isfinite(p_proxima_fecha) OR p_proxima_fecha <= hoy
     OR pg_catalog.char_length(v_motivo) > 500 THEN
    RAISE EXCEPTION 'La fecha de posposición debe ser posterior a hoy y el motivo válido'
      USING ERRCODE = '22023';
  END IF;
  SELECT id_producto INTO v_id_producto FROM private.fase023_propuestas
  WHERE id_propuesta = p_propuesta AND id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM public.productos WHERE id_producto = v_id_producto AND id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO prop FROM private.fase023_propuestas WHERE id_propuesta = p_propuesta FOR UPDATE;
  IF prop.id_productor IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'Acceso denegado' USING ERRCODE = '42501';
  END IF;
  IF prop.estado NOT IN ('pendiente','pospuesta') THEN
    RAISE EXCEPTION 'La propuesta ya fue resuelta o invalidada' USING ERRCODE = '40001';
  END IF;
  SELECT e.* INTO eval FROM private.fase023_evaluar_producto(hoy, v_id_producto) e;
  IF NOT FOUND OR eval.es_candidato IS NOT TRUE
     OR eval.fase_actual IS DISTINCT FROM prop.fase_origen
     OR eval.fase_sugerida IS DISTINCT FROM prop.fase_destino
     OR eval.id_historial IS DISTINCT FROM prop.id_historial_origen
     OR (prop.fase_origen <> 'preventa' AND eval.id_regla IS DISTINCT FROM prop.id_regla) THEN
    RAISE EXCEPTION 'La propuesta quedó obsoleta; sincroniza las evaluaciones'
      USING ERRCODE = '23514';
  END IF;

  IF prop.fase_origen = 'preventa' THEN
    IF p_proxima_fecha > hoy + (SELECT max_dias FROM private.preventa_configuracion WHERE id) THEN
      RAISE EXCEPTION 'La nueva disponibilidad supera el plazo comercial de Preventa'
        USING ERRCODE = '22023';
    END IF;
    -- Cada reprogramación explícita abre una nueva ventana desde hoy, no desde la publicación histórica.
    UPDATE public.productos SET fecha_estimada_cosecha = p_proxima_fecha
    WHERE id_producto = v_id_producto AND id_productor = actor;
  END IF;

  UPDATE private.fase023_propuestas AS x
  SET estado = 'pospuesta', proxima_evaluacion_en = p_proxima_fecha,
      pospuesta_por = actor, pospuesta_en = pg_catalog.statement_timestamp(),
      veces_pospuesta = x.veces_pospuesta + 1, motivo_resolucion = v_motivo,
      actualizada_en = pg_catalog.statement_timestamp()
  WHERE x.id_propuesta = p_propuesta RETURNING pg_catalog.to_jsonb(x) INTO respuesta;
  INSERT INTO private.fase023_operaciones (
    id_actor, clave_operacion, id_propuesta, operacion, argumentos, anterior, resultado
  ) VALUES (
    actor, p_clave, p_propuesta, 'posponer', args, pg_catalog.to_jsonb(prop), respuesta
  );
  RETURN respuesta;
END;
$rpc$;
-- CREATE OR REPLACE conserva los permisos de la RPC existente.
COMMIT;
