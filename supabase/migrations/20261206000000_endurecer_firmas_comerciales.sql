BEGIN;

-- Recuperación de solo lectura. La clave nunca autoriza a crear una propuesta.
CREATE FUNCTION public.agro_consultar_recibo_comercial(
  p_accion text,p_producto uuid,p_chat uuid,p_clave uuid,
  p_unidad_esperada text DEFAULT NULL,p_fase_esperada text DEFAULT NULL,
  p_negociacion uuid DEFAULT NULL,p_propuesta uuid DEFAULT NULL,p_version integer DEFAULT NULL,
  p_cantidad numeric DEFAULT NULL,p_precio numeric DEFAULT NULL,p_observacion text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  comprador uuid;
  productor uuid;
  previo private.eventos_negociacion%ROWTYPE;
  base jsonb;
  esperado jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'Se requiere sesión.' USING ERRCODE='42501'; END IF;
  IF p_clave IS NULL OR p_accion IS NULL OR p_accion NOT IN
    ('crear','crear_directa','contraofertar','aceptar','rechazar','cancelar') THEN
    RAISE EXCEPTION 'Acción o clave inválida.' USING ERRCODE='22023';
  END IF;
  SELECT c.id_comprador,p.id_productor INTO comprador,productor
    FROM public.chats_negociacion c JOIN public.productos p USING (id_producto)
    WHERE c.id_chat=p_chat AND c.id_producto=p_producto;
  PERFORM private.agro_negociacion_acceso(p_chat,comprador,productor);
  IF p_accion IN ('crear','crear_directa') THEN
    IF actor IS DISTINCT FROM comprador OR p_negociacion IS NOT NULL
      OR p_propuesta IS NOT NULL OR p_version IS NOT NULL THEN
      RAISE EXCEPTION 'Recibo no autorizado.' USING ERRCODE='42501';
    END IF;
  ELSIF NOT EXISTS (SELECT FROM private.negociaciones_comerciales n
    WHERE n.id_negociacion=p_negociacion AND n.id_chat=p_chat AND n.id_producto=p_producto
      AND n.id_comprador=comprador AND n.id_productor=productor) THEN
    RAISE EXCEPTION 'Recibo no autorizado.' USING ERRCODE='42501';
  END IF;

  SELECT * INTO previo FROM private.eventos_negociacion WHERE id_actor=actor AND clave_operacion=p_clave;
  IF NOT FOUND THEN RETURN jsonb_build_object('estado','ausente'); END IF;
  IF NOT EXISTS (SELECT FROM private.negociaciones_comerciales n
    WHERE n.id_negociacion=previo.id_negociacion AND n.id_chat=p_chat AND n.id_producto=p_producto
      AND n.id_comprador=comprador AND n.id_productor=productor) THEN
    RETURN jsonb_build_object('estado','conflicto');
  END IF;
  base := jsonb_build_array(p_accion,p_chat,p_negociacion,p_propuesta,p_version,p_cantidad,
    CASE WHEN p_accion IN ('crear','contraofertar') THEN p_unidad_esperada END,
    p_precio,nullif(btrim(p_observacion),''));
  IF p_accion='crear_directa' THEN base := base || jsonb_build_array(p_producto); END IF;
  esperado := base || jsonb_build_array(p_producto,p_unidad_esperada,p_fase_esperada);
  IF previo.argumentos = esperado OR previo.argumentos = base THEN
    RETURN jsonb_build_object('estado','confirmado','recibo',previo.recibo);
  END IF;
  RETURN jsonb_build_object('estado','conflicto');
END;
$fn$;

-- Retirar los grants en su origen, sin cambiar membresías ni borrar firmas.
DO $acl$
DECLARE
  dueno oid := (SELECT relowner FROM pg_class WHERE oid='private.eventos_negociacion'::regclass);
  firma regprocedure;
  entrada record;
  rol name;
  cliente boolean;
  expuestas constant regprocedure[] := ARRAY[
    'public.agro_operar_negociacion_v2(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)'::regprocedure,
    'public.agro_consultar_recibo_comercial(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)'::regprocedure,
    'public.agro_consultar_negociacion(uuid)'::regprocedure,
    'public.agro_listar_negociaciones_chat(uuid,integer,timestamptz,uuid)'::regprocedure
  ];
  retiradas constant regprocedure[] := ARRAY[
    'public.agro_solicitar_compra_directa(uuid,uuid,numeric,numeric,uuid,text)'::regprocedure,
    'public.agro_crear_negociacion(uuid,numeric,text,numeric,text,uuid)'::regprocedure,
    'public.agro_crear_contraoferta(uuid,uuid,integer,numeric,text,numeric,text,uuid)'::regprocedure,
    'public.agro_aceptar_propuesta(uuid,uuid,integer,uuid)'::regprocedure,
    'public.agro_rechazar_propuesta(uuid,uuid,integer,uuid)'::regprocedure,
    'public.agro_cancelar_negociacion(uuid,uuid,integer,uuid)'::regprocedure
  ];
  auxiliares constant regprocedure[] := ARRAY[
    'private.agro_negociacion_escribir(text,uuid,uuid,uuid,integer,numeric,text,numeric,text,uuid)'::regprocedure,
    'private.agro_negociacion_escribir_v2(text,uuid,uuid,uuid,integer,numeric,text,numeric,text,uuid,uuid)'::regprocedure,
    'private.agro_negociacion_acceso(uuid,uuid,uuid)'::regprocedure,
    'private.agro_negociacion_elegible(public.productos,text,text,numeric)'::regprocedure
  ];
BEGIN
  -- Una sobrecarga no inventariada debe revisarse antes de exponer la API.
  IF EXISTS (SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname IN (
      SELECT proname FROM pg_proc WHERE oid=ANY(expuestas || retiradas)
    ) AND NOT (p.oid=ANY(expuestas || retiradas))) THEN
    RAISE EXCEPTION 'Hay una sobrecarga comercial sin revisar.' USING ERRCODE='42501';
  END IF;
  FOREACH firma IN ARRAY expuestas || retiradas || auxiliares LOOP
    cliente := firma=ANY(expuestas);
    IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=firma AND p.proowner=dueno
      AND 'search_path=""'=ANY(p.proconfig)
      AND p.prosecdef=(NOT (firma=ANY(auxiliares)))) THEN
      RAISE EXCEPTION 'Propietario o configuración incompatibles para %.',firma USING ERRCODE='42501';
    END IF;
    FOR entrada IN SELECT DISTINCT grantee,rolname FROM pg_proc p
      CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
      LEFT JOIN pg_roles r ON r.oid=a.grantee
      WHERE p.oid=firma AND a.grantee<>dueno
    LOOP
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %s CASCADE',firma,
        CASE WHEN entrada.grantee=0 THEN 'PUBLIC' ELSE quote_ident(entrada.rolname) END);
    END LOOP;
    IF cliente THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated',firma); END IF;
    IF EXISTS (SELECT FROM pg_proc p CROSS JOIN LATERAL
      aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
      WHERE p.oid=firma AND a.grantee<>dueno AND
        (NOT cliente OR a.grantee<>'authenticated'::regrole OR a.is_grantable)) THEN
      RAISE EXCEPTION 'Quedaron concesiones incompatibles para %.',firma USING ERRCODE='42501';
    END IF;
    FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role','agro_direct_sale_executor'] LOOP
      IF pg_has_role(rol,dueno,'SET') OR pg_has_role(rol,dueno,'USAGE')
        OR has_function_privilege(rol,firma,'EXECUTE') IS DISTINCT FROM (cliente AND rol='authenticated')
        OR EXISTS (SELECT FROM pg_roles r WHERE pg_has_role(rol,r.oid,'SET') AND (
          ((NOT cliente OR rol<>'authenticated') AND has_function_privilege(r.oid,firma,'EXECUTE'))
          OR has_function_privilege(r.oid,firma,'EXECUTE WITH GRANT OPTION'))) THEN
        RAISE EXCEPTION 'Permisos efectivos incompatibles para % sobre %.',rol,firma USING ERRCODE='42501';
      END IF;
    END LOOP;
  END LOOP;
END;
$acl$;

COMMIT;
