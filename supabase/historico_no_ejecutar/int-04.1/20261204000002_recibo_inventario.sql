BEGIN;

-- Verifica el recibo de una operación propia sin invocar el escritor.
CREATE FUNCTION public.agro_verificar_movimiento_inventario(
  p_producto uuid, p_clave uuid, p_tipo text, p_cantidad numeric, p_motivo text
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  estado text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true
    OR NOT EXISTS (SELECT 1 FROM public.productos
      WHERE id_producto = p_producto AND id_productor = actor) THEN
    RAISE EXCEPTION 'Inventario no autorizado.' USING ERRCODE = '42501';
  END IF;
  IF p_clave IS NULL OR p_tipo IS NULL
    OR p_tipo NOT IN ('entrada','ajuste_positivo','ajuste_negativo','perdida')
    OR p_cantidad IS NULL OR p_cantidad NOT BETWEEN 0.01 AND 99999999.99
    OR p_cantidad <> pg_catalog.round(p_cantidad,2)
    OR p_motivo IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_motivo)) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'Argumentos de recibo inválidos.' USING ERRCODE = '22023';
  END IF;

  SELECT CASE WHEN id_responsable = actor AND tipo = p_tipo
      AND cantidad = p_cantidad AND motivo = pg_catalog.btrim(p_motivo)
    THEN 'confirmado' ELSE 'conflicto' END
    INTO estado FROM public.movimientos_inventario
    WHERE id_producto = p_producto AND clave_operacion = p_clave;
  RETURN pg_catalog.jsonb_build_object('estado', coalesce(estado,'ausente'));
END;
$fn$;

REVOKE ALL ON FUNCTION public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text)
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text)
  TO authenticated;

-- Conservar el propietario del libro y negar accesos indirectos incompatibles.
DO $acl$
DECLARE
  rutina regprocedure := 'public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text)'::regprocedure;
  dueno oid;
BEGIN
  SELECT proowner INTO STRICT dueno FROM pg_catalog.pg_proc WHERE oid = rutina;
  IF dueno <> (SELECT relowner FROM pg_catalog.pg_class
      WHERE oid = 'public.movimientos_inventario'::regclass)
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_roles r
      WHERE r.rolname IN ('anon','authenticated','service_role','agro_direct_sale_executor')
        AND (pg_catalog.pg_has_role(r.oid,dueno,'SET')
          OR (r.rolname <> 'authenticated' AND (
            pg_catalog.has_function_privilege(r.oid,rutina,'EXECUTE')
            OR pg_catalog.pg_has_role(r.oid,'authenticated','SET')))
          OR pg_catalog.has_table_privilege(r.oid,'public.movimientos_inventario',
            'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
          OR pg_catalog.has_any_column_privilege(r.oid,'public.movimientos_inventario',
            'SELECT,INSERT,UPDATE,REFERENCES'))
    ) THEN
    RAISE EXCEPTION 'Privilegios incompatibles con la verificación de inventario.' USING ERRCODE = '42501';
  END IF;
END;
$acl$;

COMMIT;