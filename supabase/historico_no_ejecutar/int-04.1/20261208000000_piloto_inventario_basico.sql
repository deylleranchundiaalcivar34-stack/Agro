BEGIN;

-- Conserva el instalador y la propiedad de B1. El corte general debe estar vacío.
DO $pre$
BEGIN
  IF current_user <> session_user
     OR NOT EXISTS (
       SELECT FROM pg_catalog.pg_class
       WHERE oid = 'public.movimientos_inventario'::regclass
         AND relowner = current_user::regrole AND relrowsecurity
     )
     OR EXISTS (SELECT FROM private.agro_inventario_corte)
     OR pg_catalog.to_regclass('private.ventas_externas') IS NOT NULL
     OR pg_catalog.to_regclass('private.negociaciones_comerciales') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text)') IS NULL THEN
    RAISE EXCEPTION 'Se requiere B1–B3 y el corte vacío para el piloto.' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (
    SELECT FROM pg_catalog.pg_roles cliente
    WHERE cliente.rolname IN ('anon', 'authenticated')
      AND EXISTS (
        SELECT FROM pg_catalog.pg_roles destino
        WHERE pg_catalog.pg_has_role(cliente.oid, destino.oid, 'SET')
          AND (pg_catalog.has_table_privilege(destino.oid, 'public.productos', 'TRUNCATE')
            OR pg_catalog.has_table_privilege(destino.oid, 'public.usuarios', 'TRUNCATE'))
      )
  ) THEN
    RAISE EXCEPTION 'Corregir TRUNCATE efectivo en productos y usuarios antes del piloto.' USING ERRCODE = '42501';
  END IF;
END
$pre$;

-- Una fila habilita una operación concreta para el titular y producto indicados.
CREATE TABLE private.agro_inventario_piloto (
  id_actor uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE CASCADE,
  id_producto uuid NOT NULL REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  operacion text NOT NULL CHECK (operacion IN ('entrada', 'ajuste', 'perdida')),
  vence_en timestamptz NOT NULL,
  PRIMARY KEY (id_actor, id_producto, operacion)
);
ALTER TABLE private.agro_inventario_piloto ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.agro_inventario_piloto
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

-- El bloqueo del producto precede al de la autorización. Revocar solo requiere
-- bloquear la fila de autorización y espera a los movimientos ya autorizados.
CREATE FUNCTION private.agro_inventario_exigir_piloto(p_producto uuid, p_operacion text)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  vencimiento timestamptz;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Operación fuera del piloto de inventario.' USING ERRCODE = '42501';
  END IF;

  PERFORM FROM public.productos p
  WHERE p.id_producto = p_producto AND p.id_productor = actor
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Operación fuera del piloto de inventario.' USING ERRCODE = '42501';
  END IF;

  SELECT a.vence_en INTO vencimiento FROM private.agro_inventario_piloto a
  WHERE a.id_actor = actor AND a.id_producto = p_producto
    AND a.operacion = p_operacion
  FOR SHARE;
  IF NOT FOUND OR vencimiento <= pg_catalog.clock_timestamp() THEN
    RAISE EXCEPTION 'Operación fuera del piloto de inventario.' USING ERRCODE = '42501';
  END IF;
END
$fn$;

-- Las firmas y los argumentos de Flutter se conservan. Cada entrada pública
-- comprueba su operación antes de alcanzar el escritor de B1.
CREATE OR REPLACE FUNCTION public.agro_registrar_entrada_inventario(
  p_producto uuid, p_cantidad numeric, p_motivo text, p_clave uuid
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto, 'entrada');
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, 'entrada', p_cantidad, p_motivo, p_clave));
END
$fn$;

CREATE OR REPLACE FUNCTION public.agro_ajustar_inventario_libre(
  p_producto uuid, p_delta numeric, p_motivo text, p_clave uuid
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto, 'ajuste');
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, CASE WHEN p_delta < 0 THEN 'ajuste_negativo' ELSE 'ajuste_positivo' END,
    pg_catalog.abs(p_delta), p_motivo, p_clave));
END
$fn$;

CREATE OR REPLACE FUNCTION public.agro_registrar_perdida_inventario(
  p_producto uuid, p_cantidad numeric, p_motivo text, p_clave uuid
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto, 'perdida');
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, 'perdida', p_cantidad, p_motivo, p_clave));
END
$fn$;

REVOKE ALL ON FUNCTION private.agro_inventario_exigir_piloto(uuid,text),
  public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid),
  public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid),
  public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid),
  public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid),
  public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid) TO authenticated;

-- Aborta ante rutas heredadas, sobrecargas u objetos privados alcanzables.
DO $acl$
DECLARE
  firma regprocedure;
  escritores regprocedure[] := ARRAY[
    'public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid)'::regprocedure,
    'public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)'::regprocedure,
    'public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)'::regprocedure
  ];
BEGIN
  IF EXISTS (
    SELECT FROM pg_catalog.pg_proc p
    WHERE p.pronamespace = 'public'::regnamespace
      AND p.proname IN ('agro_registrar_entrada_inventario','agro_ajustar_inventario_libre',
        'agro_registrar_perdida_inventario') AND p.oid <> ALL(escritores)
  ) THEN RAISE EXCEPTION 'Sobrecarga de escritor fuera del piloto.' USING ERRCODE = '42501'; END IF;

  FOREACH firma IN ARRAY escritores || ARRAY[
    'private.agro_inventario_exigir_piloto(uuid,text)'::regprocedure,
    'private.agro_inventario_mover(uuid,text,numeric,text,uuid)'::regprocedure,
    'private.agro_inventario_abrir(uuid,uuid,text,uuid)'::regprocedure
  ] LOOP
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_proc WHERE oid = firma AND proowner = current_user::regrole)
       OR EXISTS (
         SELECT FROM pg_catalog.pg_proc p
         CROSS JOIN LATERAL pg_catalog.aclexplode(coalesce(p.proacl, pg_catalog.acldefault('f',p.proowner))) a
         WHERE p.oid = firma AND a.grantee <> p.proowner
           AND (NOT (firma = ANY(escritores) AND a.grantee = 'authenticated'::regrole) OR a.is_grantable)
       )
       OR EXISTS (
         SELECT FROM pg_catalog.pg_roles c JOIN pg_catalog.pg_roles d
           ON c.oid = d.oid OR pg_catalog.pg_has_role(c.oid,d.oid,'SET')
         WHERE c.rolname IN ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
           AND pg_catalog.has_function_privilege(d.oid,firma,'EXECUTE')
           AND NOT (c.rolname IN ('authenticated','authenticator') AND firma = ANY(escritores)
                    AND NOT pg_catalog.has_function_privilege(d.oid,firma,'EXECUTE WITH GRANT OPTION'))
       ) THEN RAISE EXCEPTION 'Permisos incompatibles en %.', firma USING ERRCODE = '42501'; END IF;
  END LOOP;

  IF EXISTS (
    SELECT FROM pg_catalog.pg_roles c JOIN pg_catalog.pg_roles d
      ON c.oid = d.oid OR pg_catalog.pg_has_role(c.oid,d.oid,'SET')
    WHERE c.rolname IN ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
      AND (pg_catalog.has_table_privilege(d.oid,'private.agro_inventario_piloto',
           'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN')
        OR pg_catalog.has_any_column_privilege(d.oid,'private.agro_inventario_piloto',
           'SELECT, INSERT, UPDATE, REFERENCES'))
  ) THEN RAISE EXCEPTION 'ACL de la autorización del piloto incompatible.' USING ERRCODE = '42501'; END IF;
END
$acl$;

COMMIT;

