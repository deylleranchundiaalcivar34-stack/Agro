-- Verificación sin escrituras. El generador la ejecuta dentro del lote antes de cerrarlo.
DO $verificar_ped01$
DECLARE
  tabla regclass;
  firma regprocedure;
  esperado record;
  lectura constant regprocedure := 'private.can_access_order(uuid)'::regprocedure;
BEGIN
  -- Comprobar todas las RPC nuevas y los permisos efectivos, incluida la herencia.
  FOR esperado IN SELECT * FROM (VALUES
    ('public.agro_confirmar_pedido(uuid,uuid,integer,uuid)',true),
    ('public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)',true),
    ('public.agro_consultar_pedido_acuerdo(uuid)',true),
    ('public.agro_consultar_recibo_pedido(uuid,uuid)',true),
    ('public.agro_listar_mis_pedidos(text,text,text,timestamptz,uuid,integer)',false)
  ) x(nombre,definer) LOOP
    firma := to_regprocedure(esperado.nombre);
    IF firma IS NULL OR NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=firma
        AND p.prosecdef=esperado.definer AND 'search_path=""'=ANY(p.proconfig))
      OR NOT has_function_privilege('authenticated',firma,'EXECUTE')
      OR EXISTS (SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname='public' AND p.proname=split_part(split_part(esperado.nombre,'(',1),'.',2) AND p.oid<>firma)
      OR EXISTS (SELECT FROM pg_roles cliente JOIN pg_roles rol
        ON cliente.oid=rol.oid OR pg_has_role(cliente.oid,rol.oid,'SET')
        WHERE cliente.rolname IN ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
          AND (has_function_privilege(rol.oid,firma,'EXECUTE WITH GRANT OPTION')
            OR (has_function_privilege(rol.oid,firma,'EXECUTE')
              AND NOT (rol.rolname='authenticated' AND cliente.rolname IN ('authenticated','authenticator'))))) THEN
      RAISE EXCEPTION 'Contrato o permisos de RPC incompatibles: %',esperado.nombre USING ERRCODE='42501';
    END IF;
  END LOOP;

  FOREACH tabla IN ARRAY ARRAY['public.pedidos'::regclass,'public.detalles_pedido'::regclass,
    'public.movimientos_inventario'::regclass,'public.neg01_actualizaciones'::regclass,
    'private.reservas_pedido'::regclass,'private.recibos_pedido'::regclass,
    'private.eventos_pedido'::regclass,'private.ped01_confirmacion_piloto'::regclass] LOOP
    IF NOT EXISTS (SELECT FROM pg_class WHERE oid=tabla AND relrowsecurity AND NOT relforcerowsecurity)
      OR EXISTS (SELECT FROM pg_roles cliente JOIN pg_roles rol
        ON cliente.oid=rol.oid OR pg_has_role(cliente.oid,rol.oid,'SET')
        WHERE cliente.rolname IN ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
          AND (has_table_privilege(rol.oid,tabla,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
            OR has_any_column_privilege(rol.oid,tabla,'INSERT,UPDATE,REFERENCES')
            OR ((SELECT relnamespace FROM pg_class WHERE oid=tabla)='private'::regnamespace
              AND has_any_column_privilege(rol.oid,tabla,'SELECT')))) THEN
      RAISE EXCEPTION 'RLS o permisos de tabla incompatibles: %',tabla USING ERRCODE='42501';
    END IF;
  END LOOP;

  IF EXISTS (SELECT FROM private.ped01_confirmacion_piloto) THEN
    RAISE EXCEPTION 'El piloto debe estar vacío al verificar el despliegue inicial.' USING ERRCODE='55000';
  END IF;
  IF nullif(current_setting('agro_ped01.huella_lectura',true),'') IS NOT NULL
    AND md5(pg_get_functiondef(lectura)) IS DISTINCT FROM current_setting('agro_ped01.huella_lectura',true) THEN
    RAISE EXCEPTION 'La definición de lectura histórica cambió.' USING ERRCODE='55000';
  END IF;
  IF NOT EXISTS (SELECT FROM pg_attribute WHERE attrelid='public.detalles_pedido'::regclass
      AND attname='precio_unitario_congelado' AND format_type(atttypid,atttypmod)='numeric(12,4)')
    OR NOT EXISTS (SELECT FROM pg_trigger WHERE tgrelid='public.pedidos'::regclass
      AND tgname='ped01_verificar_conversion' AND tgdeferrable AND tginitdeferred AND tgenabled='O')
    OR NOT EXISTS (SELECT FROM pg_trigger WHERE tgrelid='public.movimientos_inventario'::regclass
      AND tgname='ped01_guardar_capacidad' AND tgenabled='O')
    OR NOT EXISTS (SELECT FROM pg_publication_tables JOIN pg_publication USING(pubname)
      WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='neg01_actualizaciones'
        AND pubinsert AND pubupdate) THEN
    RAISE EXCEPTION 'Faltan garantías de precisión, inventario, conversión o Realtime.' USING ERRCODE='55000';
  END IF;
END;
$verificar_ped01$;

SELECT jsonb_build_object(
  'verificacion','PED-01.6','piloto_vacio',NOT EXISTS (SELECT FROM private.ped01_confirmacion_piloto),
  'huella_lectura',md5(pg_get_functiondef('private.can_access_order(uuid)'::regprocedure)),
  'pedidos_historicos',(SELECT count(*) FROM public.pedidos WHERE id_negociacion IS NULL),
  'pedidos_canonicos',(SELECT count(*) FROM public.pedidos WHERE id_negociacion IS NOT NULL)
) AS verificacion_ped01;
