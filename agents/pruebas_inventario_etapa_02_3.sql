-- Matriz reversible para el esquema sintético de PGlite.
BEGIN ISOLATION LEVEL REPEATABLE READ;

DO $prueba$
DECLARE
  titular uuid := '10000000-0000-0000-0000-000000000001';
  otro uuid := '10000000-0000-0000-0000-000000000002';
  admin uuid := '10000000-0000-0000-0000-000000000003';
  comprador uuid := '10000000-0000-0000-0000-000000000004';
  lote uuid := '23000000-0000-0000-0000-000000000001';
  legado uuid := '23000000-0000-0000-0000-000000000002';
  organico uuid := '23000000-0000-0000-0000-000000000003';
  lote_admin uuid := '23000000-0000-0000-0000-000000000004';
  lote_comprador uuid := '23000000-0000-0000-0000-000000000005';
  primera jsonb;
  segunda jsonb;
  pagina jsonb;
  asiento jsonb;
  rol text;
  producto_restringido uuid;
BEGIN
  INSERT INTO public.usuarios(id_usuario,rol) VALUES (comprador,'buyer');
  INSERT INTO public.productos
    (id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion)
    VALUES (lote,titular,1,'kg',2.5,true),(legado,titular,2,'kg',10,true),
           (organico,titular,1,'kg',3.25,true),
           (lote_admin,admin,1,'kg',1,true),
           (lote_comprador,comprador,1,'kg',1,true);
  PERFORM set_config('request.jwt.claim.sub',titular::text,true);
  PERFORM private.agro_inventario_abrir(lote,titular,'Apertura QA',gen_random_uuid());
  PERFORM private.agro_inventario_abrir(organico,titular,'Apertura QA',gen_random_uuid());
  PERFORM public.agro_registrar_entrada_inventario(lote,1.25,'Cosecha',gen_random_uuid());
  PERFORM public.agro_ajustar_inventario_libre(lote,-0.25,'Corrección',gen_random_uuid());
  PERFORM public.agro_registrar_perdida_inventario(lote,3.5,'Pérdida QA',gen_random_uuid());

  -- Fechas controladas exclusivamente en el libro sintético de prueba.
  UPDATE public.movimientos_inventario
    SET registrado_en = CASE tipo WHEN 'apertura' THEN '2026-12-01 00:00Z'::timestamptz
      WHEN 'entrada' THEN '2026-12-02 00:00Z'::timestamptz
      ELSE '2026-12-03 00:00Z'::timestamptz END
    WHERE id_producto = lote;

  SET LOCAL ROLE authenticated;
  primera := public.agro_listar_movimientos_inventario(lote,p_limite => 2);
  IF jsonb_typeof(primera->'movimientos') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Movimientos ausentes o inválidos';
  END IF;
  FOR asiento IN SELECT jsonb_array_elements(primera->'movimientos')
  LOOP
    IF jsonb_typeof(asiento->'id_movimiento') IS DISTINCT FROM 'string'
      OR jsonb_typeof(asiento->'tipo') IS DISTINCT FROM 'string'
      OR jsonb_typeof(asiento->'unidad_medida') IS DISTINCT FROM 'string'
      OR jsonb_typeof(asiento->'cantidad') IS DISTINCT FROM 'number'
      OR jsonb_typeof(asiento->'saldo_anterior') IS DISTINCT FROM 'number'
      OR jsonb_typeof(asiento->'saldo_posterior') IS DISTINCT FROM 'number'
      OR jsonb_typeof(asiento->'registrado_en') IS DISTINCT FROM 'string'
      OR jsonb_typeof(asiento->'motivo') IS DISTINCT FROM 'string'
      OR asiento ?| ARRAY['id_responsable','clave_operacion','id_producto'] THEN
      RAISE EXCEPTION 'Campos del movimiento ausentes, nulos o privados';
    END IF;
  END LOOP;
  IF jsonb_array_length(primera->'movimientos') IS DISTINCT FROM 2
    OR primera->'movimientos'->0->>'tipo' IS DISTINCT FROM 'perdida'
    OR primera->'movimientos'->1->>'tipo' IS DISTINCT FROM 'ajuste_negativo'
    OR primera->'movimientos'->0->'saldo_posterior' IS DISTINCT FROM '0'::jsonb
    OR primera->'movimientos'->1->'cantidad' IS DISTINCT FROM '0.25'::jsonb
    OR jsonb_typeof(primera->'cursor') IS DISTINCT FROM 'string'
    OR primera->>'cursor' IS DISTINCT FROM primera->'movimientos'->1->>'id_movimiento'
    OR (primera->'movimientos'->0->>'id_movimiento')::bigint <= (primera->>'cursor')::bigint THEN
    RAISE EXCEPTION 'Orden, saldo, cursor o campos incorrectos';
  END IF;
  PERFORM public.agro_registrar_entrada_inventario(lote,1,'Reposición QA',gen_random_uuid());
  segunda := public.agro_listar_movimientos_inventario(
    lote,p_antes_de => (primera->>'cursor')::bigint,p_limite => 2);
  IF jsonb_array_length(segunda->'movimientos') IS DISTINCT FROM 2
    OR segunda->'movimientos'->0->>'tipo' IS DISTINCT FROM 'entrada'
    OR segunda->'movimientos'->1->>'tipo' IS DISTINCT FROM 'apertura'
    OR segunda->'cursor' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION 'La reposición alteró la página anterior al cursor';
  END IF;
  pagina := public.agro_listar_movimientos_inventario(lote,ARRAY['entrada'],
    '2026-12-02 00:00Z','2026-12-03 00:00Z');
  IF jsonb_array_length(pagina->'movimientos') IS DISTINCT FROM 1
    OR pagina->'movimientos'->0->'cantidad' IS DISTINCT FROM '1.25'::jsonb
    OR pagina->'cursor' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION 'Filtro de tipo y fechas incorrecto';
  END IF;
  IF public.agro_listar_movimientos_inventario(legado)
      IS DISTINCT FROM '{"movimientos":[],"cursor":null}'::jsonb
    OR public.agro_listar_movimientos_inventario(lote, p_antes_de => 1)
      IS DISTINCT FROM '{"movimientos":[],"cursor":null}'::jsonb THEN
    RAISE EXCEPTION 'Se inventaron movimientos para un producto legado';
  END IF;

  PERFORM public.agro_pasar_a_canales_alternativos(organico::text,3.25,1,'kg',1,true);
  PERFORM public.agro_pasar_a_aprovechamiento_organico(organico::text,3,true);
  pagina := public.agro_listar_movimientos_inventario(organico,ARRAY['destino_organico']);
  IF jsonb_array_length(pagina->'movimientos') IS DISTINCT FROM 1
    OR pagina->'cursor' IS DISTINCT FROM 'null'::jsonb
    OR pagina->'movimientos'->0->'cantidad' IS DISTINCT FROM '3.25'::jsonb
    OR pagina->'movimientos'->0->'saldo_posterior' IS DISTINCT FROM '0'::jsonb THEN
    RAISE EXCEPTION 'No se representó el destino orgánico';
  END IF;

  -- El cliente autenticado conserva únicamente acceso por RPC.
  BEGIN
    PERFORM * FROM public.movimientos_inventario;
    RAISE EXCEPTION 'El libro admite lectura directa';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    UPDATE public.movimientos_inventario SET motivo = 'Alterado' WHERE id_producto = lote;
    RAISE EXCEPTION 'El libro admite UPDATE directo';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    DELETE FROM public.movimientos_inventario WHERE id_producto = lote;
    RAISE EXCEPTION 'El libro admite DELETE directo';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_listar_movimientos_inventario(lote,p_limite => 101);
    RAISE EXCEPTION 'Se aceptó un límite excesivo';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_listar_movimientos_inventario(lote,p_limite => 0);
    RAISE EXCEPTION 'Se aceptó un límite cero';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  pagina := public.agro_listar_movimientos_inventario(lote,p_limite => 100);
  IF jsonb_array_length(pagina->'movimientos') IS DISTINCT FROM 5
    OR pagina->'cursor' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION 'Límite máximo aceptado con resultado incorrecto';
  END IF;
  BEGIN
    PERFORM public.agro_listar_movimientos_inventario(lote,ARRAY['venta']);
    RAISE EXCEPTION 'Se aceptó un tipo desconocido';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    PERFORM public.agro_listar_movimientos_inventario(lote,p_desde => '2026-12-03Z',p_hasta => '2026-12-02Z');
    RAISE EXCEPTION 'Se aceptó un intervalo invertido';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  FOR rol, producto_restringido IN
    VALUES (otro::text,lote),(admin::text,lote_admin),
           (comprador::text,lote_comprador),(''::text,lote)
  LOOP
    PERFORM set_config('request.jwt.claim.sub',rol,true);
    BEGIN
      PERFORM public.agro_listar_movimientos_inventario(producto_restringido);
      RAISE EXCEPTION 'Una sesión no autorizada pudo leer movimientos';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
  END LOOP;
  RESET ROLE;

  SET LOCAL ROLE anon;
  BEGIN
    PERFORM public.agro_listar_movimientos_inventario(lote);
    RAISE EXCEPTION 'El rol anónimo pudo ejecutar la RPC';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;
END;
$prueba$;

SELECT 'Historial superado' AS resultado;
ROLLBACK;
