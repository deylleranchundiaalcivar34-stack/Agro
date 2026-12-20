-- HAB-01. Ejecutar el bloque completo solo con autorización y desde una sesión
-- de inspección con lectura de los catálogos y tablas privadas. Salida interna.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '60s';
SET LOCAL lock_timeout = '3s';

-- Comparar el listado con las 46 versiones previas y los pasos 47 a 49 de HAB-05. Un marcador no certifica su cuerpo.
SELECT current_setting('transaction_read_only') AS solo_lectura,
       version, name, statements IS NULL AS sin_sql_registrado, count(*) OVER () AS total
FROM supabase_migrations.schema_migrations ORDER BY version;

-- Catálogo y permisos efectivos, incluidos roles accesibles por SET ROLE.
WITH objetos(nombre) AS (
  VALUES ('public.productos'), ('public.usuarios'), ('public.movimientos_inventario'),
    ('public.pedidos'), ('public.detalles_pedido'), ('private.ventas_externas'),
    ('private.reservas_pedido'), ('private.recibos_pedido'), ('private.eventos_pedido'),
    ('private.agro_inventario_piloto'), ('private.agro_inventario_corte'),
    ('private.ped01_confirmacion_piloto'), ('private.negociaciones_comerciales'),
    ('private.propuestas_comerciales'), ('private.agro_operaciones_comerciales')
), roles AS (
  SELECT c.rolname AS cliente, r.oid, r.rolname, r.rolbypassrls, r.rolsuper
  FROM pg_roles c JOIN pg_roles r ON c.oid = r.oid OR pg_has_role(c.oid, r.oid, 'SET')
  WHERE c.rolname IN ('anon','authenticated','service_role','authenticator')
)
SELECT o.nombre, c.oid IS NOT NULL AS existe, pg_get_userbyid(c.relowner) AS propietario,
       c.relrowsecurity AS rls, c.relforcerowsecurity AS fuerza_rls,
       (SELECT jsonb_agg(to_jsonb(p)) FROM pg_policies p
        WHERE p.schemaname || '.' || p.tablename = o.nombre) AS politicas,
       (SELECT jsonb_agg(jsonb_build_object('nombre', t.tgname, 'estado', t.tgenabled,
         'definicion', pg_get_triggerdef(t.oid))) FROM pg_trigger t
        WHERE t.tgrelid = c.oid AND NOT t.tgisinternal) AS triggers,
       (SELECT jsonb_agg(pg_get_constraintdef(k.oid)) FROM pg_constraint k
        WHERE k.conrelid = c.oid) AS restricciones,
       (SELECT jsonb_agg(jsonb_build_object('definicion', pg_get_indexdef(i.indexrelid),
         'valido', i.indisvalid, 'listo', i.indisready))
        FROM pg_index i WHERE i.indrelid = c.oid) AS indices,
       (SELECT jsonb_agg(jsonb_build_object('cliente', r.cliente, 'rol', r.rolname,
         'bypass_rls', r.rolbypassrls OR r.rolsuper,
         'delete', has_table_privilege(r.oid,c.oid,'DELETE'),
         'truncate', has_table_privilege(r.oid,c.oid,'TRUNCATE'),
         'trigger', has_table_privilege(r.oid,c.oid,'TRIGGER'),
         'insert_columnas', ARRAY(SELECT a.attname FROM pg_attribute a WHERE a.attrelid = c.oid
           AND a.attnum > 0 AND NOT a.attisdropped AND has_column_privilege(r.oid,c.oid,a.attnum,'INSERT')
           ORDER BY a.attnum),
         'update_columnas', ARRAY(SELECT a.attname FROM pg_attribute a WHERE a.attrelid = c.oid
           AND a.attnum > 0 AND NOT a.attisdropped AND has_column_privilege(r.oid,c.oid,a.attnum,'UPDATE')
           ORDER BY a.attnum)) ORDER BY r.cliente,r.rolname) FROM roles r WHERE c.oid IS NOT NULL) AS permisos
FROM objetos o LEFT JOIN pg_class c ON c.oid = to_regclass(o.nombre) ORDER BY o.nombre;

-- Todas las sobrecargas relevantes y funciones disparadas por las tablas críticas.
SELECT n.nspname AS esquema, p.proname, pg_get_function_identity_arguments(p.oid) AS argumentos,
       pg_get_userbyid(p.proowner) AS propietario, p.prosecdef, p.proconfig, p.proacl,
       ARRAY(SELECT r.rolname FROM pg_roles r WHERE has_function_privilege(r.oid,p.oid,'EXECUTE')
         ORDER BY r.rolname) AS roles_execute,
       md5(replace(pg_get_functiondef(p.oid), E'\r\n', E'\n')) AS huella,
       pg_get_functiondef(p.oid) AS definicion
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE p.prokind = 'f' AND (
  (n.nspname IN ('public','private','agro_direct_sale_private') AND
    p.proname ~ 'inventario|venta_externa|agro_operacion_habilitada|agro_resumir_mis_publicaciones|ped01|pedido|order|^agro_pasar_a_|^neg01_|^comp01_|^has_role$')
  OR EXISTS (SELECT FROM pg_trigger t WHERE t.tgfoid = p.oid AND NOT t.tgisinternal
    AND t.tgrelid IN (to_regclass('public.productos'), to_regclass('public.movimientos_inventario'),
      to_regclass('public.pedidos'), to_regclass('public.detalles_pedido'))))
ORDER BY esquema, p.proname, argumentos;

-- Desde aquí se requiere el esquema de los tres pilotos. Si falta un objeto,
-- detener el diagnóstico de datos y reconciliar primero el resultado de catálogo.
SELECT 'inventario_y_ventas' AS control, operacion, count(*) AS permisos,
       count(*) FILTER (WHERE vence_en > transaction_timestamp()) AS vigentes
FROM private.agro_inventario_piloto GROUP BY operacion
UNION ALL
SELECT 'pedidos','confirmar',count(*),count(*) FILTER (WHERE vence_en > transaction_timestamp())
FROM private.ped01_confirmacion_piloto
UNION ALL
SELECT 'corte','alta_automatica',count(*),count(*) FILTER (WHERE habilitado)
FROM private.agro_inventario_corte;

-- Clasificación agregada. Ningún valor almacenado demuestra stock físico.
WITH libro AS (
  SELECT m.*, lag(saldo_posterior) OVER (PARTITION BY id_producto ORDER BY id_movimiento) AS anterior_libro
  FROM public.movimientos_inventario m
), resumen AS (
  SELECT id_producto, count(*) FILTER (WHERE tipo = 'apertura') AS aperturas,
         bool_or(anterior_libro IS NOT NULL AND saldo_anterior IS DISTINCT FROM anterior_libro) AS salto,
         sum(CASE WHEN tipo = 'reserva' THEN cantidad
                  WHEN tipo IN ('liberacion_reserva','entrega_reserva','perdida_reservada') THEN -cantidad
                  ELSE 0 END) AS comprometido
  FROM libro GROUP BY id_producto
), ultimo AS (
  SELECT DISTINCT ON (id_producto) id_producto,tipo,unidad_medida,cantidad,saldo_posterior
  FROM libro ORDER BY id_producto,id_movimiento DESC
), clasificacion AS (
  SELECT lower(btrim(f.nombre_fase)) AS fase, p.unidad_medida, p.estado_publicacion,
    CASE
      WHEN r.id_producto IS NOT NULL AND (r.aperturas <> 1 OR r.salto OR r.comprometido < 0
        OR u.saldo_posterior + r.comprometido > 99999999.99
        OR u.unidad_medida IS DISTINCT FROM p.unidad_medida
        OR p.cantidad_disponible IS DISTINCT FROM
           CASE WHEN u.tipo = 'destino_organico' THEN u.cantidad ELSE u.saldo_posterior END)
        THEN 'libro_por_conciliar'
      WHEN u.tipo = 'destino_organico' THEN 'destino_organico'
      WHEN r.id_producto IS NOT NULL THEN 'con_apertura'
      WHEN t.nombre_tipo = 'producer' AND lower(btrim(f.nombre_fase)) IN ('venta directa','canales alternativos')
        AND p.unidad_medida IN ('kg','lb','unidad') THEN 'pendiente_conteo_fisico'
      ELSE 'fuera_de_incorporacion'
    END AS diagnostico,
    coalesce(r.comprometido, 0) > 0 AS con_reservas
  FROM public.productos p LEFT JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
  LEFT JOIN public.usuarios a ON a.id_usuario = p.id_productor
  LEFT JOIN public.tipos_usuario t ON t.id_tipo_usuario = a.id_tipo_usuario
  LEFT JOIN resumen r ON r.id_producto = p.id_producto
  LEFT JOIN ultimo u ON u.id_producto = p.id_producto
)
SELECT fase, unidad_medida, estado_publicacion, diagnostico, con_reservas, count(*) AS productos
FROM clasificacion GROUP BY 1,2,3,4,5 ORDER BY 1,2,3,4,5;

-- Línea base de conservación. Saldo comprometido calculado por reserva, no por estado visual.
WITH reservas AS (
  SELECT r.id_reserva,
    count(*) FILTER (WHERE m.tipo = 'reserva') AS inicios,
    coalesce(sum(CASE WHEN m.tipo = 'reserva' THEN m.cantidad ELSE -m.cantidad END), 0) AS pendiente
  FROM private.reservas_pedido r LEFT JOIN public.movimientos_inventario m USING (id_reserva)
  GROUP BY r.id_reserva
)
SELECT (SELECT count(*) FROM public.pedidos WHERE id_negociacion IS NULL) AS pedidos_historicos,
       (SELECT count(*) FROM public.pedidos WHERE id_negociacion IS NOT NULL) AS pedidos_canonicos,
       (SELECT count(*) FROM public.detalles_pedido) AS detalles,
       (SELECT count(*) FROM public.movimientos_inventario) AS movimientos,
       (SELECT count(*) FROM private.ventas_externas) AS ventas_y_correcciones,
       (SELECT count(*) FROM private.eventos_pedido) AS eventos,
       (SELECT count(*) FROM private.recibos_pedido) AS recibos,
       count(*) AS reservas, count(*) FILTER (WHERE pendiente > 0) AS reservas_abiertas,
       count(*) FILTER (WHERE inicios <> 1 OR pendiente < 0) AS reservas_por_conciliar
FROM reservas;
ROLLBACK;
