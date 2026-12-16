-- Aplicada con aprobación explícita: conserva coordenadas originales tras JSON.
-- Solo acepta el valor exacto o su representación PostgreSQL de 15 dígitos;
-- siempre persiste el original y sigue rechazando cambios de ubicación.
begin;
create or replace function private.rec06_validar_parada() returns trigger
language plpgsql security definer set search_path='' set extra_float_digits=0 as $$
declare original_lat double precision; original_lon double precision;
begin
 if new.id_solicitud_visita is not null and (tg_op='INSERT'
  or new.id_solicitud_visita is distinct from old.id_solicitud_visita
  or new.id_productor is distinct from old.id_productor
  or new.latitud is distinct from old.latitud or new.longitud is distinct from old.longitud) then
  select s.latitud,s.longitud into original_lat,original_lon
  from public.solicitudes_visita s where s.id_solicitud=new.id_solicitud_visita
   and s.id_productor=new.id_productor and s.id_productor=auth.uid() and s.estado='aceptada'
   and (s.latitud=new.latitud or s.latitud::text::double precision=new.latitud)
   and (s.longitud=new.longitud or s.longitud::text::double precision=new.longitud)
   for update;
  if not found then raise exception 'La visita debe estar aceptada y conservar su ubicación.' using errcode='23514'; end if;
  new.latitud:=original_lat;
  new.longitud:=original_lon;
 end if;
 return new;
end $$;
commit;
