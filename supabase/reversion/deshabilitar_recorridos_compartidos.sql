-- Reversión operativa: revoca lectura y escritura nuevas, sin borrar datos.
begin;
revoke execute on function private.rec05_configurar(uuid,integer,boolean,boolean,text,jsonb),private.rec05_mi_autorizacion(uuid),private.rec05_sesion(uuid,integer,uuid,boolean),private.rec05_posicion(uuid,integer,uuid,double precision,double precision,double precision,timestamptz),private.rec05_listar(),public.rec05_configurar(uuid,integer,boolean,boolean,text,jsonb),public.rec05_mi_autorizacion(uuid),public.rec05_sesion(uuid,integer,uuid,boolean),public.rec05_posicion(uuid,integer,uuid,double precision,double precision,double precision,timestamptz),public.rec05_listar() from authenticated;
-- Los avisos no incluyen coordenadas. Los clientes cierran sus vistas al perder acceso.
commit;
