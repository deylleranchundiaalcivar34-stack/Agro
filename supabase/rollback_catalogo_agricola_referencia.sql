-- Reversión del catálogo de sugerencias. Ejecutar como una migración controlada.
-- Se conservan las extensiones compartidas unaccent y pg_trgm.
BEGIN;
SET LOCAL lock_timeout = '5s';

DROP FUNCTION public.agro_buscar_productos_referencia(text) RESTRICT;
DROP TABLE public.alias_producto_referencia RESTRICT;
DROP TABLE public.productos_referencia RESTRICT;
DROP FUNCTION public.agro_fijar_clave_referencia() RESTRICT;
DROP FUNCTION public.agro_normalizar_nombre_referencia(text) RESTRICT;

COMMIT;
