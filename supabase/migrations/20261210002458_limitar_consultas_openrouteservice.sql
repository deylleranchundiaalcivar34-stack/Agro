-- Limites por usuario para ORS. No almacena coordenadas ni credenciales.
BEGIN;
SET LOCAL lock_timeout = '5s';
CREATE TABLE private.ors01_consumo_usuario (
  id_usuario uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  inicio_minuto timestamptz NOT NULL,
  solicitudes_minuto integer NOT NULL CHECK (solicitudes_minuto BETWEEN 0 AND 10),
  dia_utc date NOT NULL,
  solicitudes_dia integer NOT NULL CHECK (solicitudes_dia BETWEEN 0 AND 100)
);
ALTER TABLE private.ors01_consumo_usuario ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.ors01_consumo_usuario FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.ors01_reservar_consulta(p_usuario uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $ors$
DECLARE
  consumo private.ors01_consumo_usuario%ROWTYPE;
  ahora timestamptz;
  espera integer := 0;
BEGIN
  IF p_usuario IS NULL THEN
    RAISE EXCEPTION 'Usuario requerido' USING ERRCODE='22023';
  END IF;
  ahora := clock_timestamp();
  INSERT INTO private.ors01_consumo_usuario
    VALUES (p_usuario,ahora,0,(ahora AT TIME ZONE 'UTC')::date,0)
    ON CONFLICT (id_usuario) DO NOTHING;
  SELECT * INTO STRICT consumo FROM private.ors01_consumo_usuario
    WHERE id_usuario=p_usuario FOR UPDATE;
  ahora := clock_timestamp();
  IF ahora >= consumo.inicio_minuto + interval '1 minute' THEN
    consumo.inicio_minuto := ahora;
    consumo.solicitudes_minuto := 0;
  END IF;
  IF consumo.dia_utc <> (ahora AT TIME ZONE 'UTC')::date THEN
    consumo.dia_utc := (ahora AT TIME ZONE 'UTC')::date;
    consumo.solicitudes_dia := 0;
  END IF;
  IF consumo.solicitudes_minuto >= 10 THEN
    espera := greatest(1,ceil(extract(epoch FROM consumo.inicio_minuto + interval '1 minute' - ahora))::integer);
  END IF;
  IF consumo.solicitudes_dia >= 100 THEN
    espera := greatest(espera,1,ceil(extract(epoch FROM
      ((consumo.dia_utc+1)::timestamp AT TIME ZONE 'UTC') - ahora))::integer);
  END IF;
  IF espera > 0 THEN
    RETURN jsonb_build_object('allowed',false,'retry_after_seconds',espera);
  END IF;
  UPDATE private.ors01_consumo_usuario SET
    inicio_minuto=consumo.inicio_minuto,
    solicitudes_minuto=consumo.solicitudes_minuto+1,
    dia_utc=consumo.dia_utc,
    solicitudes_dia=consumo.solicitudes_dia+1
    WHERE id_usuario=p_usuario;
  RETURN jsonb_build_object('allowed',true);
END;
$ors$;
REVOKE ALL ON FUNCTION public.ors01_reservar_consulta(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ors01_reservar_consulta(uuid) TO service_role;
COMMIT;
