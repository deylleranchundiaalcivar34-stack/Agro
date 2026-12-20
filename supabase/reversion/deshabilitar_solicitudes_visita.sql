-- Deshabilita la funcionalidad conservando solicitudes, avisos y paradas.
begin;
revoke execute on function public.rec06_listar(uuid),public.rec06_crear(uuid,uuid,text,double precision,double precision,timestamptz,integer),public.rec06_responder(uuid,integer,text,timestamptz),public.rec06_incorporar(uuid,integer,uuid) from authenticated;
revoke execute on function public.rec06_autorizar_push(uuid,text,uuid) from service_role;
commit;
