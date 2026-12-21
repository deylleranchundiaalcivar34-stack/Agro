# AGRO+ · FASE-05.2.4: Respaldo y preparación segura del despliegue de `send-push`

## 1. Versión remota verificada y compatibilidad con Gateway JWT

> [!WARNING]
> **Bloqueo temporal registrado (FASE-06.1):** FASE-05.2 queda en pausa temporal únicamente en su despliegue remoto por falta de permisos del operador para administrar Supabase Edge Function Secrets (`AGRO_PHASE_PUSH_INTERNAL_SECRET`) y redesplegar `send-push`. El transporte en base de datos permanece instalado y desactivado (`private.fase025_push_config.habilitado = false`). Se retomará al contar con permisos administrativos de Edge Secrets.

Inspección directa en Supabase (`tatxjpawpldvlfsxozxd` · `READ ONLY`):

- **Función activa:** `send-push` (`id: 8a72586c-453d-42da-8306-d637a976a959`) en **versión `16`**, `status: ACTIVE`, **`verify_jwt: true`**, `import_map: false`.
- **Diferencia crítica detectada respecto al `HEAD` local:** la versión remota `v16` incluye soporte para **`visit_request`** (`rec06_autorizar_push`, `visit_request_id` y `chat_id` opcional). Ese comportamiento se integró íntegramente en [handler.ts](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/functions/send-push/handler.ts) y [index.ts](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/functions/send-push/index.ts).

### Matriz de compatibilidad (`verify_jwt: true` + HMAC interno)

| Origen / Evento | Gateway Supabase (`verify_jwt: true`) | Validación en `send-push` (`handler.ts`) | Resultado |
| --- | --- | --- | --- |
| App Flutter → `contact_request`, `contact_response`, `message`, `negotiation`, `purchase`, `visit_request` (JWT usuario) | Acepta JWT válido | Bloquea cabeceras `x-agro-internal-*` (`403`), valida sesión vía `/auth/v1/user` y autoriza RPC `chat05`/`chat06`/`rec06` | **Permitido** |
| Cliente externo con `anon` JWT → evento de usuario/chat | Pasa Gateway (`role: anon`) | `/auth/v1/user` rechaza token `anon` (`401 Sesion no valida`) sin llamar ninguna RPC | **Bloqueado (`401`)** |
| Cliente autenticado → `phase_proposal` sin HMAC interno | Pasa Gateway | `verifyInternalPushHeaders` rechaza (`401`/`403`) sin llamar `fase052_autorizar_push` | **Bloqueado (`401`/`403`)** |
| `pg_cron` + `pg_net` → `phase_proposal` (`Bearer <agro_fase052_gateway_jwt (anon)>` + HMAC-SHA256) | Pasa Gateway (`role: anon`, sin suplantar usuario) | No llama `/auth/v1/user`; valida `actor=pg_cron_fase025`, ventana `<=300s`, `nonce` UUID y firma HMAC; autoriza vía `fase052_autorizar_push` (`service_role`) | **Permitido y auditable** |

---

## 2. Respaldo recuperable y procedimiento de restauración (`v16`)

El código descargado del despliegue remoto `v16` se guardó sin modificar la carpeta local `supabase/functions/send-push/` en:

- [supabase/reversion/send-push_v16/index.ts](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/reversion/send-push_v16/index.ts) (`15,282` bytes · SHA-256 `897FC9B23829B6FA1A8D267824DC47F646B52EEA78AB05C899B6CF034231E401`).
- [supabase/reversion/send-push_v16/deno.json](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/reversion/send-push_v16/deno.json) (`55` bytes).

---

## 3. Generación segura del secreto HMAC y carga en Edge + Vault

Se reemplazó el ejemplo anterior por [fase052_preparar_secretos.ps1](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_preparar_secretos.ps1):

- Genera el secreto de `256` bits (`64` hex) con **`System.Security.Cryptography.RandomNumberGenerator`** (nunca `Get-Random`).
- Solicita mediante `Read-Host -AsSecureString` la **anon JWT pública** del proyecto y valida que el claim `role` sea `'anon'` (aborta si corresponde a `service_role`).
- Registra `AGRO_PHASE_PUSH_INTERNAL_SECRET` vía CLI sin imprimirlo por consola ni escribirlo en disco o `.env`.
- Construye en memoria el bloque idempotente para `vault.secrets` (`agro_fase052_edge_url`, `agro_fase052_push_hmac_secret` y `agro_fase052_gateway_jwt`), lo envía al portapapeles para ejecutar en SQL Editor y limpia portapapeles y memoria al terminar.

---

## 4. Comandos exactos para respaldo, configuración, despliegue, verificación y recuperación

> [!IMPORTANT]
> **No ejecutar ningún comando de escritura remota sin autorización expresa del equipo.** Ejecutar desde `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`.

### A. Verificar respaldo local de `v16` (o refrescarlo sin tocar `supabase/functions/send-push`)
```powershell
$tmp = Join-Path $env:TEMP ('agro_backup_v16_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path "$tmp\supabase" | Out-Null
Push-Location $tmp
try {
  npx.cmd supabase@3 functions download send-push --remote=tatxjpawpldvlfsxozxd --use-api
  Get-FileHash .\supabase\functions\send-push\index.ts -Algorithm SHA256
} finally {
  Pop-Location
  Remove-Item -Recurse -Force $tmp
}
```

### B. Configurar secreto HMAC (Edge Secret + SQL de Vault al portapapeles)
```powershell
.\agents\fase052_preparar_secretos.ps1 -Proyecto 'tatxjpawpldvlfsxozxd'
```
*(Pegar el SQL generado en SQL Editor de Supabase y luego presionar `ENTER` en PowerShell para limpiar el portapapeles.)*

### C. Desplegar la nueva versión de `send-push` (conservando `verify_jwt=true`)
```powershell
npx.cmd supabase@3 functions deploy send-push --remote=tatxjpawpldvlfsxozxd --use-api
npx.cmd supabase@3 functions list --remote=tatxjpawpldvlfsxozxd
```
*(Confirmar en la salida que `send-push` siga con `"status": "ACTIVE"` y `"verify_jwt": true`.)*

### D. Activar el despacho push y verificar (`SQL Editor`)
```powershell
# 1. Activar despacho (exige pg_net, pg_cron y los 3 secretos en Vault):
Get-Content -Raw -Encoding UTF8 .\agents\fase052_activar_push.sql | Set-Clipboard
```
```powershell
# 2. Verificar estado, trabajos y seguridad (READ ONLY):
Get-Content -Raw -Encoding UTF8 .\agents\fase052_verificar_push.sql | Set-Clipboard
```

### E. Recuperación / reversión inmediata ante incidente (sin sobrescribir el código local nuevo)
1. **Pausar el despacho push en base de datos** (detiene `pg_net` / `agro_fase025_despacho_push`, conserva avisos internos y evaluación `pg_cron`):
   ```powershell
   Get-Content -Raw -Encoding UTF8 .\agents\fase052_pausar_push.sql | Set-Clipboard
   ```
2. **Restaurar exactamente `send-push` `v16` en remoto desde un directorio temporal aislado:**
   ```powershell
   $rest = Join-Path $env:TEMP ('agro_restore_v16_' + [guid]::NewGuid().ToString('N'))
   New-Item -ItemType Directory -Force -Path "$rest\supabase\functions\send-push" | Out-Null
   Copy-Item .\supabase\reversion\send-push_v16\* "$rest\supabase\functions\send-push\" -Force
   try {
     npx.cmd supabase@3 functions deploy send-push --workdir $rest --remote=tatxjpawpldvlfsxozxd --use-api
     npx.cmd supabase@3 functions list --remote=tatxjpawpldvlfsxozxd
   } finally {
     Remove-Item -Recurse -Force $rest
   }
   ```

---

## 5. Pruebas de regresión y validación ejecutadas

1. **[pruebas_send_push_regresion.mjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_send_push_regresion.mjs):** **9/9 casos aprobados**:
   - Regresión de los 6 eventos `v16`: `contact_request`, `contact_response`, `message`, `negotiation`, `purchase` y `visit_request` (`rec06_autorizar_push`).
   - Rechazo de `anon` JWT (`401`) y de cabeceras internas (`403`) en eventos de usuario.
   - `phase_proposal` con `Bearer <anon_jwt>` + HMAC-SHA256 válido (sin `/auth/v1/user`), etiqueta `tag`, limpieza de token `UNREGISTERED` y cierre `fase052_cerrar_envio_push`.
   - Rechazo `401` de `phase_proposal` emitido por cliente autenticado sin HMAC.
2. **[pruebas_fase052_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase052_local.cjs):** **6/6 grupos aprobados** en PostgreSQL `17.12` local (verificando explícitamente el envío de `Authorization: Bearer <agro_fase052_gateway_jwt>` junto a la firma `pgcrypto.hmac` exigida por `fase052_activar_push.sql`).
