-- CONCILIACION: version ya registrada en Agro. NO ES EL SQL ORIGINAL.
-- El historial remoto tiene statements=NULL y el archivo no esta en Git.
-- Este marcador solo verifica el estado; no reconstruye ni vuelve a aplicar DDL.
-- Definiciones vigentes: ../conciliacion/inventario_estado_vigente.sql
-- Una base nueva debe detenerse aqui hasta recuperar su historia/base original.
DO $conciliacion$
BEGIN
  IF pg_catalog.to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
    RAISE EXCEPTION 'Falta el historial original: no se puede reproducir 20261204000001 automaticamente';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version='20261204000001') THEN
    RAISE EXCEPTION 'La version 20261204000001 requiere recuperacion historica; este marcador no instala inventario';
  END IF;
  IF pg_catalog.to_regclass('public.movimientos_inventario') IS NULL THEN
    RAISE EXCEPTION 'Esquema de inventario ausente; revisar la captura vigente';
  END IF;
END
$conciliacion$;
