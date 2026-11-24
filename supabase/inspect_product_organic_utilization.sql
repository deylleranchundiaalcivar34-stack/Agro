-- SOLO LECTURA. No invoca la RPC ni lee publicaciones ni usuarios.
SELECT p.oid::regprocedure AS firma,
       pg_get_function_arguments(p.oid) AS parametros,
       pg_get_function_result(p.oid) AS retorno,
       p.prosecdef AS security_definer,
       r.rolname AS propietario,
       p.proconfig AS configuracion,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute,
       pg_get_functiondef(p.oid) AS definicion_instalada
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
JOIN pg_roles r ON r.oid = p.proowner
WHERE n.nspname = 'public' AND p.proname = 'agro_pasar_a_aprovechamiento_organico';

SELECT id_fase, nombre_fase
FROM public.fases_comercializacion
WHERE lower(btrim(nombre_fase)) IN ('canales alternativos', 'aprovechamiento orgánico');

SELECT table_name, column_name, data_type, udt_name, is_nullable
FROM information_schema.columns
WHERE table_schema = 'public' AND (
  (table_name = 'productos' AND column_name IN (
    'id_producto', 'id_productor', 'id_fase_actual', 'cantidad_disponible',
    'precio_unitario', 'unidad_medida', 'estado_publicacion'))
  OR (table_name = 'fases_comercializacion' AND column_name = 'id_fase')
) ORDER BY table_name, ordinal_position;

-- Diagnóstico específico para 42501 durante la RPC orgánica.
SELECT has_column_privilege('agro_direct_sale_executor', 'public.productos',
                            'id_fase_actual', 'UPDATE') AS puede_cambiar_fase,
       has_column_privilege('agro_direct_sale_executor', 'public.productos',
                            'estado_publicacion', 'UPDATE') AS puede_ocultar_publicacion;
