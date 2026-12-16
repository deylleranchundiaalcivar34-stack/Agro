-- PED-01.6. Complementa inspeccion_inventario_pedidos_etapa_01.sql.
-- Ejecutar con el candidato a instalador, en una conexión autorizada de solo lectura.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;

WITH requeridas(nombre,dueno,rls) AS (
  VALUES ('public.pedidos',true,true), ('public.detalles_pedido',true,true),
    ('public.movimientos_inventario',true,true), ('public.neg01_actualizaciones',true,true),
    ('private.negociaciones_comerciales',true,true), ('private.propuestas_comerciales',false,true),
    ('public.conversaciones_privadas',false,true), ('public.solicitudes_contacto',false,true),
    ('public.productos',false,true), ('public.usuarios',false,false),
    ('public.fases_comercializacion',false,false), ('private.ventas_externas',false,true),
    ('private.agro_inventario_corte',false,true), ('private.agro_inventario_piloto',false,true)
), relaciones AS (
  SELECT r.*,c.oid,pg_get_userbyid(c.relowner) AS propietario,c.relrowsecurity,c.relforcerowsecurity
  FROM requeridas r LEFT JOIN pg_class c ON c.oid=to_regclass(r.nombre)
), columnas(tabla,nombre,tipo) AS (
  VALUES ('public.pedidos','id_pedido','uuid'), ('public.pedidos','id_comprador','uuid'),
    ('public.pedidos','id_productor','uuid'), ('public.pedidos','id_metodo_pago','integer'),
    ('public.pedidos','id_ubicacion_entrega','uuid'), ('public.pedidos','monto_total','numeric(10,2)'),
    ('public.detalles_pedido','precio_unitario_congelado','numeric(10,2)'),
    ('public.detalles_pedido','cantidad_solicitada','numeric(10,2)'),
    ('public.detalles_pedido','subtotal','numeric(10,2)'),
    ('public.detalles_pedido','id_detalle','uuid'),
    ('public.detalles_pedido','id_pedido','uuid'),
    ('public.detalles_pedido','id_producto','uuid'),
    ('public.productos','unidad_medida','text'),
    ('public.productos','cantidad_disponible','numeric(10,2)'),
    ('private.negociaciones_comerciales','id_conversacion','uuid'),
    ('private.negociaciones_comerciales','id_solicitud','uuid'),
    ('private.negociaciones_comerciales','origen','text'),
    ('private.negociaciones_comerciales','nombre_producto_publicado','text'),
    ('private.propuestas_comerciales','version','integer'),
    ('public.neg01_actualizaciones','revision','bigint')
), columnas_reales AS (
  SELECT x.*,format_type(a.atttypid,a.atttypmod) AS real
  FROM columnas x LEFT JOIN pg_attribute a
    ON a.attrelid=to_regclass(x.tabla) AND a.attname=x.nombre AND a.attnum>0 AND NOT a.attisdropped
), firmas(nombre,dueno) AS (
  VALUES ('auth.uid()',false), ('private.has_role(text)',false),
    ('private.can_access_order(uuid)',false), ('private.neg01_contexto(uuid)',false),
    ('private.agro_negociacion_elegible(public.productos,text,text,numeric)',false),
    ('public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)',false),
    ('public.comp01_operar(text,uuid,uuid,numeric,text,numeric)',false),
    ('public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)',true),
    ('public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamptz,timestamptz,bigint,integer)',true),
    ('private.agro_venta_externa_autorizar(uuid)',false),
    ('private.agro_venta_externa_detalle(public.movimientos_inventario,private.ventas_externas)',false),
    ('public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid)',false),
    ('public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)',false),
    ('public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)',false),
    ('public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)',false),
    ('public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid)',false),
    ('private.agro_inventario_proteger_saldo()',false)
), rutinas AS (
  SELECT f.*,p.oid,pg_get_userbyid(p.proowner) AS propietario,p.prosecdef,
    p.proconfig,md5(pg_get_functiondef(p.oid)) AS huella
  FROM firmas f LEFT JOIN pg_proc p ON p.oid=to_regprocedure(f.nombre)
), clientes(nombre) AS (
  VALUES ('anon'),('authenticated'),('authenticator'),('service_role'),('agro_direct_sale_executor')
), candidatos(nombre) AS (
  VALUES ('agro_confirmar_pedido'),('agro_operar_pedido'),('agro_consultar_pedido_acuerdo'),
    ('agro_consultar_recibo_pedido'),('agro_listar_mis_pedidos')
), claves(tabla,columnas) AS (
  VALUES ('public.pedidos',ARRAY['id_pedido']), ('public.detalles_pedido',ARRAY['id_detalle']),
    ('public.productos',ARRAY['id_producto']), ('public.usuarios',ARRAY['id_usuario']),
    ('public.neg01_actualizaciones',ARRAY['id_conversacion']),
    ('private.propuestas_comerciales',ARRAY['id_negociacion','id_propuesta','version']),
    ('private.propuestas_comerciales',ARRAY['id_negociacion','id_propuesta','estado'])
), problemas(motivo) AS (
  SELECT 'PostgreSQL 17 o superior requerido para verificar MAINTAIN'
  WHERE current_setting('server_version_num')::int<170000
  UNION ALL SELECT 'Relación ausente, propietario incorrecto o RLS incompatible: '||nombre
    FROM relaciones WHERE oid IS NULL OR (dueno AND propietario<>current_user)
      OR (rls AND (NOT relrowsecurity OR relforcerowsecurity))
  UNION ALL SELECT 'Columna ausente o tipo distinto: '||tabla||'.'||nombre FROM columnas_reales
    WHERE real IS DISTINCT FROM tipo
  UNION ALL SELECT 'Clave única no diferible ausente: '||k.tabla||' ('||array_to_string(k.columnas,', ')||')'
    FROM claves k WHERE NOT EXISTS (
      SELECT FROM pg_constraint c WHERE c.conrelid=to_regclass(k.tabla)
        AND c.contype IN ('p','u') AND c.convalidated AND NOT c.condeferrable
        AND (SELECT array_agg(a.attname::text ORDER BY col.orden)
          FROM unnest(c.conkey) WITH ORDINALITY col(numero,orden)
          JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=col.numero)=k.columnas)
  UNION ALL SELECT 'Firma ausente o propietario incorrecto: '||nombre FROM rutinas
    WHERE oid IS NULL OR (dueno AND propietario<>current_user)
  UNION ALL SELECT 'Rol ausente: '||nombre FROM clientes WHERE to_regrole(nombre) IS NULL
  UNION ALL SELECT 'El instalador carece de permisos sobre esquemas'
    WHERE NOT coalesce(has_schema_privilege(to_regnamespace('public'),'CREATE'),false)
       OR NOT coalesce(has_schema_privilege(to_regnamespace('private'),'CREATE'),false)
  UNION ALL SELECT 'Faltan referencias o permiso de trigger sobre tablas base'
    WHERE NOT coalesce(has_column_privilege(to_regclass('public.usuarios'),'id_usuario','REFERENCES'),false)
       OR NOT coalesce(has_column_privilege(to_regclass('public.productos'),'id_producto','REFERENCES'),false)
       OR NOT coalesce(has_table_privilege(to_regclass('public.productos'),'TRIGGER'),false)
  UNION ALL SELECT 'Falta el SELECT del rol authenticated para el listado con RLS'
    WHERE NOT coalesce(has_table_privilege(to_regrole('authenticated'),to_regclass('public.pedidos'),'SELECT'),false)
       OR NOT coalesce(has_table_privilege(to_regrole('authenticated'),to_regclass('public.detalles_pedido'),'SELECT'),false)
       OR NOT coalesce(has_column_privilege(to_regrole('authenticated'),to_regclass('public.productos'),'id_producto','SELECT'),false)
       OR NOT coalesce(has_column_privilege(to_regrole('authenticated'),to_regclass('public.productos'),'nombre_producto','SELECT'),false)
  UNION ALL SELECT 'Falta la política histórica de lectura de ' || r.nombre
    FROM relaciones r WHERE r.nombre IN ('public.pedidos','public.detalles_pedido')
      AND NOT EXISTS (SELECT FROM pg_policy p WHERE p.polrelid=r.oid AND p.polcmd IN ('r','*')
        AND to_regrole('authenticated')::oid=ANY(p.polroles)
        AND pg_get_expr(p.polqual,p.polrelid) LIKE '%can_access_order%')
  UNION ALL SELECT 'Falta el CHECK de inventario '||nombre
    FROM (VALUES ('movimientos_inventario_tipo_check'),('movimientos_inventario_balance_check')) x(nombre)
    WHERE NOT EXISTS (SELECT FROM pg_constraint c
      WHERE c.conrelid=to_regclass('public.movimientos_inventario') AND c.conname=x.nombre AND c.convalidated)
  UNION ALL SELECT 'Falta el trigger de sincronización de saldo existente'
    WHERE NOT EXISTS (SELECT FROM pg_trigger t WHERE t.tgrelid=to_regclass('public.productos')
      AND t.tgname='agro_inventario_proteger_saldo' AND t.tgenabled IN ('O','A'))
  UNION ALL SELECT 'Falta la señal NEG-01 en supabase_realtime (INSERT y UPDATE)'
    WHERE NOT EXISTS (SELECT FROM pg_publication_tables t JOIN pg_publication p USING(pubname)
      WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='neg01_actualizaciones'
        AND p.pubinsert AND p.pubupdate)
  UNION ALL SELECT 'La negociación canónica aún exige solicitud de contacto para COMP-01'
    WHERE NOT EXISTS (SELECT FROM pg_attribute a WHERE attrelid=to_regclass('private.negociaciones_comerciales')
      AND attname='id_solicitud' AND NOT attisdropped AND NOT attnotnull)
  UNION ALL SELECT 'Estado parcial o firma preexistente: public.'||c.nombre FROM candidatos c
    WHERE EXISTS (SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='public' AND p.proname=c.nombre)
  UNION ALL SELECT 'Estado parcial o tabla preexistente: '||nombre
    FROM (VALUES ('private.reservas_pedido'),('private.recibos_pedido'),('private.eventos_pedido'),
      ('private.ped01_confirmacion_piloto')) x(nombre)
    WHERE to_regclass(nombre) IS NOT NULL
  UNION ALL SELECT 'La función histórica de lectura no coincide con el contrato de seguridad'
    WHERE NOT EXISTS (SELECT FROM rutinas WHERE nombre='private.can_access_order(uuid)'
      AND prosecdef AND 'search_path=""'=ANY(proconfig))
)
SELECT jsonb_build_object(
  'version',current_setting('server_version'),'instalador',current_user,'modo',current_setting('transaction_read_only'),
  'dependencias_sin_bloqueos',NOT EXISTS (SELECT FROM problemas),
  'bloqueos',coalesce((SELECT jsonb_agg(motivo ORDER BY motivo) FROM problemas),'[]'::jsonb),
  'rutinas',(SELECT jsonb_agg(jsonb_build_object('firma',nombre,'propietario',propietario,'huella',huella)
    ORDER BY nombre) FROM rutinas),
  'huella_lectura_reportada','c0cd31f385c66becb7c075041caa576e',
  'hash_cuerpo_lectura',(SELECT md5(replace(p.prosrc,E'\r\n',E'\n')) FROM pg_proc p
    WHERE p.oid=to_regprocedure('private.can_access_order(uuid)')),
  'fotos_catalogo_opcional',to_regclass('public.fotografias_producto') IS NOT NULL,
  'roles_alcanzables',(SELECT jsonb_agg(jsonb_build_object('cliente',c.nombre,'rol',r.rolname,'bypassrls',r.rolbypassrls)
    ORDER BY c.nombre,r.rolname) FROM clientes c JOIN pg_roles r
    ON pg_has_role(to_regrole(c.nombre),r.oid,'SET') OR to_regrole(c.nombre)::oid=r.oid)
) AS inspeccion_ped01;
ROLLBACK;
