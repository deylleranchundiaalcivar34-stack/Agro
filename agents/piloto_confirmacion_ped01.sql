-- Plantilla PED-01.6 para un piloto posterior y expresamente autorizado.
-- Los parámetros vacíos bloquean la ejecución. El cierre es reversible.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;

DO $piloto$
DECLARE
  productor constant uuid := NULL; -- UUID del productor de prueba aprobado.
  producto_id constant uuid := NULL; -- UUID del único producto autorizado.
  minutos constant integer := 30; -- Ventana aprobada, entre 1 y 120 minutos.
  producto public.productos%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  vence timestamptz;
BEGIN
  IF productor IS NULL OR producto_id IS NULL OR minutos NOT BETWEEN 1 AND 120 THEN
    RAISE EXCEPTION 'Completar únicamente productor, producto y ventana aprobados.' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (SELECT FROM pg_class WHERE oid='private.ped01_confirmacion_piloto'::regclass
      AND relowner=current_user::regrole AND relrowsecurity) THEN
    RAISE EXCEPTION 'Se requiere el propietario del control del piloto.' USING ERRCODE='42501';
  END IF;

  -- Comparte el bloqueo de producto con confirmaciones y movimientos.
  SELECT * INTO producto FROM public.productos WHERE id_producto=producto_id FOR UPDATE;
  IF NOT FOUND OR producto.id_productor IS DISTINCT FROM productor OR NOT EXISTS (
    SELECT FROM public.usuarios u JOIN public.tipos_usuario t USING(id_tipo_usuario)
    WHERE u.id_usuario=productor AND t.nombre_tipo='producer'
  ) THEN
    RAISE EXCEPTION 'El producto debe pertenecer al productor autorizado.' USING ERRCODE='42501';
  END IF;
  SELECT * INTO ultimo FROM public.movimientos_inventario
    WHERE id_producto=producto_id ORDER BY id_movimiento DESC LIMIT 1;
  IF NOT FOUND OR ultimo.tipo='destino_organico' OR ultimo.unidad_medida IS DISTINCT FROM producto.unidad_medida
    OR ultimo.saldo_posterior IS DISTINCT FROM producto.cantidad_disponible OR ultimo.saldo_posterior<=0
    OR producto.estado_publicacion IS DISTINCT FROM true
    OR NOT EXISTS (SELECT FROM public.movimientos_inventario WHERE id_producto=producto_id AND tipo='apertura')
    OR NOT EXISTS (SELECT FROM public.fases_comercializacion WHERE id_fase=producto.id_fase_actual
      AND lower(btrim(nombre_fase))='venta directa') THEN
    RAISE EXCEPTION 'Se requiere Venta directa publicada e inventario conciliado con apertura y saldo.' USING ERRCODE='23514';
  END IF;

  LOCK TABLE private.ped01_confirmacion_piloto IN SHARE ROW EXCLUSIVE MODE;
  IF EXISTS (SELECT FROM private.ped01_confirmacion_piloto WHERE vence_en>clock_timestamp()) THEN
    RAISE EXCEPTION 'Ya existe una autorización vigente de confirmación.' USING ERRCODE='55000';
  END IF;
  vence := clock_timestamp()+make_interval(mins=>minutos);
  INSERT INTO private.ped01_confirmacion_piloto(id_actor,id_producto,vence_en)
    VALUES (productor,producto_id,vence)
    ON CONFLICT (id_actor,id_producto) DO UPDATE SET vence_en=EXCLUDED.vence_en;
END;
$piloto$;

SELECT id_actor,id_producto,vence_en FROM private.ped01_confirmacion_piloto
WHERE vence_en>clock_timestamp();
ROLLBACK;
