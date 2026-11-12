-- INCREMENTAL REVISABLE. NO EJECUTADA.
-- Ejecutar como postgres después de 20261112_product_organic_utilization.sql.
-- La RPC orgánica debe ocultar el producto; su dueño dedicado carecía de este UPDATE.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$
DECLARE rpc_oid oid; owner_oid oid;
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Ejecutar este parche como postgres';
  END IF;
  rpc_oid := pg_catalog.to_regprocedure('public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean)');
  SELECT oid INTO owner_oid FROM pg_catalog.pg_roles WHERE rolname = 'agro_direct_sale_executor';
  IF rpc_oid IS NULL OR owner_oid IS NULL OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc
    WHERE oid = rpc_oid AND proowner = owner_oid AND prosecdef
      AND prorettype = 'jsonb'::regtype
      AND proargnames = ARRAY['p_id_producto', 'p_fase_esperada', 'p_confirmado']
  ) THEN
    RAISE EXCEPTION 'Verificar primero la RPC orgánica y su dueño dedicado';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE oid = owner_oid
      AND (rolcanlogin OR rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb))
     OR pg_catalog.pg_has_role('authenticated', owner_oid, 'MEMBER')
     OR pg_catalog.pg_has_role('anon', owner_oid, 'MEMBER') THEN
    RAISE EXCEPTION 'El rol RPC tiene privilegios o membresías inesperados';
  END IF;
END;
$$;
-- Sólo una columna, sólo el dueño dedicado. RLS y autorización de la RPC siguen vigentes.
GRANT UPDATE (estado_publicacion) ON public.productos TO agro_direct_sale_executor;
COMMIT;
