-- Recibo reversible sobre identidades y productos sintéticos.
BEGIN ISOLATION LEVEL REPEATABLE READ;
DO $prueba$
DECLARE
  titular uuid := '10000000-0000-0000-0000-000000000001';
  otro uuid := '10000000-0000-0000-0000-000000000002';
  lote uuid := '24000000-0000-0000-0000-000000000001';
  clave uuid := gen_random_uuid();
  movimiento jsonb;
BEGIN
  INSERT INTO public.productos
    (id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion)
    VALUES (lote,titular,1,'kg',5,true);
  PERFORM private.agro_inventario_abrir(lote,titular,'Apertura',gen_random_uuid());
  PERFORM set_config('request.jwt.claim.sub',titular::text,true);
  SET LOCAL ROLE authenticated;
  IF public.agro_verificar_movimiento_inventario(lote,clave,'ajuste_negativo',1.25,'Corrección')
    IS DISTINCT FROM '{"estado":"ausente"}'::jsonb THEN
    RAISE EXCEPTION 'Un recibo inexistente debe estar ausente';
  END IF;
  movimiento := public.agro_ajustar_inventario_libre(lote,-1.25,'Corrección',clave);
  IF public.agro_verificar_movimiento_inventario(lote,clave,'ajuste_negativo',1.25,'Corrección')
      IS DISTINCT FROM '{"estado":"confirmado"}'::jsonb
    OR public.agro_verificar_movimiento_inventario(lote,clave,'ajuste_positivo',1.25,'Corrección')
      IS DISTINCT FROM '{"estado":"conflicto"}'::jsonb
    OR public.agro_verificar_movimiento_inventario(lote,clave,'ajuste_negativo',2,'Corrección')
      IS DISTINCT FROM '{"estado":"conflicto"}'::jsonb
    OR public.agro_verificar_movimiento_inventario(lote,clave,'ajuste_negativo',1.25,'Otro motivo')
      IS DISTINCT FROM '{"estado":"conflicto"}'::jsonb
    OR public.agro_ajustar_inventario_libre(lote,-1.25,'Corrección',clave)
      IS DISTINCT FROM movimiento THEN
    RAISE EXCEPTION 'Confirmación o comparación del recibo incorrecta';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',otro::text,true);
  BEGIN
    PERFORM public.agro_verificar_movimiento_inventario(lote,clave,'ajuste_negativo',1.25,'Corrección');
    RAISE EXCEPTION 'Se leyó un recibo ajeno';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;
  SET LOCAL ROLE anon;
  BEGIN
    PERFORM public.agro_verificar_movimiento_inventario(lote,clave,'ajuste_negativo',1.25,'Corrección');
    RAISE EXCEPTION 'El rol anónimo leyó un recibo';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;
  IF (SELECT count(*) FROM public.movimientos_inventario WHERE id_producto = lote) <> 2
    OR (SELECT cantidad_disponible FROM public.productos WHERE id_producto = lote)
      IS DISTINCT FROM 3.75::numeric THEN
    RAISE EXCEPTION 'Verificación o reintento modificaron el libro';
  END IF;
END;
$prueba$;
SELECT 'Recibos superados' AS resultado;
ROLLBACK;