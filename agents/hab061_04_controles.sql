-- HAB-06.1 · Solo después de la 48. Validar el resumen tras la 49.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL statement_timeout = '45s';
SET LOCAL lock_timeout = '3s';
SET LOCAL row_security = off;

-- Mostrar en una misma salida controles, RLS y privilegios, sin ejecutar el resumen.
WITH roles AS (
  SELECT DISTINCT r.oid,r.rolname FROM pg_roles c JOIN pg_roles r
    ON c.oid=r.oid OR pg_has_role(c.oid,r.oid,'SET')
  WHERE c.rolname IN ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
), objetos AS (
  SELECT 'private.agro_operaciones_comerciales'::regclass AS tabla,
    to_regprocedure('public.agro_resumir_mis_publicaciones(uuid[])') AS resumen
), permisos AS (
  SELECT r.rolname,has_function_privilege(r.oid,o.resumen,'EXECUTE') AS ejecutar_resumen,
    has_any_column_privilege(r.oid,o.tabla,'SELECT,INSERT,UPDATE,REFERENCES')
    OR has_table_privilege(r.oid,o.tabla,'DELETE,TRUNCATE,TRIGGER') AS acceso_control
  FROM roles r CROSS JOIN objetos o
)
SELECT EXISTS (SELECT FROM private.agro_inventario_corte WHERE habilitado) AS corte,
  (SELECT relrowsecurity FROM pg_class,objetos WHERE oid=tabla) AS rls_control,
  (SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales) AS controles,
  (SELECT count(*)=3 AND count(DISTINCT operacion) FILTER (WHERE habilitada IS FALSE AND
    operacion IN ('inventario','ventas_externas','confirmar_pedidos'))=3
    FROM private.agro_operaciones_comerciales) AS tres_cerrados,
  (SELECT resumen IS NOT NULL FROM objetos) AS resumen_instalado,
  (SELECT bool_or(acceso_control) FROM permisos) AS algun_acceso_control,
  (SELECT jsonb_agg(to_jsonb(p) ORDER BY rolname) FROM permisos p) AS privilegios;
ROLLBACK;
