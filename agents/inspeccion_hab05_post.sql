-- HAB-05. Solo después de la migración 49, con lectura privada autorizada.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';

-- Antes de activar se esperan tres filas en false y corte en true.
SELECT e.operacion, c.habilitada, c.habilitada IS FALSE AS cerrada,
       EXISTS (SELECT FROM private.agro_inventario_corte WHERE habilitado) AS corte
FROM (VALUES ('inventario'), ('ventas_externas'), ('confirmar_pedidos')) e(operacion)
LEFT JOIN private.agro_operaciones_comerciales c USING (operacion)
ORDER BY 1;

-- El cliente autenticado solo necesita ejecutar el resumen, sin acceso al control.
SELECT r.rolname, has_function_privilege(r.oid,
  'public.agro_resumir_mis_publicaciones(uuid[])','EXECUTE') AS resumen,
  has_any_column_privilege(r.oid,'private.agro_operaciones_comerciales','SELECT,INSERT,UPDATE,REFERENCES')
    OR has_table_privilege(r.oid,'private.agro_operaciones_comerciales','DELETE,TRUNCATE,TRIGGER') AS acceso_control
FROM pg_roles r WHERE rolname IN ('anon','authenticated','service_role','authenticator','agro_direct_sale_executor')
ORDER BY 1;
ROLLBACK;
