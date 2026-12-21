# AGRO+ · FASE-05.2.4: Generación CSPRNG y sincronización segura del secreto HMAC y Vault.
# Ejecutar manualmente en PowerShell únicamente cuando el equipo autorice el despliegue.
# Reglas de seguridad:
# - No usa Get-Random (emplea System.Security.Cryptography.RandomNumberGenerator, 256 bits).
# - No imprime secretos por consola, no lee .env, ni escribe secretos en disco/Git.
# - Limpia variables sensibles y permite limpiar el portapapeles tras pegar en SQL Editor.

[CmdletBinding()]
param(
  [string]$Proyecto = 'tatxjpawpldvlfsxozxd',
  [string]$EdgeUrl = 'https://tatxjpawpldvlfsxozxd.supabase.co/functions/v1/send-push'
)

$ErrorActionPreference = 'Stop'

# 1. Generar secreto HMAC criptográfico (32 bytes -> 64 caracteres hexadecimales).
$bytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$hmac = $null
$secAnon = $null
$bstr = [IntPtr]::Zero
$anonJwt = $null
$sqlVault = $null

try {
  $rng.GetBytes($bytes)
  $hmac = -join ($bytes | ForEach-Object { $_.ToString('x2') })
  [Array]::Clear($bytes, 0, $bytes.Length)

  # 2. Solicitar en forma enmascarada la clave pública anon JWT del proyecto (requerida por verify_jwt=true).
  $secAnon = Read-Host -Prompt 'Pega la Supabase anon JWT publica (entrada oculta, no service_role)' -AsSecureString
  $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secAnon)
  $anonJwt = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr).Trim()

  if ($anonJwt -notmatch '^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$') {
    throw 'La clave anon proporcionada no tiene formato JWT de tres segmentos.'
  }

  # Validar que NO corresponda a service_role decodificando unicamente el claim "role" en memoria.
  $payloadB64 = $anonJwt.Split('.')[1].Replace('-', '+').Replace('_', '/')
  while ($payloadB64.Length % 4 -ne 0) { $payloadB64 += '=' }
  $claims = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payloadB64)) | ConvertFrom-Json
  if ($claims.role -ne 'anon') {
    throw "Se esperaba role='anon' para agro_fase052_gateway_jwt; se recibio '$($claims.role)'. Abortado."
  }

  # 3. Registrar el secreto HMAC en Edge Function Secrets de Supabase sin imprimirlo.
  Write-Host 'Configurando AGRO_PHASE_PUSH_INTERNAL_SECRET en Supabase Secrets...'
  npx.cmd supabase@3 secrets set "AGRO_PHASE_PUSH_INTERNAL_SECRET=$hmac" --remote="$Proyecto"
  if ($LASTEXITCODE -ne 0) {
    throw 'Fallo al registrar AGRO_PHASE_PUSH_INTERNAL_SECRET en Supabase.'
  }

  # 4. Construir bloque idempotente para Supabase Vault en memoria y enviarlo solo al portapapeles.
  $edgeEsc = $EdgeUrl.Replace("'", "''")
  $hmacEsc = $hmac.Replace("'", "''")
  $jwtEsc = $anonJwt.Replace("'", "''")

  $sqlVault = @"
BEGIN;
SET LOCAL search_path = vault, pg_catalog, pg_temp;
SELECT CASE
  WHEN EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'agro_fase052_edge_url')
  THEN (SELECT vault.update_secret(id, '$edgeEsc', 'agro_fase052_edge_url', 'URL Edge Function send-push') FROM vault.secrets WHERE name = 'agro_fase052_edge_url' LIMIT 1)::text
  ELSE vault.create_secret('$edgeEsc', 'agro_fase052_edge_url', 'URL Edge Function send-push')::text
END AS edge_url_secret;
SELECT CASE
  WHEN EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'agro_fase052_push_hmac_secret')
  THEN (SELECT vault.update_secret(id, '$hmacEsc', 'agro_fase052_push_hmac_secret', 'Secreto HMAC FASE-05.2') FROM vault.secrets WHERE name = 'agro_fase052_push_hmac_secret' LIMIT 1)::text
  ELSE vault.create_secret('$hmacEsc', 'agro_fase052_push_hmac_secret', 'Secreto HMAC FASE-05.2')::text
END AS hmac_secret;
SELECT CASE
  WHEN EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'agro_fase052_gateway_jwt')
  THEN (SELECT vault.update_secret(id, '$jwtEsc', 'agro_fase052_gateway_jwt', 'JWT publico anon para verify_jwt=true') FROM vault.secrets WHERE name = 'agro_fase052_gateway_jwt' LIMIT 1)::text
  ELSE vault.create_secret('$jwtEsc', 'agro_fase052_gateway_jwt', 'JWT publico anon para verify_jwt=true')::text
END AS gateway_jwt_secret;
COMMIT;
"@

  Set-Clipboard -Value $sqlVault
  Write-Host 'Listo: el SQL de Vault esta en tu portapapeles (sin imprimirse en pantalla).'
  Read-Host -Prompt 'Pega y ejecuta en Supabase SQL Editor; luego presiona ENTER para limpiar el portapapeles'
} finally {
  Set-Clipboard -Value ''
  if ($bstr -ne [IntPtr]::Zero) { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
  if ($rng) { $rng.Dispose() }
  if ($secAnon) { $secAnon.Dispose() }
  $hmac = $null
  $anonJwt = $null
  $sqlVault = $null
  [GC]::Collect()
}
