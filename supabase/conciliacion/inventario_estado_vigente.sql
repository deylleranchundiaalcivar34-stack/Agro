-- CAPTURA DEL ESQUEMA VIGENTE DE INVENTARIO EN AGRO, 2026-12-09.
-- NO ES EL SQL ORIGINAL DE LAS SEIS MIGRACIONES. NO ES UN RESPALDO DE DATOS.
-- SOLO PARA REVISION Y PRUEBAS AISLADAS. NO EJECUTAR SOBRE PRODUCCION.
-- Requiere tablas base, roles y helpers del proyecto. No se instala automaticamente.
BEGIN;
SET LOCAL check_function_bodies = false;
CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS agro_direct_sale_private;

CREATE TABLE "public"."movimientos_inventario" (
id_movimiento bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
id_producto uuid NOT NULL,
tipo text NOT NULL,
unidad_medida text NOT NULL,
cantidad numeric(10,2) NOT NULL,
saldo_anterior numeric(10,2) NOT NULL,
saldo_posterior numeric(10,2) NOT NULL,
id_responsable uuid NOT NULL,
registrado_en timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
motivo text NOT NULL,
clave_operacion uuid NOT NULL
);
ALTER TABLE "public"."movimientos_inventario" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE "public"."movimientos_inventario" FROM PUBLIC, anon, authenticated, service_role;
CREATE TABLE "private"."ventas_externas" (
id_movimiento bigint NOT NULL,
id_original bigint,
fecha_efectiva date,
canal text,
precio_unitario numeric,
importe numeric,
origen_importe text NOT NULL,
observacion text,
solicitud jsonb NOT NULL
);
ALTER TABLE "private"."ventas_externas" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE "private"."ventas_externas" FROM PUBLIC, anon, authenticated, service_role;
CREATE TABLE "private"."agro_inventario_piloto" (
id_actor uuid NOT NULL,
id_producto uuid NOT NULL,
operacion text NOT NULL,
vence_en timestamp with time zone NOT NULL
);
ALTER TABLE "private"."agro_inventario_piloto" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE "private"."agro_inventario_piloto" FROM PUBLIC, anon, authenticated, service_role;
CREATE TABLE "private"."agro_inventario_corte" (
habilitado boolean NOT NULL
);
ALTER TABLE "private"."agro_inventario_corte" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE "private"."agro_inventario_corte" FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE "private"."agro_inventario_corte" ADD CONSTRAINT "agro_inventario_corte_habilitado_check" CHECK (habilitado);
ALTER TABLE "private"."agro_inventario_corte" ADD CONSTRAINT "agro_inventario_corte_pkey" PRIMARY KEY (habilitado);
ALTER TABLE "private"."agro_inventario_piloto" ADD CONSTRAINT "agro_inventario_piloto_operacion_check" CHECK ((operacion = ANY (ARRAY['entrada'::text, 'ajuste'::text, 'perdida'::text, 'venta_externa'::text, 'correccion_venta_externa'::text])));
ALTER TABLE "private"."agro_inventario_piloto" ADD CONSTRAINT "agro_inventario_piloto_id_producto_fkey" FOREIGN KEY (id_producto) REFERENCES productos(id_producto) ON DELETE CASCADE;
ALTER TABLE "private"."agro_inventario_piloto" ADD CONSTRAINT "agro_inventario_piloto_id_actor_fkey" FOREIGN KEY (id_actor) REFERENCES usuarios(id_usuario) ON DELETE CASCADE;
ALTER TABLE "private"."agro_inventario_piloto" ADD CONSTRAINT "agro_inventario_piloto_pkey" PRIMARY KEY (id_actor, id_producto, operacion);
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_importe_check" CHECK ((((importe >= (0)::numeric) AND (importe <= 99999999.99)) AND (importe = round(importe, 2))));
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_precio_unitario_check" CHECK ((((precio_unitario >= (0)::numeric) AND (precio_unitario <= 99999999.99)) AND (precio_unitario = round(precio_unitario, 4))));
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_origen_importe_check" CHECK ((origen_importe = ANY (ARRAY['calculado'::text, 'declarado'::text, 'no_informado'::text, 'reversion'::text])));
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_observacion_check" CHECK (((char_length(observacion) >= 1) AND (char_length(observacion) <= 500)));
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_canal_check" CHECK ((canal = ANY (ARRAY['mercado'::text, 'feria'::text, 'terreno'::text, 'intermediario'::text, 'otro'::text])));
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_check" CHECK ((((id_original IS NULL) AND (canal IS NOT NULL) AND (origen_importe <> 'reversion'::text)) OR ((id_original IS NOT NULL) AND (id_original <> id_movimiento) AND (canal IS NULL) AND (fecha_efectiva IS NULL) AND (precio_unitario IS NULL) AND (observacion IS NULL) AND (origen_importe = 'reversion'::text))));
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_check1" CHECK (((origen_importe = 'reversion'::text) OR ((origen_importe = 'calculado'::text) AND (precio_unitario IS NOT NULL) AND (importe IS NOT NULL)) OR ((origen_importe = 'declarado'::text) AND (precio_unitario IS NULL) AND (importe IS NOT NULL)) OR ((origen_importe = 'no_informado'::text) AND (precio_unitario IS NULL) AND (importe IS NULL))));
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_id_original_fkey" FOREIGN KEY (id_original) REFERENCES private.ventas_externas(id_movimiento) ON DELETE RESTRICT;
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_id_movimiento_fkey" FOREIGN KEY (id_movimiento) REFERENCES movimientos_inventario(id_movimiento) ON DELETE RESTRICT;
ALTER TABLE "private"."ventas_externas" ADD CONSTRAINT "ventas_externas_pkey" PRIMARY KEY (id_movimiento);
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_tipo_check" CHECK ((tipo = ANY (ARRAY['apertura'::text, 'entrada'::text, 'ajuste_positivo'::text, 'ajuste_negativo'::text, 'perdida'::text, 'regularizacion_cosecha'::text, 'destino_organico'::text, 'venta_externa'::text, 'correccion_venta_externa'::text])));
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_motivo_check" CHECK (((char_length(btrim(motivo)) >= 1) AND (char_length(btrim(motivo)) <= 500)));
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_check1" CHECK (((unidad_medida <> 'unidad'::text) OR ((cantidad = trunc(cantidad)) AND (saldo_anterior = trunc(saldo_anterior)) AND (saldo_posterior = trunc(saldo_posterior)))));
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_balance_check" CHECK ((((tipo = 'apertura'::text) AND (saldo_anterior = (0)::numeric) AND (saldo_posterior = cantidad)) OR ((cantidad > (0)::numeric) AND (tipo = ANY (ARRAY['entrada'::text, 'ajuste_positivo'::text, 'regularizacion_cosecha'::text, 'correccion_venta_externa'::text])) AND (saldo_posterior = (saldo_anterior + cantidad))) OR ((tipo = 'destino_organico'::text) AND (cantidad > (0)::numeric) AND (cantidad = saldo_anterior) AND (saldo_posterior = (0)::numeric)) OR ((cantidad > (0)::numeric) AND (tipo = ANY (ARRAY['ajuste_negativo'::text, 'perdida'::text, 'venta_externa'::text])) AND (saldo_posterior = (saldo_anterior - cantidad)))));
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_check" CHECK ((((cantidad >= (0)::numeric) AND (cantidad <= 99999999.99)) AND ((saldo_anterior >= (0)::numeric) AND (saldo_anterior <= 99999999.99)) AND ((saldo_posterior >= (0)::numeric) AND (saldo_posterior <= 99999999.99))));
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_unidad_medida_check" CHECK ((unidad_medida = ANY (ARRAY['kg'::text, 'lb'::text, 'unidad'::text])));
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_id_producto_fkey" FOREIGN KEY (id_producto) REFERENCES productos(id_producto) ON DELETE RESTRICT;
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_id_responsable_fkey" FOREIGN KEY (id_responsable) REFERENCES usuarios(id_usuario) ON DELETE RESTRICT;
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_pkey" PRIMARY KEY (id_movimiento);
ALTER TABLE "public"."movimientos_inventario" ADD CONSTRAINT "movimientos_inventario_id_producto_clave_operacion_key" UNIQUE (id_producto, clave_operacion);
CREATE INDEX ventas_externas_original ON private.ventas_externas USING btree (id_original);
CREATE UNIQUE INDEX movimientos_inventario_apertura_unica ON public.movimientos_inventario USING btree (id_producto) WHERE (tipo = 'apertura'::text);
CREATE INDEX movimientos_inventario_producto_orden ON public.movimientos_inventario USING btree (id_producto, id_movimiento DESC);
CREATE INDEX movimientos_venta_externa_producto ON public.movimientos_inventario USING btree (id_producto) WHERE (tipo = ANY (ARRAY['venta_externa'::text, 'correccion_venta_externa'::text]));

-- INICIO FUNCION agro_direct_sale_private.agro_inventario_integrar_fase
CREATE OR REPLACE FUNCTION agro_direct_sale_private.agro_inventario_integrar_fase(previo productos, actual productos)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
-- FIN FUNCION agro_direct_sale_private.agro_inventario_integrar_fase
REVOKE ALL ON FUNCTION agro_direct_sale_private.agro_inventario_integrar_fase(productos,productos) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION agro_direct_sale_private.agro_inventario_integrar_fase(productos,productos) TO "agro_direct_sale_executor";
ALTER FUNCTION agro_direct_sale_private.agro_inventario_integrar_fase(productos,productos) OWNER TO "postgres";

-- INICIO FUNCION private.agro_inventario_abrir
CREATE OR REPLACE FUNCTION private.agro_inventario_abrir(p_producto uuid, p_responsable uuid, p_motivo text, p_clave uuid)
 RETURNS movimientos_inventario
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
$function$
-- FIN FUNCION private.agro_inventario_abrir
REVOKE ALL ON FUNCTION private.agro_inventario_abrir(uuid,uuid,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_inventario_abrir(uuid,uuid,text,uuid) OWNER TO "postgres";

-- INICIO FUNCION private.agro_inventario_alta
CREATE OR REPLACE FUNCTION private.agro_inventario_alta()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM agro_direct_sale_private.agro_inventario_integrar_fase(NULL::public.productos, NEW);
  RETURN NEW;
END;
$function$
-- FIN FUNCION private.agro_inventario_alta
REVOKE ALL ON FUNCTION private.agro_inventario_alta() FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_inventario_alta() OWNER TO "postgres";

-- INICIO FUNCION private.agro_inventario_cambio_fase
CREATE OR REPLACE FUNCTION private.agro_inventario_cambio_fase()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF current_user <> 'agro_direct_sale_executor' THEN
    RAISE EXCEPTION 'El cambio de fase requiere una operación comercial.' USING ERRCODE = '42501';
  END IF;
  PERFORM agro_direct_sale_private.agro_inventario_integrar_fase(OLD, NEW);
  RETURN NEW;
END;
$function$
-- FIN FUNCION private.agro_inventario_cambio_fase
REVOKE ALL ON FUNCTION private.agro_inventario_cambio_fase() FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_inventario_cambio_fase() OWNER TO "postgres";

-- INICIO FUNCION private.agro_inventario_exigir_piloto
CREATE OR REPLACE FUNCTION private.agro_inventario_exigir_piloto(p_producto uuid, p_operacion text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
$function$
-- FIN FUNCION private.agro_inventario_exigir_piloto
REVOKE ALL ON FUNCTION private.agro_inventario_exigir_piloto(uuid,text) FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_inventario_exigir_piloto(uuid,text) OWNER TO "postgres";

-- INICIO FUNCION private.agro_inventario_mover
CREATE OR REPLACE FUNCTION private.agro_inventario_mover(p_producto uuid, p_tipo text, p_cantidad numeric, p_motivo text, p_clave uuid)
 RETURNS movimientos_inventario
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
$function$
-- FIN FUNCION private.agro_inventario_mover
REVOKE ALL ON FUNCTION private.agro_inventario_mover(uuid,text,numeric,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_inventario_mover(uuid,text,numeric,text,uuid) OWNER TO "postgres";

-- INICIO FUNCION private.agro_inventario_proteger_saldo
CREATE OR REPLACE FUNCTION private.agro_inventario_proteger_saldo()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
-- FIN FUNCION private.agro_inventario_proteger_saldo
REVOKE ALL ON FUNCTION private.agro_inventario_proteger_saldo() FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_inventario_proteger_saldo() OWNER TO "postgres";

-- INICIO FUNCION private.agro_inventario_validar_solicitud
CREATE OR REPLACE FUNCTION private.agro_inventario_validar_solicitud()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
-- FIN FUNCION private.agro_inventario_validar_solicitud
REVOKE ALL ON FUNCTION private.agro_inventario_validar_solicitud() FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_inventario_validar_solicitud() OWNER TO "postgres";

-- INICIO FUNCION private.agro_venta_externa_autorizar
CREATE OR REPLACE FUNCTION private.agro_venta_externa_autorizar(p_producto uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR private.has_role('producer') IS DISTINCT FROM true
    OR NOT EXISTS (SELECT 1 FROM public.productos
      WHERE id_producto = p_producto AND id_productor = auth.uid()) THEN
    RAISE EXCEPTION 'Inventario no autorizado.' USING ERRCODE = '42501';
  END IF;
END;
$function$
-- FIN FUNCION private.agro_venta_externa_autorizar
REVOKE ALL ON FUNCTION private.agro_venta_externa_autorizar(uuid) FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_venta_externa_autorizar(uuid) OWNER TO "postgres";

-- INICIO FUNCION private.agro_venta_externa_detalle
CREATE OR REPLACE FUNCTION private.agro_venta_externa_detalle(m movimientos_inventario, v private.ventas_externas)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
 SET "TimeZone" TO 'UTC'
AS $function$
  SELECT jsonb_build_object('id_movimiento',m.id_movimiento::text,'tipo',m.tipo,
    'unidad_medida',m.unidad_medida,'cantidad',m.cantidad,
    'saldo_anterior',m.saldo_anterior,'saldo_posterior',m.saldo_posterior,
    'registrado_en',m.registrado_en,'motivo',m.motivo,'fecha_efectiva',v.fecha_efectiva,
    'canal',v.canal,'precio_unitario',trim_scale(v.precio_unitario)::text,
    'importe',v.importe::text,'origen_importe',v.origen_importe,
    'observacion',v.observacion,'id_original',v.id_original::text);
$function$
-- FIN FUNCION private.agro_venta_externa_detalle
REVOKE ALL ON FUNCTION private.agro_venta_externa_detalle(movimientos_inventario,private.ventas_externas) FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_venta_externa_detalle(movimientos_inventario,private.ventas_externas) OWNER TO "postgres";

-- INICIO FUNCION private.agro_venta_externa_escribir
CREATE OR REPLACE FUNCTION private.agro_venta_externa_escribir(p_producto uuid, p_clave uuid, p_cantidad numeric, p_unidad text, p_fecha date, p_precio numeric, p_importe numeric, p_canal text, p_observacion text, p_original bigint, p_motivo text, p_recuperado boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  SELECT * INTO producto FROM public.productos
    WHERE id_producto = p_producto AND id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Inventario no autorizado.' USING ERRCODE = '42501'; END IF;

  solicitud := jsonb_build_object('tipo',tipo,'cantidad',p_cantidad,'unidad',p_unidad,
    'fecha_efectiva',p_fecha,'precio_unitario',p_precio,'importe_declarado',p_importe,'canal',p_canal,
    'observacion',observacion,'id_original',p_original::text,'motivo',motivo,'recuperado',p_recuperado);
  IF p_clave IS NULL THEN RAISE EXCEPTION 'Se requiere UUID de operaci├│n.' USING ERRCODE = '22023'; END IF;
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
  IF fase IS NULL OR fase NOT IN ('venta directa','canales alternativos') THEN
    RAISE EXCEPTION 'La fase no admite ventas externas.' USING ERRCODE = '23514';
  END IF;
  SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = p_producto
    ORDER BY id_movimiento DESC LIMIT 1;
  IF NOT FOUND OR producto.cantidad_disponible IS DISTINCT FROM ultimo.saldo_posterior
    OR producto.unidad_medida IS DISTINCT FROM ultimo.unidad_medida THEN
    RAISE EXCEPTION 'El inventario requiere incorporaci├│n o conciliaci├│n.' USING ERRCODE = '55000';
  END IF;
  IF ultimo.tipo = 'destino_organico' THEN
    RAISE EXCEPTION 'El inventario comercial est├í cerrado.' USING ERRCODE = '23514';
  END IF;
  unidad := ultimo.unidad_medida;
  IF p_cantidad IS NULL OR p_cantidad NOT BETWEEN 0.01 AND 99999999.99
    OR p_cantidad <> round(p_cantidad,2) OR (unidad = 'unidad' AND p_cantidad <> trunc(p_cantidad)) THEN
    RAISE EXCEPTION 'Cantidad inv├ílida.' USING ERRCODE = '22023';
  END IF;

  IF p_original IS NULL THEN
    IF p_unidad IS DISTINCT FROM unidad OR p_canal IS NULL
      OR p_canal NOT IN ('mercado','feria','terreno','intermediario','otro')
      OR char_length(observacion) > 500
      OR (p_fecha IS NOT NULL AND (NOT isfinite(p_fecha)
        OR p_fecha > (clock_timestamp() AT TIME ZONE 'America/Guayaquil')::date))
      OR (p_precio IS NOT NULL AND (p_precio NOT BETWEEN 0 AND 99999999.99 OR p_precio <> round(p_precio,4)))
      OR (p_importe IS NOT NULL AND (p_importe NOT BETWEEN 0 AND 99999999.99 OR p_importe <> round(p_importe,2))) THEN
      RAISE EXCEPTION 'Datos de venta externa inv├ílidos.' USING ERRCODE = '22023';
    END IF;
    importe := coalesce(round(p_cantidad * p_precio,2),p_importe);
    IF importe > 99999999.99 OR (p_precio IS NOT NULL AND p_importe IS NOT NULL AND importe <> p_importe) THEN
      RAISE EXCEPTION 'Importe inv├ílido o incompatible con el precio.' USING ERRCODE = '22023';
    END IF;
    origen := CASE WHEN p_precio IS NOT NULL THEN 'calculado'
      WHEN p_importe IS NOT NULL THEN 'declarado' ELSE 'no_informado' END;
    posterior := ultimo.saldo_posterior - p_cantidad;
  ELSE
    IF p_recuperado IS DISTINCT FROM true OR motivo IS NULL OR char_length(motivo) > 500 THEN
      RAISE EXCEPTION 'La correcci├│n exige motivo y confirmaci├│n de stock f├¡sico recuperado y comercializable.'
        USING ERRCODE = '22023';
    END IF;
    SELECT m.* INTO original FROM public.movimientos_inventario m WHERE m.id_movimiento = p_original
      AND m.id_producto = p_producto AND m.tipo = 'venta_externa' AND m.unidad_medida = unidad;
    IF NOT FOUND THEN RAISE EXCEPTION 'Venta original inv├ílida.' USING ERRCODE = '23514'; END IF;
    SELECT * INTO STRICT datos_original FROM private.ventas_externas WHERE id_movimiento = p_original;
    SELECT coalesce(sum(m.cantidad),0),coalesce(sum(v.importe),0) INTO corregido,importe_corregido
      FROM private.ventas_externas v JOIN public.movimientos_inventario m USING (id_movimiento)
      WHERE v.id_original = p_original;
    IF corregido + p_cantidad > original.cantidad THEN
      RAISE EXCEPTION 'La correcci├│n supera la cantidad pendiente.' USING ERRCODE = '23514';
    END IF;
    -- Cociente entero en centavos, con mitad hacia arriba y sin redondeo intermedio.
    importe := div(2 * datos_original.importe * 100 * (corregido + p_cantidad) + original.cantidad,
      2 * original.cantidad) * 0.01 - importe_corregido;
    origen := 'reversion';
    posterior := ultimo.saldo_posterior + p_cantidad;
  END IF;
  IF posterior NOT BETWEEN 0 AND 99999999.99 THEN
    RAISE EXCEPTION 'Stock libre insuficiente o saldo fuera de rango.' USING ERRCODE = '23514';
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
    RAISE EXCEPTION 'No se pudo confirmar la proyecci├│n.' USING ERRCODE = '55000';
  END IF;
  RETURN private.agro_venta_externa_detalle(movimiento,datos);
END;
$function$
-- FIN FUNCION private.agro_venta_externa_escribir
REVOKE ALL ON FUNCTION private.agro_venta_externa_escribir(uuid,uuid,numeric,text,date,numeric,numeric,text,text,bigint,text,boolean) FROM PUBLIC, anon, authenticated, service_role;
ALTER FUNCTION private.agro_venta_externa_escribir(uuid,uuid,numeric,text,date,numeric,numeric,text,text,bigint,text,boolean) OWNER TO "postgres";

-- INICIO FUNCION public.agro_ajustar_inventario_libre
CREATE OR REPLACE FUNCTION public.agro_ajustar_inventario_libre(p_producto uuid, p_delta numeric, p_motivo text, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto, 'ajuste');
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, CASE WHEN p_delta < 0 THEN 'ajuste_negativo' ELSE 'ajuste_positivo' END,
    pg_catalog.abs(p_delta), p_motivo, p_clave));
END
$function$
-- FIN FUNCION public.agro_ajustar_inventario_libre
REVOKE ALL ON FUNCTION public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid) TO "authenticated";
ALTER FUNCTION public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid) OWNER TO "postgres";

-- INICIO FUNCION public.agro_consultar_inventario
CREATE OR REPLACE FUNCTION public.agro_consultar_inventario(p_producto uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
-- FIN FUNCION public.agro_consultar_inventario
REVOKE ALL ON FUNCTION public.agro_consultar_inventario(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_consultar_inventario(uuid) TO "authenticated";
ALTER FUNCTION public.agro_consultar_inventario(uuid) OWNER TO "postgres";

-- INICIO FUNCION public.agro_consultar_venta_externa
CREATE OR REPLACE FUNCTION public.agro_consultar_venta_externa(p_producto uuid, p_movimiento bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  RETURN (SELECT private.agro_venta_externa_detalle(m,v)
    FROM public.movimientos_inventario m JOIN private.ventas_externas v USING (id_movimiento)
    WHERE m.id_producto = p_producto AND m.id_movimiento = p_movimiento);
END;
$function$
-- FIN FUNCION public.agro_consultar_venta_externa
REVOKE ALL ON FUNCTION public.agro_consultar_venta_externa(uuid,bigint) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_consultar_venta_externa(uuid,bigint) TO "authenticated";
ALTER FUNCTION public.agro_consultar_venta_externa(uuid,bigint) OWNER TO "postgres";

-- INICIO FUNCION public.agro_corregir_venta_externa
CREATE OR REPLACE FUNCTION public.agro_corregir_venta_externa(p_producto uuid, p_original bigint, p_cantidad numeric, p_motivo text, p_stock_recuperado boolean, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto,'correccion_venta_externa');
  IF p_original IS NULL OR p_original <= 0 THEN
    RAISE EXCEPTION 'Se requiere la venta original.' USING ERRCODE = '22023';
  END IF;
  RETURN private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,NULL,NULL,
    NULL,NULL,NULL,NULL,p_original,p_motivo,p_stock_recuperado);
END
$function$
-- FIN FUNCION public.agro_corregir_venta_externa
REVOKE ALL ON FUNCTION public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid) TO "authenticated";
ALTER FUNCTION public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid) OWNER TO "postgres";

-- INICIO FUNCION public.agro_listar_movimientos_inventario
CREATE OR REPLACE FUNCTION public.agro_listar_movimientos_inventario(p_producto uuid, p_tipos text[] DEFAULT NULL::text[], p_desde timestamp with time zone DEFAULT NULL::timestamp with time zone, p_hasta timestamp with time zone DEFAULT NULL::timestamp with time zone, p_antes_de bigint DEFAULT NULL::bigint, p_limite integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF EXISTS (SELECT 1 FROM public.movimientos_inventario WHERE id_producto = p_producto
    AND tipo IN ('venta_externa','correccion_venta_externa')) THEN
    RAISE EXCEPTION 'Actualiza el cliente para consultar el historial completo.' USING ERRCODE = '0A000';
  END IF;
  IF p_tipos IS NOT NULL AND (cardinality(p_tipos) > 7
    OR p_tipos && ARRAY['venta_externa','correccion_venta_externa']) THEN
    RAISE EXCEPTION 'Filtros de historial inv├ílidos.' USING ERRCODE = '22023';
  END IF;
  RETURN public.agro_listar_movimientos_inventario_v2(p_producto,p_tipos,p_desde,p_hasta,p_antes_de,p_limite);
END;
$function$
-- FIN FUNCION public.agro_listar_movimientos_inventario
REVOKE ALL ON FUNCTION public.agro_listar_movimientos_inventario(uuid,text[],timestamp with time zone,timestamp with time zone,bigint,integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_listar_movimientos_inventario(uuid,text[],timestamp with time zone,timestamp with time zone,bigint,integer) TO "authenticated";
ALTER FUNCTION public.agro_listar_movimientos_inventario(uuid,text[],timestamp with time zone,timestamp with time zone,bigint,integer) OWNER TO "postgres";

-- INICIO FUNCION public.agro_listar_movimientos_inventario_v2
CREATE OR REPLACE FUNCTION public.agro_listar_movimientos_inventario_v2(p_producto uuid, p_tipos text[] DEFAULT NULL::text[], p_desde timestamp with time zone DEFAULT NULL::timestamp with time zone, p_hasta timestamp with time zone DEFAULT NULL::timestamp with time zone, p_antes_de bigint DEFAULT NULL::bigint, p_limite integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  tipos constant text[] := ARRAY['apertura','entrada','ajuste_positivo','ajuste_negativo','perdida',
    'regularizacion_cosecha','destino_organico','venta_externa','correccion_venta_externa'];
  resultado jsonb;
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_antes_de <= 0
    OR NOT isfinite(p_desde) OR NOT isfinite(p_hasta) OR p_desde >= p_hasta
    OR (p_tipos IS NOT NULL AND (cardinality(p_tipos) NOT BETWEEN 1 AND 9 OR NOT (p_tipos <@ tipos))) THEN
    RAISE EXCEPTION 'Filtros de historial inv├ílidos.' USING ERRCODE = '22023';
  END IF;
  WITH ventana AS MATERIALIZED (
    SELECT m.* FROM public.movimientos_inventario m
    WHERE m.id_producto = p_producto
      AND (p_antes_de IS NULL OR m.id_movimiento < p_antes_de)
      AND (p_tipos IS NULL OR m.tipo = ANY(p_tipos))
      AND (p_desde IS NULL OR m.registrado_en >= p_desde)
      AND (p_hasta IS NULL OR m.registrado_en < p_hasta)
    ORDER BY m.id_movimiento DESC LIMIT p_limite + 1
  ), pagina AS (
    SELECT * FROM ventana ORDER BY id_movimiento DESC LIMIT p_limite
  )
  SELECT jsonb_build_object('movimientos',coalesce(jsonb_agg(
    CASE WHEN v.id_movimiento IS NULL THEN
      (to_jsonb(m) - ARRAY['id_producto','id_responsable','clave_operacion'])
        || jsonb_build_object('id_movimiento',m.id_movimiento::text)
    ELSE private.agro_venta_externa_detalle(m,v) END ORDER BY m.id_movimiento DESC),'[]'::jsonb),
    'cursor',CASE WHEN (SELECT count(*) FROM ventana) > p_limite THEN min(m.id_movimiento)::text END)
    INTO resultado FROM pagina ids JOIN public.movimientos_inventario m USING (id_movimiento)
    LEFT JOIN private.ventas_externas v USING (id_movimiento);
  RETURN resultado;
END;
$function$
-- FIN FUNCION public.agro_listar_movimientos_inventario_v2
REVOKE ALL ON FUNCTION public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamp with time zone,timestamp with time zone,bigint,integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamp with time zone,timestamp with time zone,bigint,integer) TO "authenticated";
ALTER FUNCTION public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamp with time zone,timestamp with time zone,bigint,integer) OWNER TO "postgres";

-- INICIO FUNCION public.agro_registrar_entrada_inventario
CREATE OR REPLACE FUNCTION public.agro_registrar_entrada_inventario(p_producto uuid, p_cantidad numeric, p_motivo text, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto, 'entrada');
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, 'entrada', p_cantidad, p_motivo, p_clave));
END
$function$
-- FIN FUNCION public.agro_registrar_entrada_inventario
REVOKE ALL ON FUNCTION public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid) TO "authenticated";
ALTER FUNCTION public.agro_registrar_entrada_inventario(uuid,numeric,text,uuid) OWNER TO "postgres";

-- INICIO FUNCION public.agro_registrar_perdida_inventario
CREATE OR REPLACE FUNCTION public.agro_registrar_perdida_inventario(p_producto uuid, p_cantidad numeric, p_motivo text, p_clave uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto, 'perdida');
  RETURN pg_catalog.to_jsonb(private.agro_inventario_mover(
    p_producto, 'perdida', p_cantidad, p_motivo, p_clave));
END
$function$
-- FIN FUNCION public.agro_registrar_perdida_inventario
REVOKE ALL ON FUNCTION public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid) TO "authenticated";
ALTER FUNCTION public.agro_registrar_perdida_inventario(uuid,numeric,text,uuid) OWNER TO "postgres";

-- INICIO FUNCION public.agro_registrar_venta_externa
CREATE OR REPLACE FUNCTION public.agro_registrar_venta_externa(p_producto uuid, p_cantidad numeric, p_unidad text, p_canal text, p_clave uuid, p_fecha_efectiva date DEFAULT NULL::date, p_precio_unitario numeric DEFAULT NULL::numeric, p_importe_declarado numeric DEFAULT NULL::numeric, p_observacion text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  PERFORM private.agro_inventario_exigir_piloto(p_producto,'venta_externa');
  RETURN private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,p_unidad,p_fecha_efectiva,
    p_precio_unitario,p_importe_declarado,p_canal,p_observacion,NULL,NULL,NULL);
END
$function$
-- FIN FUNCION public.agro_registrar_venta_externa
REVOKE ALL ON FUNCTION public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text) TO "authenticated";
ALTER FUNCTION public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text) OWNER TO "postgres";

-- INICIO FUNCION public.agro_verificar_movimiento_inventario
CREATE OR REPLACE FUNCTION public.agro_verificar_movimiento_inventario(p_producto uuid, p_clave uuid, p_tipo text, p_cantidad numeric, p_motivo text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
-- FIN FUNCION public.agro_verificar_movimiento_inventario
REVOKE ALL ON FUNCTION public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text) TO "authenticated";
ALTER FUNCTION public.agro_verificar_movimiento_inventario(uuid,uuid,text,numeric,text) OWNER TO "postgres";

-- INICIO FUNCION public.agro_verificar_venta_externa
CREATE OR REPLACE FUNCTION public.agro_verificar_venta_externa(p_producto uuid, p_clave uuid, p_solicitud jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  resultado jsonb;
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF p_clave IS NULL OR jsonb_typeof(p_solicitud) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Recibo inv├ílido.' USING ERRCODE = '22023';
  END IF;
  SELECT CASE WHEN m.id_responsable = auth.uid() AND v.solicitud = p_solicitud
    THEN jsonb_build_object('estado','confirmado','movimiento',private.agro_venta_externa_detalle(m,v))
    ELSE jsonb_build_object('estado','conflicto') END INTO resultado
    FROM public.movimientos_inventario m LEFT JOIN private.ventas_externas v USING (id_movimiento)
    WHERE m.id_producto = p_producto AND m.clave_operacion = p_clave;
  RETURN coalesce(resultado,jsonb_build_object('estado','ausente'));
END;
$function$
-- FIN FUNCION public.agro_verificar_venta_externa
REVOKE ALL ON FUNCTION public.agro_verificar_venta_externa(uuid,uuid,jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.agro_verificar_venta_externa(uuid,uuid,jsonb) TO "authenticated";
ALTER FUNCTION public.agro_verificar_venta_externa(uuid,uuid,jsonb) OWNER TO "postgres";

CREATE TRIGGER agro_inventario_alta AFTER INSERT ON public.productos FOR EACH ROW EXECUTE FUNCTION private.agro_inventario_alta();

CREATE TRIGGER agro_inventario_cambio_fase AFTER UPDATE ON public.productos FOR EACH ROW WHEN ((old.id_fase_actual IS DISTINCT FROM new.id_fase_actual)) EXECUTE FUNCTION private.agro_inventario_cambio_fase();

CREATE TRIGGER agro_inventario_proteger_saldo AFTER INSERT OR UPDATE ON public.productos FOR EACH ROW EXECUTE FUNCTION private.agro_inventario_proteger_saldo();

CREATE TRIGGER agro_inventario_validar_solicitud BEFORE INSERT ON public.solicitudes_contacto FOR EACH ROW EXECUTE FUNCTION private.agro_inventario_validar_solicitud();
COMMIT;
