-- EJECUCION MANUAL SOLO SI SE AUTORIZA UNA REVERSION.
-- No elimina columnas, puntos, recorridos ni paradas.
begin;
revoke execute on function public.rec01_guardar_borrador(uuid,text,jsonb) from authenticated;
revoke execute on function public.rec01_capacidades() from authenticated;
commit;
