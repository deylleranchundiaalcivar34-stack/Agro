-- SOLO RECUPERACION AUTORIZADA. Redesplegar antes calculate-route_v8 con JWT.
-- Conserva contadores, tablas y versiones del historial.
BEGIN;
REVOKE EXECUTE ON FUNCTION public.ors01_reservar_consulta(uuid) FROM service_role;
COMMIT;
