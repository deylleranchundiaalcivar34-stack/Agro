BEGIN;

DO $integridad$
BEGIN
  IF (SELECT count(*) FROM public.productos_referencia WHERE fuente = 'Agro+') <> 42 OR
     (SELECT count(*) FROM public.productos_referencia WHERE fuente = 'MAG/SIPA') <> 45 THEN
    RAISE EXCEPTION 'La carga no coincide con el catálogo revisado';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.productos_referencia
    WHERE fuente = 'MAG/SIPA' AND (fuente_url IS NULL OR nombre_en_fuente IS NULL)
  ) THEN
    RAISE EXCEPTION 'Una referencia oficial perdió su procedencia';
  END IF;
  IF has_table_privilege('anon', 'public.productos_referencia', 'SELECT') OR
     has_function_privilege('anon', 'public.agro_buscar_productos_referencia(text)', 'EXECUTE') OR
     has_table_privilege('authenticated', 'public.productos_referencia', 'INSERT') OR
     has_table_privilege('authenticated', 'public.alias_producto_referencia', 'UPDATE') OR
     has_sequence_privilege('authenticated', 'public.productos_referencia_id_seq', 'UPDATE')
  THEN
    RAISE EXCEPTION 'Permisos demasiado amplios';
  END IF;

  BEGIN
    INSERT INTO public.productos_referencia(nombre, id_categoria, fuente)
      SELECT ' MARACUYA ', id_categoria, 'Prueba' FROM public.categorias_agricolas WHERE nombre_categoria = 'Frutas';
    RAISE EXCEPTION 'Se admitió un nombre canónico duplicado';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;
END;
$integridad$;

WITH pendiente AS (
  INSERT INTO public.productos_referencia(nombre, id_categoria, fuente)
    SELECT 'Cultivo oculto', id_categoria, 'Prueba'
    FROM public.categorias_agricolas WHERE nombre_categoria = 'Frutas'
    RETURNING id
)
INSERT INTO public.alias_producto_referencia(id_producto_referencia, nombre, fuente)
  SELECT id, 'Alias oculto', 'Prueba' FROM pendiente;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '12345678-1234-1234-1234-123456789abc', true);

DO $busqueda$
BEGIN
  IF (SELECT nombre FROM public.agro_buscar_productos_referencia('pap') LIMIT 1) IS DISTINCT FROM 'Papa' OR
     (SELECT count(*) FROM public.agro_buscar_productos_referencia('papa')) <> 6 THEN
    RAISE EXCEPTION 'Falló el prefijo o el límite de sugerencias';
  END IF;
  IF (SELECT nombre FROM public.agro_buscar_productos_referencia('  PÁLTA  ') LIMIT 1)
        IS DISTINCT FROM 'Aguacate' OR
     (SELECT nombre FROM public.agro_buscar_productos_referencia('poroto') LIMIT 1)
        IS DISTINCT FROM 'Fréjol' OR
     (SELECT nombre FROM public.agro_buscar_productos_referencia('maracuya') LIMIT 1)
        IS DISTINCT FROM 'Maracuyá' OR
     (SELECT nombre FROM public.agro_buscar_productos_referencia('aguacte') LIMIT 1)
        IS DISTINCT FROM 'Aguacate' THEN
    RAISE EXCEPTION 'Falló un alias, la normalización o la similitud';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.agro_buscar_productos_referencia('aguacate fuerte')
    WHERE nombre = 'Aguacate Fuerte' AND nombre_categoria = 'Frutas'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.agro_buscar_productos_referencia('frutilla')
    WHERE nombre = 'Frutilla' AND nombre_categoria = 'Frutas'
  ) THEN
    RAISE EXCEPTION 'No se diferenciaron productos o variedades de la fuente oficial';
  END IF;
  IF EXISTS (SELECT 1 FROM public.agro_buscar_productos_referencia('pa')) OR
     EXISTS (SELECT 1 FROM public.agro_buscar_productos_referencia('zzkxwy')) OR
     EXISTS (SELECT 1 FROM public.agro_buscar_productos_referencia('oculto')) OR
     EXISTS (SELECT 1 FROM public.alias_producto_referencia WHERE nombre = 'Alias oculto') THEN
    RAISE EXCEPTION 'Se mostró un resultado demasiado corto, desconocido o pendiente';
  END IF;
END;
$busqueda$;

ROLLBACK;
