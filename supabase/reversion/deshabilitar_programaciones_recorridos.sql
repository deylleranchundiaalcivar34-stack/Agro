-- Reversión operativa: conserva programaciones, ejecuciones y todos los planes.
revoke execute on function public.rec03_guardar_programacion(uuid,uuid,text,date,date,smallint[],time,integer,boolean),public.rec03_estado_programacion(uuid,text,integer),public.rec03_listar_programaciones() from authenticated;
revoke execute on function private.rec03_guardar(uuid,uuid,text,date,date,smallint[],time,integer,boolean),private.rec03_estado(uuid,text,integer),private.rec03_listar() from authenticated;
