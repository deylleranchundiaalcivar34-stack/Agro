BEGIN;

-- Los pedidos históricos conservan estado y metadatos. Los canónicos nacen en revisión cero.
ALTER TABLE public.pedidos
  ADD COLUMN revision_ciclo bigint,
  ADD COLUMN despachado_en timestamptz,
  ADD COLUMN etapa_previa_incidencia text,
  ADD COLUMN cancelacion_autorizada_en timestamptz,
  ADD CONSTRAINT pedidos_ciclo_canonico CHECK (
    (id_negociacion IS NULL AND num_nonnulls(revision_ciclo,despachado_en,
      etapa_previa_incidencia,cancelacion_autorizada_en) = 0)
    OR (id_negociacion IS NOT NULL AND estado_pedido IS NOT NULL
      AND estado_pedido IN ('confirmado','en_preparacion','en_entrega','con_incidencia',
        'cancelacion_solicitada','entregado','cancelado')
      AND (coalesce(revision_ciclo,0) > 0 OR (revision_ciclo IS NULL AND estado_pedido = 'confirmado'))
      AND ((estado_pedido = 'con_incidencia') = (etapa_previa_incidencia IS NOT NULL))
      AND (etapa_previa_incidencia IS NULL OR etapa_previa_incidencia IN ('confirmado','en_preparacion','en_entrega'))
      AND (estado_pedido NOT IN ('en_entrega','entregado') OR despachado_en IS NOT NULL)
      AND (cancelacion_autorizada_en IS NULL OR estado_pedido IN ('cancelacion_solicitada','cancelado'))));

-- Cada transición queda vinculada a la reserva, al actor y al recibo del intento.
ALTER TABLE private.reservas_pedido ADD UNIQUE (id_pedido,id_reserva);
CREATE TABLE private.eventos_pedido (
  id_evento uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  id_pedido uuid NOT NULL,
  id_reserva uuid NOT NULL,
  revision bigint NOT NULL CHECK (revision > 0),
  id_actor uuid NOT NULL REFERENCES public.usuarios ON DELETE RESTRICT,
  clave_operacion uuid NOT NULL,
  accion text NOT NULL CHECK (accion IN ('preparar','despachar','confirmar_recepcion',
    'reportar_incidencia','reanudar','solicitar_cancelacion','autorizar_cancelacion','conciliar_cancelacion')),
  estado_anterior text NOT NULL,
  estado_nuevo text NOT NULL,
  categoria_incidencia text CHECK (categoria_incidencia IN ('transporte','via_cerrada','clima',
    'dano_producto','comprador_no_disponible','otro')),
  motivo text CHECK (char_length(motivo) BETWEEN 1 AND 500),
  ocurrido_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK ((accion = 'reportar_incidencia') = (categoria_incidencia IS NOT NULL)),
  FOREIGN KEY (id_pedido,id_reserva) REFERENCES private.reservas_pedido(id_pedido,id_reserva) ON DELETE RESTRICT,
  FOREIGN KEY (id_actor,clave_operacion) REFERENCES private.recibos_pedido(id_actor,clave_operacion)
    ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (id_pedido,revision),
  UNIQUE (id_actor,clave_operacion),
  UNIQUE (id_evento,id_reserva)
);
ALTER TABLE private.eventos_pedido ENABLE ROW LEVEL SECURITY;

-- Los asientos de cierre enlazan el evento y la reserva. La recepción se registra una vez.
ALTER TABLE public.movimientos_inventario ADD COLUMN id_evento_pedido uuid,
  ADD CONSTRAINT movimientos_resolucion_evento CHECK (
    (id_evento_pedido IS NOT NULL) = (tipo IN ('liberacion_reserva','entrega_reserva','perdida_reservada'))),
  ADD FOREIGN KEY (id_evento_pedido,id_reserva)
    REFERENCES private.eventos_pedido(id_evento,id_reserva) ON DELETE RESTRICT;
CREATE UNIQUE INDEX movimientos_resolucion_evento_tipo
  ON public.movimientos_inventario(id_evento_pedido,tipo) WHERE id_evento_pedido IS NOT NULL;
CREATE UNIQUE INDEX movimientos_entrega_reserva_unica
  ON public.movimientos_inventario(id_reserva) WHERE tipo = 'entrega_reserva';

-- La revisión esperada distingue una nueva decisión física de un doble envío.
-- La resolución se autoriza por participantes persistidos, incluso con el piloto vencido.
CREATE FUNCTION public.agro_operar_pedido(
  p_pedido uuid, p_accion text, p_revision bigint, p_clave uuid,
  p_motivo text DEFAULT NULL, p_categoria text DEFAULT NULL,
  p_recuperada numeric DEFAULT NULL, p_perdida numeric DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  actor uuid := auth.uid();
  pedido public.pedidos%ROWTYPE;
  reserva private.reservas_pedido%ROWTYPE;
  detalle public.detalles_pedido%ROWTYPE;
  producto public.productos%ROWTYPE;
  ultimo public.movimientos_inventario%ROWTYPE;
  previo private.recibos_pedido%ROWTYPE;
  motivo text := nullif(btrim(p_motivo),'');
  argumentos jsonb;
  recibo jsonb;
  evento uuid;
  nuevo text;
  productor boolean;
  revision bigint;
  comprometido numeric;
  recuperada numeric := coalesce(p_recuperada,0);
  perdida numeric := coalesce(p_perdida,0);
  entregada numeric := 0;
  libre numeric;
  despacho timestamptz;
  autorizada timestamptz;
  etapa_previa text;
BEGIN
  IF actor IS NULL THEN
    RAISE EXCEPTION 'Se requiere sesión.' USING ERRCODE = '42501';
  END IF;
  IF num_nonnulls(p_pedido,p_accion,p_revision,p_clave) <> 4 OR p_revision < 0
    OR char_length(motivo) > 500
    OR p_accion NOT IN ('preparar','despachar','confirmar_recepcion','reportar_incidencia',
      'reanudar','solicitar_cancelacion','autorizar_cancelacion','conciliar_cancelacion')
    OR (p_accion <> 'conciliar_cancelacion' AND num_nonnulls(p_recuperada,p_perdida) > 0)
    OR (p_accion <> 'reportar_incidencia' AND p_categoria IS NOT NULL)
    OR (p_accion IN ('reportar_incidencia','solicitar_cancelacion','conciliar_cancelacion') AND motivo IS NULL)
    OR NOT (recuperada BETWEEN 0 AND 99999999.99 AND perdida BETWEEN 0 AND 99999999.99
      AND recuperada = round(recuperada,2) AND perdida = round(perdida,2)) THEN
    RAISE EXCEPTION 'Argumentos de operación inválidos.' USING ERRCODE = '22023';
  END IF;

  -- Misma clave por actor que confirmación. Luego producto, acuerdo, pedido y reserva.
  PERFORM pg_advisory_xact_lock(hashtextextended('agro:ped01:' || actor || ':' || p_clave,0));
  SELECT * INTO pedido FROM public.pedidos WHERE id_pedido = p_pedido AND id_negociacion IS NOT NULL
    AND actor IN (id_comprador,id_productor);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pedido no autorizado.' USING ERRCODE = '42501';
  END IF;
  argumentos := jsonb_build_array(p_pedido,p_accion,p_revision,motivo,p_categoria,recuperada,perdida);
  SELECT * INTO previo FROM private.recibos_pedido WHERE id_actor = actor AND clave_operacion = p_clave;
  IF FOUND THEN
    IF previo.argumentos IS DISTINCT FROM argumentos THEN
      RAISE EXCEPTION 'Clave de operación incompatible.' USING ERRCODE = '23505';
    END IF;
    RETURN previo.recibo;
  END IF;
  SELECT * INTO STRICT reserva FROM private.reservas_pedido WHERE id_pedido = p_pedido;
  SELECT * INTO STRICT producto FROM public.productos WHERE id_producto = reserva.id_producto FOR UPDATE;
  PERFORM 1 FROM private.negociaciones_comerciales WHERE id_negociacion = pedido.id_negociacion FOR UPDATE;
  SELECT * INTO STRICT pedido FROM public.pedidos WHERE id_pedido = p_pedido FOR UPDATE;
  SELECT * INTO STRICT reserva FROM private.reservas_pedido WHERE id_pedido = p_pedido FOR UPDATE;
  SELECT * INTO STRICT detalle FROM public.detalles_pedido WHERE id_detalle = reserva.id_detalle;
  IF actor NOT IN (pedido.id_comprador,pedido.id_productor) OR reserva.id_producto <> producto.id_producto THEN
    RAISE EXCEPTION 'Pedido no autorizado.' USING ERRCODE = '42501';
  END IF;

  productor := actor = pedido.id_productor;
  nuevo := pedido.estado_pedido;
  revision := coalesce(pedido.revision_ciclo,0);
  despacho := pedido.despachado_en;
  autorizada := pedido.cancelacion_autorizada_en;
  etapa_previa := pedido.etapa_previa_incidencia;
  IF (p_accion IN ('preparar','despachar','reanudar','conciliar_cancelacion') AND NOT productor)
    OR (p_accion IN ('confirmar_recepcion','autorizar_cancelacion') AND productor) THEN
    RAISE EXCEPTION 'Acción no autorizada para este participante.' USING ERRCODE = '42501';
  END IF;
  IF revision <> p_revision THEN
    RAISE EXCEPTION 'La revisión del pedido cambió.' USING ERRCODE = '40001';
  END IF;
  comprometido := private.ped01_comprometido(reserva.id_producto,reserva.id_reserva);
  IF comprometido <= 0 THEN
    RAISE EXCEPTION 'El pedido no tiene reserva pendiente.' USING ERRCODE = '23514';
  END IF;

  -- El despacho persiste durante incidencias y solicitudes de cancelación.
  CASE p_accion
    WHEN 'preparar' THEN
      IF nuevo = 'confirmado' THEN nuevo := 'en_preparacion'; ELSE nuevo := NULL; END IF;
    WHEN 'despachar' THEN
      IF nuevo = 'en_preparacion' THEN
        nuevo := 'en_entrega';
        despacho := clock_timestamp();
      ELSE nuevo := NULL; END IF;
    WHEN 'confirmar_recepcion' THEN
      IF nuevo = 'en_entrega' AND comprometido = detalle.cantidad_solicitada THEN
        nuevo := 'entregado';
        entregada := comprometido;
      ELSE nuevo := NULL; END IF;
    WHEN 'reportar_incidencia' THEN
      IF nuevo IN ('confirmado','en_preparacion','en_entrega') AND p_categoria IN
        ('transporte','via_cerrada','clima','dano_producto','comprador_no_disponible','otro') THEN
        etapa_previa := nuevo;
        nuevo := 'con_incidencia';
      ELSE nuevo := NULL; END IF;
    WHEN 'reanudar' THEN
      IF nuevo = 'con_incidencia' AND comprometido = detalle.cantidad_solicitada THEN
        nuevo := etapa_previa;
        etapa_previa := NULL;
      ELSE nuevo := NULL; END IF;
    WHEN 'solicitar_cancelacion' THEN
      IF nuevo IN ('confirmado','en_preparacion','en_entrega','con_incidencia') THEN
        nuevo := 'cancelacion_solicitada';
        etapa_previa := NULL;
        IF NOT productor THEN autorizada := clock_timestamp(); END IF;
      ELSE nuevo := NULL; END IF;
    WHEN 'autorizar_cancelacion' THEN
      IF nuevo = 'cancelacion_solicitada' AND despacho IS NOT NULL AND autorizada IS NULL THEN
        autorizada := clock_timestamp();
      ELSE nuevo := NULL; END IF;
    WHEN 'conciliar_cancelacion' THEN
      IF nuevo <> 'cancelacion_solicitada' OR (despacho IS NOT NULL AND autorizada IS NULL)
        OR recuperada + perdida NOT BETWEEN 0.01 AND comprometido
        OR (detalle.unidad_pactada = 'unidad'
          AND (recuperada <> trunc(recuperada) OR perdida <> trunc(perdida))) THEN
        nuevo := NULL;
      ELSIF recuperada + perdida = comprometido THEN
        nuevo := 'cancelado';
      END IF;
  END CASE;
  IF nuevo IS NULL THEN
    RAISE EXCEPTION 'Transición o conciliación no permitida.' USING ERRCODE = '23514';
  END IF;

  revision := revision + 1;
  INSERT INTO private.eventos_pedido (id_pedido,id_reserva,revision,id_actor,clave_operacion,
    accion,estado_anterior,estado_nuevo,categoria_incidencia,motivo)
  VALUES (p_pedido,reserva.id_reserva,revision,actor,p_clave,p_accion,pedido.estado_pedido,nuevo,
    p_categoria,motivo) RETURNING id_evento INTO evento;

  -- Liberar solo recuperación apta. Entrega y pérdida consumen exclusivamente comprometido.
  IF recuperada + perdida + entregada > 0 THEN
    SELECT * INTO STRICT ultimo FROM public.movimientos_inventario
      WHERE id_producto = reserva.id_producto ORDER BY id_movimiento DESC LIMIT 1;
    libre := ultimo.saldo_posterior;
    IF libre IS DISTINCT FROM producto.cantidad_disponible OR ultimo.unidad_medida <> detalle.unidad_pactada THEN
      RAISE EXCEPTION 'Se requiere inventario conciliado.' USING ERRCODE = '23514';
    END IF;
    IF perdida + entregada > 0 THEN
      INSERT INTO public.movimientos_inventario (id_producto,id_reserva,id_evento_pedido,tipo,unidad_medida,
        cantidad,saldo_anterior,saldo_posterior,id_responsable,motivo,clave_operacion)
      VALUES (reserva.id_producto,reserva.id_reserva,evento,
        CASE WHEN entregada > 0 THEN 'entrega_reserva' ELSE 'perdida_reservada' END,
        detalle.unidad_pactada,perdida + entregada,libre,libre,actor,
        coalesce(motivo,'Recepción completa confirmada'),gen_random_uuid());
    END IF;
    IF recuperada > 0 THEN
      INSERT INTO public.movimientos_inventario (id_producto,id_reserva,id_evento_pedido,tipo,unidad_medida,
        cantidad,saldo_anterior,saldo_posterior,id_responsable,motivo,clave_operacion)
      VALUES (reserva.id_producto,reserva.id_reserva,evento,'liberacion_reserva',detalle.unidad_pactada,
        recuperada,libre,libre + recuperada,actor,motivo,gen_random_uuid());
      UPDATE public.productos SET cantidad_disponible = libre + recuperada WHERE id_producto = reserva.id_producto;
    END IF;
  END IF;
  UPDATE public.pedidos SET estado_pedido = nuevo, revision_ciclo = revision, despachado_en = despacho,
    etapa_previa_incidencia = etapa_previa, cancelacion_autorizada_en = autorizada WHERE id_pedido = p_pedido;
  recibo := jsonb_build_object('id_pedido',p_pedido,'id_evento',evento,'estado',nuevo,'revision',revision,
    'comprometido',comprometido - recuperada - perdida - entregada);
  INSERT INTO private.recibos_pedido (id_actor,clave_operacion,id_pedido,argumentos,recibo)
    VALUES (actor,p_clave,p_pedido,argumentos,recibo);
  INSERT INTO public.neg01_actualizaciones AS a (id_conversacion) VALUES (pedido.id_conversacion)
    ON CONFLICT (id_conversacion) DO UPDATE SET revision = a.revision + 1;
  RETURN recibo;
END;
$fn$;

-- La proyección V2 continúa ocultando identificadores privados del libro.
CREATE OR REPLACE FUNCTION public.agro_listar_movimientos_inventario_v2(
  p_producto uuid,p_tipos text[] DEFAULT NULL,p_desde timestamptz DEFAULT NULL,
  p_hasta timestamptz DEFAULT NULL,p_antes_de bigint DEFAULT NULL,p_limite integer DEFAULT 25
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
DECLARE
  tipos constant text[] := ARRAY['apertura','entrada','ajuste_positivo','ajuste_negativo','perdida',
    'regularizacion_cosecha','destino_organico','venta_externa','correccion_venta_externa',
    'reserva','liberacion_reserva','entrega_reserva','perdida_reservada'];
  resultado jsonb;
BEGIN
  PERFORM private.agro_venta_externa_autorizar(p_producto);
  IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_antes_de <= 0
    OR NOT isfinite(p_desde) OR NOT isfinite(p_hasta) OR p_desde >= p_hasta
    OR (p_tipos IS NOT NULL AND (cardinality(p_tipos) NOT BETWEEN 1 AND 13 OR NOT (p_tipos <@ tipos))) THEN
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
      (to_jsonb(m) - ARRAY['id_producto','id_responsable','clave_operacion','id_reserva','id_evento_pedido'])
        || jsonb_build_object('id_movimiento',m.id_movimiento::text)
    ELSE private.agro_venta_externa_detalle(m,v) END ORDER BY m.id_movimiento DESC),'[]'::jsonb),
    'cursor',CASE WHEN (SELECT count(*) FROM ventana) > p_limite THEN min(m.id_movimiento)::text END)
    INTO resultado FROM pagina ids JOIN public.movimientos_inventario m USING (id_movimiento)
    LEFT JOIN private.ventas_externas v USING (id_movimiento);
  RETURN resultado;
END;
$fn$;

-- Las escrituras solo se exponen por la RPC, incluidas las vías de herencia.
REVOKE ALL ON private.eventos_pedido FROM PUBLIC,anon,authenticated,authenticator,service_role,agro_direct_sale_executor;
REVOKE ALL ON FUNCTION public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)
  FROM PUBLIC,anon,authenticated,authenticator,service_role,agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)
  TO authenticated;
DO $acl$
DECLARE
  firma constant regprocedure := 'public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)'::regprocedure;
BEGIN
  IF EXISTS (
    SELECT FROM pg_roles c JOIN pg_roles d ON c.oid = d.oid OR pg_has_role(c.oid,d.oid,'SET')
    WHERE c.rolname IN ('anon','authenticated','authenticator','service_role','agro_direct_sale_executor')
      AND (has_table_privilege(d.oid,'private.eventos_pedido',
          'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        OR has_any_column_privilege(d.oid,'private.eventos_pedido','SELECT,INSERT,UPDATE,REFERENCES')
        OR has_function_privilege(d.oid,firma,'EXECUTE WITH GRANT OPTION')
        OR (has_function_privilege(d.oid,firma,'EXECUTE') AND NOT
          (d.rolname = 'authenticated' AND c.rolname IN ('authenticated','authenticator'))))
  ) THEN
    RAISE EXCEPTION 'Privilegios incompatibles con el ciclo de pedidos.' USING ERRCODE = '42501';
  END IF;
END;
$acl$;

COMMIT;
