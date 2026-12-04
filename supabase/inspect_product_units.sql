-- Solo lectura. Revisar antes de aplicar la migración propuesta.
SELECT table_name, column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_schema = 'public'
  AND (table_name = 'productos' OR column_name ILIKE '%unidad%' OR table_name ILIKE '%unidad%')
ORDER BY table_name, ordinal_position;

SELECT conname, pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'public.productos'::regclass;
