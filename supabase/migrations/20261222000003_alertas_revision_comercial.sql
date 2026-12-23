-- ETAPA 4: avisos internos y contexto autorizado. No modifica plazos ni transiciones.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $$ BEGIN
  IF to_regclass('private.comercial_plazos_publicacion') IS NULL
    OR to_regclass('private.fase025_notificaciones') IS NULL THEN
    RAISE EXCEPTION 'Se requieren ETAPA 2 y FASE-02.5';
  END IF;
END $$;

CREATE FUNCTION private.comercial_sumar_dias(d date, dias integer)
RETURNS date LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
BEGIN RETURN d+dias;
EXCEPTION WHEN datetime_field_overflow OR numeric_value_out_of_range THEN RETURN NULL;
END $$;

CREATE FUNCTION private.comercial_revision(p public.productos, d date)
RETURNS TABLE (fase text, historial uuid, fecha date, duracion integer, restantes integer, accion text)
LANGUAGE sql STABLE SET search_path = '' AS $$
  WITH reloj AS (
    SELECT r.*, CASE WHEN r.fase = 'preventa' AND isfinite(p.fecha_estimada_cosecha::date)
        THEN p.fecha_estimada_cosecha::date
      WHEN r.fase IN ('venta directa','canales alternativos') AND r.duracion IS NOT NULL
        THEN private.comercial_sumar_dias(r.ingreso,r.duracion) END AS fecha_objetivo
    FROM private.fase073_reloj(p,d) r
  )
  SELECT r.fase, r.id_historial, CASE WHEN r.error_historial IS NULL THEN r.fecha_objetivo END,
    CASE WHEN r.fase = 'preventa' THEN r.fecha_objetivo-r.ingreso ELSE r.duracion END,
    CASE WHEN r.error_historial IS NULL THEN r.fecha_objetivo-d END,
    CASE r.fase
      WHEN 'preventa' THEN 'Prepara la cosecha y confirma su disponibilidad real antes de cambiar de fase.'
      WHEN 'venta directa' THEN 'Revisa la comercialización y los compromisos del lote antes de decidir la siguiente fase.'
      WHEN 'canales alternativos' THEN 'Evalúa otros aprovechamientos y verifica su aptitud con asesoría antes de decidir.'
      ELSE 'Consulta alternativas de gestión responsable; no se anuncia aptitud para consumo.' END
  FROM reloj r
$$;

CREATE TABLE private.comercial_avisos_anticipados (
  producto uuid NOT NULL REFERENCES public.productos(id_producto) ON DELETE CASCADE,
  historial uuid NOT NULL,
  fecha_revision date NOT NULL CHECK (isfinite(fecha_revision)),
  anticipacion integer NOT NULL CHECK (anticipacion IN (3,1)),
  alerta uuid UNIQUE REFERENCES public.alertas_notificaciones(id_notificacion) ON DELETE SET NULL,
  creado_en timestamptz NOT NULL DEFAULT statement_timestamp(),
  PRIMARY KEY (producto,historial,fecha_revision,anticipacion)
);
ALTER TABLE private.comercial_avisos_anticipados ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.comercial_avisos_anticipados
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;

CREATE FUNCTION private.comercial_avisar_revision(d date, productor uuid, despues uuid, limite integer)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = '' AS $$
DECLARE lote record; revision record; creado uuid; v_alerta uuid;
BEGIN
  IF (SELECT habilitada FROM private.fase073_control WHERE id IS TRUE) IS DISTINCT FROM true THEN RETURN; END IF;
  FOR lote IN SELECT p FROM public.productos p
    JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
    WHERE lower(btrim(f.nombre_fase)) IN ('preventa','venta directa','canales alternativos')
      AND (productor IS NULL OR p.id_productor=productor)
      AND (despues IS NULL OR p.id_producto>despues)
    ORDER BY p.id_producto LIMIT limite FOR UPDATE OF p SKIP LOCKED
  LOOP
    IF (lote.p).estado_publicacion IS NOT TRUE THEN CONTINUE; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
      WHERE u.id_usuario=(lote.p).id_productor AND t.nombre_tipo='producer') THEN CONTINUE; END IF;
    SELECT * INTO revision FROM private.comercial_revision(lote.p,d);
    -- No emitir al ingresar: el plazo debe ser mayor que la anticipación.
    IF revision.historial IS NULL OR revision.restantes IS NULL OR revision.restantes NOT IN (3,1)
       OR revision.duracion IS NULL OR revision.duracion<=revision.restantes THEN CONTINUE; END IF;
    creado := NULL;
    INSERT INTO private.comercial_avisos_anticipados(producto,historial,fecha_revision,anticipacion)
    VALUES ((lote.p).id_producto,revision.historial,revision.fecha,revision.restantes)
    ON CONFLICT DO NOTHING RETURNING producto INTO creado;
    IF creado IS NULL THEN CONTINUE; END IF;
    INSERT INTO public.alertas_notificaciones
      (id_usuario_receptor,titulo,mensaje_cuerpo,referencia_tipo,referencia_id)
    VALUES ((lote.p).id_productor,'Próxima revisión comercial',
      format('%s · %s: revisión prevista el %s. Aviso del %s, con %s día(s) de anticipación. %s No es fecha de caducidad.',
        left((lote.p).nombre_producto,120),revision.fase,to_char(revision.fecha,'DD/MM/YYYY'),
        to_char(d,'DD/MM/YYYY'),revision.restantes,revision.accion),
      'revision_comercial',(lote.p).id_producto)
    RETURNING id_notificacion INTO v_alerta;
    UPDATE private.comercial_avisos_anticipados SET alerta=v_alerta
      WHERE producto=(lote.p).id_producto AND historial=revision.historial
        AND fecha_revision=revision.fecha AND anticipacion=revision.restantes;
  END LOOP;
END $$;

-- Conservar el resultado, paginación y reglas del motor original. Sin otro cron.
DO $motor$
DECLARE original text; copia text;
BEGIN
  original := pg_get_functiondef('private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text)'::regprocedure);
  copia := replace(original,'CREATE OR REPLACE FUNCTION private.fase023_sincronizar_propuestas(',
    'CREATE FUNCTION private.fase023_sincronizar_sin_anticipados(');
  IF copia = original THEN RAISE EXCEPTION 'No se pudo conservar el motor instalado'; END IF;
  EXECUTE copia;
END;
$motor$;
-- Conservar también el OID para las dependencias y sesiones existentes.
CREATE OR REPLACE FUNCTION private.fase023_sincronizar_propuestas(
  p_fecha date, p_productor uuid DEFAULT NULL, p_despues uuid DEFAULT NULL,
  p_limite integer DEFAULT 100, p_generado_por text DEFAULT 'evaluador'
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = '' AS $$
DECLARE resultado jsonb;
BEGIN
  resultado := private.fase023_sincronizar_sin_anticipados(p_fecha,p_productor,p_despues,p_limite,p_generado_por);
  PERFORM private.comercial_avisar_revision(p_fecha,p_productor,p_despues,p_limite);
  RETURN resultado;
END $$;

CREATE FUNCTION public.agro_contexto_revision_comercial(p_producto uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE producto public.productos%ROWTYPE; revision record; categoria text; fase text;
BEGIN
  IF auth.uid() IS NULL OR private.has_role('producer') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Solo productor' USING ERRCODE='42501';
  END IF;
  SELECT * INTO producto FROM public.productos
    WHERE id_producto=p_producto AND id_productor=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'Publicación no autorizada' USING ERRCODE='42501'; END IF;
  PERFORM private.fase073_requerir_activa();
  SELECT nombre_categoria INTO categoria FROM public.categorias_agricolas WHERE id_categoria=producto.id_categoria;
  SELECT lower(btrim(nombre_fase)) INTO fase FROM public.fases_comercializacion WHERE id_fase=producto.id_fase_actual;
  IF fase NOT IN ('preventa','venta directa','canales alternativos','aprovechamiento orgánico') THEN
    RAISE EXCEPTION 'Fase sin orientación disponible' USING ERRCODE='22023';
  END IF;
  SELECT * INTO revision FROM private.comercial_revision(producto,
    (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date);
  RETURN jsonb_build_object('nombre',left(producto.nombre_producto,120),'categoria',left(categoria,120),
    'fase',fase,'fecha_revision',revision.fecha,'dias_restantes',revision.restantes,
    'plazo_dias',revision.duracion,'proxima_accion',revision.accion);
END $$;

REVOKE ALL ON FUNCTION private.comercial_sumar_dias(date,integer),
  private.comercial_revision(public.productos,date),
  private.comercial_avisar_revision(date,uuid,uuid,integer),
  private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text),
  private.fase023_sincronizar_sin_anticipados(date,uuid,uuid,integer,text),
  public.agro_contexto_revision_comercial(uuid)
  FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor;
GRANT EXECUTE ON FUNCTION public.agro_contexto_revision_comercial(uuid) TO authenticated;
COMMIT;
