BEGIN;

-- Aplicar en la misma transacción que C2. Las autorizaciones básicas se conservan.
DO $pre$
BEGIN
  IF current_user <> session_user OR EXISTS (SELECT FROM private.agro_inventario_corte)
     OR NOT EXISTS (
       SELECT FROM pg_catalog.pg_class
       WHERE oid = 'private.agro_inventario_piloto'::regclass
         AND relowner = current_user::regrole AND relrowsecurity
     )
     OR pg_catalog.to_regprocedure('private.agro_inventario_exigir_piloto(uuid,text)') IS NULL
     OR pg_catalog.to_regclass('private.negociaciones_comerciales') IS NOT NULL THEN
    RAISE EXCEPTION 'Se requiere el piloto básico, corte vacío y ventas externas sin negociación.' USING ERRCODE = '55000';
  END IF;
END
$pre$;

ALTER TABLE private.agro_inventario_piloto
  DROP CONSTRAINT agro_inventario_piloto_operacion_check,
  ADD CONSTRAINT agro_inventario_piloto_operacion_check
    CHECK (operacion IN ('entrada','ajuste','perdida','venta_externa','correccion_venta_externa'));

-- Conserva las firmas de Flutter. El control compartido bloquea producto y
-- autorización antes de llamar al escritor transaccional y reutilizable de C2.
CREATE OR REPLACE FUNCTION public.agro_registrar_venta_externa(
  p_producto uuid,p_cantidad numeric,p_unidad text,p_canal text,p_clave uuid,
  p_fecha_efectiva date DEFAULT NULL,p_precio_unitario numeric DEFAULT NULL,
  p_importe_declarado numeric DEFAULT NULL,p_observacion text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto,'venta_externa');
  RETURN private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,p_unidad,p_fecha_efectiva,
    p_precio_unitario,p_importe_declarado,p_canal,p_observacion,NULL,NULL,NULL);
END
$fn$;

CREATE OR REPLACE FUNCTION public.agro_corregir_venta_externa(
  p_producto uuid,p_original bigint,p_cantidad numeric,p_motivo text,p_stock_recuperado boolean,p_clave uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto,'correccion_venta_externa');
  IF p_original IS NULL OR p_original <= 0 THEN
    RAISE EXCEPTION 'Se requiere la venta original.' USING ERRCODE = '22023';
  END IF;
  RETURN private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,NULL,NULL,
    NULL,NULL,NULL,NULL,p_original,p_motivo,p_stock_recuperado);
END
$fn$;

-- C2 comprueba sus ACL. Rechaza además sobrecargas y accesos alternativos
-- desde las cuentas cliente o el rol que atiende la API.
DO $acl$
DECLARE
  escritores constant regprocedure[] := ARRAY[
    'public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)'::regprocedure,
    'public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid)'::regprocedure
  ];
BEGIN
  IF EXISTS (SELECT FROM private.agro_inventario_piloto WHERE operacion IN ('venta_externa','correccion_venta_externa'))
     OR EXISTS (
       SELECT FROM pg_catalog.pg_proc p WHERE p.pronamespace='public'::regnamespace
         AND p.proname IN ('agro_registrar_venta_externa','agro_corregir_venta_externa')
         AND p.oid <> ALL(escritores)
     )
     OR EXISTS (
       SELECT FROM pg_catalog.pg_roles c JOIN pg_catalog.pg_roles d
         ON c.oid=d.oid OR pg_catalog.pg_has_role(c.oid,d.oid,'SET')
       WHERE c.rolname IN ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
         AND (pg_catalog.has_function_privilege(d.oid,
           'private.agro_venta_externa_escribir(uuid,uuid,numeric,text,date,numeric,numeric,text,text,bigint,text,boolean)',
           'EXECUTE')
           OR pg_catalog.has_function_privilege(d.oid,'private.agro_inventario_exigir_piloto(uuid,text)','EXECUTE')
           OR pg_catalog.has_table_privilege(d.oid,'private.agro_inventario_piloto',
             'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
           OR pg_catalog.has_any_column_privilege(d.oid,'private.agro_inventario_piloto',
             'SELECT,INSERT,UPDATE,REFERENCES'))
     ) THEN
    RAISE EXCEPTION 'Acceso alternativo o permisos previos incompatibles con el piloto.' USING ERRCODE = '42501';
  END IF;
END
$acl$;

COMMIT;
