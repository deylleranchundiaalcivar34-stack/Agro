-- SOLO RECUPERACION MANUAL AUTORIZADA. NO EJECUTAR DURANTE EL DESPLIEGUE.
-- Primero redeplegar send-push_v13 conservando verify_jwt=true.
-- No elimina tablas, funciones, eventos, entregas ni historial.
BEGIN;
SET LOCAL lock_timeout = '5s';
ALTER TABLE private.eventos_negociacion DISABLE TRIGGER chat06_aviso_comercial;
REVOKE EXECUTE ON FUNCTION public.chat06_resolver_aviso(text,uuid) FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.chat06_autorizar_push(uuid,text,uuid),
 public.chat05_autorizar_push_v2(uuid,text,uuid),
 public.chat05_reservar_dispositivo_v2(text,uuid,text),
 public.chat05_finalizar_dispositivo_v2(text,uuid,text,uuid,boolean) FROM service_role;
COMMIT;
