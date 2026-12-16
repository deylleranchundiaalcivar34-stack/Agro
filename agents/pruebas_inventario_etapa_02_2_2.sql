-- Exclusivo para PGlite o una base local desechable con el esquema sintético,
-- usuarios y fases de la prueba. No ejecutar en Supabase compartido.
BEGIN;

INSERT INTO public.productos (id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion)
VALUES
  ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',1,'kg',100,true),
  ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001',2,'kg',30,true),
  ('20000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001',1,'unidad',10,false),
  ('20000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001',1,'lb',20,true);

-- Apertura, reintento y tratamiento de preventa.
DO $test$
DECLARE
  producto uuid := '20000000-0000-0000-0000-000000000001';
  actor uuid := '10000000-0000-0000-0000-000000000001';
  clave uuid := '30000000-0000-0000-0000-000000000001';
  apertura public.movimientos_inventario%ROWTYPE;
BEGIN
  apertura := private.agro_inventario_abrir(producto,actor,'Saldo verificado',clave);
  IF apertura.tipo <> 'apertura' OR apertura.saldo_posterior <> 100
    OR (private.agro_inventario_abrir(producto,actor,'Saldo verificado',clave)).id_movimiento <> apertura.id_movimiento THEN
    RAISE EXCEPTION 'Apertura incorrecta';
  END IF;
  PERFORM private.agro_inventario_abrir('20000000-0000-0000-0000-000000000003',actor,'Saldo verificado',clave);
  BEGIN
    PERFORM private.agro_inventario_abrir('20000000-0000-0000-0000-000000000002',actor,'Preventa',clave);
    RAISE EXCEPTION 'La preventa se abrió como stock físico';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END;
$test$;

-- El trigger de prueba fuerza error después del UPDATE y del INSERT del movimiento.
CREATE FUNCTION private.inventario_prueba_fallo()
RETURNS trigger LANGUAGE plpgsql AS $test$
BEGIN
  IF NEW.cantidad_disponible = 1 THEN
    RAISE EXCEPTION 'Fallo simulado' USING ERRCODE = 'PZ001';
  END IF;
  RETURN NEW;
END;
$test$;
CREATE TRIGGER inventario_prueba_fallo AFTER UPDATE ON public.productos
FOR EACH ROW EXECUTE FUNCTION private.inventario_prueba_fallo();

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);

DO $test$
DECLARE
  producto uuid := '20000000-0000-0000-0000-000000000001';
  legacy uuid := '20000000-0000-0000-0000-000000000002';
  unidades uuid := '20000000-0000-0000-0000-000000000003';
  otro uuid := '20000000-0000-0000-0000-000000000004';
  entrada uuid := '30000000-0000-0000-0000-000000000002';
  mas uuid := '30000000-0000-0000-0000-000000000003';
  menos uuid := '30000000-0000-0000-0000-000000000004';
  perdida uuid := '30000000-0000-0000-0000-000000000005';
  cero uuid := '30000000-0000-0000-0000-000000000006';
  invalida uuid := '30000000-0000-0000-0000-000000000007';
  cantidad numeric;
  ultimo jsonb;
BEGIN
  IF public.agro_consultar_inventario(legacy)->>'incorporado' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'Se incorporó inventario legado automáticamente';
  END IF;
  UPDATE public.productos SET cantidad_disponible = 31, unidad_medida = 'lb' WHERE id_producto = legacy;
  IF public.agro_consultar_inventario(legacy)->>'cantidad_disponible' IS DISTINCT FROM '31.00' THEN
    RAISE EXCEPTION 'Se rompió la edición heredada';
  END IF;

  BEGIN
    PERFORM public.agro_registrar_entrada_inventario(otro,1,'Aún no abierto',invalida);
    RAISE EXCEPTION 'Se mutó un producto sin apertura';
  EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
  END;
  IF (public.agro_registrar_entrada_inventario(producto,20.12,'Entrada',entrada)->>'saldo_posterior')::numeric
       IS DISTINCT FROM 120.12::numeric THEN RAISE EXCEPTION 'Entrada incorrecta'; END IF;
  IF (public.agro_ajustar_inventario_libre(producto,0.01,'Ajuste',mas)->>'saldo_posterior')::numeric
       IS DISTINCT FROM 120.13::numeric THEN RAISE EXCEPTION 'Ajuste positivo incorrecto'; END IF;
  IF (public.agro_ajustar_inventario_libre(producto,-20.03,'Ajuste',menos)->>'saldo_posterior')::numeric
       IS DISTINCT FROM 100.10::numeric THEN RAISE EXCEPTION 'Ajuste negativo incorrecto'; END IF;
  IF (public.agro_registrar_perdida_inventario(producto,0.10,'Pérdida',perdida)->>'saldo_posterior')::numeric
       IS DISTINCT FROM 100::numeric THEN RAISE EXCEPTION 'Pérdida incorrecta'; END IF;
  IF (public.agro_registrar_entrada_inventario(producto,20.12,'Entrada',entrada)->>'saldo_posterior')::numeric
       IS DISTINCT FROM 120.12::numeric THEN RAISE EXCEPTION 'Reintento incorrecto'; END IF;

  BEGIN
    PERFORM public.agro_registrar_entrada_inventario(producto,20.13,'Entrada',entrada);
    RAISE EXCEPTION 'La clave admitió otros argumentos';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  FOREACH cantidad IN ARRAY ARRAY[0::numeric,-1,0.001,100000000,'NaN','Infinity','-Infinity',NULL] LOOP
    BEGIN
      PERFORM public.agro_registrar_entrada_inventario(producto,cantidad,'Inválida',invalida);
      RAISE EXCEPTION 'Cantidad inválida aceptada: %',cantidad;
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
  END LOOP;
  BEGIN
    PERFORM public.agro_registrar_entrada_inventario(unidades,0.5,'Fracción',invalida);
    RAISE EXCEPTION 'Se aceptó una fracción de unidad';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_registrar_entrada_inventario(producto,1,' ',invalida);
    RAISE EXCEPTION 'Se aceptó un motivo vacío';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_ajustar_inventario_libre(producto,-100.01,'Exceso',invalida);
    RAISE EXCEPTION 'Se aceptó saldo negativo';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_ajustar_inventario_libre(producto,-99,'Fallo',cero);
    RAISE EXCEPTION 'No se produjo el fallo simulado';
  EXCEPTION WHEN SQLSTATE 'PZ001' THEN NULL;
  END;
  IF (public.agro_consultar_inventario(producto)->>'cantidad_disponible')::numeric IS DISTINCT FROM 100::numeric THEN
    RAISE EXCEPTION 'Se alteró el saldo tras un fallo';
  END IF;
  ultimo := public.agro_ajustar_inventario_libre(producto,-100,'Agotamiento',cero);
  IF (ultimo->>'saldo_posterior')::numeric IS DISTINCT FROM 0::numeric
    OR public.agro_consultar_inventario(producto)->>'estado_publicacion' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Agotamiento incorrecto';
  END IF;

  BEGIN
    UPDATE public.productos SET cantidad_disponible = 7 WHERE id_producto = producto;
    RAISE EXCEPTION 'PATCH directo modificó inventario incorporado';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    UPDATE public.productos SET unidad_medida = 'lb' WHERE id_producto = producto;
    RAISE EXCEPTION 'Se cambió la unidad de un producto incorporado';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    PERFORM private.agro_inventario_abrir(otro,'10000000-0000-0000-0000-000000000001','Directo',invalida);
    RAISE EXCEPTION 'El cliente pudo habilitar un producto';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF pg_catalog.has_table_privilege(current_user,'public.movimientos_inventario','SELECT')
    OR pg_catalog.has_table_privilege(current_user,'public.movimientos_inventario','INSERT')
    OR pg_catalog.has_table_privilege(current_user,'public.movimientos_inventario','UPDATE')
    OR pg_catalog.has_table_privilege(current_user,'public.movimientos_inventario','DELETE')
    OR pg_catalog.has_table_privilege(current_user,'public.movimientos_inventario','TRUNCATE') THEN
    RAISE EXCEPTION 'El cliente tiene acceso directo al libro';
  END IF;

  PERFORM pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
  BEGIN
    PERFORM public.agro_registrar_entrada_inventario(producto,1,'Ajeno',invalida);
    RAISE EXCEPTION 'Se permitió modificar inventario ajeno';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',true);
  BEGIN
    PERFORM public.agro_consultar_inventario(producto);
    RAISE EXCEPTION 'Se permitió consultar inventario con rol no autorizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM pg_catalog.set_config('request.jwt.claim.sub','',true);
  BEGIN
    PERFORM public.agro_consultar_inventario(producto);
    RAISE EXCEPTION 'Se permitió una llamada sin identidad';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$test$;

RESET ROLE;

-- Verificación del libro, fase, FK restrictiva y alta positiva.
DO $test$
DECLARE
  producto uuid := '20000000-0000-0000-0000-000000000001';
BEGIN
  IF (SELECT count(*) FROM public.movimientos_inventario WHERE id_producto = producto) <> 6
    OR EXISTS (
      SELECT 1 FROM (
        SELECT saldo_anterior, lag(saldo_posterior,1,0::numeric)
          OVER (ORDER BY id_movimiento) AS previo
        FROM public.movimientos_inventario WHERE id_producto = producto
      ) s WHERE s.saldo_anterior <> s.previo
    )
    OR NOT EXISTS (
      SELECT 1 FROM public.productos p WHERE p.id_producto = producto
        AND p.cantidad_disponible = 0 AND p.id_fase_actual = 1 AND p.estado_publicacion
    ) THEN RAISE EXCEPTION 'Libro, saldo o fase inconsistentes'; END IF;

  BEGIN
    UPDATE public.productos SET id_fase_actual = 2 WHERE id_producto = producto;
    RAISE EXCEPTION 'Se permitió una transición aún no adaptada';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- La apertura sola ya es historial y bloquea la eliminación física.
  BEGIN
    DELETE FROM public.productos WHERE id_producto = '20000000-0000-0000-0000-000000000003';
    RAISE EXCEPTION 'Se permitió borrar un producto con solo apertura';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;
  BEGIN
    DELETE FROM public.productos WHERE id_producto = producto;
    RAISE EXCEPTION 'Se permitió borrar el historial';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.productos (id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible)
    VALUES ('20000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000001',1,'kg',0);
    RAISE EXCEPTION 'Se permitió un alta con cero';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  IF pg_catalog.has_function_privilege('anon','public.agro_consultar_inventario(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'La RPC quedó abierta a anon';
  END IF;
END;
$test$;

SELECT 'Inventario transaccional: comprobaciones simuladas superadas' AS resultado;
ROLLBACK;
