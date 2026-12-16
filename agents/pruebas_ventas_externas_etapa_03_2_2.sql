-- Matriz reversible sobre el fixture PGlite de inventario y negociación.
BEGIN;
CREATE FUNCTION pg_temp.venta_comprobar(ok boolean, caso text)
RETURNS void LANGUAGE plpgsql AS $fn$
BEGIN
  IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'Falló: %',caso; END IF;
END;
$fn$;
CREATE FUNCTION pg_temp.venta_rechazo(sql text, estado text)
RETURNS void LANGUAGE plpgsql AS $fn$
BEGIN
  EXECUTE sql;
  RAISE EXCEPTION 'Se esperaba rechazo en %',sql USING ERRCODE = 'XX000';
EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE <> estado THEN
    RAISE EXCEPTION 'Esperado %, recibido %: % en %',estado,SQLSTATE,SQLERRM,sql;
  END IF;
END;
$fn$;

DO $matriz$
DECLARE
  productor constant uuid := '10000000-0000-0000-0000-000000000001';
  producto uuid := gen_random_uuid();
  alternativo uuid := gen_random_uuid();
  legado uuid := gen_random_uuid();
  preventa uuid := gen_random_uuid();
  organico uuid := gen_random_uuid();
  clave uuid := gen_random_uuid();
  clave_correccion uuid := gen_random_uuid();
  venta jsonb;
  correccion jsonb;
  respuesta jsonb;
  pagina jsonb;
  solicitud jsonb;
  original bigint;
  sin_precio bigint;
  venta_alternativa bigint;
  invalido uuid;
  actor uuid;
  intento text;
BEGIN
  -- Las aperturas manuales son fixtures; el corte automático permanece vacío.
  INSERT INTO public.productos (id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    VALUES (producto,productor,1,'kg',5,false,7.25),(alternativo,productor,3,'unidad',3,true,5),
      (legado,productor,1,'lb',8,true,3),(preventa,productor,2,'kg',8,true,3),(organico,productor,4,'kg',8,false,3);
  PERFORM private.agro_inventario_abrir(producto,productor,'Fixture',gen_random_uuid());
  PERFORM private.agro_inventario_abrir(alternativo,productor,'Fixture',gen_random_uuid());

  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.venta_comprobar(public.agro_listar_movimientos_inventario(producto)
    = public.agro_listar_movimientos_inventario_v2(producto),'v1 preserva la forma anterior');
  solicitud := jsonb_build_object('tipo','venta_externa','cantidad',1.25,'unidad','kg',
    'fecha_efectiva',NULL,'precio_unitario',2.012,'importe_declarado',2.52,'canal','mercado',
    'observacion','de prueba','id_original',NULL,'motivo','Venta externa','recuperado',NULL);
  PERFORM pg_temp.venta_comprobar(public.agro_verificar_venta_externa(producto,clave,solicitud)->>'estado' = 'ausente','recibo ausente');
  venta := public.agro_registrar_venta_externa(producto,1.25,'kg','mercado',clave,NULL,2.012,2.52,' de prueba ');
  original := (venta->>'id_movimiento')::bigint;
  PERFORM pg_temp.venta_comprobar(venta->>'importe' = '2.52' AND venta->>'precio_unitario' = '2.012'
    AND (venta->>'saldo_posterior')::numeric=3.75,'venta oculta y dinero exacto');
  PERFORM pg_temp.venta_comprobar(public.agro_registrar_venta_externa(producto,1.250,'kg','mercado',clave,NULL,2.0120,2.520,'de prueba') = venta,
    'reintento con argumentos canónicos');
  PERFORM pg_temp.venta_comprobar(public.agro_verificar_venta_externa(producto,clave,solicitud)->'movimiento'=venta
    AND public.agro_verificar_venta_externa(producto,clave,solicitud || '{"canal":"feria"}')->>'estado'='conflicto',
    'recibo confirmado y conflicto');
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,1.25,%L,%L,%L)',producto,'kg','feria',clave),'23505');
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_perdida_inventario(%L,1,%L,%L)',producto,'colisión',clave),'23505');
  PERFORM pg_temp.venta_comprobar(public.agro_consultar_venta_externa(producto,original)=venta,'consulta titular');
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_listar_movimientos_inventario(%L)',producto),'0A000');
  PERFORM pg_temp.venta_rechazo('UPDATE private.ventas_externas SET canal=''otro''','42501');
  PERFORM pg_temp.venta_rechazo('DELETE FROM public.movimientos_inventario','42501');

  respuesta := public.agro_registrar_venta_externa(producto,3.75,'kg','feria',gen_random_uuid());
  sin_precio := (respuesta->>'id_movimiento')::bigint;
  PERFORM pg_temp.venta_comprobar(respuesta->>'precio_unitario' IS NULL AND respuesta->>'importe' IS NULL
    AND respuesta->>'origen_importe'='no_informado' AND (respuesta->>'saldo_posterior')::numeric=0,
    'venta sin precio y agotamiento');
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,0.01,%L,%L,gen_random_uuid())',
    producto,'kg','mercado'),'23514');

  respuesta := public.agro_registrar_venta_externa(alternativo,1,'unidad','intermediario',gen_random_uuid(),DATE '2020-01-01',0);
  PERFORM pg_temp.venta_comprobar((respuesta->>'importe')::numeric=0 AND respuesta->>'origen_importe'='calculado'
    AND respuesta->>'fecha_efectiva'='2020-01-01','alternativos, unidad y precio cero');
  respuesta := public.agro_registrar_venta_externa(alternativo,1,'unidad','terreno',gen_random_uuid(),NULL,NULL,1.10);
  venta_alternativa := (respuesta->>'id_movimiento')::bigint;
  PERFORM pg_temp.venta_comprobar(respuesta->>'precio_unitario' IS NULL AND (respuesta->>'importe')::numeric=1.10
    AND respuesta->>'origen_importe'='declarado','importe declarado sin precio');
  FOR intento IN SELECT unnest(ARRAY[
    '1.5,''unidad'',''otro'',gen_random_uuid()','1,''kg'',''otro'',gen_random_uuid()',
    '1,''unidad'',''desconocido'',gen_random_uuid()','0,''unidad'',''otro'',gen_random_uuid()',
    '1,''unidad'',''otro'',gen_random_uuid(),''infinity''','1,''unidad'',''otro'',gen_random_uuid(),''3000-01-01''',
    '1,''unidad'',''otro'',gen_random_uuid(),NULL,''NaN''','1,''unidad'',''otro'',gen_random_uuid(),NULL,0.00001',
    '1,''unidad'',''otro'',gen_random_uuid(),NULL,1,2',
    '1,''unidad'',''otro'',gen_random_uuid(),NULL,NULL,NULL,repeat(''x'',501)'
  ]) LOOP
    PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,%s)',alternativo,intento),'22023');
  END LOOP;
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,1,%L,%L,gen_random_uuid())',
    legado,'lb','otro'),'55000');
  FOREACH invalido IN ARRAY ARRAY[preventa,organico] LOOP
    PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,1,%L,%L,gen_random_uuid())',
      invalido,'kg','otro'),'23514');
  END LOOP;

  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_corregir_venta_externa(%L,%L,0.5,%L,false,gen_random_uuid())',
    producto,original,'Prueba'),'22023');
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_corregir_venta_externa(%L,%L,1,%L,true,gen_random_uuid())',
    alternativo,original,'Prueba'),'23514');
  correccion := public.agro_corregir_venta_externa(producto,original,0.50,' Devuelto ',true,clave_correccion);
  PERFORM pg_temp.venta_comprobar((correccion->>'saldo_posterior')::numeric=0.50
    AND (correccion->>'importe')::numeric=1.01,'corrección parcial');
  respuesta := public.agro_corregir_venta_externa(producto,original,0.75,'Resto devuelto',true,gen_random_uuid());
  PERFORM pg_temp.venta_comprobar((respuesta->>'saldo_posterior')::numeric=1.25
    AND (respuesta->>'importe')::numeric=1.51 AND public.agro_consultar_venta_externa(producto,original)=venta,
    'reversión completa acumulada exacta y original intacto');
  PERFORM pg_temp.venta_comprobar(public.agro_corregir_venta_externa(producto,original,0.5,'Devuelto',true,clave_correccion)=correccion,
    'reintentar corrección parcial luego de completar');
  solicitud := jsonb_build_object('tipo','correccion_venta_externa','cantidad',0.5,'unidad',NULL,
    'fecha_efectiva',NULL,'precio_unitario',NULL,'importe_declarado',NULL,'canal',NULL,
    'observacion',NULL,'id_original',original::text,'motivo','Devuelto','recuperado',true);
  PERFORM pg_temp.venta_comprobar(public.agro_verificar_venta_externa(producto,clave_correccion,solicitud)
    ->'movimiento'=correccion,'recibo de corrección');
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_corregir_venta_externa(%L,%L,0.01,%L,true,gen_random_uuid())',
    producto,original,'Exceso'),'23514');
  respuesta := public.agro_corregir_venta_externa(producto,sin_precio,0.25,'Devuelto sin precio',true,gen_random_uuid());
  PERFORM pg_temp.venta_comprobar(respuesta->>'importe' IS NULL,'reversión sin precio');
  pagina := public.agro_listar_movimientos_inventario_v2(producto,NULL,NULL,NULL,NULL,2);
  PERFORM pg_temp.venta_comprobar(jsonb_array_length(pagina->'movimientos')=2
    AND pagina->'movimientos'->0->>'id_original'=sin_precio::text
    AND jsonb_array_length(public.agro_listar_movimientos_inventario_v2(producto,NULL,NULL,NULL,(pagina->>'cursor')::bigint,100)
      ->'movimientos')=4,'historial completo paginado');
  PERFORM pg_temp.venta_comprobar(jsonb_array_length(public.agro_listar_movimientos_inventario_v2(producto,ARRAY['venta_externa'])
    ->'movimientos')=2,'filtro v2');

  FOREACH actor IN ARRAY ARRAY['10000000-0000-0000-0000-000000000002'::uuid,
    '10000000-0000-0000-0000-000000000003'::uuid,'10000000-0000-0000-0000-000000000004'::uuid] LOOP
    PERFORM set_config('request.jwt.claim.sub',actor::text,true);
    PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_consultar_venta_externa(%L,%L)',producto,original),'42501');
    PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,1,%L,%L,gen_random_uuid())',
      producto,'kg','mercado'),'42501');
  END LOOP;
  RESET ROLE;
  SET LOCAL ROLE anon;
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_listar_movimientos_inventario_v2(%L)',producto),'42501');
  RESET ROLE;

  -- Forzar fallo de metadatos después de insertar el movimiento.
  ALTER TABLE private.ventas_externas ADD CONSTRAINT fixture_falla CHECK (canal <> 'otro') NOT VALID;
  PERFORM set_config('request.jwt.claim.sub',productor::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,1,%L,%L,gen_random_uuid())',
    producto,'kg','otro'),'23514');
  RESET ROLE;
  CREATE FUNCTION pg_temp.venta_bloquear_proyeccion() RETURNS trigger LANGUAGE plpgsql AS $fn$
  BEGIN
    RETURN NULL;
  END;
  $fn$;
  CREATE TRIGGER fixture_bloquear_proyeccion BEFORE UPDATE ON public.productos
    FOR EACH ROW EXECUTE FUNCTION pg_temp.venta_bloquear_proyeccion();
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_registrar_venta_externa(%L,1,%L,%L,gen_random_uuid())',
    producto,'kg','feria'),'55000');
  RESET ROLE;
  DROP TRIGGER fixture_bloquear_proyeccion ON public.productos;
  PERFORM pg_temp.venta_comprobar((SELECT cantidad_disponible = 1.50 AND precio_unitario = 7.25
    FROM public.productos WHERE id_producto = producto)
    AND (SELECT count(*) FROM public.movimientos_inventario WHERE id_producto = producto)=6
    AND (SELECT count(*) FROM private.ventas_externas)=7,'saldo, precio y recibos sin efectos parciales');
  PERFORM pg_temp.venta_comprobar(NOT EXISTS (SELECT FROM public.pedidos)
    AND NOT EXISTS (SELECT FROM public.detalles_pedido)
    AND NOT EXISTS (SELECT FROM public.chats_negociacion)
    AND NOT EXISTS (SELECT FROM private.agro_inventario_corte),'sin pedidos, chats ni corte');

  -- Un producto incorporado con ventas previas no reabre stock tras pasar a orgánico.
  SET LOCAL ROLE authenticated;
  PERFORM public.agro_pasar_a_aprovechamiento_organico(alternativo::text,3,true);
  PERFORM pg_temp.venta_rechazo(format('SELECT public.agro_corregir_venta_externa(%L,%L,1,%L,true,gen_random_uuid())',
    alternativo,venta_alternativa,'Devolución'),'23514');
  RESET ROLE;
END;
$matriz$;
SELECT 'Ventas externas superadas' AS resultado;
ROLLBACK;
