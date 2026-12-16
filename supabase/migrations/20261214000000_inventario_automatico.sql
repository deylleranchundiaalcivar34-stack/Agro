BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

-- Serializa el corte con las altas, las transiciones y las operaciones de PED-01,
-- cuyo primer bloqueo comercial es el del producto. Las lecturas siguen disponibles.
LOCK TABLE public.productos IN EXCLUSIVE MODE;
LOCK TABLE public.pedidos, public.detalles_pedido IN SHARE MODE;

-- Exige las protecciones del esquema conciliado antes de incorporar saldos.
DO $requisitos$
BEGIN
  -- La activación depende de la rama automática de este cuerpo conciliado.
  IF to_regprocedure('public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean)') IS NULL
    OR NOT EXISTS (
      SELECT FROM pg_proc p
      WHERE p.oid = to_regprocedure(
        'agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)')
        AND encode(sha256(convert_to(replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')), 'hex')
          = '8f7fe2534326c9efebdd6ced2d652f074b49d84c2908da9d2951320f93c464f6'
    ) THEN
    RAISE EXCEPTION 'HAB-02.1 requiere conciliar primero la RPC de Venta directa y su integrador de inventario.'
      USING ERRCODE = '55000';
  END IF;

  IF EXISTS (
    SELECT FROM (VALUES
      ('public.productos'::regclass, 'agro_inventario_alta', 'private.agro_inventario_alta()', 5),
      ('public.productos'::regclass, 'agro_inventario_cambio_fase', 'private.agro_inventario_cambio_fase()', 17),
      ('public.productos'::regclass, 'agro_inventario_proteger_saldo', 'private.agro_inventario_proteger_saldo()', 21),
      ('public.productos'::regclass, 'ped01_proteger_producto_edicion', 'private.ped01_proteger_producto()', 19),
      ('public.movimientos_inventario'::regclass, 'ped01_guardar_capacidad', 'private.ped01_guardar_capacidad()', 7)
    ) r(tabla, nombre, rutina, tipo)
    WHERE NOT EXISTS (
      SELECT FROM pg_trigger t
      WHERE t.tgrelid = r.tabla AND t.tgname = r.nombre
        AND t.tgfoid = to_regprocedure(r.rutina) AND t.tgtype = r.tipo
        AND t.tgenabled IN ('O','A')
    )
  ) OR NOT EXISTS (
    SELECT FROM pg_index i
    JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attname = 'id_producto' AND NOT a.attisdropped
    WHERE i.indexrelid = to_regclass('public.movimientos_inventario_apertura_unica')
      AND i.indrelid = 'public.movimientos_inventario'::regclass
      AND i.indisunique AND i.indisvalid AND i.indisready
      AND i.indnkeyatts = 1 AND i.indkey[0] = a.attnum
      AND pg_get_expr(i.indpred, i.indrelid) = '(tipo = ''apertura''::text)'
  ) THEN
    RAISE EXCEPTION 'HAB-02.1 requiere las protecciones de inventario y reservas del esquema conciliado.'
      USING ERRCODE = '55000';
  END IF;

  -- Comprueba permisos efectivos y roles alcanzables por las cuentas de la API.
  IF EXISTS (
    SELECT FROM pg_roles cliente
    JOIN pg_roles rol ON rol.oid = cliente.oid OR pg_has_role(cliente.oid, rol.oid, 'SET')
    CROSS JOIN (VALUES ('public.movimientos_inventario'::regclass),
      ('private.agro_inventario_corte'::regclass)) objetos(tabla)
    WHERE cliente.rolname IN ('anon','authenticated','service_role','authenticator')
      AND (has_table_privilege(rol.oid, objetos.tabla, 'DELETE, TRUNCATE')
        OR has_any_column_privilege(rol.oid, objetos.tabla, 'INSERT, UPDATE')
        OR has_function_privilege(rol.oid, 'private.agro_inventario_abrir(uuid,uuid,text,uuid)', 'EXECUTE')
        OR has_function_privilege(rol.oid,
          'agro_direct_sale_private.agro_inventario_integrar_fase(public.productos,public.productos)', 'EXECUTE'))
  ) THEN
    RAISE EXCEPTION 'HAB-02.1 detectó una ruta de escritura directa sobre inventario o el corte.'
      USING ERRCODE = '42501';
  END IF;
END;
$requisitos$;

-- Conserva la proyección del libro y comprueba la apertura después del trigger de
-- alta o cambio de fase. Una transacción con una instantánea anterior al corte
-- puede no ver el control activado; en ese caso tampoco puede confirmar el alta.
CREATE OR REPLACE FUNCTION private.agro_inventario_proteger_saldo()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  ultimo public.movimientos_inventario%ROWTYPE;
  fase text;
BEGIN
  IF TG_OP = 'UPDATE'
    AND NEW.cantidad_disponible IS NOT DISTINCT FROM OLD.cantidad_disponible
    AND NEW.unidad_medida IS NOT DISTINCT FROM OLD.unidad_medida
    AND NEW.id_fase_actual IS NOT DISTINCT FROM OLD.id_fase_actual
    AND NEW.estado_publicacion IS NOT DISTINCT FROM OLD.estado_publicacion
    AND NEW.id_productor IS NOT DISTINCT FROM OLD.id_productor THEN
    RETURN NEW;
  END IF;

  SELECT lower(btrim(f.nombre_fase)) INTO fase FROM public.fases_comercializacion f
  WHERE f.id_fase = NEW.id_fase_actual;
  IF fase = 'aprovechamiento orgánico' AND NEW.estado_publicacion IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'El aprovechamiento orgánico debe quedar fuera del catálogo de ventas.'
      USING ERRCODE = '23514';
  END IF;

  IF TG_OP = 'INSERT' OR NEW.id_fase_actual IS DISTINCT FROM OLD.id_fase_actual THEN
    IF fase IN ('venta directa','canales alternativos') AND NOT EXISTS (
      SELECT FROM public.movimientos_inventario m
      WHERE m.id_producto = NEW.id_producto AND m.tipo = 'apertura'
    ) THEN
      RAISE EXCEPTION 'La fase comercial requiere una apertura de inventario en la misma operación.'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  IF TG_OP = 'INSERT' AND (NEW.cantidad_disponible IS NULL OR NEW.cantidad_disponible <= 0) THEN
    RAISE EXCEPTION 'La cantidad inicial debe ser positiva.' USING ERRCODE = '23514';
  END IF;

  SELECT m.* INTO ultimo FROM public.movimientos_inventario m
  WHERE m.id_producto = NEW.id_producto ORDER BY m.id_movimiento DESC LIMIT 1;
  IF FOUND THEN
    IF NEW.cantidad_disponible IS DISTINCT FROM (CASE WHEN ultimo.tipo = 'destino_organico'
         THEN ultimo.cantidad ELSE ultimo.saldo_posterior END)
      OR NEW.unidad_medida IS DISTINCT FROM ultimo.unidad_medida
      OR (ultimo.tipo = 'destino_organico' AND NEW.estado_publicacion IS DISTINCT FROM false)
      OR (TG_OP = 'UPDATE' AND NEW.id_productor IS DISTINCT FROM OLD.id_productor) THEN
      RAISE EXCEPTION 'El inventario incorporado requiere una operación compatible con el libro.'
        USING ERRCODE = '23514';
    END IF;
  ELSIF NEW.cantidad_disponible = 0 THEN
    RAISE EXCEPTION 'El saldo cero requiere un inventario incorporado.' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$fn$;

-- Mantiene los libros conciliados. La base de una apertura nueva es el saldo
-- comercial ya registrado; un compromiso sin resolver impide incorporarlo.
DO $incorporacion$
DECLARE
  producto record;
  ultimo public.movimientos_inventario%ROWTYPE;
BEGIN
  FOR producto IN
    SELECT p.id_producto, p.id_productor, p.unidad_medida, p.cantidad_disponible
    FROM public.productos p JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
    WHERE lower(btrim(f.nombre_fase)) IN ('venta directa','canales alternativos')
    ORDER BY p.id_producto
    FOR UPDATE OF p
  LOOP
    SELECT m.* INTO ultimo FROM public.movimientos_inventario m
    WHERE m.id_producto = producto.id_producto ORDER BY m.id_movimiento DESC LIMIT 1;

    IF FOUND THEN
      IF ultimo.tipo = 'destino_organico'
        OR ultimo.unidad_medida IS DISTINCT FROM producto.unidad_medida
        OR ultimo.saldo_posterior IS DISTINCT FROM producto.cantidad_disponible
        OR EXISTS (
          SELECT FROM (
            SELECT m.tipo, m.saldo_anterior, m.unidad_medida,
              lag(m.saldo_posterior) OVER (ORDER BY m.id_movimiento) AS anterior
            FROM public.movimientos_inventario m WHERE m.id_producto = producto.id_producto
          ) libro
          WHERE libro.unidad_medida IS DISTINCT FROM producto.unidad_medida
            OR (libro.anterior IS NULL AND libro.tipo <> 'apertura')
            OR (libro.anterior IS NOT NULL AND (
              libro.tipo = 'apertura' OR libro.saldo_anterior IS DISTINCT FROM libro.anterior))
        )
        OR EXISTS (
          SELECT FROM private.reservas_pedido r JOIN public.pedidos o USING (id_pedido)
          CROSS JOIN LATERAL (
            SELECT private.ped01_comprometido(r.id_producto, r.id_reserva) AS saldo
          ) c
          WHERE r.id_producto = producto.id_producto AND (
            c.saldo < 0 OR (c.saldo = 0) IS DISTINCT FROM (o.estado_pedido IN ('entregado','cancelado'))
            OR NOT EXISTS (SELECT FROM public.movimientos_inventario m
              WHERE m.id_reserva = r.id_reserva AND m.tipo = 'reserva')
          )
        )
        OR ultimo.saldo_posterior + private.ped01_comprometido(producto.id_producto) > 99999999.99 THEN
        RAISE EXCEPTION 'El libro o las reservas del producto % requieren conciliación.', producto.id_producto
          USING ERRCODE = '23514';
      END IF;
      CONTINUE;
    END IF;

    PERFORM FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
    WHERE u.id_usuario = producto.id_productor AND t.nombre_tipo = 'producer'
    FOR SHARE OF u, t;
    IF NOT FOUND OR producto.unidad_medida IS NULL OR producto.unidad_medida NOT IN ('kg','lb','unidad')
      OR producto.cantidad_disponible IS NULL
      OR producto.cantidad_disponible NOT BETWEEN 0 AND 99999999.99
      OR producto.cantidad_disponible <> round(producto.cantidad_disponible, 2)
      OR (producto.unidad_medida = 'unidad' AND producto.cantidad_disponible <> trunc(producto.cantidad_disponible))
      OR EXISTS (SELECT FROM private.reservas_pedido r WHERE r.id_producto = producto.id_producto)
      OR EXISTS (
        SELECT FROM public.detalles_pedido d LEFT JOIN public.pedidos o USING (id_pedido)
        WHERE d.id_producto = producto.id_producto AND (
          o.id_negociacion IS NOT NULL OR lower(btrim(coalesce(o.estado_pedido,''))) NOT IN
            ('entregado','entregada','completado','completada','cancelado','cancelada')
        )
      ) THEN
      RAISE EXCEPTION 'El saldo o los compromisos del producto % requieren conciliación.', producto.id_producto
        USING ERRCODE = '23514';
    END IF;

    PERFORM private.agro_inventario_abrir(producto.id_producto, producto.id_productor,
      'HAB-02.1: incorporación del saldo comercial registrado', gen_random_uuid());
  END LOOP;
END;
$incorporacion$;

-- Activa la rama ya instalada de alta y de regularización desde Preventa.
INSERT INTO private.agro_inventario_corte (habilitado) VALUES (true)
ON CONFLICT (habilitado) DO NOTHING;

COMMIT;
