BEGIN;

-- Extender el libro sin cambiar los asientos ni la guardia de proyección existentes.
ALTER TABLE public.movimientos_inventario
  DROP CONSTRAINT movimientos_inventario_tipo_check,
  DROP CONSTRAINT movimientos_inventario_check2,
  ADD CONSTRAINT movimientos_inventario_tipo_check CHECK (tipo IN (
    'apertura','entrada','ajuste_positivo','ajuste_negativo','perdida','regularizacion_cosecha',
    'destino_organico','venta_externa','correccion_venta_externa')),
  ADD CONSTRAINT movimientos_inventario_balance_check CHECK (
    (tipo = 'apertura' AND saldo_anterior = 0 AND saldo_posterior = cantidad)
    OR (cantidad > 0 AND tipo IN ('entrada','ajuste_positivo','regularizacion_cosecha','correccion_venta_externa')
        AND saldo_posterior = saldo_anterior + cantidad)
    OR (tipo = 'destino_organico' AND cantidad > 0 AND cantidad = saldo_anterior AND saldo_posterior = 0)
    OR (cantidad > 0 AND tipo IN ('ajuste_negativo','perdida','venta_externa')
        AND saldo_posterior = saldo_anterior - cantidad));

-- Los metadatos son privados. La cantidad, el actor y el UUID siguen en el libro.
CREATE TABLE private.ventas_externas (
  id_movimiento bigint PRIMARY KEY REFERENCES public.movimientos_inventario ON DELETE RESTRICT,
  id_original bigint REFERENCES private.ventas_externas ON DELETE RESTRICT,
  fecha_efectiva date,
  canal text CHECK (canal IN ('mercado','feria','terreno','intermediario','otro')),
  precio_unitario numeric CHECK (precio_unitario BETWEEN 0 AND 99999999.99
    AND precio_unitario = round(precio_unitario,4)),
  importe numeric CHECK (importe BETWEEN 0 AND 99999999.99 AND importe = round(importe,2)),
  origen_importe text NOT NULL CHECK (origen_importe IN ('calculado','declarado','no_informado','reversion')),
  observacion text CHECK (char_length(observacion) BETWEEN 1 AND 500),
  solicitud jsonb NOT NULL,
  CHECK ((id_original IS NULL AND canal IS NOT NULL AND origen_importe <> 'reversion')
    OR (id_original IS NOT NULL AND id_original <> id_movimiento AND canal IS NULL
      AND fecha_efectiva IS NULL AND precio_unitario IS NULL AND observacion IS NULL
      AND origen_importe = 'reversion')),
  CHECK (origen_importe = 'reversion'
    OR (origen_importe = 'calculado' AND precio_unitario IS NOT NULL AND importe IS NOT NULL)
    OR (origen_importe = 'declarado' AND precio_unitario IS NULL AND importe IS NOT NULL)
    OR (origen_importe = 'no_informado' AND precio_unitario IS NULL AND importe IS NULL))
);
CREATE INDEX ventas_externas_original ON private.ventas_externas(id_original);
CREATE INDEX movimientos_venta_externa_producto ON public.movimientos_inventario(id_producto)
  WHERE tipo IN ('venta_externa','correccion_venta_externa');
ALTER TABLE private.ventas_externas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.ventas_externas FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor;

-- La proyección de lectura excluye identidad, argumentos internos y clave de operación.
CREATE FUNCTION private.agro_venta_externa_detalle(
  m public.movimientos_inventario, v private.ventas_externas
) RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' SET TimeZone = 'UTC'
AS $fn$
  SELECT jsonb_build_object('id_movimiento',m.id_movimiento::text,'tipo',m.tipo,
    'unidad_medida',m.unidad_medida,'cantidad',m.cantidad,
    'saldo_anterior',m.saldo_anterior,'saldo_posterior',m.saldo_posterior,
    'registrado_en',m.registrado_en,'motivo',m.motivo,'fecha_efectiva',v.fecha_efectiva,
    'canal',v.canal,'precio_unitario',trim_scale(v.precio_unitario)::text,
    'importe',v.importe::text,'origen_importe',v.origen_importe,
    'observacion',v.observacion,'id_original',v.id_original::text);
$fn$;

CREATE FUNCTION private.agro_venta_externa_autorizar(p_producto uuid)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = ''
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR private.has_role('producer') IS DISTINCT FROM true
    OR NOT EXISTS (SELECT 1 FROM public.productos
      WHERE id_producto = p_producto AND id_productor = auth.uid()) THEN
    RAISE EXCEPTION 'Inventario no autorizado.' USING ERRCODE = '42501';
  END IF;
END;
$fn$;

-- El producto se bloquea antes de leer el saldo, la clave y las correcciones acumuladas.
CREATE FUNCTION private.agro_venta_externa_escribir(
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
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  SELECT * INTO producto FROM public.productos
    WHERE id_producto = p_producto AND id_productor = actor FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Inventario no autorizado.' USING ERRCODE = '42501'; END IF;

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
  IF fase IS NULL OR fase NOT IN ('venta directa','canales alternativos') THEN
    RAISE EXCEPTION 'La fase no admite ventas externas.' USING ERRCODE = '23514';
  END IF;
  SELECT * INTO ultimo FROM public.movimientos_inventario WHERE id_producto = p_producto
    ORDER BY id_movimiento DESC LIMIT 1;
  IF NOT FOUND OR producto.cantidad_disponible IS DISTINCT FROM ultimo.saldo_posterior
    OR producto.unidad_medida IS DISTINCT FROM ultimo.unidad_medida THEN
    RAISE EXCEPTION 'El inventario requiere incorporación o conciliación.' USING ERRCODE = '55000';
  END IF;
  IF ultimo.tipo = 'destino_organico' THEN
    RAISE EXCEPTION 'El inventario comercial está cerrado.' USING ERRCODE = '23514';
  END IF;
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
    RAISE EXCEPTION 'No se pudo confirmar la proyección.' USING ERRCODE = '55000';
  END IF;
  RETURN private.agro_venta_externa_detalle(movimiento,datos);
END;
$fn$;

-- Las RPC exponen solo las operaciones autorizadas y las lecturas propias.
CREATE FUNCTION public.agro_registrar_venta_externa(
  p_producto uuid,p_cantidad numeric,p_unidad text,p_canal text,p_clave uuid,
  p_fecha_efectiva date DEFAULT NULL,p_precio_unitario numeric DEFAULT NULL,
  p_importe_declarado numeric DEFAULT NULL,p_observacion text DEFAULT NULL
) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $fn$
  SELECT private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,p_unidad,p_fecha_efectiva,
    p_precio_unitario,p_importe_declarado,p_canal,p_observacion,NULL,NULL,NULL);
$fn$;

CREATE FUNCTION public.agro_corregir_venta_externa(
  p_producto uuid,p_original bigint,p_cantidad numeric,p_motivo text,p_stock_recuperado boolean,p_clave uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF p_original IS NULL OR p_original <= 0 THEN
    RAISE EXCEPTION 'Se requiere la venta original.' USING ERRCODE = '22023';
  END IF;
  RETURN private.agro_venta_externa_escribir(p_producto,p_clave,p_cantidad,NULL,NULL,
    NULL,NULL,NULL,NULL,p_original,p_motivo,p_stock_recuperado);
END;
$fn$;

CREATE FUNCTION public.agro_consultar_venta_externa(p_producto uuid,p_movimiento bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  RETURN (SELECT private.agro_venta_externa_detalle(m,v)
    FROM public.movimientos_inventario m JOIN private.ventas_externas v USING (id_movimiento)
    WHERE m.id_producto = p_producto AND m.id_movimiento = p_movimiento);
END;
$fn$;

CREATE FUNCTION public.agro_verificar_venta_externa(p_producto uuid,p_clave uuid,p_solicitud jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  resultado jsonb;
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF p_clave IS NULL OR jsonb_typeof(p_solicitud) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Recibo inválido.' USING ERRCODE = '22023';
  END IF;
  SELECT CASE WHEN m.id_responsable = auth.uid() AND v.solicitud = p_solicitud
    THEN jsonb_build_object('estado','confirmado','movimiento',private.agro_venta_externa_detalle(m,v))
    ELSE jsonb_build_object('estado','conflicto') END INTO resultado
    FROM public.movimientos_inventario m LEFT JOIN private.ventas_externas v USING (id_movimiento)
    WHERE m.id_producto = p_producto AND m.clave_operacion = p_clave;
  RETURN coalesce(resultado,jsonb_build_object('estado','ausente'));
END;
$fn$;

-- La versión nueva conserva el cursor bigint como texto y agrega datos por asiento.
CREATE FUNCTION public.agro_listar_movimientos_inventario_v2(
  p_producto uuid,p_tipos text[] DEFAULT NULL,p_desde timestamptz DEFAULT NULL,
  p_hasta timestamptz DEFAULT NULL,p_antes_de bigint DEFAULT NULL,p_limite integer DEFAULT 25
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  tipos constant text[] := ARRAY['apertura','entrada','ajuste_positivo','ajuste_negativo','perdida',
    'regularizacion_cosecha','destino_organico','venta_externa','correccion_venta_externa'];
  resultado jsonb;
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_antes_de <= 0
    OR NOT isfinite(p_desde) OR NOT isfinite(p_hasta) OR p_desde >= p_hasta
    OR (p_tipos IS NOT NULL AND (cardinality(p_tipos) NOT BETWEEN 1 AND 9 OR NOT (p_tipos <@ tipos))) THEN
    RAISE EXCEPTION 'Filtros de historial inválidos.' USING ERRCODE = '22023';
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
$fn$;

-- Un cliente antiguo recibe el contrato anterior o un error explícito de actualización.
CREATE OR REPLACE FUNCTION public.agro_listar_movimientos_inventario(
  p_producto uuid,p_tipos text[] DEFAULT NULL,p_desde timestamptz DEFAULT NULL,
  p_hasta timestamptz DEFAULT NULL,p_antes_de bigint DEFAULT NULL,p_limite integer DEFAULT 25
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF EXISTS (SELECT 1 FROM public.movimientos_inventario WHERE id_producto = p_producto
    AND tipo IN ('venta_externa','correccion_venta_externa')) THEN
    RAISE EXCEPTION 'Actualiza el cliente para consultar el historial completo.' USING ERRCODE = '0A000';
  END IF;
  IF p_tipos IS NOT NULL AND (cardinality(p_tipos) > 7
    OR p_tipos && ARRAY['venta_externa','correccion_venta_externa']) THEN
    RAISE EXCEPTION 'Filtros de historial inválidos.' USING ERRCODE = '22023';
  END IF;
  RETURN public.agro_listar_movimientos_inventario_v2(p_producto,p_tipos,p_desde,p_hasta,p_antes_de,p_limite);
END;
$fn$;

-- Verificar la propiedad y las concesiones efectivas, incluidas membresías asumibles.
DO $acl$
DECLARE
  dueno oid := (SELECT relowner FROM pg_class WHERE oid = 'public.movimientos_inventario'::regclass);
  firma regprocedure;
  rol name;
  publica boolean;
  roles constant text[] := ARRAY['anon','authenticated','service_role','agro_direct_sale_executor'];
BEGIN
  IF (SELECT relowner FROM pg_class WHERE oid = 'private.ventas_externas'::regclass) <> dueno THEN
    RAISE EXCEPTION 'Se requiere el propietario del libro.' USING ERRCODE = '42501';
  END IF;
  FOREACH firma IN ARRAY ARRAY[
    'private.agro_venta_externa_detalle(public.movimientos_inventario,private.ventas_externas)'::regprocedure,
    'private.agro_venta_externa_autorizar(uuid)'::regprocedure,
    'private.agro_venta_externa_escribir(uuid,uuid,numeric,text,date,numeric,numeric,text,text,bigint,text,boolean)'::regprocedure,
    'public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)'::regprocedure,
    'public.agro_corregir_venta_externa(uuid,bigint,numeric,text,boolean,uuid)'::regprocedure,
    'public.agro_consultar_venta_externa(uuid,bigint)'::regprocedure,
    'public.agro_verificar_venta_externa(uuid,uuid,jsonb)'::regprocedure,
    'public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamptz,timestamptz,bigint,integer)'::regprocedure,
    'public.agro_listar_movimientos_inventario(uuid,text[],timestamptz,timestamptz,bigint,integer)'::regprocedure
  ] LOOP
    SELECT n.nspname = 'public' INTO STRICT publica FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
      WHERE p.oid = firma AND p.proowner = dueno;
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC,anon,authenticated,service_role,agro_direct_sale_executor',firma);
    IF publica THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated',firma); END IF;
    FOREACH rol IN ARRAY roles LOOP
      IF pg_has_role(rol,dueno,'USAGE') OR pg_has_role(rol,dueno,'SET')
        OR has_function_privilege(rol,firma,'EXECUTE') IS DISTINCT FROM (publica AND rol = 'authenticated')
        OR EXISTS (SELECT 1 FROM pg_roles r WHERE pg_has_role(rol,r.oid,'SET') AND (
          ((NOT publica OR rol <> 'authenticated') AND has_function_privilege(r.oid,firma,'EXECUTE'))
          OR has_function_privilege(r.oid,firma,'EXECUTE WITH GRANT OPTION'))) THEN
        RAISE EXCEPTION 'Permisos incompatibles para % sobre %.',rol,firma USING ERRCODE = '42501';
      END IF;
    END LOOP;
  END LOOP;
  FOREACH rol IN ARRAY roles LOOP
    IF EXISTS (SELECT 1 FROM pg_roles r
      CROSS JOIN unnest(ARRAY['private.ventas_externas'::regclass,'public.movimientos_inventario'::regclass]) t(oid)
      WHERE (pg_has_role(rol,r.oid,'SET') OR pg_has_role(rol,r.oid,'USAGE')) AND (
        has_table_privilege(r.oid,t.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        OR has_any_column_privilege(r.oid,t.oid,'SELECT,INSERT,UPDATE,REFERENCES')
        OR has_sequence_privilege(r.oid,'public.movimientos_inventario_id_movimiento_seq','USAGE,SELECT,UPDATE'))) THEN
      RAISE EXCEPTION 'Permisos incompatibles para % sobre el libro o sus metadatos.',rol USING ERRCODE = '42501';
    END IF;
  END LOOP;
END;
$acl$;

COMMIT;
