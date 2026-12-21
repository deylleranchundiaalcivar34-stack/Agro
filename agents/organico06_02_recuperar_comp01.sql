-- ORG-06.2 · Solo lectura. Exportar el resultado completo en CSV para revisión privada.
-- No ejecuta las sentencias recuperadas, no invoca RPC de negocio y no cambia controles.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '3s';
SET LOCAL search_path = pg_catalog, pg_temp;

-- Separar la integridad de las primeras 67 del reconocimiento de la versión adicional.
WITH historial AS (
  SELECT version::text AS v, coalesce(name::text,'') AS n
  FROM supabase_migrations.schema_migrations
), firmas AS (
  SELECT count(*) AS total, max(v) AS ultima, count(DISTINCT v) AS distintas,
    count(*) FILTER (WHERE v <= '20261218000005') AS n64,
    md5(string_agg(v||':'||n,'|' ORDER BY v) FILTER (WHERE v <= '20261218000005')) AS h64,
    count(*) FILTER (WHERE v <= '20261219000003') AS n67,
    md5(string_agg(v||':'||n,'|' ORDER BY v) FILTER (WHERE v <= '20261219000003')) AS h67,
    md5(string_agg(v||':'||n,'|' ORDER BY v)) AS h_total,
    count(*) FILTER (WHERE (v,n) IN (
      ('20261219000001','fase073_tipos_agricolas_relojes'),
      ('20261219000002','org03_ofertas_aprovechamiento_organico'),
      ('20261219000003','org04_chat_consultas_organicas'))) AS trio,
    count(*) FILTER (WHERE v='20261220045051' AND n='comp01_contraofertas_versionadas') AS adicional
  FROM historial
), integridad AS (
  SELECT f.*, (n64=64 AND h64='91ed275c37adf1b6e1d72e0c5d36daf1' AND trio=3
    AND n67=67 AND h67='b42fc1eade6c74756dd1d010b783b73d') IS TRUE AS previas_67_ok,
    (total=68 AND distintas=68 AND adicional=1 AND ultima='20261220045051'
    AND h_total='8b262902c2ef9c8b22c898818c83bfdd') IS TRUE AS registro_68_ok
  FROM firmas f
), registro AS (
  -- to_jsonb tolera que el historial no tenga columna statements. No exportar la fila completa.
  SELECT to_jsonb(m)->'statements' AS sentencias
  FROM supabase_migrations.schema_migrations m
  WHERE m.version::text='20261220045051' AND m.name::text='comp01_contraofertas_versionadas'
), fuente AS (
  SELECT CASE jsonb_typeof(sentencias)
    WHEN 'array' THEN sentencias WHEN 'string' THEN jsonb_build_array(sentencias)
    ELSE '[]'::jsonb END AS lista FROM registro
), originales AS (
  SELECT s.orden, s.sql_texto
  FROM fuente f CROSS JOIN LATERAL jsonb_array_elements_text(f.lista)
    WITH ORDINALITY AS s(sql_texto,orden)
),
-- Metadatos actuales para detectar sobrecargas y permisos. No atribuir todo el catálogo a la migración.
rutinas AS (
  SELECT p.oid, n.nspname||'.'||p.proname||'('||oidvectortypes(p.proargtypes)||')' AS firma,
    pg_get_function_arguments(p.oid) AS argumentos,pg_get_function_result(p.oid) AS retorno,
    pg_get_userbyid(p.proowner) AS propietario,p.prosecdef AS definidor,
    has_function_privilege('anon',p.oid,'EXECUTE') AS anon,
    has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated,
    has_function_privilege('service_role',p.oid,'EXECUTE') AS service_role,
    EXISTS (SELECT FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
            WHERE a.grantee=0 AND a.privilege_type='EXECUTE') AS acceso_public,
    encode(sha256(convert_to(replace(p.prosrc,E'\r\n',E'\n'),'UTF8')),'hex') AS sha256_cuerpo
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','private') AND p.prokind='f'
    AND (p.proname ~ '^(comp01_|neg01_)|contraoferta' OR p.proname IN (
      'agro_motivo_confirmacion','agro_contexto_pedido_valido','agro_confirmar_pedido',
      'agro_negociacion_elegible','agro_contexto_consulta','org04_validar','org03_libre','fase021_evaluar'))
), relaciones AS (
  SELECT c.oid,n.nspname||'.'||c.relname AS tabla,c.relrowsecurity AS rls,
    has_table_privilege('anon',c.oid,'INSERT,UPDATE,DELETE') AS escribe_anon,
    has_table_privilege('authenticated',c.oid,'INSERT,UPDATE,DELETE') AS escribe_authenticated,
    (SELECT jsonb_agg(pg_get_triggerdef(t.oid,true)||' ['||t.tgenabled::text||']' ORDER BY t.tgname)
     FROM pg_trigger t WHERE t.tgrelid=c.oid AND NOT t.tgisinternal) AS triggers,
    (SELECT jsonb_agg(pg_get_constraintdef(k.oid,true) ORDER BY k.conname)
     FROM pg_constraint k WHERE k.conrelid=c.oid AND k.contype='c') AS restricciones
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname IN ('private','public') AND c.relkind IN ('r','p')
    AND (c.relname ~ '(^comp01_|contraoferta)' OR c.relname IN ('negociaciones_comerciales',
      'propuestas_comerciales','eventos_negociacion','solicitudes_contacto','pedidos','detalles_pedido','reservas_pedido'))
),
-- No confundir contexto de sala y solicitud. Cero filas no demuestra el rechazo de operaciones futuras.
vinculos AS (
  SELECT count(DISTINCT s.id_solicitud) AS consultas,count(DISTINCT n.id_negociacion) AS negociaciones,
    count(DISTINCT pc.id_propuesta) AS propuestas,count(DISTINCT p.id_pedido) AS pedidos,
    count(DISTINCT r.id_reserva) AS reservas
  FROM public.solicitudes_contacto s
  LEFT JOIN private.negociaciones_comerciales n ON n.id_solicitud=s.id_solicitud
  LEFT JOIN private.propuestas_comerciales pc ON pc.id_negociacion=n.id_negociacion
  LEFT JOIN public.pedidos p ON p.id_negociacion=n.id_negociacion
  LEFT JOIN private.reservas_pedido r ON r.id_pedido=p.id_pedido
  WHERE s.contexto='organico'
), salida AS (
  SELECT '00_REGISTRO' AS bloque, '' AS objeto, 0::bigint AS orden,
    to_jsonb(i)||jsonb_build_object('sentencias',(SELECT count(*) FROM originales),
    'fuente',CASE WHEN NOT EXISTS (SELECT FROM originales WHERE btrim(sql_texto)<>'') THEN 'SIN_DEFINICION'
      WHEN EXISTS (SELECT FROM originales WHERE nullif(btrim(sql_texto),'') IS NULL) THEN 'REVISAR_VACIOS'
      ELSE 'REVISAR_SQL' END) AS detalle FROM integridad i
  UNION ALL SELECT '01_SQL_REGISTRADO','20261220045051',orden,
    jsonb_build_object('sql',sql_texto,'bytes',octet_length(sql_texto),
    'sha256',encode(sha256(convert_to(sql_texto,'UTF8')),'hex')) FROM originales
  UNION ALL SELECT '02_RUTINA',firma,0,to_jsonb(r)-'oid' FROM rutinas r
  UNION ALL SELECT '03_TABLA',tabla,0,to_jsonb(t)-'oid' FROM relaciones t
  UNION ALL SELECT '04_AISLAMIENTO','organico',0,to_jsonb(v)||jsonb_build_object(
    'fase073',(SELECT habilitada FROM private.fase073_control WHERE id),
    'org03',(SELECT habilitada FROM private.org03_control WHERE id),
    'comercio',(SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales))
    FROM vinculos v
)
SELECT bloque,objeto,orden,detalle FROM salida ORDER BY bloque,orden,objeto;
ROLLBACK;
