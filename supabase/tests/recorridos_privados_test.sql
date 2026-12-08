-- Ejecutar en una base de pruebas con dos productores (...001 y ...002)
-- y un comprador (...003) con los UUID indicados. Los cambios se revierten.
begin;
set local role authenticated;

select set_config('request.jwt.claim.sub', 'ac700000-0000-4000-8000-000000000001', true);
insert into public.puntos_frecuentes (id_punto, nombre, latitud, longitud)
values ('ac700000-0000-4000-8000-000000000011', 'Finca uno', -1.23, -78.61);
insert into public.recorridos (id_recorrido, titulo, salida_at)
values ('ac700000-0000-4000-8000-000000000021', 'Salida uno', now());
insert into public.recorrido_paradas
  (id_recorrido, id_punto_frecuente, orden, nombre, latitud, longitud)
values ('ac700000-0000-4000-8000-000000000021',
  'ac700000-0000-4000-8000-000000000011', 0, 'Origen', -1.23, -78.61);

do $propietario$
begin
  update public.puntos_frecuentes set nombre = 'Finca editada'
    where id_punto = 'ac700000-0000-4000-8000-000000000011';
  if not found then raise exception 'El dueño no pudo editar su punto'; end if;

  if exists (select 1 from public.recorrido_paradas where es_publica) then
    raise exception 'Una parada nueva quedó autorizada sin consentimiento';
  end if;

  begin
    delete from public.puntos_frecuentes
      where id_punto = 'ac700000-0000-4000-8000-000000000011';
    raise exception 'Se eliminó un punto en uso';
  exception when foreign_key_violation then null;
  end;

  begin
    insert into public.recorrido_paradas (id_recorrido, orden, nombre, latitud, longitud)
    values ('ac700000-0000-4000-8000-000000000021', 0, 'Duplicada', -1, -78);
    raise exception 'Se permitió un orden duplicado';
  exception when unique_violation then null;
  end;
end;
$propietario$;

select set_config('request.jwt.claim.sub', 'ac700000-0000-4000-8000-000000000002', true);
insert into public.recorridos (id_recorrido, titulo, salida_at)
values ('ac700000-0000-4000-8000-000000000022', 'Salida dos', now());

do $otro_productor$
begin
  if exists (select 1 from public.puntos_frecuentes) or
     exists (select 1 from public.recorrido_paradas) or
     exists (select 1 from public.recorridos where titulo = 'Salida uno') then
    raise exception 'Un productor vio datos privados de otro';
  end if;
  update public.puntos_frecuentes set nombre = 'Cambio ajeno'
    where id_punto = 'ac700000-0000-4000-8000-000000000011';
  if found then raise exception 'Un productor editó un punto ajeno'; end if;
  delete from public.puntos_frecuentes
    where id_punto = 'ac700000-0000-4000-8000-000000000011';
  if found then raise exception 'Un productor eliminó un punto ajeno'; end if;

  begin
    insert into public.puntos_frecuentes (id_productor, nombre, latitud, longitud)
    values ('ac700000-0000-4000-8000-000000000001', 'Suplantación', 0, 0);
    raise exception 'Un productor suplantó otra cuenta';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into public.recorrido_paradas
      (id_recorrido, id_punto_frecuente, orden, nombre, latitud, longitud)
    values ('ac700000-0000-4000-8000-000000000022',
      'ac700000-0000-4000-8000-000000000011', 0, 'Ajena', 0, 0);
    raise exception 'Se enlazó un punto frecuente ajeno';
  exception when foreign_key_violation then null;
  end;
end;
$otro_productor$;

select set_config('request.jwt.claim.sub', 'ac700000-0000-4000-8000-000000000003', true);
do $comprador$
begin
  if exists (select 1 from public.puntos_frecuentes) or
     exists (select 1 from public.recorridos) or
     exists (select 1 from public.recorrido_paradas) then
    raise exception 'El comprador pudo ver datos privados';
  end if;
  begin
    insert into public.puntos_frecuentes (nombre, latitud, longitud)
    values ('No productor', 0, 0);
    raise exception 'El comprador guardó un punto';
  exception when insufficient_privilege then null;
  end;
end;
$comprador$;

reset role;
do $anon$
begin
  if has_table_privilege('anon', 'public.puntos_frecuentes', 'SELECT') or
     has_table_privilege('anon', 'public.recorridos', 'SELECT') or
     has_table_privilege('anon', 'public.recorrido_paradas', 'SELECT') then
    raise exception 'Se concedió acceso anónimo';
  end if;
end;
$anon$;
rollback;
