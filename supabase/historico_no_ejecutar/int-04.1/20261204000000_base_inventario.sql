BEGIN;

-- Libro de movimientos. La apertura es explícita y esta migración no incorpora filas.
CREATE TABLE public.movimientos_inventario (
  id_movimiento bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_producto uuid NOT NULL REFERENCES public.productos(id_producto) ON DELETE RESTRICT,
  tipo text NOT NULL CHECK (tipo IN (
    'apertura','entrada','ajuste_positivo','ajuste_negativo','perdida','regularizacion_cosecha','destino_organico'
  )),
  unidad_medida text NOT NULL CHECK (unidad_medida IN ('kg','lb','unidad')),
  cantidad numeric(10,2) NOT NULL,
  saldo_anterior numeric(10,2) NOT NULL,
  saldo_posterior numeric(10,2) NOT NULL,
  id_responsable uuid NOT NULL REFERENCES public.usuarios(id_usuario) ON DELETE RESTRICT,
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  motivo text NOT NULL CHECK (pg_catalog.char_length(pg_catalog.btrim(motivo)) BETWEEN 1 AND 500),
  clave_operacion uuid NOT NULL,
  UNIQUE (id_producto, clave_operacion),
  CHECK (cantidad BETWEEN 0 AND 99999999.99 AND saldo_anterior BETWEEN 0 AND 99999999.99
    AND saldo_posterior BETWEEN 0 AND 99999999.99),
  CHECK (unidad_medida <> 'unidad' OR (
    cantidad = pg_catalog.trunc(cantidad) AND saldo_anterior = pg_catalog.trunc(saldo_anterior)
    AND saldo_posterior = pg_catalog.trunc(saldo_posterior)
  )),
  CHECK (
    (tipo = 'apertura' AND saldo_anterior = 0 AND saldo_posterior = cantidad)
    OR (cantidad > 0 AND tipo IN ('entrada','ajuste_positivo','regularizacion_cosecha')
        AND saldo_posterior = saldo_anterior + cantidad)
    OR (tipo = 'destino_organico' AND cantidad > 0 AND cantidad = saldo_anterior AND saldo_posterior = 0)
    OR (cantidad > 0 AND tipo IN ('ajuste_negativo','perdida')
        AND saldo_posterior = saldo_anterior - cantidad)
  )
);
CREATE UNIQUE INDEX movimientos_inventario_apertura_unica
  ON public.movimientos_inventario (id_producto) WHERE tipo = 'apertura';
CREATE INDEX movimientos_inventario_producto_orden
  ON public.movimientos_inventario (id_producto, id_movimiento DESC);

ALTER TABLE public.movimientos_inventario ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.movimientos_inventario FROM PUBLIC, anon, authenticated, service_role, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE public.movimientos_inventario_id_movimiento_seq
  FROM PUBLIC, anon, authenticated, service_role, agro_direct_sale_executor;

-- La proyección admite cero; las altas mantienen la exigencia de saldo positivo.
ALTER TABLE public.productos DROP CONSTRAINT productos_cantidad_disponible_positiva;
ALTER TABLE public.productos ADD CONSTRAINT productos_cantidad_disponible_no_negativa
  CHECK (cantidad_disponible BETWEEN 0 AND 99999999.99);

-- El corte se activa exclusivamente por mantenimiento, después de validar los clientes.
CREATE TABLE private.agro_inventario_corte (
  habilitado boolean PRIMARY KEY CHECK (habilitado)
);
ALTER TABLE private.agro_inventario_corte ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.agro_inventario_corte
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;

-- Registra la apertura sobre una fila recién escrita o el destino del saldo libre.
CREATE FUNCTION agro_direct_sale_private.agro_inventario_integrar_fase(
  previo public.productos, actual public.productos
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  origen text;
  destino text;
  ultimo public.movimientos_inventario%ROWTYPE;
  actor uuid := auth.uid();
BEGIN
  SELECT lower(btrim(nombre_fase)) INTO destino FROM public.fases_comercializacion
    WHERE id_fase = actual.id_fase_actual;
  IF previo.id_producto IS NOT NULL THEN
    SELECT lower(btrim(nombre_fase)) INTO origen FROM public.fases_comercializacion
      WHERE id_fase = previo.id_fase_actual;
    SELECT m.* INTO ultimo FROM public.movimientos_inventario m
      WHERE m.id_producto = actual.id_producto ORDER BY m.id_movimiento DESC LIMIT 1;
  END IF;

  IF ultimo.id_movimiento IS NOT NULL THEN
    IF previo.cantidad_disponible IS DISTINCT FROM ultimo.saldo_posterior
      OR actual.cantidad_disponible IS DISTINCT FROM ultimo.saldo_posterior
      OR actual.unidad_medida IS DISTINCT FROM ultimo.unidad_medida
      OR previo.id_productor IS DISTINCT FROM actual.id_productor
      OR actor IS DISTINCT FROM actual.id_productor
      OR private.has_role('producer') IS DISTINCT FROM true
      OR ultimo.saldo_posterior <= 0 THEN
      RAISE EXCEPTION 'El cambio de fase debe conservar el saldo libre positivo y su titular.'
        USING ERRCODE = '23514';
    END IF;
    IF origen = 'canales alternativos' AND destino = 'aprovechamiento orgánico'
      AND actual.estado_publicacion IS FALSE THEN
      INSERT INTO public.movimientos_inventario (
        id_producto,tipo,unidad_medida,cantidad,saldo_anterior,saldo_posterior,
        id_responsable,motivo,clave_operacion
      ) VALUES (
        actual.id_producto,'destino_organico',actual.unidad_medida,ultimo.saldo_posterior,
        ultimo.saldo_posterior,0,actor,'Saldo libre destinado a aprovechamiento orgánico',
        pg_catalog.gen_random_uuid()
      );
    ELSIF origen IS DISTINCT FROM 'venta directa' OR destino IS DISTINCT FROM 'canales alternativos' THEN
      RAISE EXCEPTION 'Transición incompatible con el inventario.' USING ERRCODE = '23514';
    END IF;
  ELSIF destino = 'venta directa' AND (previo.id_producto IS NULL OR origen = 'preventa')
    AND actor = actual.id_productor AND private.has_role('producer') IS TRUE
    AND EXISTS (SELECT 1 FROM private.agro_inventario_corte) THEN
    INSERT INTO public.movimientos_inventario (
      id_producto,tipo,unidad_medida,cantidad,saldo_anterior,saldo_posterior,
      id_responsable,motivo,clave_operacion
    ) VALUES (
      actual.id_producto,'apertura',actual.unidad_medida,actual.cantidad_disponible,
      0,actual.cantidad_disponible,actor,
      CASE WHEN previo.id_producto IS NULL THEN 'Publicación con saldo físico inicial'
        ELSE 'Cosecha real regularizada desde preventa' END,pg_catalog.gen_random_uuid()
    );
  END IF;
END;
$fn$;

-- El invocador efectivo de las RPC existentes es su rol dedicado. La validación
-- ocurre dentro de la misma escritura de producto y antes de la guardia del saldo.
CREATE FUNCTION private.agro_inventario_cambio_fase()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $fn$
BEGIN
  IF current_user <> 'agro_direct_sale_executor' THEN
    RAISE EXCEPTION 'El cambio de fase requiere una operación comercial.' USING ERRCODE = '42501';
  END IF;
  PERFORM agro_direct_sale_private.agro_inventario_integrar_fase(OLD, NEW);
  RETURN NEW;
END;
$fn$;

CREATE FUNCTION private.agro_inventario_alta()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM agro_direct_sale_private.agro_inventario_integrar_fase(NULL::public.productos, NEW);
  RETURN NEW;
END;
$fn$;

CREATE TRIGGER agro_inventario_alta AFTER INSERT ON public.productos
  FOR EACH ROW EXECUTE FUNCTION private.agro_inventario_alta();
CREATE TRIGGER agro_inventario_cambio_fase AFTER UPDATE ON public.productos
  FOR EACH ROW WHEN (OLD.id_fase_actual IS DISTINCT FROM NEW.id_fase_actual)
  EXECUTE FUNCTION private.agro_inventario_cambio_fase();

REVOKE ALL ON FUNCTION private.agro_inventario_alta(), private.agro_inventario_cambio_fase(),
  agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)
  TO agro_direct_sale_executor;

-- Los clientes jamás deben alcanzar el escritor interno por herencia o SET ROLE.
DO $corte_acl$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles r
    WHERE r.rolname IN ('anon','authenticated','service_role')
      AND (pg_catalog.pg_has_role(r.oid,'agro_direct_sale_executor','SET')
        OR pg_catalog.has_function_privilege(r.oid,
          'agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)','EXECUTE')
        OR pg_catalog.has_table_privilege(r.oid,'private.agro_inventario_corte','INSERT, UPDATE, DELETE, TRUNCATE')
        OR pg_catalog.has_any_column_privilege(r.oid,'private.agro_inventario_corte','INSERT, UPDATE'))
  ) THEN
    RAISE EXCEPTION 'Privilegios incompatibles con el corte de inventario.' USING ERRCODE = '42501';
  END IF;
END;
$corte_acl$;


CREATE FUNCTION private.agro_inventario_proteger_saldo()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  ultimo public.movimientos_inventario%ROWTYPE;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.cantidad_disponible IS NULL OR NEW.cantidad_disponible <= 0 THEN
      RAISE EXCEPTION 'La cantidad inicial debe ser positiva.' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.cantidad_disponible IS NOT DISTINCT FROM OLD.cantidad_disponible
    AND NEW.unidad_medida IS NOT DISTINCT FROM OLD.unidad_medida
    AND NEW.id_fase_actual IS NOT DISTINCT FROM OLD.id_fase_actual
    AND NEW.estado_publicacion IS NOT DISTINCT FROM OLD.estado_publicacion
    AND NEW.id_productor IS NOT DISTINCT FROM OLD.id_productor THEN
    RETURN NEW;
  END IF;

  SELECT m.* INTO ultimo FROM public.movimientos_inventario m
  WHERE m.id_producto = OLD.id_producto ORDER BY m.id_movimiento DESC LIMIT 1;

  IF FOUND THEN
    IF NEW.cantidad_disponible IS DISTINCT FROM (CASE WHEN ultimo.tipo = 'destino_organico'
         THEN ultimo.cantidad ELSE ultimo.saldo_posterior END)
      OR NEW.unidad_medida IS DISTINCT FROM ultimo.unidad_medida
      OR (ultimo.tipo = 'destino_organico' AND NEW.estado_publicacion IS DISTINCT FROM false)
      OR NEW.id_productor IS DISTINCT FROM OLD.id_productor THEN
      RAISE EXCEPTION 'El inventario incorporado requiere una operación compatible con el libro.'
        USING ERRCODE = '23514';
    END IF;
  ELSIF NEW.cantidad_disponible = 0 THEN
    RAISE EXCEPTION 'El saldo cero requiere un inventario incorporado.' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$fn$;

CREATE TRIGGER agro_inventario_proteger_saldo
  AFTER INSERT OR UPDATE ON public.productos
  FOR EACH ROW EXECUTE FUNCTION private.agro_inventario_proteger_saldo();

-- Apertura de mantenimiento. Solo el propietario de la función puede ejecutarla.
-- El responsable es la cuenta auditada para el corte; el saldo conserva su valor.
CREATE FUNCTION private.agro_inventario_abrir(
  p_producto uuid, p_responsable uuid, p_motivo text, p_clave uuid
)
RETURNS public.movimientos_inventario LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $fn$
DECLARE
  producto public.productos%ROWTYPE;
  movimiento public.movimientos_inventario%ROWTYPE;
  fase text;
BEGIN
  SELECT p.* INTO producto FROM public.productos p
  WHERE p.id_producto = p_producto FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Producto inexistente.' USING ERRCODE = 'P0002';
  END IF;

  SELECT m.* INTO movimiento FROM public.movimientos_inventario m
  WHERE m.id_producto = p_producto AND m.tipo = 'apertura';
  IF FOUND THEN
    IF movimiento.clave_operacion = p_clave
      AND movimiento.id_responsable = p_responsable
      AND movimiento.motivo = pg_catalog.btrim(p_motivo) THEN
      RETURN movimiento;
    END IF;
    RAISE EXCEPTION 'El inventario ya fue incorporado.' USING ERRCODE = '23505';
  END IF;

  SELECT pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) INTO fase
  FROM public.fases_comercializacion f WHERE f.id_fase = producto.id_fase_actual;
  IF fase IS NULL OR fase NOT IN ('venta directa','canales alternativos')
    OR producto.unidad_medida IS NULL OR producto.unidad_medida NOT IN ('kg','lb','unidad') THEN
    RAISE EXCEPTION 'La fase o unidad requiere conciliación antes de la apertura.' USING ERRCODE = '23514';
  END IF;

  INSERT INTO public.movimientos_inventario (
    id_producto,tipo,unidad_medida,cantidad,saldo_anterior,saldo_posterior,
    id_responsable,motivo,clave_operacion
  ) VALUES (
    p_producto,'apertura',producto.unidad_medida,producto.cantidad_disponible,0,
    producto.cantidad_disponible,p_responsable,pg_catalog.btrim(p_motivo),p_clave
  ) RETURNING * INTO movimiento;

  -- Materializar una nueva versión de la fila impide que una sesión con una
  -- instantánea anterior a la apertura modifique el producto sin ver el libro.
  UPDATE public.productos SET cantidad_disponible = producto.cantidad_disponible
  WHERE id_producto = p_producto AND id_productor = producto.id_productor
    AND id_fase_actual = producto.id_fase_actual
    AND unidad_medida = producto.unidad_medida
  RETURNING * INTO producto;
  IF NOT FOUND OR producto.cantidad_disponible IS DISTINCT FROM movimiento.saldo_posterior
    OR producto.unidad_medida IS DISTINCT FROM movimiento.unidad_medida THEN
    RAISE EXCEPTION 'No se pudo confirmar la apertura.' USING ERRCODE = '55000';
  END IF;
  RETURN movimiento;
END;
$fn$;

-- Único escritor comercial. El bloqueo serializa ajustes y reintentos por producto.
CREATE FUNCTION private.agro_inventario_mover(
  p_producto uuid, p_tipo text, p_cantidad numeric, p_motivo text, p_clave uuid
)
RETURNS public.movimientos_inventario LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  movimiento public.movimientos_inventario%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  posterior numeric;
  motivo_normalizado text := pg_catalog.btrim(p_motivo);
  saldo_confirmado numeric;
  unidad_confirmada text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Se requiere un productor autenticado.' USING ERRCODE = '42501';
  END IF;

  SELECT p.* INTO producto FROM public.productos p
  WHERE p.id_producto = p_producto AND p.id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Inventario no autorizado.' USING ERRCODE = '42501';
  END IF;

  IF p_tipo IS NULL OR p_tipo NOT IN (
      'entrada','ajuste_positivo','ajuste_negativo','perdida','regularizacion_cosecha')
    OR p_clave IS NULL OR motivo_normalizado IS NULL
    OR pg_catalog.char_length(motivo_normalizado) NOT BETWEEN 1 AND 500
    OR p_cantidad IS NULL OR p_cantidad NOT BETWEEN 0.01 AND 99999999.99
    OR p_cantidad <> pg_catalog.round(p_cantidad,2)
    OR (producto.unidad_medida = 'unidad' AND p_cantidad <> pg_catalog.trunc(p_cantidad)) THEN
    RAISE EXCEPTION 'Movimiento, cantidad, motivo o clave inválidos.' USING ERRCODE = '22023';
  END IF;

  SELECT m.* INTO movimiento FROM public.movimientos_inventario m
  WHERE m.id_producto = p_producto AND m.clave_operacion = p_clave;
  IF FOUND THEN
    IF movimiento.id_responsable = actor AND movimiento.tipo = p_tipo
      AND movimiento.cantidad = p_cantidad AND movimiento.motivo = motivo_normalizado THEN
      RETURN movimiento;
    END IF;
    RAISE EXCEPTION 'La clave ya corresponde a otro movimiento.' USING ERRCODE = '23505';
  END IF;

  SELECT m.* INTO ultimo FROM public.movimientos_inventario m
  WHERE m.id_producto = p_producto ORDER BY m.id_movimiento DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Inventario pendiente de incorporación.' USING ERRCODE = '55000';
  END IF;
  IF ultimo.tipo = 'destino_organico' THEN
    RAISE EXCEPTION 'El saldo orgánico no admite movimientos comerciales.' USING ERRCODE = '23514';
  END IF;
  IF producto.cantidad_disponible IS DISTINCT FROM ultimo.saldo_posterior
    OR producto.unidad_medida IS DISTINCT FROM ultimo.unidad_medida THEN
    RAISE EXCEPTION 'El inventario requiere conciliación.' USING ERRCODE = '55000';
  END IF;

  posterior := producto.cantidad_disponible + CASE
    WHEN p_tipo IN ('ajuste_negativo','perdida') THEN -p_cantidad ELSE p_cantidad END;
  IF posterior NOT BETWEEN 0 AND 99999999.99 THEN
    RAISE EXCEPTION 'El saldo resultante está fuera de rango.' USING ERRCODE = '23514';
  END IF;

  INSERT INTO public.movimientos_inventario (
    id_producto,tipo,unidad_medida,cantidad,saldo_anterior,saldo_posterior,
    id_responsable,motivo,clave_operacion
  ) VALUES (
    p_producto,p_tipo,producto.unidad_medida,p_cantidad,producto.cantidad_disponible,
    posterior,actor,motivo_normalizado,p_clave
  ) RETURNING * INTO movimiento;

  UPDATE public.productos
  SET cantidad_disponible = posterior
  WHERE id_producto = p_producto AND id_productor = actor
  RETURNING cantidad_disponible, unidad_medida INTO saldo_confirmado, unidad_confirmada;
  IF NOT FOUND OR saldo_confirmado IS DISTINCT FROM posterior
    OR unidad_confirmada IS DISTINCT FROM movimiento.unidad_medida THEN
    RAISE EXCEPTION 'No se pudo confirmar la proyección del inventario.' USING ERRCODE = '55000';
  END IF;
  RETURN movimiento;
END;
$fn$;

-- Contrato público. La consulta devuelve el saldo actual; las mutaciones devuelven
-- el movimiento original incluso cuando el producto avanzó tras el primer intento.
CREATE FUNCTION public.agro_consultar_inventario(p_producto uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  respuesta jsonb;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Se requiere un productor autenticado.' USING ERRCODE = '42501';
  END IF;
  SELECT pg_catalog.jsonb_build_object(
    'id_producto',p.id_producto,'cantidad_disponible',coalesce(m.saldo_posterior,p.cantidad_disponible),
    'cantidad_organica',CASE WHEN m.tipo = 'destino_organico' THEN m.cantidad END,
    'unidad_medida',p.unidad_medida,'estado_publicacion',p.estado_publicacion,
    'incorporado',m.id_movimiento IS NOT NULL,'ultimo_movimiento',m.id_movimiento
  ) INTO respuesta
  FROM public.productos p
  LEFT JOIN LATERAL (
    SELECT h.id_movimiento,h.tipo,h.cantidad,h.saldo_posterior FROM public.movimientos_inventario h
    WHERE h.id_producto = p.id_producto ORDER BY h.id_movimiento DESC LIMIT 1
  ) m ON true
  WHERE p.id_producto = p_producto AND p.id_productor = actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Inventario no autorizado.' USING ERRCODE = '42501';
  END IF;
  RETURN respuesta;
END;
$fn$;

CREATE FUNCTION public.agro_registrar_entrada_inventario(
  p_producto uuid,p_cantidad numeric,p_motivo text,p_clave uuid
)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto,'entrada',p_cantidad,p_motivo,p_clave));
$fn$;

CREATE FUNCTION public.agro_ajustar_inventario_libre(
  p_producto uuid,p_delta numeric,p_motivo text,p_clave uuid
)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto,CASE WHEN p_delta < 0 THEN 'ajuste_negativo' ELSE 'ajuste_positivo' END,
    pg_catalog.abs(p_delta),p_motivo,p_clave));
$fn$;

CREATE FUNCTION public.agro_registrar_perdida_inventario(
  p_producto uuid,p_cantidad numeric,p_motivo text,p_clave uuid
)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto,'perdida',p_cantidad,p_motivo,p_clave));
$fn$;

REVOKE ALL ON FUNCTION private.agro_inventario_proteger_saldo(),
  private.agro_inventario_abrir(uuid,uuid,text,uuid),
  private.agro_inventario_mover(uuid,text,numeric,text,uuid)
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
REVOKE ALL ON FUNCTION public.agro_consultar_inventario(uuid),
  public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid),
  public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid),
  public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_consultar_inventario(uuid),
  public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid),
  public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid),
  public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)
  TO authenticated;

-- Revocar concesiones nominales no elimina accesos heredados. Si el entorno
-- conserva alguno, abortar la instalación en vez de modificar roles existentes.
DO $acl$
DECLARE
  rol name;
BEGIN
  FOR rol IN SELECT rolname FROM pg_catalog.pg_roles
    WHERE rolname IN ('anon','authenticated','service_role','agro_direct_sale_executor')
  LOOP
    IF pg_catalog.has_table_privilege(rol,'public.movimientos_inventario',
        'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN')
      OR pg_catalog.has_any_column_privilege(rol,'public.movimientos_inventario',
        'SELECT, INSERT, UPDATE, REFERENCES')
      OR pg_catalog.has_sequence_privilege(rol,'public.movimientos_inventario_id_movimiento_seq',
        'USAGE, SELECT, UPDATE')
      OR pg_catalog.has_function_privilege(rol,'private.agro_inventario_abrir(uuid,uuid,text,uuid)','EXECUTE')
      OR pg_catalog.has_function_privilege(rol,'private.agro_inventario_mover(uuid,text,numeric,text,uuid)','EXECUTE')
      OR pg_catalog.has_function_privilege(rol,'private.agro_inventario_proteger_saldo()','EXECUTE')
      OR (rol <> 'authenticated' AND (
        pg_catalog.has_function_privilege(rol,'public.agro_consultar_inventario(uuid)','EXECUTE')
        OR pg_catalog.has_function_privilege(rol,'public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid)','EXECUTE')
        OR pg_catalog.has_function_privilege(rol,'public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)','EXECUTE')
        OR pg_catalog.has_function_privilege(rol,'public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)','EXECUTE')
      )) THEN
      RAISE EXCEPTION 'El rol % conserva privilegios incompatibles de inventario.', rol
        USING ERRCODE = '42501';
    END IF;
  END LOOP;
END;
$acl$;

-- Valida la solicitud contra la misma fila que bloquean los movimientos.
CREATE FUNCTION private.agro_inventario_validar_solicitud()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  producto public.productos%ROWTYPE;
BEGIN
  SELECT p.* INTO producto FROM public.productos p
    WHERE p.id_producto = NEW.id_producto FOR SHARE;
  IF NOT FOUND OR producto.estado_publicacion IS DISTINCT FROM true
    OR producto.cantidad_disponible <= 0
    OR (NEW.cantidad_solicitada > producto.cantidad_disponible AND EXISTS (
      SELECT 1 FROM public.movimientos_inventario m WHERE m.id_producto = NEW.id_producto
    )) THEN
    RAISE EXCEPTION 'La publicación no tiene disponibilidad para esta solicitud.'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$fn$;

REVOKE ALL ON FUNCTION private.agro_inventario_validar_solicitud()
  FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;
CREATE TRIGGER agro_inventario_validar_solicitud BEFORE INSERT ON public.solicitudes_contacto
  FOR EACH ROW EXECUTE FUNCTION private.agro_inventario_validar_solicitud();

COMMIT;
