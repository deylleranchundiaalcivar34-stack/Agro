-- PENDIENTE DE APROBACIÓN: no modifica productos, categorías ni cuotas de usuarios.
CREATE TABLE public.gemini_presupuesto_global (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  minuto timestamptz NOT NULL,
  llamadas_minuto integer NOT NULL CHECK (llamadas_minuto BETWEEN 0 AND 30),
  dia date NOT NULL,
  llamadas_dia integer NOT NULL CHECK (llamadas_dia BETWEEN 0 AND 500)
);
ALTER TABLE public.gemini_presupuesto_global ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gemini_presupuesto_global FROM PUBLIC, anon, authenticated;
INSERT INTO public.gemini_presupuesto_global VALUES (true, now(), 0, (now() AT TIME ZONE 'UTC')::date, 0);

-- Cada intento al proveedor consume presupuesto, incluso errores y respaldos.
CREATE FUNCTION public.agro_reservar_llamada_gemini()
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_ahora timestamptz := clock_timestamp();
  v_dia date := (v_ahora AT TIME ZONE 'UTC')::date;
BEGIN
  UPDATE public.gemini_presupuesto_global
  SET minuto = CASE WHEN minuto <= v_ahora - interval '1 minute' THEN v_ahora ELSE minuto END,
      llamadas_minuto = CASE WHEN minuto <= v_ahora - interval '1 minute' THEN 1 ELSE llamadas_minuto + 1 END,
      dia = v_dia,
      llamadas_dia = CASE WHEN dia <> v_dia THEN 1 ELSE llamadas_dia + 1 END
  WHERE singleton
    AND (minuto <= v_ahora - interval '1 minute' OR llamadas_minuto < 30)
    AND (dia <> v_dia OR llamadas_dia < 500);
  RETURN FOUND;
END;
$$;
REVOKE ALL ON FUNCTION public.agro_reservar_llamada_gemini() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_reservar_llamada_gemini() TO service_role;

-- Coincidencia exacta con nombre o sinónimo aprobado. Dos filas indican ambigüedad.
CREATE FUNCTION public.agro_resolver_producto_imagen(p_nombre text)
RETURNS TABLE(nombre text, id_categoria integer, nombre_categoria text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT DISTINCT p.nombre, p.id_categoria, c.nombre_categoria::text
  FROM public.productos_referencia p
  JOIN public.categorias_agricolas c ON c.id_categoria = p.id_categoria
  WHERE p.estado = 'aprobado'
    AND char_length(p_nombre) BETWEEN 3 AND 80
    AND (p.clave_busqueda = public.agro_normalizar_nombre_referencia(p_nombre)
      OR EXISTS (
        SELECT 1 FROM public.alias_producto_referencia a
        WHERE a.id_producto_referencia = p.id
          AND a.clave_busqueda = public.agro_normalizar_nombre_referencia(p_nombre)
      ))
  LIMIT 2;
$$;
REVOKE ALL ON FUNCTION public.agro_resolver_producto_imagen(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.agro_resolver_producto_imagen(text) TO authenticated;
