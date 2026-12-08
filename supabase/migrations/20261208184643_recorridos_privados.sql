-- Los datos de planificación permanecen privados. La lectura pública
-- se incorporará mediante una proyección que aplique las autorizaciones.
create table public.puntos_frecuentes (
  id_punto uuid primary key default gen_random_uuid(),
  id_productor uuid not null default auth.uid()
    references public.usuarios (id_usuario) on delete cascade,
  nombre text not null check (char_length(nombre) <= 80 and nombre ~ '[^[:space:]]'),
  latitud double precision not null check (latitud between -90 and 90),
  longitud double precision not null check (longitud between -180 and 180),
  creado_at timestamptz not null default now(),
  unique (id_punto, id_productor)
);

create table public.recorridos (
  id_recorrido uuid primary key default gen_random_uuid(),
  id_productor uuid not null default auth.uid()
    references public.usuarios (id_usuario) on delete cascade,
  titulo text not null check (char_length(titulo) <= 120 and titulo ~ '[^[:space:]]'),
  salida_at timestamptz not null check (isfinite(salida_at)),
  zona_horaria text not null default 'America/Guayaquil' check (btrim(zona_horaria) <> ''),
  estado text not null default 'borrador'
    check (estado in ('borrador', 'publicado', 'cancelado')),
  geometria jsonb check (
    geometria is null or (
      jsonb_typeof(geometria) = 'object'
      and (geometria ->> 'type' = 'LineString') is true
      and (jsonb_typeof(geometria -> 'coordinates') = 'array') is true
    )
  ),
  distancia_metros double precision check (distancia_metros > 0 and distancia_metros < 'Infinity'::float8),
  duracion_segundos integer check (duracion_segundos > 0),
  creado_at timestamptz not null default now(),
  unique (id_recorrido, id_productor)
);

create table public.recorrido_paradas (
  id_parada uuid primary key default gen_random_uuid(),
  id_recorrido uuid not null,
  id_productor uuid not null default auth.uid(),
  id_punto_frecuente uuid,
  orden integer not null check (orden >= 0),
  nombre text not null check (char_length(nombre) <= 80 and nombre ~ '[^[:space:]]'),
  -- La parada conserva su propio nombre y coordenadas si se edita el punto.
  latitud double precision not null check (latitud between -90 and 90),
  longitud double precision not null check (longitud between -180 and 180),
  duracion_visita_minutos integer not null default 0 check (duracion_visita_minutos >= 0),
  llegada_estimada_at timestamptz check (isfinite(llegada_estimada_at)),
  es_publica boolean not null default false,
  etiqueta_publica text check (
    char_length(etiqueta_publica) <= 80 and etiqueta_publica ~ '[^[:space:]]'
  ),
  check (not es_publica or etiqueta_publica is not null),
  unique (id_recorrido, orden) deferrable initially immediate,
  foreign key (id_recorrido, id_productor)
    references public.recorridos (id_recorrido, id_productor) on delete cascade,
  foreign key (id_punto_frecuente, id_productor)
    references public.puntos_frecuentes (id_punto, id_productor)
);

create index puntos_frecuentes_productor_nombre_idx
  on public.puntos_frecuentes (id_productor, nombre);
create index recorridos_productor_salida_idx
  on public.recorridos (id_productor, salida_at);
create index recorrido_paradas_productor_idx
  on public.recorrido_paradas (id_productor);
create index recorrido_paradas_punto_idx
  on public.recorrido_paradas (id_punto_frecuente, id_productor)
  where id_punto_frecuente is not null;

alter table public.puntos_frecuentes enable row level security;
alter table public.recorridos enable row level security;
alter table public.recorrido_paradas enable row level security;

revoke all on public.puntos_frecuentes, public.recorridos, public.recorrido_paradas
  from public, anon, authenticated;
grant select, insert, update, delete
  on public.puntos_frecuentes, public.recorridos, public.recorrido_paradas to authenticated;

create policy puntos_frecuentes_del_productor
  on public.puntos_frecuentes for all to authenticated
  using (id_productor = (select auth.uid()) and (select private.has_role('producer')))
  with check (id_productor = (select auth.uid()) and (select private.has_role('producer')));

create policy recorridos_del_productor
  on public.recorridos for all to authenticated
  using (id_productor = (select auth.uid()) and (select private.has_role('producer')))
  with check (id_productor = (select auth.uid()) and (select private.has_role('producer')));

create policy recorrido_paradas_del_productor
  on public.recorrido_paradas for all to authenticated
  using (id_productor = (select auth.uid()) and (select private.has_role('producer')))
  with check (id_productor = (select auth.uid()) and (select private.has_role('producer')));
