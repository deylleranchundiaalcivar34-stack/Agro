-- ESCRITURA REVERSIBLE. Usar únicamente en Supabase de pruebas, tras instalar
-- la migración y revisar que los triggers no tengan efectos externos.
-- Completar las cuatro variables con UUID de cuentas de prueba distintas.
-- Ejecutar como operador con SET ROLE autorizado. Los claims son simulados.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

-- SET LOCAL agro.prueba_comprador = '<uuid QA>';
-- SET LOCAL agro.prueba_productor = '<uuid QA>';
-- SET LOCAL agro.prueba_admin_a = '<uuid QA>';
-- SET LOCAL agro.prueba_admin_b = '<uuid QA>';

-- Registra grupos de comprobaciones en una sola salida, sin UUID ni mensajes del servidor.
DO $$
DECLARE
  comprador uuid;
  productor uuid;
  admin_a uuid;
  admin_b uuid;
  actor uuid;
  tipo integer;
  destino text;
  perfil jsonb;
  caso text;
BEGIN
  PERFORM set_config('agro.resultado_authenticated', 'OMITIDA: falta preparación', true);
  PERFORM set_config('agro.resultado_anon', 'OMITIDA: falta preparación', true);
  BEGIN
    comprador := nullif(current_setting('agro.prueba_comprador', true), '')::uuid;
    productor := nullif(current_setting('agro.prueba_productor', true), '')::uuid;
    admin_a := nullif(current_setting('agro.prueba_admin_a', true), '')::uuid;
    admin_b := nullif(current_setting('agro.prueba_admin_b', true), '')::uuid;
    IF (
      SELECT count(*) FROM public.usuarios
      WHERE (id_usuario, id_tipo_usuario) IN
        ((comprador, 2), (productor, 1), (admin_a, 3), (admin_b, 3))
    ) <> 4 THEN
      PERFORM set_config('agro.resultado_preparacion', 'OMITIDA: se requieren cuatro cuentas QA distintas con sus tipos esperados', true);
      RETURN;
    END IF;
    PERFORM set_config('agro.resultado_preparacion', 'APROBADA', true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('agro.resultado_preparacion', 'FALLIDA: ' || SQLSTATE, true);
    RETURN;
  END;

  IF NOT pg_has_role(current_user, 'authenticated', 'SET') THEN
    PERFORM set_config('agro.resultado_authenticated', 'OMITIDA: sin SET ROLE authenticated', true);
  ELSE
  BEGIN
  caso := 'asumir rol';
  SET LOCAL ROLE authenticated;
  FOREACH actor IN ARRAY ARRAY[comprador, productor, admin_a, admin_b] LOOP
    caso := 'identidad simulada y guardado propio';
    PERFORM set_config('request.jwt.claim.sub', actor::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object(
      'sub', actor, 'role', 'authenticated'
    )::text, true);
    UPDATE public.usuarios SET nombres = nombres, apellidos = apellidos, nombre_empresa = nombre_empresa
      WHERE id_usuario = actor RETURNING id_tipo_usuario INTO STRICT tipo;
    IF tipo <> (CASE WHEN actor = comprador THEN 2 WHEN actor = productor THEN 1 ELSE 3 END) THEN
      RAISE EXCEPTION 'El guardado del perfil alteró su tipo';
    END IF;
    caso := 'guardado ajeno';
    UPDATE public.usuarios SET nombres = nombres
      WHERE id_usuario = CASE WHEN actor = admin_b THEN admin_a ELSE admin_b END;
    IF FOUND THEN
      RAISE EXCEPTION 'Se permitió actualizar un perfil ajeno';
    END IF;

    caso := 'UPDATE directo del tipo';
    BEGIN
      UPDATE public.usuarios SET id_tipo_usuario = 2 WHERE id_usuario = actor;
      RAISE EXCEPTION 'Se permitió UPDATE directo del tipo';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    caso := 'asignación de administrador';
    BEGIN
      PERFORM public.agro_cambiar_tipo_propio('admin');
      RAISE EXCEPTION 'Se permitió asignar admin';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    caso := 'transición según tipo persistido';
    IF tipo = 3 THEN
      FOREACH destino IN ARRAY ARRAY['buyer', 'producer'] LOOP
        BEGIN
          PERFORM public.agro_cambiar_tipo_propio(destino);
          RAISE EXCEPTION 'Se permitió degradar admin';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
      END LOOP;
    ELSE
      destino := CASE WHEN tipo = 1 THEN 'buyer' ELSE 'producer' END;
      perfil := public.agro_cambiar_tipo_propio(destino);
      IF (perfil->>'id_usuario')::uuid IS DISTINCT FROM actor
          OR perfil#>>'{tipos_usuario,nombre_tipo}' IS DISTINCT FROM destino THEN
        RAISE EXCEPTION 'La RPC no devolvió el perfil esperado';
      END IF;
    END IF;
  END LOOP;
  RESET ROLE;
  PERFORM set_config('agro.resultado_authenticated', 'APROBADA', true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('agro.resultado_authenticated', 'FALLIDA: ' || caso || ' (' || SQLSTATE || ')', true);
  END;
  END IF;

  IF NOT pg_has_role(current_user, 'anon', 'SET') THEN
    PERFORM set_config('agro.resultado_anon', 'OMITIDA: sin SET ROLE anon', true);
  ELSE
  BEGIN
  SET LOCAL ROLE anon;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  IF has_function_privilege(current_user, 'public.agro_cambiar_tipo_propio(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Anónimo conserva EXECUTE efectivo';
  END IF;
  BEGIN
    PERFORM public.agro_cambiar_tipo_propio('buyer');
    RAISE EXCEPTION 'Se permitió ejecutar la RPC a anon';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;
  PERFORM set_config('agro.resultado_anon', 'APROBADA', true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('agro.resultado_anon', 'FALLIDA: ' || SQLSTATE, true);
  END;
  END IF;
END;
$$;

-- Exportar este resultado y comprobar el cierre de la transacción aparte.
SELECT grupo, resultado
FROM (VALUES
  (1, 'Preparación QA', current_setting('agro.resultado_preparacion')),
  (2, 'Perfil propio, aislamiento y transiciones', current_setting('agro.resultado_authenticated')),
  (3, 'Ejecución anónima', current_setting('agro.resultado_anon'))
) AS evidencia(orden, grupo, resultado)
ORDER BY orden;
ROLLBACK;
