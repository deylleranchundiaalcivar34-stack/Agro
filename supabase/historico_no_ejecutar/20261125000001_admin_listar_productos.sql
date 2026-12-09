-- Lectura administrativa con el mismo propietario que la RPC de usuarios.
-- postgres dispone de BYPASSRLS: esta alternativa ofrece menos aislamiento que un ejecutor independiente.
BEGIN;
DO $$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Instalar como postgres tras revisar esquema y privilegios';
  END IF;
END $$;
CREATE FUNCTION public.agro_admin_listar_productos(p_busqueda text DEFAULT '', p_categoria bigint DEFAULT NULL, p_fase text DEFAULT NULL, p_visible boolean DEFAULT NULL, p_limite integer DEFAULT 25, p_desplazamiento integer DEFAULT 0)
-- Limita la resolución implícita a objetos del sistema y sitúa los temporales al final.
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE resultado jsonb;
BEGIN
  -- El rol se comprueba en datos del servidor y nunca en metadatos del cliente.
  -- La función existente debe negar una identidad ausente; false y NULL se rechazan.
  IF auth.uid() IS NULL OR private.has_role('admin') IS NOT TRUE THEN
    RAISE EXCEPTION 'Acceso administrativo requerido' USING ERRCODE='42501';
  END IF;
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_desplazamiento IS NULL OR p_desplazamiento < 0 OR pg_catalog.length(COALESCE(p_busqueda,'')) > 200 OR (p_categoria IS NOT NULL AND p_categoria < 1) OR (p_fase IS NOT NULL AND p_fase NOT IN ('Preventa','Venta directa','Canales alternativos','Aprovechamiento orgánico')) THEN
    RAISE EXCEPTION 'Parámetros inválidos' USING ERRCODE='22023';
  END IF;
  -- Los contadores aplican búsqueda, categoría y visibilidad antes del filtro de fase.
  WITH base AS (
    SELECT p.id_producto, p.nombre_producto, p.cantidad_disponible, p.unidad_medida, p.precio_unitario, p.fecha_estimada_cosecha, p.created_at, p.estado_publicacion, p.id_categoria,
      p.descripcion AS descripcion,
      COALESCE(c.nombre_categoria,'Sin categoría') AS categoria, COALESCE(f.nombre_fase,'Sin fase') AS fase,
      pg_catalog.btrim(pg_catalog.concat_ws(' ',u.nombres,u.apellidos)) AS productor
    FROM public.productos p LEFT JOIN public.usuarios u ON u.id_usuario=p.id_productor
    LEFT JOIN public.categorias_agricolas c ON c.id_categoria=p.id_categoria
    LEFT JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
    WHERE (p_categoria IS NULL OR p.id_categoria=p_categoria) AND (p_visible IS NULL OR p.estado_publicacion=p_visible)
      AND pg_catalog.strpos(pg_catalog.lower(pg_catalog.concat_ws(' ',p.nombre_producto,u.nombres,u.apellidos)),pg_catalog.lower(pg_catalog.btrim(COALESCE(p_busqueda,''))))>0
  ), filtrados AS (SELECT * FROM base WHERE p_fase IS NULL OR pg_catalog.lower(pg_catalog.btrim(fase))=pg_catalog.lower(p_fase)),
  pagina AS (SELECT * FROM filtrados ORDER BY created_at DESC NULLS LAST, id_producto DESC LIMIT p_limite OFFSET p_desplazamiento)
  SELECT pg_catalog.jsonb_build_object(
    'total',(SELECT pg_catalog.count(*) FROM filtrados),
    'contadores',(SELECT pg_catalog.jsonb_build_object('Preventa',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='preventa'),'Venta directa',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='venta directa'),'Canales alternativos',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='canales alternativos'),'Aprovechamiento orgánico',pg_catalog.count(*) FILTER (WHERE pg_catalog.lower(pg_catalog.btrim(fase))='aprovechamiento orgánico')) FROM base),
    'categorias',COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id',c.id_categoria,'nombre',c.nombre_categoria) ORDER BY c.nombre_categoria,c.id_categoria) FROM public.categorias_agricolas c),'[]'::jsonb),
    'productos',COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id',p.id_producto,'nombre',p.nombre_producto,'productor',p.productor,'categoria',p.categoria,'fase',p.fase,'cantidad',p.cantidad_disponible,'unidad',p.unidad_medida,'precio',CASE WHEN pg_catalog.lower(pg_catalog.btrim(p.fase))='aprovechamiento orgánico' THEN NULL ELSE p.precio_unitario END,'visible',p.estado_publicacion,'cosecha',p.fecha_estimada_cosecha,'registro',p.created_at,'descripcion',p.descripcion,'recomendaciones',CASE WHEN pg_catalog.lower(pg_catalog.btrim(p.fase))='aprovechamiento orgánico' THEN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('titulo',r.titulo_recomendacion,'descripcion',r.descripcion_proceso) ORDER BY r.titulo_recomendacion,r.id_alternativa) FROM (SELECT a.id_alternativa,a.titulo_recomendacion,a.descripcion_proceso FROM public.alternativas_aprovechamiento a WHERE a.id_categoria=p.id_categoria UNION ALL SELECT a.id_alternativa,a.titulo_recomendacion,a.descripcion_proceso FROM public.alternativas_aprovechamiento a WHERE a.id_categoria IS NULL AND NOT EXISTS (SELECT 1 FROM public.alternativas_aprovechamiento x WHERE x.id_categoria=p.id_categoria) AND a.id_alternativa=(SELECT g.id_alternativa FROM public.alternativas_aprovechamiento g WHERE g.id_categoria IS NULL ORDER BY g.titulo_recomendacion,g.id_alternativa LIMIT 1)) r),'[]'::jsonb) ELSE '[]'::jsonb END,'fotos',COALESCE((SELECT pg_catalog.jsonb_agg(foto.url_fotografia ORDER BY foto.id_fotografia::text) FROM public.fotografias_producto foto WHERE foto.id_producto=p.id_producto AND foto.url_fotografia IS NOT NULL),'[]'::jsonb)) ORDER BY p.created_at DESC NULLS LAST,p.id_producto DESC) FROM pagina p),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END $$;
-- Solo authenticated puede invocar la RPC; la función verifica identidad y rol.
ALTER FUNCTION public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_admin_listar_productos(text,bigint,text,boolean,integer,integer) TO authenticated;
COMMIT;
