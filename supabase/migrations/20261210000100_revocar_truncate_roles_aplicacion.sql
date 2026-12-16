-- PROPUESTA LOCAL. NO APLICADA A PRODUCCION.
-- Solo retira TRUNCATE: conserva CRUD, REFERENCES, TRIGGER y las politicas RLS.
BEGIN;
SET LOCAL lock_timeout = '5s';

DO $verificar$
DECLARE
  tabla text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon')
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    RAISE EXCEPTION 'Faltan los roles de aplicacion esperados';
  END IF;
  FOREACH tabla IN ARRAY ARRAY[
    'alternativas_aprovechamiento', 'chats_lecturas', 'fotografias_producto',
    'perfiles_contacto_privados', 'productos_favoritos'
  ] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public' AND c.relname = tabla
        AND c.relkind = 'r' AND c.relrowsecurity
    ) THEN
      RAISE EXCEPTION 'Tabla public.% ausente, incompatible o sin RLS; no se modifican permisos', tabla;
    END IF;
  END LOOP;
END
$verificar$;

REVOKE TRUNCATE ON TABLE
  public.alternativas_aprovechamiento,
  public.chats_lecturas,
  public.fotografias_producto,
  public.perfiles_contacto_privados,
  public.productos_favoritos
FROM anon, authenticated;

DO $comprobar$
DECLARE
  tabla text;
  rol text;
BEGIN
  FOREACH tabla IN ARRAY ARRAY[
    'alternativas_aprovechamiento', 'chats_lecturas', 'fotografias_producto',
    'perfiles_contacto_privados', 'productos_favoritos'
  ] LOOP
    FOREACH rol IN ARRAY ARRAY['anon', 'authenticated'] LOOP
      IF has_table_privilege(rol, format('public.%I', tabla), 'TRUNCATE') THEN
        RAISE EXCEPTION 'TRUNCATE heredado por % en public.%; se revierte toda la transaccion', rol, tabla;
      END IF;
    END LOOP;
  END LOOP;
END
$comprobar$;
COMMIT;
