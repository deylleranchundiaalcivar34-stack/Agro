-- Older notifications have no recorded creation time.
alter table public.alertas_notificaciones
  add column if not exists creada_en timestamptz;

alter table public.alertas_notificaciones
  alter column creada_en set default now();
