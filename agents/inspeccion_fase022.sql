-- FASE-02.2. Solo metadatos y totales, sin identificadores de usuarios o productos.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout='15s';
WITH m AS (SELECT version, version||'_'||coalesce(name,'') AS n FROM supabase_migrations.schema_migrations),
c AS (SELECT t.relname||'.'||a.attname AS k, a.atttypid::regtype::text AS tipo
FROM pg_attribute a JOIN pg_class t ON t.oid=a.attrelid WHERE t.relnamespace='public'::regnamespace AND a.attnum>0 AND NOT a.attisdropped),
f AS (SELECT unnest(ARRAY['auth.uid()','private.has_role(text)','private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario)','private.ped01_comprometido(uuid,uuid)','public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)','public.agro_pasar_a_canales_alternativos(text,numeric,numeric,text,bigint,boolean)','public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)']) AS firma)
SELECT '01 historial' AS control,count(*)||' / '||max(version)||' / '||md5(string_agg(n,'|' ORDER BY version)) AS resultado FROM m
UNION ALL SELECT '02 posteriores',coalesce(string_agg(n,', ' ORDER BY version),'ninguna') FROM m WHERE version>'20261216221007'
UNION ALL SELECT '03 producto',string_agg(split_part(k,'.',2)||'='||tipo,', ' ORDER BY k) FROM c WHERE k IN ('productos.id_producto','productos.id_productor','productos.id_categoria','productos.id_fase_actual','productos.fecha_estimada_cosecha','productos.fecha_real_cosecha')
UNION ALL SELECT '04 historial',string_agg(split_part(k,'.',2)||'='||tipo,', ' ORDER BY k) FROM c WHERE k LIKE 'historial_fases_producto.%'
UNION ALL SELECT '05 contratos ausentes',coalesce(string_agg(firma,', '),'ninguno') FROM f WHERE to_regprocedure(firma) IS NULL
UNION ALL SELECT '06 colisiones',concat_ws(', ',to_regclass('private.fase021_cosechas'),to_regclass('private.fase021_reglas'),to_regclass('private.fase022_operaciones'),(SELECT string_agg(proname,', ') FROM pg_proc WHERE proname IN ('agro_confirmar_cosecha','agro_consultar_cosecha','agro_admin_configurar_periodos','agro_admin_listar_periodos','agro_evaluar_mis_fases','fase021_evaluar','fase022_recibo')))
UNION ALL SELECT '07 comerciales / sin historial',count(*)||' / '||count(*) FILTER(WHERE NOT EXISTS(SELECT FROM public.historial_fases_producto h WHERE h.id_producto=p.id_producto)) FROM public.productos p JOIN public.fases_comercializacion s ON s.id_fase=p.id_fase_actual WHERE lower(btrim(s.nombre_fase)) IN ('venta directa','canales alternativos')
UNION ALL SELECT '08 auxiliares',string_agg(k||'='||tipo,', ' ORDER BY k) FROM c WHERE k IN ('categorias_agricolas.id_categoria','movimientos_inventario.id_movimiento','usuarios.id_usuario','fases_comercializacion.id_fase')
ORDER BY 1;
ROLLBACK;

-- FASE-02.2. Contrastar zona, fecha e integridad sin exportar datos individuales.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout='15s';
WITH lotes AS (SELECT p.id_fase_actual,h.* FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual LEFT JOIN LATERAL (SELECT id_fase_nueva,fecha_transicion,count(*) OVER(PARTITION BY fecha_transicion) AS n FROM public.historial_fases_producto a WHERE a.id_producto=p.id_producto ORDER BY fecha_transicion DESC LIMIT 1) h ON true WHERE lower(btrim(f.nombre_fase)) IN ('venta directa','canales alternativos'))
SELECT '01 tipo / defecto / zona' AS control, data_type||' / '||coalesce(column_default,'NULL')||' / '||current_setting('TimeZone') AS resultado FROM information_schema.columns WHERE table_schema='public' AND table_name='historial_fases_producto' AND column_name='fecha_transicion'
UNION ALL SELECT '02 anomalias UTC',count(*)::text FROM lotes WHERE fecha_transicion IS NULL OR n<>1 OR id_fase_actual IS DISTINCT FROM id_fase_nueva OR fecha_transicion AT TIME ZONE 'UTC'>now()
UNION ALL SELECT '03 zonas configuradas',coalesce(string_agg(DISTINCT v,', '),'ninguna') FROM pg_db_role_setting CROSS JOIN LATERAL unnest(setconfig) v WHERE lower(v) LIKE 'timezone=%'
UNION ALL SELECT '04 columnas faltantes',coalesce(string_agg(k,', '),'ninguna') FROM unnest(ARRAY['private.reservas_pedido.id_reserva','private.reservas_pedido.id_pedido','private.reservas_pedido.id_detalle','private.reservas_pedido.id_producto','private.negociaciones_comerciales.estado','private.negociaciones_comerciales.id_producto','private.negociaciones_comerciales.id_negociacion','public.pedidos.id_negociacion','public.pedidos.estado_pedido','public.productos.estado_publicacion','public.productos.cantidad_disponible','public.productos.unidad_medida','public.tipos_usuario.nombre_tipo','public.usuarios.id_tipo_usuario']) k WHERE NOT EXISTS (SELECT FROM information_schema.columns WHERE table_schema||'.'||table_name||'.'||column_name=k)
ORDER BY 1;
ROLLBACK;
