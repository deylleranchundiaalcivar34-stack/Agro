# Genera SQL para revisión manual. No abre conexiones.
param(
    [Parameter(Mandatory=$true)][string]$Confirmaciones,
    [string]$Salida,
    [guid]$AislarChat = [guid]::Empty,
    [switch]$ConfirmarCorte
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false, $true)
$lista = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Confirmaciones).Path, $utf8)
$null = ConvertFrom-Json -InputObject $lista
$versiones = @(
    '20261208000002_chat_conversaciones_unificadas.sql',
    '20261208000003_chat_lecturas_y_escritura.sql',
    '20261208000004_chat_realtime_y_push.sql'
)
$ruta = Join-Path $PSScriptRoot '../supabase/migrations'

$bloque = & {
@'
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL standard_conforming_strings = on;
LOCK TABLE public.productos, public.chats_negociacion, public.solicitudes_contacto,
  public.mensajes, public.chats_lecturas IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE chat05_confirmacion (
  tipo text NOT NULL CHECK (tipo IN ('chat','solicitud')),
  id uuid NOT NULL, propietario_historico uuid NOT NULL,
  evidencia text NOT NULL CHECK (length(btrim(evidencia)) > 0),
  PRIMARY KEY (tipo, id)
) ON COMMIT DROP;
'@
$aislado = if ($AislarChat -eq [guid]::Empty) { '' } else { $AislarChat.ToString() }
"SELECT set_config('agro.chat03_hilo_aislado', '$aislado', true);"
'INSERT INTO chat05_confirmacion SELECT * FROM jsonb_to_recordset(''' +
    $lista.Replace("'", "''") + '''::jsonb) AS x(tipo text,id uuid,propietario_historico uuid,evidencia text);'
@'
DO $$
BEGIN
  -- Se exige un esquema previo al corte, incluso si el registro de versiones está atrasado.
  IF to_regclass('public.conversaciones_privadas') IS NOT NULL
    OR to_regclass('public.conversaciones_chats_historicos') IS NOT NULL
    OR to_regclass('public.chat04_lecturas') IS NOT NULL
    OR to_regclass('private.chat03_hilos_aislados') IS NOT NULL
    OR to_regclass('private.chat05_push_emitidos') IS NOT NULL
    OR to_regprocedure('public.chat05_reclamar_push(uuid,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'CHAT-03/04/05 ya aplicado o instalación parcial. Revisar el catálogo antes de continuar.';
  END IF;
  IF EXISTS (
    WITH origen AS (
      SELECT 'chat'::text AS tipo, id_chat AS id, id_producto FROM public.chats_negociacion
      WHERE id_chat IS DISTINCT FROM nullif(current_setting('agro.chat03_hilo_aislado'), '')::uuid
      UNION ALL
      SELECT 'solicitud', id_solicitud, id_producto FROM public.solicitudes_contacto
    )
    SELECT 1 FROM origen o FULL JOIN chat05_confirmacion c USING (tipo,id)
    LEFT JOIN public.productos p ON p.id_producto = o.id_producto
    WHERE o.id IS NULL OR c.id IS NULL OR p.id_productor IS DISTINCT FROM c.propietario_historico
  ) THEN
    RAISE EXCEPTION 'Revisión histórica incompleta, desactualizada o incompatible. Corte cancelado.';
  END IF;
END;
$$;
CREATE TEMP TABLE chat05_antes ON COMMIT DROP AS
SELECT 'chats' AS entidad, to_jsonb(c) AS fila FROM public.chats_negociacion c
UNION ALL SELECT 'mensajes', to_jsonb(m) FROM public.mensajes m
UNION ALL SELECT 'lecturas', to_jsonb(l) FROM public.chats_lecturas l
UNION ALL SELECT 'solicitudes', to_jsonb(s) FROM public.solicitudes_contacto s;
'@

foreach ($version in $versiones) {
    $archivo = Join-Path $ruta $version
    $texto = [IO.File]::ReadAllText($archivo, $utf8).Trim()
    if (-not $texto.StartsWith('BEGIN;') -or -not $texto.EndsWith('COMMIT;')) {
        throw "Revisar límites de transacción en $version"
    }
    "-- $version SHA256 $((Get-FileHash -LiteralPath $archivo -Algorithm SHA256).Hash)"
    $texto.Substring(6, $texto.Length - 13)
}

@'
DO $$
BEGIN
  IF EXISTS (
    SELECT * FROM chat05_antes
    EXCEPT ALL (
      SELECT 'chats', to_jsonb(c) FROM public.chats_negociacion c
      UNION ALL SELECT 'mensajes', to_jsonb(m) - 'id_conversacion' FROM public.mensajes m
      UNION ALL SELECT 'lecturas', to_jsonb(l) FROM public.chats_lecturas l
      UNION ALL SELECT 'solicitudes', to_jsonb(s) - ARRAY[
        'id_conversacion','id_destinatario','producto_nombre_contacto','unidad_contacto'
      ] FROM public.solicitudes_contacto s
    )
  ) OR (SELECT count(*) FROM public.conversaciones_chats_historicos) <>
       (SELECT count(*) FROM chat05_antes WHERE entidad = 'chats') -
       (SELECT count(*) FROM private.chat03_hilos_aislados) THEN
    RAISE EXCEPTION 'Falló la conservación de registros históricos.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.chat03_hilos_aislados a
    JOIN public.conversaciones_chats_historicos h USING (id_chat)
  ) OR (SELECT count(*) FROM private.chat03_hilos_aislados) <>
    (CASE WHEN current_setting('agro.chat03_hilo_aislado') = '' THEN 0 ELSE 1 END) THEN
    RAISE EXCEPTION 'El aislamiento histórico difiere de lo autorizado.';
  END IF;
  -- Confirmar la pareja exacta y la identidad de la solicitud tras la incorporación.
  IF EXISTS (
    SELECT 1 FROM chat05_confirmacion a
    JOIN public.chats_negociacion c ON a.tipo = 'chat' AND a.id = c.id_chat
    LEFT JOIN public.conversaciones_chats_historicos h USING (id_chat)
    LEFT JOIN public.conversaciones_privadas v USING (id_conversacion)
    WHERE v.usuario_menor IS DISTINCT FROM least(c.id_comprador, a.propietario_historico)
       OR v.usuario_mayor IS DISTINCT FROM greatest(c.id_comprador, a.propietario_historico)
  ) OR EXISTS (
    SELECT 1 FROM chat05_confirmacion a
    JOIN public.solicitudes_contacto s ON a.tipo = 'solicitud' AND a.id = s.id_solicitud
    LEFT JOIN public.conversaciones_privadas v USING (id_conversacion)
    WHERE s.id_destinatario IS DISTINCT FROM a.propietario_historico
       OR v.usuario_menor IS DISTINCT FROM least(s.id_comprador, a.propietario_historico)
       OR v.usuario_mayor IS DISTINCT FROM greatest(s.id_comprador, a.propietario_historico)
  ) THEN
    RAISE EXCEPTION 'La pareja incorporada difiere de la evidencia aprobada.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime' AND pubinsert AND pubupdate
  ) OR EXISTS (
    SELECT 1
    FROM unnest(ARRAY['mensajes','solicitudes_contacto','conversaciones_privadas',
                      'chats_lecturas','chat04_lecturas']) esperada(tabla)
    LEFT JOIN pg_publication_tables r ON r.pubname = 'supabase_realtime'
      AND r.schemaname = 'public' AND r.tablename = esperada.tabla
    WHERE r.tablename IS NULL OR r.rowfilter IS NOT NULL
       OR NOT EXISTS (
         SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
         WHERE n.nspname = 'public' AND c.relname = esperada.tabla AND c.relrowsecurity
       )
  ) THEN
    RAISE EXCEPTION 'Publicación Realtime incompleta, filtrada o sin RLS. Revisar antes del corte.';
  END IF;
  IF has_table_privilege('authenticated', 'public.chats_negociacion','INSERT')
     OR has_table_privilege('authenticated', 'public.solicitudes_contacto','INSERT')
     OR has_any_column_privilege('authenticated','public.solicitudes_contacto','INSERT')
     OR has_any_column_privilege('authenticated','public.chats_negociacion','INSERT')
     OR has_function_privilege('authenticated','public.respond_to_contact_request(uuid,boolean)','EXECUTE')
     OR has_function_privilege('authenticated','public.chat05_reclamar_push(uuid,text,uuid)','EXECUTE')
     OR has_function_privilege('anon','public.chat05_reclamar_push(uuid,text,uuid)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.chat05_reclamar_push(uuid,text,uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'Permisos de corte inesperados.';
  END IF;
END;
$$;
SELECT entidad, count(*) AS filas_conservadas FROM chat05_antes GROUP BY entidad;
NOTIFY pgrst, 'reload schema';
'@
if ($ConfirmarCorte) { 'COMMIT;' } else { 'ROLLBACK;' }
}
if ($Salida) {
    [IO.File]::WriteAllLines($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Salida),
        [string[]]$bloque, $utf8)
} else {
    $bloque
}
