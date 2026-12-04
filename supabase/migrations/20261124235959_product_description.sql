-- Registro local del cambio ya aplicado manualmente; inspeccionar historial antes de aplicar.
BEGIN;
ALTER TABLE public.productos ADD COLUMN IF NOT EXISTS descripcion text;
DO $$
DECLARE columna record; expresion text; validada boolean;
BEGIN
  SELECT a.atttypid, a.attnotnull, a.atthasdef,
    pg_catalog.pg_get_expr(d.adbin,d.adrelid) AS valor_defecto INTO columna
  FROM pg_catalog.pg_attribute a
  LEFT JOIN pg_catalog.pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
  WHERE a.attrelid = 'public.productos'::regclass AND a.attname = 'descripcion' AND a.attnum > 0 AND NOT a.attisdropped;
  IF NOT FOUND OR columna.atttypid <> 'pg_catalog.text'::regtype OR columna.attnotnull OR (columna.atthasdef AND columna.valor_defecto NOT IN ('NULL::text','NULL')) THEN
    RAISE EXCEPTION 'productos.descripcion debe ser text nullable con valor predeterminado NULL';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint WHERE conrelid = 'public.productos'::regclass AND conname = 'productos_descripcion_max_length') THEN
    ALTER TABLE public.productos ADD CONSTRAINT productos_descripcion_max_length CHECK (pg_catalog.char_length(descripcion) <= 500);
  END IF;
  SELECT pg_catalog.regexp_replace(pg_catalog.lower(pg_catalog.pg_get_expr(c.conbin,c.conrelid)), '[[:space:]()]', '', 'g'), c.convalidated
  INTO expresion, validada FROM pg_catalog.pg_constraint c
  WHERE c.conrelid='public.productos'::regclass AND c.conname='productos_descripcion_max_length' AND c.contype='c';
  IF NOT FOUND OR NOT validada OR expresion NOT IN ('char_lengthdescripcion<=500', 'lengthdescripcion<=500', 'descripcionisnullorchar_lengthdescripcion<=500', 'descripcionisnullorlengthdescripcion<=500') THEN
    RAISE EXCEPTION 'Revisar definición y validación de productos_descripcion_max_length: %', expresion;
  END IF;
END $$;
-- Mantiene los permisos de lectura e inserción existentes; registra el permiso solicitado.
GRANT UPDATE (descripcion) ON TABLE public.productos TO authenticated;
COMMIT;
