-- ORG-03: Ofertas privadas y públicas de aprovechamiento orgánico con disponibilidad acreditada.
-- Instalación pasiva en servidor: private.org03_control inicia con habilitada = false (independiente de FASE-07.3).
-- Mientras esté desactivada, las cinco RPC de ORG-03 rechazan con SQLSTATE 55000 (DETAIL: ORG03_DESHABILITADA).
-- Conserva los productos orgánicos fuera del catálogo comercial, protege agro_impedir_venta_organica()
-- y mantiene el lote histórico de 5 lb sin disponibilidad acreditada hasta conciliación explícita.

BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '8s';
SET LOCAL statement_timeout = '30s';

-- 1. Verificación previa de dependencias base y ausencia de colisiones.
DO $preflight$
BEGIN
  IF pg_catalog.to_regnamespace('private') IS NULL
     OR pg_catalog.to_regclass('public.productos') IS NULL
     OR pg_catalog.to_regclass('public.fases_comercializacion') IS NULL
     OR pg_catalog.to_regclass('public.movimientos_inventario') IS NULL
     OR pg_catalog.to_regclass('public.detalles_pedido') IS NULL
     OR pg_catalog.to_regclass('public.pedidos') IS NULL
     OR pg_catalog.to_regclass('private.reservas_pedido') IS NULL
     OR pg_catalog.to_regclass('public.fotografias_producto') IS NULL
     OR pg_catalog.to_regclass('public.ubicaciones_productores_publicas') IS NULL
     OR pg_catalog.to_regprocedure('private.has_role(text)') IS NULL
     OR pg_catalog.to_regprocedure('private.ped01_comprometido(uuid,uuid)') IS NULL
     OR pg_catalog.to_regprocedure('public.agro_impedir_venta_organica()') IS NULL THEN
    RAISE EXCEPTION 'ORG-03 requiere esquema base, PED-01, fotografías, ubicaciones públicas y agro_impedir_venta_organica().'
      USING ERRCODE = '55000';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.fases_comercializacion
    WHERE pg_catalog.lower(pg_catalog.btrim(nombre_fase)) = 'aprovechamiento orgánico'
  ) THEN
    RAISE EXCEPTION 'ORG-03 requiere la fase aprovechamiento orgánico en public.fases_comercializacion.'
      USING ERRCODE = '55000';
  END IF;

  IF pg_catalog.to_regclass('private.org03_control') IS NOT NULL
     OR pg_catalog.to_regclass('private.org03_lotes') IS NOT NULL
     OR pg_catalog.to_regclass('private.org03_recibos') IS NOT NULL
     OR pg_catalog.to_regclass('private.org03_historia') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_consultar_mi_disponibilidad_organica(uuid)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_conciliar_organico_historico(uuid,uuid,bigint,numeric)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_ofrecer_organico(uuid,uuid,bigint)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_retirar_oferta_organica(uuid,uuid,bigint)') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.agro_listar_ofertas_organicas(uuid,integer)') IS NOT NULL THEN
    RAISE EXCEPTION 'Ya existen objetos de ORG-03 instalados en el esquema.'
      USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Serializa la captura inicial del conjunto histórico sin bloquear lecturas de productos.
LOCK TABLE public.productos IN SHARE ROW EXCLUSIVE MODE;

-- 2. Control privado de activación en servidor (independiente de FASE-07.3).
CREATE TABLE private.org03_control (
  id boolean PRIMARY KEY DEFAULT true CHECK (id IS TRUE),
  habilitada boolean NOT NULL DEFAULT false,
  actualizado_en timestamptz NOT NULL DEFAULT pg_catalog.statement_timestamp(),
  actualizado_por uuid
);
INSERT INTO private.org03_control (id, habilitada) VALUES (true, false);

-- 3. Estado privado de lotes orgánicos, recibos idempotentes e historial de cambios de control.
CREATE TABLE private.org03_lotes (
  id_producto uuid PRIMARY KEY REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  titular uuid NOT NULL,
  unidad text NOT NULL,
  registrada numeric NOT NULL,
  historico boolean NOT NULL DEFAULT false,
  confirmada numeric(10,2) CHECK (confirmada IS NULL OR (historico AND confirmada BETWEEN 0 AND registrada)),
  activa boolean NOT NULL DEFAULT false,
  revision bigint NOT NULL DEFAULT 0
);

CREATE TABLE private.org03_recibos (
  actor uuid NOT NULL,
  clave uuid NOT NULL,
  producto uuid NOT NULL,
  accion text NOT NULL,
  argumentos jsonb NOT NULL,
  resultado jsonb NOT NULL,
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (actor, clave)
);

CREATE TABLE private.org03_historia (
  evento bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entidad text NOT NULL,
  operacion text NOT NULL,
  actor uuid,
  anterior jsonb,
  posterior jsonb,
  registrado_en timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE private.org03_control ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.org03_lotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.org03_recibos ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.org03_historia ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.org03_control, private.org03_lotes, private.org03_recibos, private.org03_historia
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;
REVOKE ALL ON SEQUENCE private.org03_historia_evento_seq
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

-- Auditoría de activación y desactivación del control privado.
CREATE FUNCTION private.org03_auditar_control()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO private.org03_historia (entidad, operacion, actor, anterior, posterior)
  VALUES (TG_TABLE_NAME, TG_OP, auth.uid(), pg_catalog.to_jsonb(OLD), pg_catalog.to_jsonb(NEW));
  RETURN NULL;
END;
$$;

CREATE TRIGGER org03_control_auditoria AFTER INSERT OR UPDATE OR DELETE ON private.org03_control
  FOR EACH ROW EXECUTE FUNCTION private.org03_auditar_control();

-- 4. Captura pasiva del conjunto histórico elegible sin libro de movimientos.
-- Conserva activa = false y confirmada = NULL: nunca acredita stock ni activa ofertas automáticamente.
INSERT INTO private.org03_lotes (id_producto, titular, unidad, registrada, historico)
SELECT p.id_producto, p.id_productor, p.unidad_medida, p.cantidad_disponible, true
FROM public.productos p
JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
WHERE pg_catalog.lower(pg_catalog.btrim(f.nombre_fase)) = 'aprovechamiento orgánico'
  AND p.estado_publicacion IS FALSE
  AND p.id_productor IS NOT NULL
  AND p.unidad_medida IN ('kg', 'lb', 'unidad')
  AND p.cantidad_disponible > 0
  AND NOT EXISTS (SELECT 1 FROM public.movimientos_inventario m WHERE m.id_producto = p.id_producto);

INSERT INTO private.org03_historia (entidad, operacion, posterior)
SELECT 'org03_lotes', 'BASE_HISTORICO', pg_catalog.to_jsonb(l) FROM private.org03_lotes l;

-- 5. Funciones de verificación del control de activación (reutilizables por ORG-04).
CREATE FUNCTION private.org03_habilitada()
RETURNS boolean LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT COALESCE((SELECT c.habilitada FROM private.org03_control c WHERE c.id IS TRUE), false);
$$;

CREATE FUNCTION private.org03_requerir_activa()
RETURNS void LANGUAGE plpgsql STABLE SET search_path = ''
AS $$
BEGIN
  IF NOT private.org03_habilitada() THEN
    RAISE EXCEPTION 'Las ofertas de aprovechamiento orgánico están desactivadas.'
      USING ERRCODE = '55000', DETAIL = 'ORG03_DESHABILITADA';
  END IF;
END;
$$;

-- 6. Protección de coherencia en public.productos e invalidación automática de consentimiento si cambia el lote.
-- Convive con public.agro_impedir_venta_organica() y mantiene estado_publicacion = false en aprovechamiento orgánico.
CREATE FUNCTION private.org03_proteger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NEW.estado_publicacion IS DISTINCT FROM false AND EXISTS (
    SELECT 1 FROM public.fases_comercializacion
    WHERE id_fase = NEW.id_fase_actual
      AND pg_catalog.lower(pg_catalog.btrim(nombre_fase)) = 'aprovechamiento orgánico'
  ) THEN
    RAISE EXCEPTION 'El lote orgánico debe permanecer fuera de ventas' USING ERRCODE = '23514';
  END IF;

  IF TG_OP = 'UPDATE' AND (OLD.id_fase_actual, OLD.id_productor, OLD.cantidad_disponible, OLD.unidad_medida)
     IS DISTINCT FROM (NEW.id_fase_actual, NEW.id_productor, NEW.cantidad_disponible, NEW.unidad_medida) THEN
    UPDATE private.org03_lotes
    SET activa = false,
        historico = false,
        confirmada = NULL,
        revision = revision + 1,
        titular = NEW.id_productor,
        unidad = NEW.unidad_medida,
        registrada = NEW.cantidad_disponible
    WHERE id_producto = OLD.id_producto;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER org03_proteger AFTER INSERT OR UPDATE ON public.productos
  FOR EACH ROW EXECUTE FUNCTION private.org03_proteger();

-- 7. Verificación de ausencia de compromisos comerciales (pedidos canónicos, legados y reservas PED-01).
CREATE FUNCTION private.org03_libre(p_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT NOT EXISTS (
    SELECT 1 FROM public.detalles_pedido d
    LEFT JOIN public.pedidos o USING (id_pedido)
    WHERE d.id_producto = p_id
      AND CASE WHEN o.id_negociacion IS NULL THEN
        pg_catalog.lower(pg_catalog.btrim(COALESCE(o.estado_pedido, ''))) NOT IN
          ('entregado', 'entregada', 'completado', 'completada', 'cancelado', 'cancelada')
      ELSE COALESCE(o.estado_pedido, '') NOT IN ('entregado', 'cancelado') END
  )
  AND NOT EXISTS (
    SELECT 1 FROM private.reservas_pedido r
    LEFT JOIN public.movimientos_inventario m ON m.id_producto = r.id_producto AND m.id_reserva = r.id_reserva
    LEFT JOIN public.pedidos o ON o.id_pedido = r.id_pedido
    LEFT JOIN public.detalles_pedido d ON d.id_detalle = r.id_detalle AND d.id_pedido = r.id_pedido AND d.id_producto = r.id_producto
    WHERE r.id_producto = p_id
    GROUP BY r.id_reserva
    HAVING count(*) FILTER (WHERE m.tipo = 'reserva') <> 1
       OR private.ped01_comprometido(p_id, r.id_reserva) <> 0
       OR bool_or(d.id_detalle IS NULL OR COALESCE(o.estado_pedido, '') NOT IN ('entregado', 'cancelado'))
  )
  AND NOT EXISTS (
    SELECT 1 FROM public.movimientos_inventario m
    WHERE m.id_producto = p_id
      AND m.id_reserva IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM private.reservas_pedido r
        WHERE r.id_reserva = m.id_reserva AND r.id_producto = p_id
      )
  );
$$;

-- 8. Cálculo de disponibilidad orgánica acreditada sin modificar inventario comercial.
CREATE FUNCTION private.org03_saldo(p public.productos)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = ''
AS $$
DECLARE
  l private.org03_lotes;
  m public.movimientos_inventario;
  motivo text;
  cantidad numeric;
  origen text;
BEGIN
  SELECT * INTO l FROM private.org03_lotes WHERE id_producto = p.id_producto;
  SELECT * INTO m FROM public.movimientos_inventario
  WHERE id_producto = p.id_producto ORDER BY id_movimiento DESC LIMIT 1;

  IF p.estado_publicacion IS DISTINCT FROM false OR NOT EXISTS (
    SELECT 1 FROM public.fases_comercializacion
    WHERE id_fase = p.id_fase_actual
      AND pg_catalog.lower(pg_catalog.btrim(nombre_fase)) = 'aprovechamiento orgánico'
  ) THEN
    motivo := 'fase_invalida';
  ELSIF p.unidad_medida IS NULL OR p.unidad_medida NOT IN ('kg', 'lb', 'unidad')
     OR p.cantidad_disponible IS NULL OR p.cantidad_disponible NOT BETWEEN 0 AND 99999999.99
     OR (p.unidad_medida = 'unidad' AND pg_catalog.trunc(p.cantidad_disponible) <> p.cantidad_disponible) THEN
    motivo := 'datos_invalidos';
  ELSIF NOT private.org03_libre(p.id_producto) THEN
    motivo := 'compromisos';
  ELSIF m.id_movimiento IS NULL THEN
    IF l.historico IS NOT TRUE OR (l.titular, l.unidad, l.registrada) IS DISTINCT FROM
       (p.id_productor, p.unidad_medida, p.cantidad_disponible) THEN
      motivo := 'sin_origen';
    ELSIF l.confirmada IS NULL THEN
      motivo := 'requiere_conciliacion';
    ELSE
      origen := 'conciliacion';
      cantidad := l.confirmada;
    END IF;
  ELSIF l.historico IS TRUE OR m.tipo <> 'destino_organico' OR m.saldo_posterior <> 0
     OR m.cantidad <> m.saldo_anterior OR m.cantidad <> p.cantidad_disponible
     OR EXISTS (
       SELECT 1 FROM (
         SELECT a.*, lag(saldo_posterior) OVER (ORDER BY id_movimiento) AS previo
         FROM public.movimientos_inventario a WHERE id_producto = p.id_producto
       ) h
       WHERE h.unidad_medida IS DISTINCT FROM p.unidad_medida
          OR (h.previo IS NULL AND h.tipo <> 'apertura')
          OR (h.previo IS NOT NULL AND (h.tipo = 'apertura' OR h.previo <> h.saldo_anterior))
          OR (h.tipo = 'destino_organico' AND h.id_movimiento <> m.id_movimiento)
     ) THEN
    motivo := 'libro_inconsistente';
  ELSE
    origen := 'destino_organico';
    cantidad := m.cantidad;
  END IF;

  -- Punto único para aplicar en el futuro entregas netas vinculadas al origen (ORG-07).
  IF cantidad = 0 THEN
    motivo := 'agotado';
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'id_producto', p.id_producto,
    'unidad', p.unidad_medida,
    'disponible', cantidad,
    'registrada', p.cantidad_disponible,
    'origen', origen,
    'id_movimiento', m.id_movimiento,
    'motivo', motivo,
    'revision', COALESCE(l.revision, 0),
    'activa', COALESCE(l.activa, false),
    'visible', COALESCE(l.activa AND motivo IS NULL AND cantidad > 0, false)
  );
END;
$$;

-- 9. Operaciones serializadas del titular con verificación previa de autorización y control activo.
CREATE FUNCTION private.org03_operar(
  p_id uuid, p_accion text, p_clave uuid, p_revision bigint, p_cantidad numeric
) RETURNS jsonb LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
  actor_id uuid := auth.uid();
  prod public.productos;
  recibo private.org03_recibos;
  datos jsonb;
  args jsonb := pg_catalog.jsonb_build_object('revision', p_revision, 'cantidad', p_cantidad);
BEGIN
  IF actor_id IS NULL OR private.has_role('producer') IS NOT TRUE THEN
    RAISE EXCEPTION 'Se requiere productor' USING ERRCODE = '42501';
  END IF;
  IF p_accion <> 'consultar' THEN
    IF p_clave IS NULL OR p_revision IS NULL OR p_revision < 0 THEN
      RAISE EXCEPTION 'Falta clave o revisión válida' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(actor_id::text || p_clave::text, 303));
    SELECT * INTO prod FROM public.productos WHERE id_producto = p_id AND id_productor = actor_id FOR UPDATE;
  ELSE
    SELECT * INTO prod FROM public.productos WHERE id_producto = p_id AND id_productor = actor_id;
  END IF;
  IF prod.id_producto IS NULL THEN
    RAISE EXCEPTION 'Lote no autorizado' USING ERRCODE = '42501';
  END IF;

  -- El control se exige después de validar rol/propiedad y antes de consultar o grabar recibos.
  PERFORM private.org03_requerir_activa();

  IF p_accion <> 'consultar' THEN
    SELECT * INTO recibo FROM private.org03_recibos WHERE actor = actor_id AND clave = p_clave;
    IF FOUND THEN
      IF (recibo.producto, recibo.accion, recibo.argumentos) IS DISTINCT FROM (p_id, p_accion, args) THEN
        RAISE EXCEPTION 'Clave reutilizada' USING ERRCODE = '22023';
      END IF;
      RETURN recibo.resultado;
    END IF;
  END IF;

  datos := private.org03_saldo(prod);
  IF datos->>'motivo' = 'fase_invalida' THEN
    RAISE EXCEPTION 'Fase no elegible' USING ERRCODE = '23514';
  END IF;
  IF p_accion = 'consultar' THEN
    RETURN datos;
  END IF;
  IF (datos->>'revision')::bigint <> p_revision THEN
    RAISE EXCEPTION 'Actualizar disponibilidad' USING ERRCODE = '40001';
  END IF;

  IF p_accion = 'conciliar' THEN
    IF datos->>'motivo' IS DISTINCT FROM 'requiere_conciliacion' OR p_cantidad IS NULL
       OR p_cantidad NOT BETWEEN 0 AND prod.cantidad_disponible
       OR pg_catalog.round(p_cantidad, 2) <> p_cantidad
       OR (prod.unidad_medida = 'unidad' AND pg_catalog.trunc(p_cantidad) <> p_cantidad) THEN
      RAISE EXCEPTION 'Conciliación inicial inválida' USING ERRCODE = '23514';
    END IF;
    UPDATE private.org03_lotes SET confirmada = p_cantidad, revision = revision + 1
    WHERE id_producto = p_id;
  ELSE
    IF p_accion = 'ofrecer' AND (datos->>'motivo' IS NOT NULL
       OR COALESCE((datos->>'disponible')::numeric, 0) <= 0) THEN
      RAISE EXCEPTION 'Disponibilidad no válida' USING ERRCODE = '23514';
    END IF;
    INSERT INTO private.org03_lotes (id_producto, titular, unidad, registrada, activa, revision)
    VALUES (p_id, actor_id, prod.unidad_medida, prod.cantidad_disponible, p_accion = 'ofrecer', 1)
    ON CONFLICT (id_producto) DO UPDATE SET activa = excluded.activa, revision = private.org03_lotes.revision + 1;
  END IF;

  datos := private.org03_saldo(prod);
  INSERT INTO private.org03_recibos (actor, clave, producto, accion, argumentos, resultado)
  VALUES (actor_id, p_clave, p_id, p_accion, args, datos);
  RETURN datos;
END;
$$;

-- 10. Frontera pública: las cinco RPC orgánicas preservando firmas y contratos exactos.
CREATE FUNCTION public.agro_consultar_mi_disponibilidad_organica(p_producto uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT private.org03_operar(p_producto, 'consultar', NULL, NULL, NULL);
$$;

CREATE FUNCTION public.agro_conciliar_organico_historico(
  p_producto uuid, p_clave uuid, p_revision bigint, p_cantidad numeric
) RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT private.org03_operar(p_producto, 'conciliar', p_clave, p_revision, p_cantidad);
$$;

CREATE FUNCTION public.agro_ofrecer_organico(p_producto uuid, p_clave uuid, p_revision bigint)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT private.org03_operar(p_producto, 'ofrecer', p_clave, p_revision, NULL);
$$;

CREATE FUNCTION public.agro_retirar_oferta_organica(p_producto uuid, p_clave uuid, p_revision bigint)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT private.org03_operar(p_producto, 'retirar', p_clave, p_revision, NULL);
$$;

-- Proyección pública exclusiva: nombre, primera foto Cloudinary validada, disponibilidad y zona pública (cantón, provincia).
CREATE FUNCTION public.agro_listar_ofertas_organicas(
  p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 20
) RETURNS TABLE (
  id_producto uuid, nombre text, fotografia text, cantidad numeric, unidad text, zona text
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor_id uuid := auth.uid();
BEGIN
  IF actor_id IS NULL OR (private.has_role('buyer') IS NOT TRUE AND private.has_role('producer') IS NOT TRUE) THEN
    RAISE EXCEPTION 'Cuenta no autorizada' USING ERRCODE = '42501';
  END IF;
  PERFORM private.org03_requerir_activa();
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Límite inválido' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  SELECT
    p.id_producto,
    p.nombre_producto::text,
    (
      SELECT f.url_fotografia::text
      FROM public.fotografias_producto f
      WHERE f.id_producto = p.id_producto
        AND f.url_fotografia ~ '^https://res[.]cloudinary[.]com/[a-zA-Z0-9_-]+/image/upload/v[0-9]+/([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+[.](jpg|jpeg|png|webp)$'
      ORDER BY f.id_fotografia LIMIT 1
    ),
    (s.valor->>'disponible')::numeric,
    p.unidad_medida::text,
    NULLIF(pg_catalog.concat_ws(', ', NULLIF(pg_catalog.btrim(z.canton), ''), NULLIF(pg_catalog.btrim(z.provincia), '')), '')
  FROM private.org03_lotes l
  JOIN public.productos p ON p.id_producto = l.id_producto
  LEFT JOIN public.ubicaciones_productores_publicas z ON z.id_productor = p.id_productor
  CROSS JOIN LATERAL (SELECT private.org03_saldo(p) AS valor OFFSET 0) s
  WHERE l.activa
    AND l.titular = p.id_productor
    AND p.id_productor <> actor_id
    AND (p_despues IS NULL OR p.id_producto > p_despues)
    AND (s.valor->>'visible')::boolean
  ORDER BY p.id_producto LIMIT p_limite;
END;
$$;

-- 11. Permisos explícitos sobre funciones privadas y las cinco RPC públicas.
REVOKE ALL ON FUNCTION
  private.org03_auditar_control(),
  private.org03_habilitada(),
  private.org03_requerir_activa(),
  private.org03_proteger(),
  private.org03_libre(uuid),
  private.org03_saldo(public.productos),
  private.org03_operar(uuid, text, uuid, bigint, numeric)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

REVOKE ALL ON FUNCTION
  public.agro_consultar_mi_disponibilidad_organica(uuid),
  public.agro_conciliar_organico_historico(uuid, uuid, bigint, numeric),
  public.agro_ofrecer_organico(uuid, uuid, bigint),
  public.agro_retirar_oferta_organica(uuid, uuid, bigint),
  public.agro_listar_ofertas_organicas(uuid, integer)
  FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor;

GRANT EXECUTE ON FUNCTION
  public.agro_consultar_mi_disponibilidad_organica(uuid),
  public.agro_conciliar_organico_historico(uuid, uuid, bigint, numeric),
  public.agro_ofrecer_organico(uuid, uuid, bigint),
  public.agro_retirar_oferta_organica(uuid, uuid, bigint),
  public.agro_listar_ofertas_organicas(uuid, integer)
  TO authenticated;

-- 12. Comprobaciones posteriores dentro de la misma transacción.
DO $postcheck$
DECLARE
  v_habilitada boolean;
  v_rls_count integer;
  v_activas bigint;
  v_confirmadas bigint;
  v_no_privados bigint;
BEGIN
  SELECT c.habilitada INTO STRICT v_habilitada FROM private.org03_control c WHERE c.id IS TRUE;
  IF v_habilitada IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'private.org03_control debe permanecer desactivado tras la instalación.' USING ERRCODE = '55000';
  END IF;

  SELECT count(*)::integer INTO v_rls_count
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'private'
    AND c.relname IN ('org03_control', 'org03_lotes', 'org03_recibos', 'org03_historia')
    AND c.relrowsecurity IS TRUE;
  IF v_rls_count <> 4 THEN
    RAISE EXCEPTION 'Falta RLS en tablas privadas de ORG-03 (% de 4).', v_rls_count USING ERRCODE = '55000';
  END IF;

  SELECT count(*) FILTER (WHERE activa IS TRUE),
         count(*) FILTER (WHERE confirmada IS NOT NULL)
    INTO STRICT v_activas, v_confirmadas
  FROM private.org03_lotes;
  IF v_activas <> 0 OR v_confirmadas <> 0 THEN
    RAISE EXCEPTION 'El backfill histórico no debe activar ofertas ni acreditar cantidades (activas=%, confirmadas=%).', v_activas, v_confirmadas
      USING ERRCODE = '55000';
  END IF;

  SELECT count(*) INTO STRICT v_no_privados
  FROM private.org03_lotes l
  JOIN public.productos p ON p.id_producto = l.id_producto
  WHERE p.estado_publicacion IS DISTINCT FROM false;
  IF v_no_privados <> 0 THEN
    RAISE EXCEPTION 'Se detectaron lotes orgánicos con publicación comercial activa.' USING ERRCODE = '23514';
  END IF;
END;
$postcheck$;

COMMIT;
