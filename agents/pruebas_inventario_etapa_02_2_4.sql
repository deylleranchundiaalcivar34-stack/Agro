-- Matriz reversible de integración sobre el esquema sintético de PGlite.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

DO $matriz$
DECLARE
  titular uuid := '10000000-0000-0000-0000-000000000001';
  ajeno uuid := '10000000-0000-0000-0000-000000000002';
  historico uuid := gen_random_uuid();
  nuevo uuid := gen_random_uuid();
  cosecha uuid := gen_random_uuid();
  clave uuid := gen_random_uuid();
  movimiento jsonb;
  consulta jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',titular::text,true);

  -- Instalación inerte y alta física solo tras activar el corte local.
  INSERT INTO public.productos VALUES (historico,titular,1,'kg',10,true);
  IF (public.agro_consultar_inventario(historico)->>'incorporado')::boolean THEN
    RAISE EXCEPTION 'La instalación incorporó un histórico';
  END IF;
  INSERT INTO private.agro_inventario_corte VALUES (true);
  INSERT INTO public.productos VALUES (nuevo,titular,1,'kg',8,true);
  INSERT INTO public.productos VALUES (cosecha,titular,2,'kg',30,true);
  IF (public.agro_consultar_inventario(cosecha)->>'incorporado')::boolean THEN
    RAISE EXCEPTION 'Una estimación abrió inventario físico';
  END IF;
  PERFORM public.agro_pasar_a_canales_alternativos(historico::text,9,2,'kg',1,true);
  IF (public.agro_consultar_inventario(historico)->>'incorporado')::boolean THEN
    RAISE EXCEPTION 'La transición incorporó un histórico sin conciliación';
  END IF;
  PERFORM public.agro_pasar_a_venta_directa(cosecha::text,12,2,'kg',2,true);
  BEGIN
    PERFORM public.agro_pasar_a_venta_directa(cosecha::text,12,2,'kg',2,true);
    RAISE EXCEPTION 'Se repitió la apertura de cosecha';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'El producto ya no está en Preventa' THEN RAISE; END IF;
  END;
  IF (SELECT count(*) FROM public.movimientos_inventario WHERE id_producto = cosecha
        AND tipo = 'apertura' AND saldo_posterior = 12) <> 1
    OR (SELECT count(*) FROM public.movimientos_inventario WHERE id_producto = nuevo
        AND tipo = 'apertura' AND saldo_posterior = 8) <> 1 THEN
    RAISE EXCEPTION 'Saldo inicial o de cosecha incorrecto';
  END IF;

  -- Las operaciones directas y las transiciones de terceros se rechazan.
  BEGIN
    UPDATE public.productos SET unidad_medida = 'lb' WHERE id_producto = cosecha;
    RAISE EXCEPTION 'Se cambió la unidad';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    UPDATE public.productos SET cantidad_disponible = 5 WHERE id_producto = cosecha;
    RAISE EXCEPTION 'Se hizo PATCH de saldo';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    UPDATE public.productos SET id_productor = ajeno WHERE id_producto = cosecha;
    RAISE EXCEPTION 'Se cambió el titular';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    UPDATE public.productos SET id_fase_actual = 3 WHERE id_producto = cosecha;
    RAISE EXCEPTION 'Se hizo PATCH de fase';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('request.jwt.claim.sub',ajeno::text,true);
  BEGIN
    PERFORM public.agro_pasar_a_canales_alternativos(cosecha::text,12,2,'kg',1,true);
    RAISE EXCEPTION 'Un tercero cambió la fase';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('request.jwt.claim.sub',titular::text,true);

  -- Saldo cero conserva la fase. La reposición admite reusar la misma clave.
  PERFORM public.agro_registrar_perdida_inventario(cosecha,12,'Pérdida',gen_random_uuid());
  BEGIN
    INSERT INTO public.solicitudes_contacto VALUES (cosecha,1);
    RAISE EXCEPTION 'Se admitió solicitud sin saldo';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_pasar_a_canales_alternativos(cosecha::text,0,2,'kg',1,true);
    RAISE EXCEPTION 'Se avanzó con saldo agotado';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Confirmar cantidad destinada, disponible y precio' THEN RAISE; END IF;
  END;
  movimiento := public.agro_registrar_entrada_inventario(cosecha,6,'Reposición',clave);
  IF movimiento IS DISTINCT FROM public.agro_registrar_entrada_inventario(cosecha,6,'Reposición',clave) THEN
    RAISE EXCEPTION 'Se duplicó la reposición';
  END IF;
  INSERT INTO public.solicitudes_contacto VALUES (cosecha,6);
  BEGIN
    INSERT INTO public.solicitudes_contacto VALUES (cosecha,7);
    RAISE EXCEPTION 'Se admitió una cantidad mayor al saldo';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_pasar_a_canales_alternativos(cosecha::text,5,2,'kg',1,true);
    RAISE EXCEPTION 'El canal alternativo redujo el saldo sin movimiento';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  PERFORM public.agro_pasar_a_canales_alternativos(cosecha::text,6,2,'kg',1,true);
  IF (SELECT count(*) FROM public.movimientos_inventario WHERE id_producto = cosecha) <> 3 THEN
    RAISE EXCEPTION 'El canal alternativo generó un movimiento ficticio';
  END IF;

  -- Al fallar la auditoría posterior, se revierten fase, visibilidad y transferencia.
  BEGIN
    ALTER TABLE public.historial_fases_producto ADD CHECK (id_fase_nueva <> 4);
    PERFORM public.agro_pasar_a_aprovechamiento_organico(cosecha::text,3,true);
    RAISE EXCEPTION 'Se confirmó sin historial';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  IF EXISTS (SELECT 1 FROM public.movimientos_inventario WHERE id_producto = cosecha AND tipo = 'destino_organico')
    OR NOT EXISTS (SELECT 1 FROM public.productos WHERE id_producto = cosecha
      AND id_fase_actual = 3 AND estado_publicacion AND cantidad_disponible = 6) THEN
    RAISE EXCEPTION 'Falló la reversión de orgánico';
  END IF;
  PERFORM public.agro_pasar_a_aprovechamiento_organico(cosecha::text,3,true);
  consulta := public.agro_consultar_inventario(cosecha);
  IF consulta->'cantidad_organica' IS DISTINCT FROM '6'::jsonb
    OR consulta->'cantidad_disponible' IS DISTINCT FROM '0'::jsonb
    OR NOT EXISTS (SELECT 1 FROM public.productos WHERE id_producto = cosecha
      AND cantidad_disponible = 6 AND estado_publicacion IS FALSE
      AND recomendacion = 'compostaje')
    OR (SELECT count(*) FROM public.historial_fases_producto WHERE id_producto = cosecha) <> 3 THEN
    RAISE EXCEPTION 'Se perdió el destino orgánico, la recomendación o el historial';
  END IF;
  IF movimiento IS DISTINCT FROM public.agro_registrar_entrada_inventario(cosecha,6,'Reposición',clave) THEN
    RAISE EXCEPTION 'El reintento dejó de reconocer un resultado previo';
  END IF;
  BEGIN
    PERFORM public.agro_registrar_entrada_inventario(cosecha,1,'Entrada incompatible',gen_random_uuid());
    RAISE EXCEPTION 'Se repuso producto orgánico';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    UPDATE public.productos SET estado_publicacion = true WHERE id_producto = cosecha;
    RAISE EXCEPTION 'Se reactivó la venta de un producto destinado a orgánico';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    DELETE FROM public.productos WHERE id_producto = nuevo;
    RAISE EXCEPTION 'Se permitió borrar una apertura';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;
END;
$matriz$;

SELECT 'Fases superadas' AS resultado;
ROLLBACK;
