-- FASE-07.1 | Solo lectura. Requiere visibilidad de auditoría de FASE-02, HAB, PED y Cron.
-- Sin llamadas de negocio, comandos de Cron, mensajes, claves, UUID ni datos de usuarios.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

-- A. Si falta una dependencia de B, ejecutar solo A dentro de los mismos límites.
WITH objetos AS (
  SELECT c.oid,n.nspname||'.'||c.relname objeto,c.relrowsecurity,c.relforcerowsecurity
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname IN ('public','private','cron') AND c.relkind IN ('r','p','v')
    AND c.relname ~ '(^productos$|referencia|tipo_producto|producto_tipo|categorias_agricolas|fase|cosecha|periodo|reservas_pedido|movimientos_inventario|operaciones_comerciales|^job$)'
), informe AS (
  SELECT 'tabla' bloque,o.objeto,jsonb_build_object('rls',relrowsecurity,'forzada',relforcerowsecurity,
    'columnas',(SELECT jsonb_object_agg(attname,format_type(atttypid,atttypmod))
      FROM pg_attribute WHERE attrelid=o.oid AND attnum>0 AND NOT attisdropped),
    'restricciones',ARRAY(SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid=o.oid),
    'indices',ARRAY(SELECT indexrelid::regclass::text FROM pg_index WHERE indrelid=o.oid AND indisvalid),
    'triggers',ARRAY(SELECT tgname||' / '||tgenabled::text||' / '||tgfoid::regprocedure::text
      FROM pg_trigger WHERE tgrelid=o.oid AND NOT tgisinternal)) detalle FROM objetos o
  UNION ALL
  SELECT 'acl',o.objeto,jsonb_build_object('rol',r.rolname,'tabla',
    ARRAY(SELECT x FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE']) x
      WHERE has_table_privilege(r.oid,o.oid,x)),
    'edicion_columnas',ARRAY(SELECT attname FROM pg_attribute WHERE attrelid=o.oid AND attnum>0
      AND NOT attisdropped AND has_column_privilege(r.oid,o.oid,attnum,'UPDATE')))
  FROM objetos o CROSS JOIN pg_roles r WHERE r.rolname IN ('anon','authenticated')
  UNION ALL
  SELECT 'rls',o.objeto,jsonb_build_object('politica',p.policyname,'roles',p.roles,
    'accion',p.cmd,'modo',p.permissive,'filtro',p.qual,'control',p.with_check)
  FROM objetos o JOIN pg_policies p ON o.objeto=p.schemaname||'.'||p.tablename
  UNION ALL
  SELECT 'rpc',n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')',
    jsonb_build_object('retorno',pg_get_function_result(p.oid),'definer',p.prosecdef,
      'uso_auth',has_schema_privilege('authenticated',n.oid,'USAGE'),
      'auth',has_function_privilege('authenticated',p.oid,'EXECUTE'),
      'anon',has_function_privilege('anon',p.oid,'EXECUTE'),
      'referencias',ARRAY(SELECT x FROM unnest(ARRAY['fecha_transicion','fecha_real_cosecha',
        'real_confirmada','dias_revision_organica','id_tipo','id_historial','id_regla','has_role',
        'auth.uid','ped01_comprometido','historial_fases_producto']) x WHERE strpos(lower(p.prosrc),x)>0))
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','private') AND p.prokind='f'
    AND (p.proname ~ '(fase|periodo|cosecha|referencia|tipo_producto|pasar_a|inventario|reserva|venta_externa|confirmar_pedido)'
      OR p.oid IN (SELECT tgfoid FROM pg_trigger JOIN objetos ON tgrelid=objetos.oid WHERE NOT tgisinternal))
)
SELECT * FROM informe ORDER BY 1,2;

-- B. Comparación diagnóstica por día civil. No sustituye los bloqueos del evaluador.
WITH reloj AS (SELECT (statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date hoy),
hist AS (
  SELECT h.id_producto,h.id_historial,h.id_fase_nueva,
    CASE WHEN pg_typeof(h.fecha_transicion)='timestamp without time zone'::regtype
      THEN h.fecha_transicion::timestamp AT TIME ZONE 'UTC'
      ELSE h.fecha_transicion::timestamptz END instante,
    count(*) OVER (PARTITION BY id_producto,fecha_transicion) empates,
    count(*) OVER (PARTITION BY id_producto) eventos,
    row_number() OVER w orden,lead(id_fase_nueva) OVER w anterior
  FROM public.historial_fases_producto h
  WINDOW w AS (PARTITION BY id_producto ORDER BY fecha_transicion DESC NULLS FIRST,id_historial DESC)
), base AS (
  SELECT p.id_producto,p.estado_publicacion,lower(btrim(f.nombre_fase)) fase,hoy,
    p.fecha_estimada_cosecha::date estimada,c.fecha_real_cosecha real_cosecha,
    (h.instante AT TIME ZONE 'America/Guayaquil')::date ingreso,h.eventos,h.id_historial,
    CASE WHEN h.id_historial IS NULL THEN 'ausente'
      WHEN h.instante IS NULL OR NOT isfinite(h.instante) THEN 'fecha_invalida'
      WHEN h.instante>statement_timestamp() THEN 'futuro'
      WHEN h.empates<>1 THEN 'empate'
      WHEN h.id_fase_nueva IS DISTINCT FROM p.id_fase_actual THEN 'fase_distinta'
      WHEN h.anterior=h.id_fase_nueva THEN 'fase_repetida'
      ELSE 'candidato' END evidencia,
    r.id_regla,CASE WHEN r.id_producto IS NOT NULL THEN 'publicacion'
      WHEN r.id_categoria IS NOT NULL THEN 'categoria' ELSE 'sin_regla' END origen,
    CASE lower(btrim(f.nombre_fase)) WHEN 'venta directa' THEN r.dias_alternativos
      WHEN 'canales alternativos' THEN r.dias_revision_organica END umbral_actual,
    CASE lower(btrim(f.nombre_fase)) WHEN 'venta directa' THEN r.dias_alternativos
      WHEN 'canales alternativos' THEN r.dias_revision_organica-r.dias_alternativos END duracion
  FROM public.productos p CROSS JOIN reloj
  LEFT JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
  LEFT JOIN hist h ON h.id_producto=p.id_producto AND h.orden=1
  LEFT JOIN private.fase021_cosechas c ON c.id_producto=p.id_producto AND c.confirmado_por=p.id_productor
  LEFT JOIN LATERAL (SELECT v.* FROM private.fase021_reglas v
    WHERE v.vigente_desde<=hoy AND (v.id_producto=p.id_producto OR v.id_categoria=p.id_categoria)
      AND lower(btrim(f.nombre_fase)) IN ('venta directa','canales alternativos')
    ORDER BY (v.id_producto IS NOT NULL) DESC,v.vigente_desde DESC LIMIT 1) r ON true
), comparacion AS (
  SELECT b.*,CASE WHEN evidencia='candidato' AND duracion IS NOT NULL AND isfinite(real_cosecha)
    AND real_cosecha<=hoy THEN hoy-real_cosecha>=umbral_actual END antes,
    CASE WHEN evidencia='candidato' AND duracion IS NOT NULL THEN hoy-ingreso>=duracion END despues
  FROM base b
), resultados AS (
  SELECT '01_base' bloque,jsonb_build_object('hoy_ec',hoy,'productos',(SELECT count(*) FROM base),
    'historial',(SELECT count(*) FROM hist),'reglas',(SELECT count(*) FROM private.fase021_reglas),
    'referencias',(SELECT count(*) FROM public.productos_referencia),
    'alias',(SELECT count(*) FROM public.alias_producto_referencia),
    'cosechas_corregidas',(SELECT count(*) FROM private.fase021_cosechas WHERE revision>1),
    'recibos_correccion',(SELECT count(*) FROM private.fase022_operaciones WHERE operacion='cosecha' AND anterior IS NOT NULL),
    'programador',to_regclass('cron.job') IS NOT NULL) detalle FROM reloj
  UNION ALL SELECT '02_fases',jsonb_build_object('fase',fase,'evidencia',evidencia,'origen',origen,
    'total',count(*),'ocultos',count(*) FILTER(WHERE estado_publicacion IS NOT TRUE),
    'venta_unico_evento',count(*) FILTER(WHERE fase='venta directa' AND eventos=1),
    'sin_estimada',count(*) FILTER(WHERE estimada IS NULL),'sin_real',count(*) FILTER(WHERE real_cosecha IS NULL),
    'real_futura',count(*) FILTER(WHERE real_cosecha>hoy),
    'real_posterior_ingreso',count(*) FILTER(WHERE fase IN ('venta directa','canales alternativos') AND real_cosecha>ingreso),
    'ambos',count(*) FILTER(WHERE antes AND despues),'solo_actual',count(*) FILTER(WHERE antes AND NOT despues),
    'solo_nuevo',count(*) FILTER(WHERE NOT antes AND despues),
    'ninguno',count(*) FILTER(WHERE NOT antes AND NOT despues),
    'no_comparables',count(*) FILTER(WHERE antes IS NULL OR despues IS NULL))
  FROM comparacion GROUP BY fase,evidencia,origen
  UNION ALL SELECT '03_reglas',jsonb_build_object('ambito',CASE WHEN id_producto IS NULL THEN 'categoria' ELSE 'publicacion' END,
    'desde',vigente_desde,'futura',vigente_desde>hoy,'directa',dias_alternativos,
    'alternativos',dias_revision_organica-dias_alternativos,'versiones',count(*))
  FROM private.fase021_reglas CROSS JOIN reloj GROUP BY id_producto IS NULL,vigente_desde,hoy,dias_alternativos,dias_revision_organica
  UNION ALL SELECT '04_catalogo',jsonb_build_object('categoria',id_categoria,'estado',estado,'total',count(*),
    'con_variedad',count(*) FILTER(WHERE nullif(btrim(variedad),'') IS NOT NULL),
    'claves_distintas',count(DISTINCT clave_busqueda)) FROM public.productos_referencia GROUP BY id_categoria,estado
  UNION ALL SELECT '05_propuestas',jsonb_build_object('estado',pr.estado,'fase',pr.fase_origen,'total',count(*),
    'otra_regla',count(*) FILTER(WHERE pr.id_regla IS DISTINCT FROM b.id_regla),
    'otro_ciclo',count(*) FILTER(WHERE pr.id_historial_origen IS DISTINCT FROM b.id_historial),
    'espera_vigente',count(*) FILTER(WHERE pr.proxima_evaluacion_en>b.hoy),
    'umbral_nuevo_no_cumplido',count(*) FILTER(WHERE b.despues IS FALSE))
  FROM private.fase023_propuestas pr LEFT JOIN comparacion b USING(id_producto) GROUP BY pr.estado,pr.fase_origen
  UNION ALL SELECT '06_operacion',jsonb_build_object(
    'controles',(SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales),
    'movimientos',(SELECT count(*) FROM public.movimientos_inventario),
    'reservas_abiertas',(SELECT count(*) FROM (SELECT id_reserva FROM public.movimientos_inventario
      WHERE id_reserva IS NOT NULL GROUP BY id_reserva HAVING sum(CASE WHEN tipo='reserva' THEN cantidad ELSE -cantidad END)>0) s),
    'notificaciones',(SELECT count(*) FROM private.fase025_notificaciones),
    'push_habilitado',(SELECT bool_or(habilitado) FROM private.fase025_push_config),
    'evaluacion',(SELECT jsonb_agg(jsonb_build_object('habilitada',habilitada,'cron',cron_expresion,
      'ultimo_estado',ultimo_estado,'fallos',fallos_consecutivos)) FROM private.fase024_configuracion))
  UNION ALL SELECT '07_cola',jsonb_build_object('estado',estado,'total',count(*)) FROM private.fase025_cola_push GROUP BY estado
  UNION ALL SELECT '08_cron',jsonb_build_object('tarea',jobname,'expresion',schedule,'activa',active)
  FROM cron.job WHERE jobname IN ('agro_fase024_evaluacion_periodica','agro_fase025_despacho_push')
)
SELECT * FROM resultados ORDER BY 1,2;
ROLLBACK;
