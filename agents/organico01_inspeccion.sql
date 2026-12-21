-- ORG-01. Ejecutar completo con visibilidad de auditoría. No invoca RPC de negocio.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

-- A. Catálogo independiente de los datos. Si falta una dependencia de B,
-- ejecutar solo A entre el mismo BEGIN y ROLLBACK. No exportar cuerpos SQL.
WITH objetos AS (
  SELECT c.oid,n.nspname||'.'||c.relname AS objeto,c.relrowsecurity,c.relforcerowsecurity
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname IN ('public','private','storage') AND c.relkind IN ('r','p','v','m')
    AND c.relname ~ '(producto|organic|aprovechamiento|fase|inventario|reserva|pedido|contacto|conversacion|mensaje|chat|negociacion|operaciones_comerciales|^objects$)'
), informe AS (
  SELECT 'relacion' bloque,o.objeto,jsonb_build_object(
    'rls',o.relrowsecurity,'forzada',o.relforcerowsecurity,
    'columnas',(SELECT jsonb_object_agg(a.attname,jsonb_build_object(
      'tipo',format_type(a.atttypid,a.atttypmod),'obligatoria',a.attnotnull,
      'default_false',CASE WHEN a.attname='oferta_organica_activa'
        THEN pg_get_expr(d.adbin,d.adrelid)='false' END))
      FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
      WHERE a.attrelid=o.oid AND a.attnum>0 AND NOT a.attisdropped)) detalle FROM objetos o
  UNION ALL
  SELECT 'permisos',o.objeto,jsonb_build_object('rol',r.rolname,
    'leer',has_table_privilege(r.oid,o.oid,'SELECT'),'insertar',has_table_privilege(r.oid,o.oid,'INSERT'),
    'editar',has_table_privilege(r.oid,o.oid,'UPDATE'),'borrar',has_table_privilege(r.oid,o.oid,'DELETE'),
    'columnas_lectura',ARRAY(SELECT attname FROM pg_attribute WHERE attrelid=o.oid AND attnum>0
      AND NOT attisdropped AND has_column_privilege(r.oid,o.oid,attnum,'SELECT')),
    'columnas_edicion',ARRAY(SELECT attname FROM pg_attribute WHERE attrelid=o.oid AND attnum>0
      AND NOT attisdropped AND has_column_privilege(r.oid,o.oid,attnum,'UPDATE')))
  FROM objetos o CROSS JOIN pg_roles r WHERE r.rolname IN ('anon','authenticated')
  UNION ALL
  SELECT 'politica',o.objeto,jsonb_build_object('nombre',p.policyname,'modo',p.permissive,
    'roles',p.roles,'accion',p.cmd,'using',p.qual,'check',p.with_check)
  FROM objetos o JOIN pg_policies p ON o.objeto=p.schemaname||'.'||p.tablename
  UNION ALL
  SELECT 'trigger',o.objeto,jsonb_build_object('nombre',t.tgname,'estado',t.tgenabled,
    'funcion',t.tgfoid::regprocedure::text)
  FROM objetos o JOIN pg_trigger t ON t.tgrelid=o.oid WHERE NOT t.tgisinternal
  UNION ALL
  SELECT 'restriccion',o.objeto,jsonb_build_object('nombre',k.conname,'validada',k.convalidated,
    'regla',pg_get_constraintdef(k.oid))
  FROM objetos o JOIN pg_constraint k ON k.conrelid=o.oid WHERE k.contype='c'
  UNION ALL
  -- Las coincidencias de texto orientan la revisión. No demuestran autorización.
  SELECT 'rutina',n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')',
    jsonb_build_object('retorno',pg_get_function_result(p.oid),'definer',p.prosecdef,
      'anon',has_function_privilege('anon',p.oid,'EXECUTE'),
      'authenticated',has_function_privilege('authenticated',p.oid,'EXECUTE'),
      'uso_esquema_auth',has_schema_privilege('authenticated',n.oid,'USAGE'),
      'referencias',ARRAY(SELECT x FROM unnest(ARRAY['estado_publicacion','cantidad_disponible',
        'oferta_organica_activa','id_productor','auth.uid','has_role','destino_organico',
        'ped01_comprometido','reservas_pedido','agro_pasar_a_aprovechamiento_organico',
        'can_view_product','solicitudes_contacto','agro_exigir_operacion_habilitada']) x
        WHERE strpos(lower(p.prosrc),x)>0))
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','private') AND p.prokind='f'
    AND (p.proname ~ '(organic|aprovechamiento|producto|product|publicacion|inventario|venta|reserva|pedido|ped01|fase|chat|contact|solicitud|negocia|compra|comercial)'
      OR p.oid IN (SELECT tgfoid FROM pg_trigger JOIN objetos ON tgrelid=objetos.oid WHERE NOT tgisinternal))
)
SELECT * FROM informe ORDER BY 1,2;

-- B. Dependencias de HAB, PED y FASE. Identificador ordinal válido solo en esta lectura.
WITH lotes AS (
  SELECT row_number() OVER (ORDER BY p.id_producto) lote,p.id_producto,p.estado_publicacion,
    p.cantidad_disponible,p.unidad_medida,to_jsonb(p)->'oferta_organica_activa' oferta
  FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
  WHERE lower(btrim(f.nombre_fase))='aprovechamiento orgánico'
), libro AS (
  SELECT m.*,lag(m.saldo_posterior) OVER (PARTITION BY m.id_producto ORDER BY m.id_movimiento) previo
  FROM public.movimientos_inventario m JOIN lotes l USING(id_producto)
), reservas AS (
  SELECT r.id_producto,r.id_reserva,count(*) FILTER (WHERE m.tipo='reserva') inicios,
    sum(CASE WHEN m.tipo='reserva' THEN m.cantidad ELSE -m.cantidad END) saldo
  FROM private.reservas_pedido r JOIN lotes l USING(id_producto)
  LEFT JOIN libro m ON m.id_reserva=r.id_reserva AND m.id_producto=r.id_producto
  GROUP BY r.id_producto,r.id_reserva
), datos AS (
  SELECT l.lote,l.estado_publicacion,l.oferta,l.cantidad_disponible,l.unidad_medida,
    u.tipo ultimo_tipo,u.saldo_posterior saldo_comercial,CASE WHEN u.tipo='destino_organico' THEN u.cantidad END cantidad_destinada,
    CASE WHEN u.id_movimiento IS NULL THEN 'SIN LIBRO'
      WHEN u.tipo<>'destino_organico' OR u.saldo_posterior IS DISTINCT FROM 0
        OR u.cantidad IS DISTINCT FROM l.cantidad_disponible OR u.cantidad IS DISTINCT FROM u.saldo_anterior
        OR EXISTS (SELECT FROM libro m WHERE m.id_producto=l.id_producto AND
          (m.unidad_medida IS DISTINCT FROM l.unidad_medida OR
           CASE WHEN m.previo IS NULL THEN m.tipo<>'apertura' ELSE m.previo IS DISTINCT FROM m.saldo_anterior END))
      THEN 'REVISAR' ELSE 'CONCILIA' END libro_estado,
    (SELECT count(*) FROM reservas r WHERE r.id_producto=l.id_producto AND saldo>0) reservas_abiertas,
    (SELECT sum(saldo) FROM reservas r WHERE r.id_producto=l.id_producto AND saldo>0) reservado_positivo,
    (SELECT count(*) FROM reservas r WHERE r.id_producto=l.id_producto AND (inicios<>1 OR saldo<0 OR saldo IS NULL)) reservas_anomalas,
    (SELECT count(DISTINCT d.id_pedido) FROM public.detalles_pedido d LEFT JOIN public.pedidos o USING(id_pedido)
      WHERE d.id_producto=l.id_producto AND CASE WHEN o.id_negociacion IS NULL THEN
        lower(btrim(coalesce(o.estado_pedido,''))) NOT IN ('entregado','entregada','completado','completada','cancelado','cancelada')
        ELSE coalesce(o.estado_pedido,'') NOT IN ('entregado','cancelado') END) pedidos_abiertos,
    (SELECT count(*) FROM private.fase023_propuestas pr WHERE pr.id_producto=l.id_producto
      AND pr.estado IN ('pendiente','pospuesta')) propuestas_sin_cerrar
  FROM lotes l LEFT JOIN LATERAL (SELECT * FROM libro m WHERE m.id_producto=l.id_producto
    ORDER BY id_movimiento DESC LIMIT 1) u ON true
)
SELECT 'resumen' bloque,jsonb_build_object('organicos',count(*),'publicacion_invalida',
  count(*) FILTER (WHERE estado_publicacion IS DISTINCT FROM false),
  'columna_oferta',EXISTS(SELECT FROM pg_attribute WHERE attrelid='public.productos'::regclass
    AND attname='oferta_organica_activa' AND NOT attisdropped),
  'transicion',to_regprocedure('public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)')::text,
  'corte', (SELECT bool_or(habilitado) FROM private.agro_inventario_corte),
  'controles',(SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales),
  'recomendaciones',(SELECT count(*) FROM public.alternativas_aprovechamiento)) detalle FROM datos
UNION ALL SELECT 'lote',to_jsonb(d) FROM datos d
UNION ALL SELECT 'propuestas',jsonb_build_object('estado',estado,'total',count(*))
  FROM private.fase023_propuestas WHERE fase_destino='aprovechamiento orgánico' GROUP BY estado
ORDER BY 1 DESC;
ROLLBACK;
