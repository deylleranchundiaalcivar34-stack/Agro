-- FASE-04.2.2 · Propuesta independiente de endurecimiento de privilegios en public.alertas_notificaciones.
-- NO forma parte de las 5 migraciones formales ya validadas (20261218000001..000005).
-- Ejecutar únicamente por separado si se autoriza retirar privilegios redundantes hoy bloqueados por RLS.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';

DO $preflight$
BEGIN
  IF pg_catalog.to_regclass('public.alertas_notificaciones') IS NULL THEN
    RAISE EXCEPTION 'Falta public.alertas_notificaciones.' USING ERRCODE = '55000';
  END IF;
END;
$preflight$;

-- Revocar privilegios de tabla excesivos heredados sobre anon, authenticated y PUBLIC.
REVOKE ALL ON TABLE public.alertas_notificaciones FROM PUBLIC, anon, authenticated;

-- Conservar exclusivamente lo requerido por ProfileNotificationsRepository (watchMine y markAsRead)
-- bajo RLS existente (alertas_select_self y alertas_update_self: id_usuario_receptor = auth.uid()).
-- Nota: los INSERT continúan vía funciones/triggers SECURITY DEFINER (chat, contacto, pedidos, FASE-02.5).
GRANT SELECT ON TABLE public.alertas_notificaciones TO authenticated;
GRANT UPDATE (leida) ON TABLE public.alertas_notificaciones TO authenticated;

-- Comprobación atómica antes de confirmar.
DO $postcheck$
BEGIN
  IF has_table_privilege('anon', 'public.alertas_notificaciones', 'SELECT')
     OR has_table_privilege('anon', 'public.alertas_notificaciones', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.alertas_notificaciones', 'INSERT')
     OR has_table_privilege('authenticated', 'public.alertas_notificaciones', 'DELETE')
     OR has_table_privilege('authenticated', 'public.alertas_notificaciones', 'UPDATE')
     OR NOT has_table_privilege('authenticated', 'public.alertas_notificaciones', 'SELECT')
     OR NOT has_column_privilege('authenticated', 'public.alertas_notificaciones', 'leida', 'UPDATE')
     OR has_column_privilege('authenticated', 'public.alertas_notificaciones', 'id_usuario_receptor', 'UPDATE') THEN
    RAISE EXCEPTION 'Los privilegios finales de alertas_notificaciones no coinciden con lo esperado.'
      USING ERRCODE = '42501';
  END IF;
END;
$postcheck$;

COMMIT;
