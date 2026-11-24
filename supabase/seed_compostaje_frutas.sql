-- EJEMPLO PARA REVISIÓN. NO EJECUTADO.
-- Abrir en SQL Editor de Supabase y revisar antes de ejecutar como postgres.
-- No modifica productos, fases, historial ni permisos.
BEGIN;
SET LOCAL lock_timeout = '5s';
-- Evita que dos ejecuciones simultáneas de este ejemplo inserten duplicados.
LOCK TABLE public.alternativas_aprovechamiento IN SHARE ROW EXCLUSIVE MODE;
DO $$
DECLARE frutas_id public.categorias_agricolas.id_categoria%TYPE;
BEGIN
  -- Resolver el ID real; abortar si Frutas no existe o su nombre es ambiguo.
  SELECT id_categoria INTO STRICT frutas_id
  FROM public.categorias_agricolas
  WHERE lower(btrim(nombre_categoria)) = 'frutas';

  -- Si ya existe, conservar la fila y asegurar el texto del ejemplo.
  UPDATE public.alternativas_aprovechamiento
  SET descripcion_proceso = 'Se pueden destinar las uvas descartadas al compostaje. Retirar previamente las etiquetas y los restos de empaque antes de incorporar las uvas al material orgánico.'
  WHERE id_categoria = frutas_id
    AND lower(btrim(titulo_recomendacion)) = 'compostaje de frutas';

  INSERT INTO public.alternativas_aprovechamiento
    (id_categoria, titulo_recomendacion, descripcion_proceso)
  SELECT frutas_id, 'Compostaje de frutas',
    'Se pueden destinar las uvas descartadas al compostaje. Retirar previamente las etiquetas y los restos de empaque antes de incorporar las uvas al material orgánico.'
  WHERE NOT EXISTS (
    SELECT 1 FROM public.alternativas_aprovechamiento
    WHERE id_categoria = frutas_id
      AND lower(btrim(titulo_recomendacion)) = 'compostaje de frutas'
  );
END;
$$;
-- Resultado revisable; también muestra la fila si ya existía.
SELECT a.id_categoria, a.titulo_recomendacion, a.descripcion_proceso
FROM public.alternativas_aprovechamiento a
JOIN public.categorias_agricolas c ON c.id_categoria = a.id_categoria
WHERE lower(btrim(c.nombre_categoria)) = 'frutas'
  AND lower(btrim(a.titulo_recomendacion)) = 'compostaje de frutas';
COMMIT;
