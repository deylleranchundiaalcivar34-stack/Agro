-- SOLO LOCAL: pendiente de revisión y despliegue autorizado.
-- Corrige el contrato de identidad; no amplía la selección autorizada ni publica el plan.
begin;
set local lock_timeout = '5s';

create or replace function private.rec05_listar()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s record;
  e public.recorrido_ejecuciones;
  result jsonb := '[]';
  points jsonb;
  st jsonb;
  actual jsonb;
  chosen jsonb;
  cursor_at timestamptz;
  arrival_at timestamptz;
  i integer;
begin
  if auth.uid() is null or not coalesce(private.has_role('buyer'), false) then
    raise exception 'Acceso para compradores.' using errcode = '42501';
  end if;
  for s in
    select c.* from private.recorridos_compartidos c
    join public.recorrido_ejecuciones pe on pe.id_ejecucion = c.id_ejecucion
    where c.activo
    order by case pe.estado when 'en_curso' then 0 when 'programada' then 1 else 2 end,
      case when pe.estado = 'programada' then pe.salida_at end, pe.salida_at desc
    limit 100
  loop
    select * into e from public.recorrido_ejecuciones where id_ejecucion = s.id_ejecucion;
    points := '[]';
    cursor_at := coalesce(e.inicio_real_at, e.salida_at);
    i := 0;
    for st in select value from jsonb_array_elements(e.plan->'recorrido_paradas') loop
      if i > 0 then
        cursor_at := cursor_at + (e.plan->'geometria'->'segments'->(i-1)->>'durationSeconds')::double precision * interval '1 second';
      end if;
      actual := e.paradas_reales->i;
      arrival_at := coalesce((actual->>'llegada_real_at')::timestamptz, cursor_at);
      if e.estado = 'en_curso' and actual->>'estado' = 'pendiente' and arrival_at < now() then
        arrival_at := now();
      end if;
      select value into chosen from jsonb_array_elements(s.seleccion)
        where (value->>'orden')::integer = i;
      if chosen is not null then
        points := points || jsonb_build_array(jsonb_build_object(
          'nombre', chosen->>'etiqueta', 'latitud', st->'latitud', 'longitud', st->'longitud',
          'horario', case when (chosen->>'horario')::boolean then arrival_at else null end,
          'tipo_horario', case
            when not (chosen->>'horario')::boolean then null
            when actual->>'llegada_real_at' is not null then 'real'
            when e.estado = 'programada' then 'planificado'
            else 'estimado_actualizado' end,
          'estado', coalesce(actual->>'estado', 'pendiente')));
      end if;
      cursor_at := coalesce((actual->>'salida_real_at')::timestamptz,
        arrival_at + case when i = 0 or actual->>'estado' = 'omitida' then interval '0 seconds'
          else (st->>'duracion_visita_minutos')::integer * interval '1 minute' end);
      if e.estado = 'en_curso' and actual->>'estado' = 'en_visita' and cursor_at < now() then
        cursor_at := now();
      end if;
      i := i + 1;
    end loop;
    result := result || jsonb_build_array(jsonb_build_object(
      'id', s.id_publico, 'productor', s.id_productor, 'titulo', s.titulo,
      'estado', e.estado, 'puntos', points,
      'admite_solicitudes', e.estado in ('programada', 'en_curso') and s.id_productor <> auth.uid(),
      'ultima_senal_at', case when s.permitir_ubicacion and e.estado = 'en_curso' then s.capturada_at else null end,
      'ubicacion', case when s.permitir_ubicacion and e.estado = 'en_curso'
        and s.caduca_at > clock_timestamp() and s.latitud is not null then
        jsonb_build_object('latitud', s.latitud, 'longitud', s.longitud,
          'actualizada_at', s.capturada_at, 'caduca_at', s.caduca_at) else null end));
  end loop;
  return jsonb_build_object('recorridos', result, 'servidor_at', clock_timestamp());
end $$;

commit;
