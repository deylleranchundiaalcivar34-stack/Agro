-- Aplicada con aprobación explícita durante las pruebas físicas del 16/12/2026.
-- Evita redondear coordenadas double precision al construir el JSON del plan.
-- Mantiene la validación exacta, RLS, permisos y datos existentes.
begin;
alter function public.rec06_incorporar(uuid, integer, uuid)
  set extra_float_digits = 3;
commit;

-- Reversión: alter function public.rec06_incorporar(uuid, integer, uuid)
--   reset extra_float_digits;
