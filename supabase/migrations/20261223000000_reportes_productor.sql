-- SOLO LOCAL. Lectura agregada; no cambia productos, relojes, reservas ni PED-01.
BEGIN;
SET LOCAL lock_timeout = '5s';

CREATE FUNCTION public.agro_reportes_productor(p_inicio date, p_fin date, p_umbral integer DEFAULT 20)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $fn$
DECLARE
  actor uuid := auth.uid();
  desde timestamptz;
  hasta timestamptz;
  resultado jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Se requiere un productor autenticado.' USING ERRCODE = '42501';
  END IF;
  IF p_inicio IS NULL OR p_fin IS NULL OR NOT isfinite(p_inicio) OR NOT isfinite(p_fin)
    OR p_inicio < DATE '2000-01-01' OR p_inicio > p_fin
    OR p_fin > (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date
    OR p_fin - p_inicio > 365 OR p_umbral IS NULL OR p_umbral NOT BETWEEN 5 AND 50 THEN
    RAISE EXCEPTION 'Período o umbral inválido.' USING ERRCODE = '22023';
  END IF;
  desde := p_inicio::timestamp AT TIME ZONE 'America/Guayaquil';
  hasta := (p_fin + 1)::timestamp AT TIME ZONE 'America/Guayaquil';

  WITH propios AS MATERIALIZED (
    SELECT p.*, f.nombre_fase AS fase FROM public.productos p
    LEFT JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    WHERE p.id_productor = actor
  ), consultas AS MATERIALIZED (
    SELECT s.id_producto, s.created_at FROM public.solicitudes_contacto s
    JOIN propios p USING (id_producto) WHERE s.created_at >= desde AND s.created_at < hasta
  ), solicitudes AS (
    SELECT id_producto, count(*) AS total FROM consultas GROUP BY id_producto
  ), libro AS (
    SELECT m.id_producto, count(*) AS total FROM public.movimientos_inventario m
    JOIN propios p USING (id_producto) WHERE m.registrado_en >= desde AND m.registrado_en < hasta
    GROUP BY m.id_producto
  ), ordenes AS MATERIALIZED (
    -- Fechas históricas sin zona no se reinterpretan con la zona de la conexión.
    SELECT o.id_pedido, o.estado_pedido, o.monto_total, to_jsonb(o)->>'moneda' AS moneda,
      coalesce(
        CASE WHEN (to_jsonb(o)->>'confirmado_en') ~ '(Z|[+-][0-9]{2}:[0-9]{2})$'
          THEN (to_jsonb(o)->>'confirmado_en')::timestamptz END,
        CASE WHEN (to_jsonb(o)->>'fecha_pedido') ~ '(Z|[+-][0-9]{2}:[0-9]{2})$'
          THEN (to_jsonb(o)->>'fecha_pedido')::timestamptz END,
        CASE WHEN (to_jsonb(o)->>'created_at') ~ '(Z|[+-][0-9]{2}:[0-9]{2})$'
          THEN (to_jsonb(o)->>'created_at')::timestamptz END) AS fecha
    FROM public.pedidos o WHERE o.id_productor = actor
  ), pedidos_periodo AS MATERIALIZED (
    SELECT * FROM ordenes WHERE fecha >= desde AND fecha < hasta
  ), pedidos_producto AS (
    SELECT d.id_producto, count(DISTINCT o.id_pedido) AS total
    FROM public.detalles_pedido d JOIN pedidos_periodo o USING (id_pedido)
    JOIN propios p USING (id_producto) GROUP BY d.id_producto
  ), datos AS MATERIALIZED (
    -- Reutiliza HAB-03.1: un saldo no conciliado permanece NULL, nunca cero.
    SELECT p.id_producto, p.nombre_producto, p.unidad_medida, p.fase, p.created_at,
      p.estado_publicacion, (s.item->>'disponible')::numeric AS disponible,
      (s.item->>'reservado')::numeric AS reservado,
      apertura.saldo_posterior AS base,
      coalesce(c.total,0) AS solicitudes, coalesce(m.total,0) AS movimientos,
      coalesce(o.total,0) AS pedidos
    FROM propios p
    LEFT JOIN LATERAL jsonb_array_elements(public.agro_resumir_mis_publicaciones(ARRAY[p.id_producto])) s(item) ON true
    LEFT JOIN solicitudes c USING (id_producto)
    LEFT JOIN libro m USING (id_producto)
    LEFT JOIN pedidos_producto o USING (id_producto)
    LEFT JOIN LATERAL (
      SELECT h.saldo_posterior FROM public.movimientos_inventario h
      WHERE h.id_producto=p.id_producto AND h.tipo='apertura' AND h.unidad_medida=p.unidad_medida
      ORDER BY h.id_movimiento LIMIT 1
    ) apertura ON true
  ), clasificados AS MATERIALIZED (
    SELECT *, disponible = 0 AS agotado,
      disponible > 0 AND base > 0 AND disponible <= base * p_umbral / 100.0 AS bajo,
      solicitudes=0 AND movimientos=0 AND pedidos=0 AS sin_actividad
    FROM datos
  ), visitas AS MATERIALIZED (
    SELECT v.id_solicitud,v.estado,v.creado_at FROM public.solicitudes_visita v
    WHERE v.id_productor=actor AND v.creado_at>=desde AND v.creado_at<hasta
  ), rutas AS (
    -- Relación actual explícita de incorporación, no atribución por coordenadas.
    SELECT r.id_recorrido,r.titulo,count(*) AS incorporadas,
      count(*) FILTER(WHERE v.estado='aceptada') AS aceptadas
    FROM public.recorrido_paradas rp JOIN public.recorridos r USING(id_recorrido)
    JOIN visitas v ON v.id_solicitud=rp.id_solicitud_visita
    WHERE rp.id_productor=actor AND r.id_productor=actor
    GROUP BY r.id_recorrido,r.titulo ORDER BY incorporadas DESC,r.id_recorrido LIMIT 10
  ), paradas AS (
    SELECT rp.etiqueta_publica AS nombre,count(*) AS solicitudes,
      count(*) FILTER(WHERE v.estado='aceptada') AS aceptadas
    FROM public.recorrido_paradas rp JOIN visitas v ON v.id_solicitud=rp.id_solicitud_visita
    WHERE rp.id_productor=actor AND rp.es_publica IS TRUE AND rp.etiqueta_publica IS NOT NULL
    GROUP BY rp.etiqueta_publica ORDER BY solicitudes DESC,nombre LIMIT 10
  ), horas AS (
    SELECT extract(hour FROM creado_at AT TIME ZONE 'America/Guayaquil')::integer AS hora,count(*) AS total
    FROM visitas GROUP BY 1 ORDER BY 1
  )
  SELECT jsonb_build_object(
    'version',1,'productor',actor,'inicio',p_inicio,'fin',p_fin,'umbral',p_umbral,
    'generado_en',statement_timestamp(),
    'totales',jsonb_build_object(
      'publicados',(SELECT count(*) FROM propios WHERE created_at>=desde AND created_at<hasta),
      'activos',(SELECT count(*) FROM propios WHERE estado_publicacion IS TRUE),
      'productos',(SELECT count(*) FROM propios),
      'agotados',(SELECT count(*) FROM clasificados WHERE agotado),
      'bajos',(SELECT count(*) FROM clasificados WHERE bajo),
      'sin_stock_verificado',(SELECT count(*) FROM clasificados WHERE disponible IS NULL OR reservado IS NULL),
      'sin_base_umbral',(SELECT count(*) FROM clasificados WHERE disponible>0 AND (base IS NULL OR base<=0)),
      'sin_actividad',(SELECT count(*) FROM clasificados WHERE sin_actividad),
      'alta_consulta_bajo_stock',(SELECT count(*) FROM clasificados WHERE solicitudes>=3 AND (bajo OR agotado)),
      'solicitudes',(SELECT count(*) FROM consultas),
      'acuerdos',(SELECT count(*) FROM private.negociaciones_comerciales n
        WHERE n.id_productor=actor AND n.creado_en>=desde AND n.creado_en<hasta AND n.estado='aceptada'),
      'confirmados',(SELECT count(*) FROM pedidos_periodo WHERE estado_pedido='confirmado'),
      'entregados',(SELECT count(*) FROM pedidos_periodo WHERE estado_pedido='entregado'),
      'cancelados',(SELECT count(*) FROM pedidos_periodo WHERE estado_pedido='cancelado'),
      'pedidos_sin_fecha',(SELECT count(*) FROM ordenes WHERE fecha IS NULL),
      'pedidos_sin_importe',(SELECT count(*) FROM pedidos_periodo WHERE monto_total IS NULL OR moneda IS DISTINCT FROM 'USD'),
      'valor_confirmado_usd',(SELECT coalesce(sum(monto_total),0) FROM pedidos_periodo
        WHERE moneda='USD' AND estado_pedido IN ('confirmado','en_preparacion','en_entrega','entregado','con_incidencia','cancelacion_solicitada')),
      'recorridos_realizados',(SELECT count(*) FROM public.recorrido_ejecuciones e
        WHERE e.id_productor=actor AND e.estado='finalizada' AND e.fin_real_at>=desde AND e.fin_real_at<hasta),
      'visitas_solicitadas',(SELECT count(*) FROM visitas),
      'visitas_aceptadas',(SELECT count(*) FROM visitas WHERE estado='aceptada'),
      'visitas_sin_vinculo',(SELECT count(*) FROM visitas v WHERE NOT EXISTS(
        SELECT FROM public.recorrido_paradas rp WHERE rp.id_productor=actor AND rp.id_solicitud_visita=v.id_solicitud))
    ),
    'productos',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id',id_producto,'nombre',nombre_producto,'unidad',unidad_medida,'fase',fase,
      'disponible',disponible,'reservado',reservado,
      'fisico',CASE WHEN disponible IS NOT NULL AND reservado IS NOT NULL THEN disponible+reservado END,
      'base',base,'solicitudes',solicitudes,'movimientos',movimientos,'pedidos',pedidos,
      'agotado',coalesce(agotado,false),'bajo',coalesce(bajo,false),'sin_actividad',sin_actividad
    ) ORDER BY solicitudes DESC,id_producto) FROM (
      SELECT * FROM clasificados ORDER BY solicitudes DESC,id_producto LIMIT 50
    ) muestra),'[]'::jsonb),
    'fases',coalesce((SELECT jsonb_agg(jsonb_build_object('nombre',fase,'total',total)) FROM (
      SELECT coalesce(fase,'Sin fase') AS fase,count(*) AS total FROM propios GROUP BY 1 ORDER BY 1
    ) f),'[]'::jsonb),
    'dias',coalesce((SELECT jsonb_agg(jsonb_build_object('nombre',dia,'total',total) ORDER BY dia) FROM (
      SELECT (created_at AT TIME ZONE 'America/Guayaquil')::date AS dia,count(*) AS total FROM consultas GROUP BY 1
    ) d),'[]'::jsonb),
    'movimientos',coalesce((SELECT jsonb_agg(jsonb_build_object('nombre',nombre_producto,'total',movimientos) ORDER BY movimientos DESC,id_producto)
      FROM (SELECT * FROM clasificados WHERE movimientos>0 ORDER BY movimientos DESC,id_producto LIMIT 10) m),'[]'::jsonb),
    'rutas',coalesce((SELECT jsonb_agg(jsonb_build_object('nombre',titulo,'total',incorporadas,'aceptadas',aceptadas)) FROM rutas),'[]'::jsonb),
    'paradas',coalesce((SELECT jsonb_agg(to_jsonb(paradas)) FROM paradas),'[]'::jsonb),
    'horas',coalesce((SELECT jsonb_agg(jsonb_build_object('nombre',lpad(hora::text,2,'0')||':00','total',total)) FROM horas),'[]'::jsonb)
  ) INTO resultado;
  RETURN resultado;
END;
$fn$;
REVOKE ALL ON FUNCTION public.agro_reportes_productor(date,date,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.agro_reportes_productor(date,date,integer) TO authenticated;
COMMENT ON FUNCTION public.agro_reportes_productor(date,date,integer) IS
  'Solo titular productor. Snapshot actual y cohortes del período; no escribe datos ni publica ubicaciones.';
COMMIT;
