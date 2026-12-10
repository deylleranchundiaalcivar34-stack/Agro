-- Aplicada en Agro como version 20261210035127. Reversion documentada en conciliacion.
-- Consultas por destinatario con orden temporal y dependencias de favoritos.
-- Conservar todos los indices existentes; no altera datos ni RLS.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
CREATE INDEX solicitudes_destinatario_reciente_idx
  ON public.solicitudes_contacto (id_destinatario, created_at DESC);
CREATE INDEX favoritos_producto_idx
  ON public.productos_favoritos (id_producto);
COMMIT;
