-- SOLO LECTURA. Revisar todas las fases antes de aplicar la migración incremental.
-- No se da por confirmado el nombre remoto de Canales alternativos ni sus IDs.
SELECT id_fase, nombre_fase,
       quote_literal(nombre_fase) AS nombre_exacto,
       length(nombre_fase) AS caracteres
FROM public.fases_comercializacion
ORDER BY id_fase;
