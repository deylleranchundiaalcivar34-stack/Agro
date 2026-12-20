-- PROPUESTA LOCAL. Requiere aprobación expresa antes de producción.
begin;
set local lock_timeout='5s';
create table private.recorridos_compartidos (
 id_publico uuid primary key default gen_random_uuid(),
 id_ejecucion uuid not null unique references public.recorrido_ejecuciones(id_ejecucion),
 id_productor uuid not null references public.usuarios(id_usuario),
 titulo text not null check(char_length(titulo) between 1 and 80),
 seleccion jsonb not null check(jsonb_typeof(seleccion)='array' and jsonb_array_length(seleccion) between 1 and 12),
 activo boolean not null default false,
 permitir_ubicacion boolean not null default false,
 version integer not null default 1,
 sesion uuid,
 latitud double precision check(latitud between -90 and 90),
 longitud double precision check(longitud between -180 and 180),
 precision_metros double precision,
 capturada_at timestamptz,
 recibida_at timestamptz,
 caduca_at timestamptz,
 check((latitud is null)=(longitud is null))
);
create index recorridos_compartidos_productor on private.recorridos_compartidos(id_productor);
alter table private.recorridos_compartidos enable row level security;
revoke all on private.recorridos_compartidos from public,anon,authenticated;
grant select on private.recorridos_compartidos to authenticated;
create policy recorridos_compartidos_propietario on private.recorridos_compartidos for select to authenticated
 using(id_productor=(select auth.uid()) and (select private.has_role('producer')));

-- Realtime nunca transporta coordenadas ni snapshots privados.
create function private.rec05_aviso() returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform realtime.send(jsonb_build_object('id',new.id_publico,'version',new.version,'revocada',not new.activo or (tg_op='UPDATE' and ((old.permitir_ubicacion and not new.permitir_ubicacion) or (old.latitud is not null and new.latitud is null)))),'cambio','agro-recorridos-compartidos',true);
 return new;
exception when others then
 raise warning 'No se pudo emitir la invalidación de recorridos (%).',sqlstate;
 return new;
end $$;
create trigger rec05_aviso after insert or update on private.recorridos_compartidos for each row execute function private.rec05_aviso();
create policy rec05_recibir_avisos on realtime.messages for select to authenticated
 using(topic='agro-recorridos-compartidos' and extension='broadcast' and ((select private.has_role('buyer')) or (select private.has_role('producer'))));

create function private.rec05_estado_ejecucion() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.estado not in ('programada','en_curso') then
  update private.recorridos_compartidos set permitir_ubicacion=false,sesion=null,latitud=null,longitud=null,precision_metros=null,capturada_at=null,recibida_at=null,caduca_at=null,version=version+1 where id_ejecucion=new.id_ejecucion;
 else
  -- Invalida la lectura pública de horarios y visitas, sin publicar el cambio privado.
  update private.recorridos_compartidos set activo=activo where id_ejecucion=new.id_ejecucion;
 end if;
 return new;
end $$;
create trigger rec05_estado_ejecucion after update on public.recorrido_ejecuciones for each row execute function private.rec05_estado_ejecucion();

create function private.rec05_configurar(p_ejecucion uuid,p_version integer,p_activo boolean,p_ubicacion boolean,p_titulo text,p_puntos jsonb) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare e public.recorrido_ejecuciones; s private.recorridos_compartidos; p jsonb; v_orden integer; v_label text;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 select * into e from public.recorrido_ejecuciones where id_ejecucion=p_ejecucion and id_productor=auth.uid();
 if not found then raise exception 'Ejecución no disponible.' using errcode='42501'; end if;
 select * into s from private.recorridos_compartidos where id_ejecucion=p_ejecucion for update;
 if s.id_publico is not null and (p_version is null or s.version<>p_version) then raise exception 'La autorización cambió. Actualiza.' using errcode='40001'; end if;
 if p_activo is null or p_ubicacion is null or (p_activo and e.estado not in ('programada','en_curso')) or (p_ubicacion and (not p_activo or e.estado<>'en_curso')) then raise exception 'Solo comparte salidas programadas o activas. El GPS requiere una salida activa.' using errcode='23514'; end if;
 if p_titulo is null or char_length(btrim(p_titulo)) not between 1 and 80 or jsonb_typeof(p_puntos) is distinct from 'array' or jsonb_array_length(p_puntos) not between 1 and 12 then raise exception 'Escribe un título público y elige puntos comerciales.' using errcode='23514'; end if;
 for p in select value from jsonb_array_elements(p_puntos) loop
  v_orden:=(p->>'orden')::integer;v_label:=btrim(p->>'etiqueta');
  if v_orden is null or v_orden<0 or v_orden>=jsonb_array_length(e.plan->'recorrido_paradas') or v_label is null or char_length(v_label) not between 1 and 80 or jsonb_typeof(p->'horario') is distinct from 'boolean' then raise exception 'Revisa los puntos y sus nombres públicos.' using errcode='23514'; end if;
 end loop;
 if (select count(distinct (v->>'orden')::integer) from jsonb_array_elements(p_puntos)v)<>jsonb_array_length(p_puntos) then raise exception 'No repitas puntos.' using errcode='23514'; end if;
 -- Solo se conservan claves explícitamente permitidas; nunca se confía en coordenadas del cliente.
 select jsonb_agg(jsonb_build_object('orden',(v->>'orden')::integer,'etiqueta',btrim(v->>'etiqueta'),'horario',(v->>'horario')::boolean) order by (v->>'orden')::integer) into p_puntos from jsonb_array_elements(p_puntos)v;
 insert into private.recorridos_compartidos(id_ejecucion,id_productor,titulo,seleccion,activo,permitir_ubicacion)
 values(p_ejecucion,auth.uid(),btrim(p_titulo),p_puntos,p_activo,p_ubicacion)
 on conflict(id_ejecucion) do update set titulo=excluded.titulo,seleccion=excluded.seleccion,activo=excluded.activo,permitir_ubicacion=excluded.permitir_ubicacion,
  version=private.recorridos_compartidos.version+1,sesion=null,latitud=null,longitud=null,precision_metros=null,capturada_at=null,recibida_at=null,caduca_at=null;
 return private.rec05_mi_autorizacion(p_ejecucion);
end $$;

create function private.rec05_mi_autorizacion(p_ejecucion uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare s private.recorridos_compartidos;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) or not exists(select 1 from public.recorrido_ejecuciones where id_ejecucion=p_ejecucion and id_productor=auth.uid()) then raise exception 'Ejecución no disponible.' using errcode='42501'; end if;
 select * into s from private.recorridos_compartidos where id_ejecucion=p_ejecucion;
 return case when s.id_publico is null then null else jsonb_build_object('id',s.id_publico,'version',s.version,'activo',s.activo,'ubicacion',s.permitir_ubicacion,'titulo',s.titulo,'seleccion',s.seleccion) end;
end $$;

create function private.rec05_sesion(p_ejecucion uuid,p_version integer,p_sesion uuid,p_activa boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare v private.recorridos_compartidos;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 if p_sesion is null or p_activa is null then raise exception 'Sesión inválida.' using errcode='23514'; end if;
 if p_activa then
  select * into v from private.recorridos_compartidos where id_ejecucion=p_ejecucion and id_productor=auth.uid() and version=p_version for update;
  if not found or not v.activo or not v.permitir_ubicacion then return false; end if;
  if v.sesion=p_sesion then return true; end if;
  if v.sesion is not null and v.caduca_at>clock_timestamp() then return false; end if;
  update private.recorridos_compartidos s set sesion=p_sesion,latitud=null,longitud=null,capturada_at=null,recibida_at=null,caduca_at=null
   where s.id_ejecucion=p_ejecucion and s.id_productor=auth.uid() and s.version=p_version and s.activo and s.permitir_ubicacion and exists(select 1 from public.recorrido_ejecuciones e where e.id_ejecucion=p_ejecucion and e.estado='en_curso');
  if found then update private.recorridos_compartidos set caduca_at=clock_timestamp()+interval '35 seconds' where id_ejecucion=p_ejecucion; return true; end if;
  return false;
 else
  update private.recorridos_compartidos set sesion=null,latitud=null,longitud=null,capturada_at=null,recibida_at=null,caduca_at=null
   where id_ejecucion=p_ejecucion and id_productor=auth.uid() and version=p_version and sesion=p_sesion;
 end if;
 return found;
end $$;
create function private.rec05_posicion(p_ejecucion uuid,p_version integer,p_sesion uuid,p_lat double precision,p_lon double precision,p_precision double precision,p_capturada timestamptz) returns boolean
 language plpgsql security definer set search_path='' as $$
declare s private.recorridos_compartidos;
begin
 if auth.uid() is null or not coalesce(private.has_role('producer'),false) then raise exception 'Solo productores.' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,303));
 select * into s from private.recorridos_compartidos where id_ejecucion=p_ejecucion and id_productor=auth.uid() for update;
 if not found or not s.activo or not s.permitir_ubicacion or s.version is distinct from p_version or s.sesion is null or s.sesion is distinct from p_sesion or not exists(select 1 from public.recorrido_ejecuciones where id_ejecucion=p_ejecucion and estado='en_curso') then return false; end if;
 if p_lat is null or p_lon is null or p_precision is null or not(p_lat between -90 and 90) or not(p_lon between -180 and 180) or not(p_precision between 0 and 60) or p_capturada is null or not isfinite(p_capturada) or p_capturada<clock_timestamp()-interval '35 seconds' or p_capturada>clock_timestamp()+interval '5 seconds' then raise exception 'Ubicación imprecisa o antigua.' using errcode='23514'; end if;
 if s.capturada_at is not null and p_capturada<=s.capturada_at then return true; end if;
 if s.recibida_at>clock_timestamp()-interval '10 seconds' then return false; end if;
 update private.recorridos_compartidos set latitud=p_lat,longitud=p_lon,precision_metros=p_precision,capturada_at=p_capturada,recibida_at=clock_timestamp(),caduca_at=least(clock_timestamp()+interval '35 seconds',p_capturada+interval '35 seconds') where id_publico=s.id_publico;
 return true;
end $$;

create function private.rec05_listar() returns jsonb language plpgsql security definer set search_path='' as $$
declare s record; e public.recorrido_ejecuciones; result jsonb:='[]'; points jsonb; st jsonb; actual jsonb; chosen jsonb; cursor_at timestamptz; arrival_at timestamptz; i integer;
begin
 if auth.uid() is null or not coalesce(private.has_role('buyer'),false) then raise exception 'Acceso para compradores.' using errcode='42501'; end if;
 for s in select c.*,coalesce(nullif(btrim(u.nombre_empresa),''),concat_ws(' ',u.nombres,u.apellidos)) productor from private.recorridos_compartidos c join public.usuarios u on u.id_usuario=c.id_productor join public.recorrido_ejecuciones pe on pe.id_ejecucion=c.id_ejecucion where c.activo order by case pe.estado when 'en_curso' then 0 when 'programada' then 1 else 2 end,case when pe.estado='programada' then pe.salida_at end,pe.salida_at desc limit 100 loop
  select * into e from public.recorrido_ejecuciones where id_ejecucion=s.id_ejecucion;
  points:='[]';cursor_at:=coalesce(e.inicio_real_at,e.salida_at);i:=0;
  for st in select value from jsonb_array_elements(e.plan->'recorrido_paradas') loop
   if i>0 then cursor_at:=cursor_at+(e.plan->'geometria'->'segments'->(i-1)->>'durationSeconds')::double precision*interval '1 second'; end if;
   actual:=e.paradas_reales->i;
   arrival_at:=coalesce((actual->>'llegada_real_at')::timestamptz,cursor_at);
   if e.estado='en_curso' and actual->>'estado'='pendiente' and arrival_at<now() then arrival_at:=now(); end if;
   select value into chosen from jsonb_array_elements(s.seleccion) where (value->>'orden')::integer=i;
   if chosen is not null then points:=points||jsonb_build_array(jsonb_build_object('nombre',chosen->>'etiqueta','latitud',st->'latitud','longitud',st->'longitud','horario',case when (chosen->>'horario')::boolean then arrival_at else null end,'estado',coalesce(actual->>'estado','pendiente'))); end if;
   cursor_at:=coalesce((actual->>'salida_real_at')::timestamptz,arrival_at+case when i=0 or actual->>'estado'='omitida' then interval '0 seconds' else (st->>'duracion_visita_minutos')::integer*interval '1 minute' end);
   if e.estado='en_curso' and actual->>'estado'='en_visita' and cursor_at<now() then cursor_at:=now(); end if;
   i:=i+1;
  end loop;
  result:=result||jsonb_build_array(jsonb_build_object('id',s.id_publico,'productor',s.productor,'titulo',s.titulo,'estado',e.estado,'puntos',points,
   'ultima_senal_at',case when s.permitir_ubicacion and e.estado='en_curso' then s.capturada_at else null end,
   'ubicacion',case when s.permitir_ubicacion and e.estado='en_curso' and s.caduca_at>clock_timestamp() and s.latitud is not null then jsonb_build_object('latitud',s.latitud,'longitud',s.longitud,'actualizada_at',s.capturada_at,'caduca_at',s.caduca_at) else null end));
 end loop;
 return jsonb_build_object('recorridos',result,'servidor_at',clock_timestamp());
end $$;

create function public.rec05_configurar(p_ejecucion uuid,p_version integer,p_activo boolean,p_ubicacion boolean,p_titulo text,p_puntos jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.rec05_configurar(p_ejecucion,p_version,p_activo,p_ubicacion,p_titulo,p_puntos)$$;
create function public.rec05_mi_autorizacion(p_ejecucion uuid) returns jsonb language sql security invoker set search_path='' as $$select private.rec05_mi_autorizacion(p_ejecucion)$$;
create function public.rec05_sesion(p_ejecucion uuid,p_version integer,p_sesion uuid,p_activa boolean) returns boolean language sql security invoker set search_path='' as $$select private.rec05_sesion(p_ejecucion,p_version,p_sesion,p_activa)$$;
create function public.rec05_posicion(p_ejecucion uuid,p_version integer,p_sesion uuid,p_lat double precision,p_lon double precision,p_precision double precision,p_capturada timestamptz) returns boolean language sql security invoker set search_path='' as $$select private.rec05_posicion(p_ejecucion,p_version,p_sesion,p_lat,p_lon,p_precision,p_capturada)$$;
create function public.rec05_listar() returns jsonb language sql security invoker set search_path='' as $$select private.rec05_listar()$$;
revoke all on function private.rec05_aviso(),private.rec05_estado_ejecucion() from public,anon,authenticated;
revoke all on function private.rec05_configurar(uuid,integer,boolean,boolean,text,jsonb),private.rec05_mi_autorizacion(uuid),private.rec05_sesion(uuid,integer,uuid,boolean),private.rec05_posicion(uuid,integer,uuid,double precision,double precision,double precision,timestamptz),private.rec05_listar(),public.rec05_configurar(uuid,integer,boolean,boolean,text,jsonb),public.rec05_mi_autorizacion(uuid),public.rec05_sesion(uuid,integer,uuid,boolean),public.rec05_posicion(uuid,integer,uuid,double precision,double precision,double precision,timestamptz),public.rec05_listar() from public,anon,authenticated;
grant execute on function private.rec05_configurar(uuid,integer,boolean,boolean,text,jsonb),private.rec05_mi_autorizacion(uuid),private.rec05_sesion(uuid,integer,uuid,boolean),private.rec05_posicion(uuid,integer,uuid,double precision,double precision,double precision,timestamptz),private.rec05_listar(),public.rec05_configurar(uuid,integer,boolean,boolean,text,jsonb),public.rec05_mi_autorizacion(uuid),public.rec05_sesion(uuid,integer,uuid,boolean),public.rec05_posicion(uuid,integer,uuid,double precision,double precision,double precision,timestamptz),public.rec05_listar() to authenticated;
commit;
