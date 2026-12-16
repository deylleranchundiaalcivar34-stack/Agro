-- HAB-06.2. Complemento de verificar para las RPC llamadas desde el candidato.
-- Solo catálogo. La presencia y los permisos no prueban el uso con JWT reales.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '20s';
WITH requeridas(etapa, firma) AS (VALUES
  ('ventas','public.agro_consultar_inventario(uuid)'),
  ('ventas','public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamptz,timestamptz,bigint,integer)'),
  ('ventas','public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)'),
  ('ventas','public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid)'),
  ('ventas','public.agro_verificar_venta_externa(uuid,uuid,jsonb)'),
  ('pedidos','public.agro_listar_mis_pedidos(text,text,text,timestamptz,uuid,integer)'),
  ('pedidos','public.agro_consultar_pedido_acuerdo(uuid)'),
  ('pedidos','public.agro_confirmar_pedido(uuid,uuid,integer,uuid)'),
  ('pedidos','public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)'),
  ('pedidos','public.agro_consultar_recibo_pedido(uuid,uuid)'),
  ('pedidos','public.comp01_listar(uuid,integer,timestamptz,uuid)'),
  ('pedidos','public.neg01_consultar(uuid)'),
  ('pedidos','public.comp01_operar(text,uuid,uuid,numeric,text,numeric)'),
  ('pedidos','public.neg01_operar(text,uuid,uuid,uuid,uuid,integer,numeric,text,numeric,text,text)')
), firmas AS (
  SELECT etapa, firma, to_regprocedure(firma)::oid AS funcion FROM requeridas
)
SELECT etapa, firma, funcion IS NOT NULL AS existe,
       has_function_privilege('authenticated',funcion,'EXECUTE') AS permite_autenticado,
       has_function_privilege('anon',funcion,'EXECUTE') AS permite_anonimo
FROM firmas ORDER BY etapa DESC, firma;
ROLLBACK;
