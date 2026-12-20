BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

-- La apertura automática es una condición previa y conserva su propio control.
DO $hab$
BEGIN
  IF NOT EXISTS (SELECT FROM private.agro_inventario_corte WHERE habilitado) THEN
    RAISE EXCEPTION 'HAB-02.2 requiere que HAB-02.1 haya completado la incorporación.'
      USING ERRCODE = '55000';
  END IF;
  -- Reemplazar rutinas instaladas conserva sus propietarios y ACL. Si faltan,
  -- abortar evita crearlas con los permisos predeterminados del proyecto.
  IF EXISTS (
    SELECT FROM (VALUES
      ('private.agro_inventario_mover(uuid,text,numeric,text,uuid)', true),
      ('private.agro_venta_externa_escribir(uuid,uuid,numeric,text,date,numeric,numeric,text,text,bigint,text,boolean)', false),
      ('public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid)', true),
      ('public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)', true),
      ('public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid)', true),
      ('public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)', true),
      ('public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid)', true),
      ('public.agro_confirmar_pedido(uuid,uuid,integer,uuid)', true),
      ('public.agro_consultar_pedido_acuerdo(uuid)', true),
      ('public.agro_consultar_inventario(uuid)', true)
    ) r(firma, definidor)
    WHERE NOT EXISTS (
      SELECT FROM pg_proc p WHERE p.oid = to_regprocedure(r.firma) AND p.prosecdef = r.definidor
    )
  ) THEN
    RAISE EXCEPTION 'HAB-02.2 requiere las firmas y el contexto de seguridad instalados.'
      USING ERRCODE = '55000';
  END IF;
END;
$hab$;

-- Tres controles independientes. Solo mantenimiento configura el despliegue.
CREATE TABLE private.agro_operaciones_comerciales (
  operacion text PRIMARY KEY CHECK (operacion IN ('inventario','ventas_externas','confirmar_pedidos')),
  habilitada boolean NOT NULL DEFAULT false
);
ALTER TABLE private.agro_operaciones_comerciales ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.agro_operaciones_comerciales
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;
INSERT INTO private.agro_operaciones_comerciales (operacion)
VALUES ('inventario'), ('ventas_externas'), ('confirmar_pedidos');

-- Motivos estables en DETAIL, con SQLSTATE compatibles con los clientes actuales.
CREATE FUNCTION private.agro_rechazar_operacion(p_motivo text, p_codigo text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SET search_path = ''
AS $fn$
BEGIN
  IF p_motivo IS NULL THEN RETURN; END IF;
  RAISE EXCEPTION '%', CASE p_motivo
    WHEN 'operacion_pausada' THEN 'Esta operación está temporalmente pausada.'
    WHEN 'no_autorizado' THEN 'Solo el productor titular puede realizar esta operación.'
    WHEN 'contexto_no_autorizado' THEN 'El contexto comercial no corresponde al acuerdo.'
    WHEN 'fase_no_elegible' THEN 'La fase del producto no admite esta operación.'
    WHEN 'no_publicado' THEN 'La publicación no está visible para confirmar pedidos.'
    WHEN 'inventario_sin_apertura' THEN 'El producto requiere una apertura de inventario.'
    WHEN 'inventario_no_conciliado' THEN 'El inventario requiere conciliación.'
    WHEN 'acuerdo_no_vigente' THEN 'Se requiere la revisión vigente aceptada del acuerdo.'
    WHEN 'origen_no_elegible' THEN 'El origen del acuerdo no admite confirmación.'
    WHEN 'unidad_incompatible' THEN 'La unidad no coincide con la del inventario.'
    WHEN 'saldo_insuficiente' THEN 'El saldo libre es insuficiente.'
    WHEN 'capacidad_excedida' THEN 'La cantidad supera la capacidad del inventario.'
    ELSE 'La operación no cumple las condiciones vigentes.'
  END USING DETAIL = p_motivo, ERRCODE = coalesce(p_codigo, CASE
    WHEN p_motivo IN ('no_autorizado','contexto_no_autorizado','operacion_pausada') THEN '42501'
    WHEN p_motivo IN ('inventario_sin_apertura','inventario_no_conciliado') THEN '55000'
    ELSE '23514'
  END);
END;
$fn$;

CREATE FUNCTION private.agro_operacion_habilitada(p_operacion text)
RETURNS boolean LANGUAGE sql STABLE SET search_path = ''
AS $fn$
  SELECT coalesce((SELECT habilitada FROM private.agro_operaciones_comerciales
    WHERE operacion = p_operacion), false);
$fn$;

-- La pausa espera a las escrituras en curso y se comprueba bajo bloqueo para
-- operaciones nuevas. Las lecturas y los recibos usan una ruta sin este bloqueo.
CREATE FUNCTION private.agro_exigir_operacion_habilitada(p_operacion text)
RETURNS void LANGUAGE plpgsql SET search_path = ''
AS $fn$
DECLARE
  estado boolean;
BEGIN
  SELECT habilitada INTO estado FROM private.agro_operaciones_comerciales
  WHERE operacion = p_operacion FOR SHARE;
  IF estado IS DISTINCT FROM true THEN
    PERFORM private.agro_rechazar_operacion('operacion_pausada');
  END IF;
END;
$fn$;

-- Predicado compartido por consulta y escritura. Los escritores lo ejecutan
-- después de bloquear el producto y leer el último movimiento.
CREATE FUNCTION private.agro_motivo_inventario(
  p_producto public.productos, p_fase text, p_ultimo public.movimientos_inventario
)
RETURNS text LANGUAGE sql STABLE SET search_path = ''
AS $fn$
  SELECT CASE
    WHEN p_fase IS NULL OR p_fase NOT IN ('venta directa','canales alternativos')
      OR p_ultimo.tipo = 'destino_organico' THEN 'fase_no_elegible'
    WHEN p_ultimo.id_movimiento IS NULL OR NOT EXISTS (
      SELECT FROM public.movimientos_inventario m
      WHERE m.id_producto = p_producto.id_producto AND m.tipo = 'apertura'
    ) THEN 'inventario_sin_apertura'
    WHEN p_producto.cantidad_disponible IS DISTINCT FROM p_ultimo.saldo_posterior
      OR p_producto.unidad_medida IS DISTINCT FROM p_ultimo.unidad_medida THEN 'inventario_no_conciliado'
  END;
$fn$;

CREATE FUNCTION private.agro_contexto_pedido_valido(p_acuerdo private.negociaciones_comerciales)
RETURNS boolean LANGUAGE sql STABLE SET search_path = ''
AS $fn$
  SELECT EXISTS (
    SELECT FROM public.conversaciones_privadas c
    WHERE c.id_conversacion = p_acuerdo.id_conversacion AND c.habilitada_en IS NOT NULL
      AND c.usuario_menor = least(p_acuerdo.id_comprador,p_acuerdo.id_productor)
      AND c.usuario_mayor = greatest(p_acuerdo.id_comprador,p_acuerdo.id_productor)
  );
$fn$;

-- Confirmación y proyección del chat comparten las mismas reglas. No se concede
-- acceso al libro ni información sobre saldo a quien no sea el productor titular.
CREATE FUNCTION private.agro_motivo_confirmacion(
  p_acuerdo private.negociaciones_comerciales, p_propuesta private.propuestas_comerciales,
  p_producto public.productos, p_fase text, p_ultimo public.movimientos_inventario
)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  motivo text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true
    OR p_acuerdo.id_productor IS DISTINCT FROM actor OR p_producto.id_productor IS DISTINCT FROM actor THEN
    RETURN 'no_autorizado';
  END IF;
  IF p_acuerdo.id_producto IS DISTINCT FROM p_producto.id_producto
    OR NOT private.agro_contexto_pedido_valido(p_acuerdo) THEN
    RETURN 'contexto_no_autorizado';
  END IF;
  IF p_acuerdo.origen = 'negociada' THEN
    IF NOT EXISTS (
      SELECT FROM public.solicitudes_contacto s
      WHERE s.id_solicitud = p_acuerdo.id_solicitud AND s.estado_solicitud = 'aceptada'
        AND s.id_conversacion = p_acuerdo.id_conversacion AND s.id_producto = p_acuerdo.id_producto
        AND s.id_comprador = p_acuerdo.id_comprador AND s.id_destinatario = actor
    ) THEN
      RETURN 'contexto_no_autorizado';
    END IF;
  ELSIF p_acuerdo.origen IS DISTINCT FROM 'precio_publicado' OR p_acuerdo.id_solicitud IS NOT NULL THEN
    RETURN 'origen_no_elegible';
  END IF;
  IF p_propuesta.id_propuesta IS NULL OR p_propuesta.id_negociacion IS DISTINCT FROM p_acuerdo.id_negociacion
    OR p_propuesta.id_propuesta IS DISTINCT FROM p_acuerdo.id_propuesta_actual
    OR p_acuerdo.estado IS DISTINCT FROM 'aceptada' OR p_propuesta.estado IS DISTINCT FROM 'aceptada'
    OR p_propuesta.id_autor NOT IN (p_acuerdo.id_comprador,actor)
    OR p_propuesta.id_responde NOT IN (p_acuerdo.id_comprador,actor)
    OR p_propuesta.id_autor = p_propuesta.id_responde
    OR (p_acuerdo.origen = 'precio_publicado' AND (p_propuesta.version <> 1
      OR p_propuesta.id_autor <> p_acuerdo.id_comprador OR p_propuesta.id_responde <> actor)) THEN
    RETURN 'acuerdo_no_vigente';
  END IF;
  IF p_fase IS DISTINCT FROM 'venta directa' OR p_propuesta.fase IS DISTINCT FROM p_fase THEN
    RETURN 'fase_no_elegible';
  END IF;
  IF p_producto.estado_publicacion IS DISTINCT FROM true THEN RETURN 'no_publicado'; END IF;
  motivo := private.agro_motivo_inventario(p_producto,p_fase,p_ultimo);
  IF motivo IS NOT NULL THEN RETURN motivo; END IF;
  IF p_propuesta.unidad IS DISTINCT FROM p_ultimo.unidad_medida THEN RETURN 'unidad_incompatible'; END IF;
  IF NOT private.agro_negociacion_elegible(p_producto,p_fase,p_propuesta.unidad,p_propuesta.cantidad) THEN
    RETURN 'saldo_insuficiente';
  END IF;
  RETURN NULL;
END;
$fn$;

REVOKE ALL ON FUNCTION private.agro_rechazar_operacion(text,text),
  private.agro_operacion_habilitada(text), private.agro_exigir_operacion_habilitada(text),
  private.agro_motivo_inventario(public.productos,text,public.movimientos_inventario),
  private.agro_contexto_pedido_valido(private.negociaciones_comerciales),
  private.agro_motivo_confirmacion(private.negociaciones_comerciales,private.propuestas_comerciales,
    public.productos,text,public.movimientos_inventario)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

-- Los escritores consultan su recibo antes de aplicar el control de operaciones
-- nuevas. Esto preserva la recuperación de reintentos durante las pausas.
CREATE OR REPLACE FUNCTION private.agro_inventario_mover(p_producto uuid, p_tipo text, p_cantidad numeric, p_motivo text, p_clave uuid)
 RETURNS public.movimientos_inventario
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  movimiento public.movimientos_inventario%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  posterior numeric;
  fase text;
  motivo_normalizado text := pg_catalog.btrim(p_motivo);
  saldo_confirmado numeric;
  unidad_confirmada text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;

  SELECT p.* INTO producto FROM public.productos p
  WHERE p.id_producto = p_producto AND p.id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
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
  SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
    WHERE id_fase = producto.id_fase_actual;
  PERFORM private.agro_rechazar_operacion(private.agro_motivo_inventario(producto,fase,ultimo));
  PERFORM private.agro_exigir_operacion_habilitada('inventario');

  posterior := producto.cantidad_disponible + CASE
    WHEN p_tipo IN ('ajuste_negativo','perdida') THEN -p_cantidad ELSE p_cantidad END;
  IF posterior < 0 THEN
    PERFORM private.agro_rechazar_operacion('saldo_insuficiente');
  ELSIF posterior > 99999999.99 THEN
    PERFORM private.agro_rechazar_operacion('capacidad_excedida');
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
$function$;

CREATE OR REPLACE FUNCTION private.agro_venta_externa_escribir(
  p_producto uuid, p_clave uuid, p_cantidad numeric, p_unidad text, p_fecha date,
  p_precio numeric, p_importe numeric, p_canal text, p_observacion text,
  p_original bigint, p_motivo text, p_recuperado boolean
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  movimiento public.movimientos_inventario%ROWTYPE;
  original public.movimientos_inventario%ROWTYPE;
  datos private.ventas_externas%ROWTYPE;
  datos_original private.ventas_externas%ROWTYPE;
  fase text;
  observacion text := nullif(btrim(p_observacion),'');
  motivo text := CASE WHEN p_original IS NULL THEN 'Venta externa' ELSE nullif(btrim(p_motivo),'') END;
  tipo text := CASE WHEN p_original IS NULL THEN 'venta_externa' ELSE 'correccion_venta_externa' END;
  unidad text;
  solicitud jsonb;
  importe numeric;
  origen text;
  corregido numeric;
  importe_corregido numeric;
  posterior numeric;
  saldo_confirmado numeric;
  unidad_confirmada text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;
  SELECT * INTO producto FROM public.productos
    WHERE id_producto = p_producto AND id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN PERFORM private.agro_rechazar_operacion('no_autorizado'); END IF;

  solicitud := jsonb_build_object('tipo',tipo,'cantidad',p_cantidad,'unidad',p_unidad,
    'fecha_efectiva',p_fecha,'precio_unitario',p_precio,'importe_declarado',p_importe,'canal',p_canal,
    'observacion',observacion,'id_original',p_original::text,'motivo',motivo,'recuperado',p_recuperado);
  IF p_clave IS NULL THEN RAISE EXCEPTION 'Se requiere UUID de operación.' USING ERRCODE = '22023'; END IF;
  SELECT * INTO movimiento FROM public.movimientos_inventario
    WHERE id_producto = p_producto AND clave_operacion = p_clave;
  IF FOUND THEN
    SELECT * INTO datos FROM private.ventas_externas WHERE id_movimiento = movimiento.id_movimiento;
    IF movimiento.id_responsable IS DISTINCT FROM actor OR datos.solicitud IS DISTINCT FROM solicitud THEN
      RAISE EXCEPTION 'La clave ya corresponde a otro movimiento.' USING ERRCODE = '23505';
    END IF;
    RETURN private.agro_venta_externa_detalle(movimiento,datos);
  END IF;

  SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
    WHERE id_fase = producto.id_fase_actual;
  SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = p_producto
    ORDER BY id_movimiento DESC LIMIT 1;
  PERFORM private.agro_rechazar_operacion(private.agro_motivo_inventario(producto,fase,ultimo));
  PERFORM private.agro_exigir_operacion_habilitada('ventas_externas');
  unidad := ultimo.unidad_medida;
  IF p_cantidad IS NULL OR p_cantidad NOT BETWEEN 0.01 AND 99999999.99
    OR p_cantidad <> round(p_cantidad,2) OR (unidad = 'unidad' AND p_cantidad <> trunc(p_cantidad)) THEN
    RAISE EXCEPTION 'Cantidad inválida.' USING ERRCODE = '22023';
  END IF;

  IF p_original IS NULL THEN
    IF p_unidad IS DISTINCT FROM unidad OR p_canal IS NULL
      OR p_canal NOT IN ('mercado','feria','terreno','intermediario','otro')
      OR char_length(observacion) > 500
      OR (p_fecha IS NOT NULL AND (NOT isfinite(p_fecha)
        OR p_fecha > (clock_timestamp() AT TIME ZONE 'America/Guayaquil')::date))
      OR (p_precio IS NOT NULL AND (p_precio NOT BETWEEN 0 AND 99999999.99 OR p_precio <> round(p_precio,4)))
      OR (p_importe IS NOT NULL AND (p_importe NOT BETWEEN 0 AND 99999999.99 OR p_importe <> round(p_importe,2))) THEN
      RAISE EXCEPTION 'Datos de venta externa inválidos.' USING ERRCODE = '22023';
    END IF;
    importe := coalesce(round(p_cantidad * p_precio,2),p_importe);
    IF importe > 99999999.99 OR (p_precio IS NOT NULL AND p_importe IS NOT NULL AND importe <> p_importe) THEN
      RAISE EXCEPTION 'Importe inválido o incompatible con el precio.' USING ERRCODE = '22023';
    END IF;
    origen := CASE WHEN p_precio IS NOT NULL THEN 'calculado'
      WHEN p_importe IS NOT NULL THEN 'declarado' ELSE 'no_informado' END;
    posterior := ultimo.saldo_posterior - p_cantidad;
  ELSE
    IF p_recuperado IS DISTINCT FROM true OR motivo IS NULL OR char_length(motivo) > 500 THEN
      RAISE EXCEPTION 'La corrección exige motivo y confirmación de stock físico recuperado y comercializable.'
        USING ERRCODE = '22023';
    END IF;
    SELECT m.* INTO original FROM public.movimientos_inventario m WHERE m.id_movimiento = p_original
      AND m.id_producto = p_producto AND m.tipo = 'venta_externa' AND m.unidad_medida = unidad;
    IF NOT FOUND THEN RAISE EXCEPTION 'Venta original inválida.' USING ERRCODE = '23514'; END IF;
    SELECT * INTO STRICT datos_original FROM private.ventas_externas WHERE id_movimiento = p_original;
    SELECT coalesce(sum(m.cantidad),0),coalesce(sum(v.importe),0) INTO corregido,importe_corregido
      FROM private.ventas_externas v JOIN public.movimientos_inventario m USING (id_movimiento)
      WHERE v.id_original = p_original;
    IF corregido + p_cantidad > original.cantidad THEN
      RAISE EXCEPTION 'La corrección supera la cantidad pendiente.' USING ERRCODE = '23514';
    END IF;
    -- Cociente entero en centavos, con mitad hacia arriba y sin redondeo intermedio.
    importe := div(2 * datos_original.importe * 100 * (corregido + p_cantidad) + original.cantidad,
      2 * original.cantidad) * 0.01 - importe_corregido;
    origen := 'reversion';
    posterior := ultimo.saldo_posterior + p_cantidad;
  END IF;
  IF posterior < 0 THEN
    PERFORM private.agro_rechazar_operacion('saldo_insuficiente');
  ELSIF posterior > 99999999.99 THEN
    PERFORM private.agro_rechazar_operacion('capacidad_excedida');
  END IF;

  INSERT INTO public.movimientos_inventario
    (id_producto,tipo,unidad_medida,cantidad,saldo_anterior,saldo_posterior,id_responsable,motivo,clave_operacion)
    VALUES (p_producto,tipo,unidad,p_cantidad,ultimo.saldo_posterior,posterior,actor,motivo,p_clave)
    RETURNING * INTO movimiento;
  INSERT INTO private.ventas_externas
    (id_movimiento,id_original,fecha_efectiva,canal,precio_unitario,importe,origen_importe,observacion,solicitud)
    VALUES (movimiento.id_movimiento,p_original,p_fecha,p_canal,p_precio,importe,origen,observacion,solicitud)
    RETURNING * INTO datos;
  UPDATE public.productos SET cantidad_disponible = posterior
    WHERE id_producto = p_producto AND id_productor = actor
    RETURNING cantidad_disponible,unidad_medida INTO saldo_confirmado,unidad_confirmada;
  IF NOT FOUND OR saldo_confirmado IS DISTINCT FROM posterior OR unidad_confirmada IS DISTINCT FROM unidad THEN
    RAISE EXCEPTION 'No se pudo confirmar la proyección.' USING ERRCODE = '55000';
  END IF;
  RETURN private.agro_venta_externa_detalle(movimiento,datos);
END;
$fn$;

-- Las firmas públicas delegan en los escritores y conservan sus ACL.
CREATE OR REPLACE FUNCTION public.agro_registrar_entrada_inventario(p_producto uuid, p_cantidad numeric, p_motivo text, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, 'entrada', p_cantidad, p_motivo, p_clave));
END
$function$;

CREATE OR REPLACE FUNCTION public.agro_ajustar_inventario_libre(p_producto uuid, p_delta numeric, p_motivo text, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, CASE WHEN p_delta < 0 THEN 'ajuste_negativo' ELSE 'ajuste_positivo' END,
    pg_catalog.abs(p_delta), p_motivo, p_clave));
END
$function$;

CREATE OR REPLACE FUNCTION public.agro_registrar_perdida_inventario(p_producto uuid, p_cantidad numeric, p_motivo text, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, 'perdida', p_cantidad, p_motivo, p_clave));
END
$function$;

CREATE OR REPLACE FUNCTION public.agro_registrar_venta_externa(p_producto uuid, p_cantidad numeric, p_unidad text, p_canal text, p_clave uuid, p_fecha_efectiva date DEFAULT NULL::date, p_precio_unitario numeric DEFAULT NULL::numeric, p_importe_declarado numeric DEFAULT NULL::numeric, p_observacion text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RETURN private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,p_unidad,p_fecha_efectiva,
    p_precio_unitario,p_importe_declarado,p_canal,p_observacion,NULL,NULL,NULL);
END
$function$;

CREATE OR REPLACE FUNCTION public.agro_corregir_venta_externa(p_producto uuid, p_original bigint, p_cantidad numeric, p_motivo text, p_stock_recuperado boolean, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF p_original IS NULL OR p_original <= 0 THEN
    RAISE EXCEPTION 'Se requiere la venta original.' USING ERRCODE = '22023';
  END IF;
  RETURN private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,NULL,NULL,
    NULL,NULL,NULL,NULL,p_original,p_motivo,p_stock_recuperado);
END
$function$;

-- PED-01 conserva la transacción de reserva y el orden original de bloqueos.
CREATE OR REPLACE FUNCTION public.agro_confirmar_pedido(
  p_negociacion uuid, p_propuesta uuid, p_version integer, p_clave uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  negocio private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  producto public.productos%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  pedido public.pedidos%ROWTYPE;
  previo private.recibos_pedido%ROWTYPE;
  fase text;
  argumentos jsonb := jsonb_build_array(p_negociacion, p_propuesta, p_version);
  recibo jsonb;
  detalle uuid;
  reserva uuid;
  saldo numeric;
  motivo text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;
  IF num_nonnulls(p_negociacion,p_propuesta,p_version,p_clave) <> 4 OR p_version < 1 THEN
    RAISE EXCEPTION 'Identidad o versión de operación inválida.' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:ped01:' || actor || ':' || p_clave, 0));
  SELECT * INTO previo FROM private.recibos_pedido WHERE id_actor = actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.recibo;
  END IF;

  -- Producto antes que negociación, igual que en la aceptación comercial.
  SELECT * INTO negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion = p_negociacion AND id_productor = actor;
  IF NOT FOUND THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;
  SELECT * INTO STRICT producto FROM public.productos WHERE id_producto = negocio.id_producto FOR UPDATE;
  SELECT * INTO STRICT negocio FROM private.negociaciones_comerciales
    WHERE id_negociacion = p_negociacion FOR UPDATE;
  IF negocio.id_producto IS DISTINCT FROM producto.id_producto OR negocio.id_productor IS DISTINCT FROM actor THEN
    PERFORM private.agro_rechazar_operacion('contexto_no_autorizado');
  END IF;

  SELECT * INTO pedido FROM public.pedidos WHERE id_negociacion = p_negociacion;
  IF FOUND THEN
    IF NOT private.agro_contexto_pedido_valido(negocio) THEN
      PERFORM private.agro_rechazar_operacion('contexto_no_autorizado');
    END IF;
    IF pedido.id_propuesta IS DISTINCT FROM p_propuesta OR pedido.version_propuesta IS DISTINCT FROM p_version THEN
      RAISE EXCEPTION 'El acuerdo ya fue convertido con otra revisión.' USING ERRCODE = '23505';
    END IF;
    recibo := jsonb_build_object('id_pedido',pedido.id_pedido,'id_negociacion',p_negociacion,
      'resultado','existente','estado',pedido.estado_pedido);
  ELSE
    SELECT * INTO propuesta FROM private.propuestas_comerciales
      WHERE id_negociacion = p_negociacion AND id_propuesta = p_propuesta AND version = p_version;
    SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
      WHERE id_fase = producto.id_fase_actual FOR SHARE;
    SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = producto.id_producto
      ORDER BY id_movimiento DESC LIMIT 1;
    motivo := private.agro_motivo_confirmacion(negocio,propuesta,producto,fase,ultimo);
    PERFORM private.agro_rechazar_operacion(motivo,
      CASE WHEN motivo IN ('inventario_sin_apertura','inventario_no_conciliado') THEN '23514' END);
    PERFORM private.agro_exigir_operacion_habilitada('confirmar_pedidos');

    -- El detalle, la reserva, el descuento y la señal se confirman juntos.
    detalle := gen_random_uuid();
    saldo := ultimo.saldo_posterior - propuesta.cantidad;
    INSERT INTO public.pedidos (id_comprador,id_productor,monto_total,estado_pedido,id_negociacion,
      id_propuesta,version_propuesta,estado_propuesta,id_conversacion,origen,confirmado_en,moneda,id_detalle_canonico)
    VALUES (negocio.id_comprador,actor,propuesta.total,'confirmado',p_negociacion,p_propuesta,p_version,
      'aceptada',negocio.id_conversacion,negocio.origen,clock_timestamp(),propuesta.moneda,detalle)
    RETURNING * INTO pedido;
    INSERT INTO public.detalles_pedido (id_detalle,id_pedido,id_producto,id_negociacion,cantidad_solicitada,
      precio_unitario_congelado,subtotal,nombre_producto_historico,unidad_pactada)
    VALUES (detalle,pedido.id_pedido,producto.id_producto,p_negociacion,propuesta.cantidad,propuesta.precio_unitario,
      propuesta.total,coalesce(negocio.nombre_producto_publicado,producto.nombre_producto),propuesta.unidad);
    INSERT INTO private.reservas_pedido (id_pedido,id_detalle,id_producto)
    VALUES (pedido.id_pedido,detalle,producto.id_producto) RETURNING id_reserva INTO reserva;
    INSERT INTO public.movimientos_inventario (id_producto,tipo,unidad_medida,cantidad,saldo_anterior,
      saldo_posterior,id_responsable,motivo,clave_operacion,id_reserva)
    VALUES (producto.id_producto,'reserva',propuesta.unidad,propuesta.cantidad,ultimo.saldo_posterior,
      saldo,actor,'Reserva de pedido confirmado',gen_random_uuid(),reserva);
    UPDATE public.productos SET cantidad_disponible = saldo WHERE id_producto = producto.id_producto;
    recibo := jsonb_build_object('id_pedido',pedido.id_pedido,'id_negociacion',p_negociacion,
      'resultado','confirmado','estado',pedido.estado_pedido);
    INSERT INTO public.neg01_actualizaciones AS a (id_conversacion) VALUES (negocio.id_conversacion)
      ON CONFLICT (id_conversacion) DO UPDATE SET revision = a.revision + 1;
  END IF;
  INSERT INTO private.recibos_pedido (id_actor,clave_operacion,id_pedido,argumentos,recibo)
    VALUES (actor,p_clave,pedido.id_pedido,argumentos,recibo);
  RETURN recibo;
END;
$fn$;

-- La proyección conserva las acciones de pedidos que ya existen.
CREATE OR REPLACE FUNCTION public.agro_consultar_pedido_acuerdo(p_negociacion uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  acuerdo private.negociaciones_comerciales%ROWTYPE;
  propuesta private.propuestas_comerciales%ROWTYPE;
  pedido public.pedidos%ROWTYPE;
  producto public.productos%ROWTYPE;
  detalle public.detalles_pedido%ROWTYPE;
  reserva private.reservas_pedido%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  acciones text[] := '{}';
  productor boolean;
  etapa text;
  fase text;
  stock numeric;
  comprometido numeric;
  recuperado numeric;
  entregado numeric;
  perdido numeric;
  eventos jsonb;
  conciliado boolean;
  motivo_confirmacion text;
BEGIN
  SELECT * INTO acuerdo FROM private.negociaciones_comerciales
    WHERE id_negociacion = p_negociacion AND actor IN (id_comprador,id_productor);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Acuerdo no autorizado.' USING ERRCODE = '42501';
  END IF;
  productor := actor = acuerdo.id_productor;
  SELECT * INTO pedido FROM public.pedidos WHERE id_negociacion = p_negociacion
    AND actor IN (id_comprador,id_productor);
  IF NOT FOUND THEN
    SELECT * INTO STRICT propuesta FROM private.propuestas_comerciales
      WHERE id_propuesta = acuerdo.id_propuesta_actual;
    IF productor THEN
      SELECT * INTO producto FROM public.productos WHERE id_producto = acuerdo.id_producto;
      SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion
        WHERE id_fase = producto.id_fase_actual;
      SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = producto.id_producto
        ORDER BY id_movimiento DESC LIMIT 1;
      motivo_confirmacion := private.agro_motivo_confirmacion(acuerdo,propuesta,producto,fase,ultimo);
      IF motivo_confirmacion IS NULL AND NOT private.agro_operacion_habilitada('confirmar_pedidos') THEN
        motivo_confirmacion := 'operacion_pausada';
      END IF;
      IF motivo_confirmacion IS NULL THEN
        acciones := ARRAY['confirmar'];
        stock := ultimo.saldo_posterior;
      END IF;
    END IF;
    RETURN jsonb_build_object('id_propuesta',propuesta.id_propuesta,'version',propuesta.version,
      'nombre',coalesce(acuerdo.nombre_producto_publicado,producto.nombre_producto),
      'estado_acuerdo',acuerdo.estado,'acciones',acciones,'libre',stock,
      'libre_estimado',stock - propuesta.cantidad,'motivo_confirmacion',motivo_confirmacion);
  END IF;

  SELECT * INTO STRICT detalle FROM public.detalles_pedido WHERE id_detalle = pedido.id_detalle_canonico;
  SELECT * INTO STRICT reserva FROM private.reservas_pedido WHERE id_pedido = pedido.id_pedido;
  SELECT coalesce(sum(cantidad) FILTER (WHERE tipo='liberacion_reserva'),0),
    coalesce(sum(cantidad) FILTER (WHERE tipo='entrega_reserva'),0),
    coalesce(sum(cantidad) FILTER (WHERE tipo='perdida_reservada'),0)
    INTO recuperado,entregado,perdido FROM public.movimientos_inventario WHERE id_reserva = reserva.id_reserva;
  comprometido := detalle.cantidad_solicitada - recuperado - entregado - perdido;
  IF comprometido > 0 THEN
    SELECT m.saldo_posterior = p.cantidad_disponible AND m.unidad_medida = detalle.unidad_pactada
      INTO conciliado
    FROM public.movimientos_inventario m JOIN public.productos p USING (id_producto)
    WHERE m.id_producto = reserva.id_producto ORDER BY m.id_movimiento DESC LIMIT 1;
    IF pedido.estado_pedido IN ('confirmado','en_preparacion','en_entrega','con_incidencia') THEN
      acciones := array_append(acciones,'solicitar_cancelacion');
    END IF;
    IF pedido.estado_pedido IN ('confirmado','en_preparacion','en_entrega') THEN
      acciones := array_append(acciones,'reportar_incidencia');
    END IF;
    acciones := acciones || CASE
      WHEN productor AND pedido.estado_pedido='confirmado' THEN ARRAY['preparar']
      WHEN productor AND pedido.estado_pedido='en_preparacion' THEN ARRAY['despachar']
      WHEN NOT productor AND pedido.estado_pedido='en_entrega' AND comprometido=detalle.cantidad_solicitada
        AND conciliado IS TRUE
        THEN ARRAY['confirmar_recepcion']
      WHEN productor AND pedido.estado_pedido='con_incidencia' AND comprometido=detalle.cantidad_solicitada
        THEN ARRAY['reanudar']
      WHEN productor AND pedido.estado_pedido='cancelacion_solicitada'
        AND conciliado IS TRUE
        AND (pedido.despachado_en IS NULL OR pedido.cancelacion_autorizada_en IS NOT NULL)
        THEN ARRAY['conciliar_cancelacion']
      WHEN NOT productor AND pedido.estado_pedido='cancelacion_solicitada'
        AND pedido.despachado_en IS NOT NULL AND pedido.cancelacion_autorizada_en IS NULL
        THEN ARRAY['autorizar_cancelacion']
      ELSE '{}'::text[] END;
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object('accion',accion,'anterior',estado_anterior,'estado',estado_nuevo,
    'fecha',ocurrido_en,'motivo',motivo,'categoria',categoria_incidencia,'propio',id_actor=actor)
    ORDER BY revision DESC),'[]'::jsonb)
    INTO eventos FROM private.eventos_pedido WHERE id_pedido = pedido.id_pedido;
  etapa := coalesce(pedido.etapa_previa_incidencia,pedido.estado_pedido);
  IF etapa IN ('cancelacion_solicitada','cancelado') THEN
    etapa := CASE WHEN pedido.despachado_en IS NOT NULL THEN 'en_entrega'
      WHEN EXISTS (SELECT FROM private.eventos_pedido WHERE id_pedido=pedido.id_pedido AND accion='preparar')
      THEN 'en_preparacion' ELSE 'confirmado' END;
  END IF;
  RETURN jsonb_build_object('id_pedido',pedido.id_pedido,'estado',pedido.estado_pedido,
    'revision',coalesce(pedido.revision_ciclo,0),'etapa',etapa,'acciones',acciones,'eventos',eventos,
    'nombre',detalle.nombre_producto_historico,'cantidad',detalle.cantidad_solicitada,'unidad',detalle.unidad_pactada,
    'precio',detalle.precio_unitario_congelado,'total',pedido.monto_total,'moneda',pedido.moneda,
    'comprometido',comprometido,'recuperado',recuperado,'entregado',entregado,'perdido',perdido);
END;
$fn$;

-- Añade capacidades por producto a la consulta existente, sin cambiar sus campos
-- históricos. La cantidad o la venta original siguen validándose al escribir.
CREATE OR REPLACE FUNCTION public.agro_consultar_inventario(p_producto uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  producto public.productos%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  fase text;
  motivo text;
  inventario text;
  ventas text;
BEGIN
  IF actor IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;
  SELECT * INTO producto FROM public.productos WHERE id_producto = p_producto AND id_productor = actor;
  IF NOT FOUND THEN
    PERFORM private.agro_rechazar_operacion('no_autorizado');
  END IF;
  SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion WHERE id_fase = producto.id_fase_actual;
  SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = p_producto
    ORDER BY id_movimiento DESC LIMIT 1;
  motivo := private.agro_motivo_inventario(producto,fase,ultimo);
  inventario := coalesce(motivo,CASE WHEN NOT private.agro_operacion_habilitada('inventario') THEN 'operacion_pausada' END);
  ventas := coalesce(motivo,CASE WHEN NOT private.agro_operacion_habilitada('ventas_externas') THEN 'operacion_pausada' END);
  RETURN jsonb_build_object(
    'id_producto',producto.id_producto,'cantidad_disponible',coalesce(ultimo.saldo_posterior,producto.cantidad_disponible),
    'cantidad_organica',CASE WHEN ultimo.tipo = 'destino_organico' THEN ultimo.cantidad END,
    'unidad_medida',producto.unidad_medida,'estado_publicacion',producto.estado_publicacion,
    'incorporado',ultimo.id_movimiento IS NOT NULL,'ultimo_movimiento',ultimo.id_movimiento,
    'operaciones',jsonb_build_object(
      'inventario',jsonb_build_object('habilitada',inventario IS NULL,'motivo',inventario),
      'ventas_externas',jsonb_build_object('habilitada',ventas IS NULL,'motivo',ventas)
    )
  );
END;
$fn$;

COMMIT;
