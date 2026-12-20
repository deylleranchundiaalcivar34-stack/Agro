-- Reversión operativa sin borrar historial ni columnas. Pendiente de ejecución.
begin;
revoke execute on function public.rec04_iniciar_ejecucion(uuid,uuid,uuid),public.rec04_operar_ejecucion(uuid,uuid,integer,text,integer,text),private.rec04_iniciar(uuid,uuid,uuid),private.rec04_operar(uuid,uuid,integer,text,integer,text) from authenticated;
-- La lectura, RLS, programaciones y snapshots permanecen disponibles.
commit;
