BEGIN;

CREATE FUNCTION public.agro_admin_estadisticas(p_inicio date, p_fin date)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $estadisticas$
DECLARE
  resultado jsonb;
  hoy date := (pg_catalog.now() AT TIME ZONE 'America/Guayaquil')::date;
  anterior date;
  inicio_utc timestamptz;
  fin_utc timestamptz;
  anterior_utc timestamptz;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE = '42501';
  END IF;
  IF p_inicio IS NULL OR p_fin IS NULL OR NOT pg_catalog.isfinite(p_inicio)
    OR NOT pg_catalog.isfinite(p_fin) OR p_inicio < DATE '2000-01-01'
    OR p_inicio > p_fin OR p_fin > hoy OR p_fin - p_inicio > 365 THEN
    RAISE EXCEPTION 'Período inválido' USING ERRCODE = '22023';
  END IF;

  anterior := p_inicio - (p_fin - p_inicio + 1);
  inicio_utc := p_inicio::timestamp AT TIME ZONE 'America/Guayaquil';
  fin_utc := (p_fin + 1)::timestamp AT TIME ZONE 'America/Guayaquil';
  anterior_utc := anterior::timestamp AT TIME ZONE 'America/Guayaquil';

  WITH usuarios AS (
    SELECT u.id_usuario, u.created_at, t.nombre_tipo AS rol
    FROM public.usuarios u
    LEFT JOIN public.tipos_usuario t ON t.id_tipo_usuario = u.id_tipo_usuario
  ), usuarios_totales AS (
    SELECT pg_catalog.count(*) AS usuarios,
      pg_catalog.count(*) FILTER (WHERE rol = 'producer') AS productores,
      pg_catalog.count(*) FILTER (WHERE rol = 'buyer') AS compradores,
      pg_catalog.count(*) FILTER (WHERE rol = 'admin') AS administradores,
      pg_catalog.count(*) FILTER (WHERE created_at >= anterior_utc AND created_at < inicio_utc) AS anteriores
    FROM usuarios
  ), publicaciones_totales AS (
    SELECT pg_catalog.count(*) AS publicaciones,
      pg_catalog.count(*) FILTER (WHERE estado_publicacion IS TRUE) AS visibles,
      pg_catalog.count(*) FILTER (WHERE estado_publicacion IS TRUE AND cantidad_disponible > 0) AS disponibles,
      pg_catalog.count(*) FILTER (WHERE created_at >= anterior_utc AND created_at < inicio_utc) AS anteriores
    FROM public.productos
  ), usuarios_periodo AS (
    SELECT id_usuario, rol, (created_at AT TIME ZONE 'America/Guayaquil')::date AS dia
    FROM usuarios
    WHERE created_at >= inicio_utc AND created_at < fin_utc
  ), publicaciones_periodo AS (
    SELECT (created_at AT TIME ZONE 'America/Guayaquil')::date AS dia,
      id_productor, id_fase_actual, id_categoria, nombre_producto,
      estado_publicacion IS TRUE AS visible,
      (estado_publicacion IS TRUE AND cantidad_disponible > 0) IS TRUE AS disponible
    FROM public.productos WHERE created_at >= inicio_utc AND created_at < fin_utc
  ), usuarios_dia AS (
    SELECT dia, pg_catalog.count(*) AS usuarios,
      pg_catalog.count(*) FILTER (WHERE rol = 'producer') AS productores,
      pg_catalog.count(*) FILTER (WHERE rol = 'buyer') AS compradores,
      pg_catalog.count(*) FILTER (WHERE rol = 'admin') AS administradores
    FROM usuarios_periodo GROUP BY dia
  ), publicaciones_dia AS (
    SELECT dia, pg_catalog.count(*) AS publicaciones,
      pg_catalog.count(*) FILTER (WHERE visible) AS visibles,
      pg_catalog.count(*) FILTER (WHERE disponible) AS disponibles
    FROM publicaciones_periodo GROUP BY dia
  ), fases AS (
    SELECT COALESCE(f.nombre_fase, 'Sin fase asignada') AS nombre, pg_catalog.count(*) AS total
    FROM publicaciones_periodo p
    LEFT JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    GROUP BY 1
  ), conteo_categoria AS (
    SELECT id_categoria, pg_catalog.count(*) AS total
    FROM publicaciones_periodo GROUP BY id_categoria
  ), categorias AS (
    SELECT c.nombre_categoria::text AS nombre, COALESCE(p.total, 0) AS total
    FROM public.categorias_agricolas c LEFT JOIN conteo_categoria p USING (id_categoria)
    UNION ALL
    SELECT 'Sin categoría asignada', pg_catalog.sum(p.total)::bigint
    FROM conteo_categoria p LEFT JOIN public.categorias_agricolas c USING (id_categoria)
    WHERE c.id_categoria IS NULL HAVING pg_catalog.count(*) > 0
  ), productos AS (
    SELECT pg_catalog.min(pg_catalog.btrim(nombre_producto)) AS nombre, pg_catalog.count(*) AS total
    FROM publicaciones_periodo
    WHERE NULLIF(pg_catalog.btrim(nombre_producto), '') IS NOT NULL
    GROUP BY pg_catalog.lower(pg_catalog.btrim(nombre_producto))
    ORDER BY total DESC, nombre
    LIMIT 10
  ), provincias_ecuador(nombre) AS (
    -- Catálogo de provincias de assets/data/ecuador_administrative_divisions.json.
    VALUES
      ('Azuay'),
      ('Bolívar'),
      ('Cañar'),
      ('Carchi'),
      ('Cotopaxi'),
      ('Chimborazo'),
      ('El Oro'),
      ('Esmeraldas'),
      ('Guayas'),
      ('Imbabura'),
      ('Loja'),
      ('Los Ríos'),
      ('Manabí'),
      ('Morona Santiago'),
      ('Napo'),
      ('Pastaza'),
      ('Pichincha'),
      ('Tungurahua'),
      ('Zamora Chinchipe'),
      ('Galápagos'),
      ('Sucumbíos'),
      ('Orellana'),
      ('Santo Domingo de los Tsáchilas'),
      ('Santa Elena')
  ), provincias AS (
    SELECT COALESCE(provincia.nombre, 'Sin provincia pública') AS nombre,
      COALESCE(pg_catalog.sum(filas.productores), 0)::bigint AS productores,
      COALESCE(pg_catalog.sum(filas.publicaciones), 0)::bigint AS publicaciones
    FROM (
      SELECT id_usuario AS id_productor, 1 AS productores, 0 AS publicaciones
      FROM usuarios_periodo WHERE rol = 'producer'
      UNION ALL
      SELECT id_productor, 0, 1 FROM publicaciones_periodo
    ) filas LEFT JOIN public.ubicaciones_productores_publicas ubicacion USING (id_productor)
    LEFT JOIN provincias_ecuador provincia ON
      pg_catalog.lower(provincia.nombre) = pg_catalog.lower(pg_catalog.btrim(ubicacion.provincia))
    GROUP BY 1
  ), sinonimos AS (
    SELECT id_producto_referencia, pg_catalog.count(*) AS total
    FROM public.alias_producto_referencia GROUP BY id_producto_referencia
  ), referencias AS (
    SELECT c.nombre_categoria AS categoria, p.estado, pg_catalog.count(*) AS referencias,
      COALESCE(pg_catalog.sum(a.total), 0)::bigint AS sinonimos
    FROM public.productos_referencia p
    JOIN public.categorias_agricolas c ON c.id_categoria = p.id_categoria
    LEFT JOIN sinonimos a ON a.id_producto_referencia = p.id
    GROUP BY c.nombre_categoria, p.estado
  ), dias AS (
    SELECT (p_inicio + serie.desplazamiento) AS fecha,
      COALESCE(u.usuarios, 0) AS usuarios,
      COALESCE(u.productores, 0) AS productores,
      COALESCE(u.compradores, 0) AS compradores,
      COALESCE(u.administradores, 0) AS administradores,
      COALESCE(p.publicaciones, 0) AS publicaciones,
      COALESCE(p.visibles, 0) AS visibles,
      COALESCE(p.disponibles, 0) AS disponibles
    FROM pg_catalog.generate_series(0, p_fin - p_inicio) serie(desplazamiento)
    LEFT JOIN usuarios_dia u ON u.dia = p_inicio + serie.desplazamiento
    LEFT JOIN publicaciones_dia p ON p.dia = p_inicio + serie.desplazamiento
  )
  SELECT pg_catalog.jsonb_build_object(
    'totales', pg_catalog.jsonb_build_object(
      'usuarios', u.usuarios, 'productores', u.productores, 'compradores', u.compradores,
      'administradores', u.administradores, 'publicaciones', p.publicaciones,
      'visibles', p.visibles, 'disponibles', p.disponibles,
      'categorias', (SELECT pg_catalog.count(*) FROM public.categorias_agricolas),
      'referencias', (SELECT COALESCE(pg_catalog.sum(r.referencias), 0) FROM referencias r),
      'sinonimos', (SELECT COALESCE(pg_catalog.sum(r.sinonimos), 0) FROM referencias r)
    ),
    'periodo_previo', pg_catalog.jsonb_build_object('usuarios', u.anteriores, 'publicaciones', p.anteriores),
    'dias', (SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(d) ORDER BY d.fecha) FROM dias d),
    'fases', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(f) ORDER BY f.total DESC, f.nombre) FROM fases f), '[]'::jsonb),
    'categorias', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(c) ORDER BY c.total DESC, c.nombre) FROM categorias c), '[]'::jsonb),
    'provincias', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(z) ORDER BY z.publicaciones DESC, z.productores DESC, z.nombre) FROM provincias z), '[]'::jsonb),
    'productos', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(x) ORDER BY x.total DESC, x.nombre) FROM productos x), '[]'::jsonb),
    'referencias', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(r) ORDER BY r.categoria, r.estado) FROM referencias r), '[]'::jsonb)
  ) INTO resultado
  FROM usuarios_totales u CROSS JOIN publicaciones_totales p;

  RETURN resultado;
END;
$estadisticas$;

ALTER FUNCTION public.agro_admin_estadisticas(date, date) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agro_admin_estadisticas(date, date)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_admin_estadisticas(date, date) TO authenticated;

COMMENT ON FUNCTION public.agro_admin_estadisticas(date, date) IS
  'Agregados administrativos. Las fechas representan días civiles de Ecuador continental.';

COMMIT;
