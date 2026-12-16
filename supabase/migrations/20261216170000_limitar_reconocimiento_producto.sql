-- Cinco análisis de imagen por minuto y usuario autenticado.
CREATE TABLE public.reconocimiento_producto_limites (
  usuario_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  ventana_inicio timestamptz NOT NULL,
  solicitudes smallint NOT NULL CHECK (solicitudes BETWEEN 1 AND 5)
);

ALTER TABLE public.reconocimiento_producto_limites ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.reconocimiento_producto_limites FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.agro_reservar_reconocimiento_producto()
RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path = ''
AS $funcion$
DECLARE
  v_usuario uuid := auth.uid();
  v_ahora timestamptz := clock_timestamp();
  v_reservado smallint;
BEGIN
  IF v_usuario IS NULL THEN RETURN false; END IF;

  INSERT INTO public.reconocimiento_producto_limites AS limite
    (usuario_id, ventana_inicio, solicitudes)
  VALUES (v_usuario, v_ahora, 1)
  ON CONFLICT (usuario_id) DO UPDATE
    SET ventana_inicio = CASE
          WHEN limite.ventana_inicio <= v_ahora - interval '1 minute'
          THEN v_ahora ELSE limite.ventana_inicio END,
        solicitudes = CASE
          WHEN limite.ventana_inicio <= v_ahora - interval '1 minute'
          THEN 1 ELSE limite.solicitudes + 1 END
    WHERE limite.ventana_inicio <= v_ahora - interval '1 minute'
       OR limite.solicitudes < 5
  RETURNING solicitudes INTO v_reservado;

  RETURN v_reservado IS NOT NULL;
END;
$funcion$;

REVOKE ALL ON FUNCTION public.agro_reservar_reconocimiento_producto() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_reservar_reconocimiento_producto() TO authenticated;
