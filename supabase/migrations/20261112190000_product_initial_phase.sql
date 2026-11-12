-- Propuesta incremental: revisar contra el esquema real antes de aplicar.
BEGIN;
DO $$
BEGIN
  IF (SELECT count(*) FROM public.fases_comercializacion WHERE nombre_fase = 'Preventa') <> 1
     OR (SELECT count(*) FROM public.fases_comercializacion WHERE nombre_fase = 'Venta directa') <> 1 THEN
    RAISE EXCEPTION 'Cada fase inicial debe existir una sola vez';
  END IF;
  IF (SELECT count(*) FROM pg_catalog.pg_trigger t
      JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid
      WHERE t.tgrelid = 'public.productos'::regclass AND NOT t.tgisinternal
        AND (t.tgtype::integer & 4) = 4 AND (t.tgtype::integer & 24) = 0
        AND t.tgenabled IN ('O', 'A') AND p.prosecdef
        AND pg_catalog.pg_get_functiondef(p.oid) ILIKE '%historial_fases_producto%'
        AND pg_catalog.pg_get_functiondef(p.oid) ~* 'new[[:space:]]*\.[[:space:]]*id_fase_actual') <> 1 THEN
    RAISE EXCEPTION 'Revisar trigger inicial: debe auditar NEW.id_fase_actual como SECURITY DEFINER';
  END IF;
END;
$$;
-- Venta directa no requiere una cosecha futura ni una fecha por defecto.
ALTER TABLE public.productos ALTER COLUMN fecha_estimada_cosecha DROP NOT NULL;
ALTER TABLE public.productos ALTER COLUMN fecha_estimada_cosecha DROP DEFAULT;

-- RESTRICTIVE impide que pol?ticas permisivas previas ampl?en el alta.
CREATE POLICY agro_initial_product_insert_guard ON public.productos
AS RESTRICTIVE FOR INSERT TO PUBLIC
WITH CHECK (
  auth.role() = 'authenticated'
  AND id_productor = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1 FROM public.usuarios u JOIN public.tipos_usuario t
      ON t.id_tipo_usuario = u.id_tipo_usuario
    WHERE u.id_usuario = (SELECT auth.uid()) AND t.nombre_tipo = 'producer'
  )
  AND EXISTS (
    SELECT 1 FROM public.fases_comercializacion f
    WHERE f.id_fase = id_fase_actual
      AND f.nombre_fase IN ('Preventa', 'Venta directa')
  )
);
CREATE POLICY agro_initial_product_insert_owner ON public.productos
FOR INSERT TO authenticated WITH CHECK (id_productor = (SELECT auth.uid()));

-- El trigger tambi?n valida escrituras que omitan RLS (p. ej. otros RPC).
CREATE FUNCTION public.agro_validate_initial_product()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE initial_phase text;
BEGIN
  IF auth.role() IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL
     OR NEW.id_productor IS DISTINCT FROM auth.uid()
     OR NOT EXISTS (
       SELECT 1 FROM public.usuarios u JOIN public.tipos_usuario t
         ON t.id_tipo_usuario = u.id_tipo_usuario
       WHERE u.id_usuario = auth.uid() AND t.nombre_tipo = 'producer'
     ) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Solo una productora autenticada puede crear publicaciones propias';
  END IF;
  SELECT f.nombre_fase INTO STRICT initial_phase FROM public.fases_comercializacion f
    WHERE f.id_fase = NEW.id_fase_actual;
  IF initial_phase IS NULL OR initial_phase NOT IN ('Preventa', 'Venta directa') THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'Fase inicial no permitida';
  END IF;
  IF initial_phase = 'Venta directa' AND NEW.fecha_estimada_cosecha IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'Venta directa se crea sin fecha estimada de cosecha';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.agro_validate_initial_product() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER agro_validate_initial_product BEFORE INSERT ON public.productos
FOR EACH ROW EXECUTE FUNCTION public.agro_validate_initial_product();
-- Se conserva el trigger AFTER INSERT existente que registra NEW.id_fase_actual.
-- Las migraciones de transiciones exigen que ese trigger sea SECURITY DEFINER.
COMMIT;
