# AGRO+ · FASE-05.2: Notificaciones push para la automatización asistida de fases

## 1. Alcance y estado verificado

- **Rama verificada:** `feature/products-crud` (`HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`).
- **Base confirmada en producción:** `64` migraciones conciliadas, `pg_cron 1.6.4` activo (`agro_fase024_evaluacion_periodica` en `0 5,11,17,23 * * *` UTC), primera corrida manual exitosa (`12` productos en `177 ms`, huella comercial intacta), `inventario = true`, `ventas_externas = true`, `confirmar_pedidos = false`.
- **Restricciones cumplidas:** cambios preexistentes conservados; sin tocar `main`, `.env` ni controles comerciales; sin Docker, `commit`/`push`, `db push`, `migration repair` ni despliegue remoto sin autorización expresa.

---

## 2. Arquitectura e integración con los componentes existentes

FASE-05.2 reutiliza directamente la infraestructura ya instalada en Agro+ sin duplicar bandejas ni alterar el flujo de chat, negociaciones, compras o pedidos:

1. **Origen y persistencia interna (`20261218000005`):**
   - Cada propuesta generada o reactivada crea su aviso en `private.fase025_notificaciones` (`public.alertas_notificaciones` en la campana de perfil) y encola su registro único en `private.fase025_cola_push` (`clave_entrega` determinística).
   - Si falla `pg_net`, Vault o FCM, las notificaciones internas permanecen íntegras y visibles en Agro+.
2. **Comunicación auditable servidor → Edge Function (`send-push`):**
   - [fase052_instalar_despacho_push.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_instalar_despacho_push.sql) añade configuración y bitácora privadas (`private.fase025_push_config`, `private.fase025_entregas_push`, `private.fase025_push_envios_http`, todas con RLS y `REVOKE ALL` para roles de aplicación).
   - PostgreSQL no suplanta sesiones de usuario (`auth/v1/user`) ni expone `service_role` en tablas: firma con **HMAC-SHA256** (`pgcrypto` + secreto guardado únicamente en `supabase_vault`) las cabeceras `x-agro-internal-actor: pg_cron_fase025`, `x-agro-internal-timestamp` (ventana `<= 300 s`), `x-agro-internal-nonce` y `x-agro-internal-signature` sobre `${ts}.${nonce}.phase_proposal.${id_cola}.${clave_entrega}`.
   - [send-push/index.ts](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/functions/send-push/index.ts) y [send-push/phase_push.ts](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/functions/send-push/phase_push.ts) validan la firma en tiempo constante contra `AGRO_PHASE_PUSH_INTERNAL_SECRET`, rechazan cabeceras internas en eventos de usuario y preservan intacto el flujo `contact_request | contact_response | message | negotiation | purchase`.
3. **Propiedad, cancelación temprana, deduplicación, reintentos y tokens inválidos:**
   - Antes de leer `dispositivos_fcm`, `send-push` llama a `public.fase052_autorizar_push` (exclusiva de `service_role`), que revalida que la propuesta siga `'pendiente'`, el aviso siga `'activo'` y el propietario en `public.productos` coincida; si fue aceptada, rechazada, pospuesta, invalidada como obsoleta o cambió de dueño, cancela la entrega al instante (`sent = 0`).
   - `public.fase052_reservar_dispositivo_push` y `private.fase025_entregas_push` reservan por `(id_cola, sha256(token))`, evitando duplicar envíos a dispositivos ya confirmados ante reintentos de otros dispositivos o disparos repetidos (además de `android.notification.tag = data.event_id`).
   - Backoff exponencial (`1, 2, 4, 8, 16 min`, hasta `max_reintentos = 5` en cola y `3` por dispositivo). Si FCM responde `UNREGISTERED` / `NOT_FOUND (404)` / `INVALID_ARGUMENT` de token inválido, `public.fase052_finalizar_dispositivo_push` purga ese token exclusivamente del propietario en `public.dispositivos_fcm`.
4. **Disparo con Flutter cerrado y navegación al tocar el aviso:**
   - Trigger `fase052_historial_despachar_push` en `private.fase024_historial_programacion` despacha inmediatamente tras las corridas de `00:00, 06:00, 12:00 y 18:00 America/Guayaquil`, y la tarea secundaria `agro_fase025_despacho_push` (`*/2 * * * *` cuando se active) concilia respuestas `net._http_response` y reintentos.
   - En [app.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/app.dart), al tocar una notificación `kind = 'phase_proposal'` (en segundo plano, primer plano o arranque en frío), se avisa si un administrador está fuera de modo Productor, se sincroniza la cuenta del productor en `PhaseViewModel` y se llama a `open(notification_id ?? proposal_id)` (`agro_resolver_notificacion_fase`) para navegar a `/products/:id?propuesta=<id_propuesta>`. La lectura (`agro_marcar_notificaciones_fase_leidas`) continúa aplicándose únicamente cuando `PhaseProposalPanel` confirma que la propuesta es visible en pantalla.

---

## 3. Archivos creados o modificados

| Tipo | Archivo | Resumen |
| --- | --- | --- |
| Edge Function | [send-push/index.ts](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/functions/send-push/index.ts), [send-push/phase_push.ts](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/functions/send-push/phase_push.ts) | Soporte `phase_proposal` por HMAC interno, autorización `service_role`, clasificación/limpieza de tokens FCM inválidos y bloqueo cruzado contra eventos de usuario. |
| Flutter | [app.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/app.dart) | Sincronización de `PhaseViewModel` en arranque en frío y aviso claro para administrador fuera de modo Productor al pulsar un push de fase. |
| SQL FASE-05.2 | [fase052_inspeccion_previa.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_inspeccion_previa.sql), [fase052_instalar_pg_net.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_instalar_pg_net.sql), [fase052_instalar_despacho_push.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_instalar_despacho_push.sql), [fase052_activar_push.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_activar_push.sql), [fase052_verificar_push.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_verificar_push.sql), [fase052_pausar_push.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_pausar_push.sql) | Inspección previa, instalación de `pg_net`, instalación pasiva de transporte/RPCs, activación controlada, auditoría `READ ONLY` y pausa no destructiva. |
| Pruebas y docs | [pruebas_fase052_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase052_local.cjs), [fase051_cron.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_cron.md) | Pruebas PG17 + Node WebCrypto de HMAC/FCM y registro oficial del resultado aprobado de FASE-05.1. |

---

## 4. Comandos exactos para despliegue manual (NO ejecutar sin autorización)

> [!IMPORTANT]
> **Sin secretos en archivos ni migraciones:** generar el secreto compartido localmente al momento del despliegue e ingresarlo únicamente en Edge Secrets y en Supabase Vault.

### Paso 0 · Inspección previa en SQL Editor (solo lectura)
```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
Get-Content -Raw -Encoding UTF8 .\agents\fase052_inspeccion_previa.sql | Set-Clipboard
```

### Paso 1 · Generar secreto HMAC (`RandomNumberGenerator`), configurar Edge + Vault y desplegar `send-push`
Seguir el procedimiento detallado con respaldo `v16` en [fase052_despliegue_send_push.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_despliegue_send_push.md):
```powershell
.\agents\fase052_preparar_secretos.ps1 -Proyecto 'tatxjpawpldvlfsxozxd'
# Pegar y ejecutar el SQL de Vault en Supabase SQL Editor; luego limpiar portapapeles con ENTER.
npx.cmd supabase@3 functions deploy send-push --remote=tatxjpawpldvlfsxozxd --use-api
```
*(Dado que `send-push` opera con `verify_jwt=true`, `fase052_preparar_secretos.ps1` solicita la **anon JWT pública** enmascarada — verificando `role='anon'` — y configura `agro_fase052_gateway_jwt`, `agro_fase052_edge_url` y `agro_fase052_push_hmac_secret` sin imprimir secretos.)*

### Paso 2 · Instalar `pg_net` y el esquema/RPCs de despacho (pasivo)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase052_instalar_pg_net.sql | Set-Clipboard
```
Luego, en una nueva pestaña:
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase052_instalar_despacho_push.sql | Set-Clipboard
```

### Paso 3 · Confirmar secretos en Vault sin leer valores (`READ ONLY`)
Incluido dentro de [fase052_inspeccion_previa.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase052_inspeccion_previa.sql) (`02_vault_secretos = VAULT_LISTO`).

### Paso 4 · Activar despacho push (cancela obsoletas previas y programa `agro_fase025_despacho_push`)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase052_activar_push.sql | Set-Clipboard
```

### Paso 5 · Verificar estado, entregas y seguridad (`READ ONLY`)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase052_verificar_push.sql | Set-Clipboard
```

### Procedimiento seguro de pausa (no destructivo)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase052_pausar_push.sql | Set-Clipboard
```

---

## 5. Resultados de pruebas y límites de cobertura

1. **PostgreSQL `17.12` + `pgcrypto` + helpers reales `send-push/phase_push.ts` ([pruebas_fase052_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase052_local.cjs)):** **6/6 grupos aprobados**:
   - Instalación pasiva, RLS en 3 tablas privadas nuevas y `EXECUTE` restringido exclusivamente a `service_role`.
   - Activación segura cancelando propuestas ya pospuestas/resueltas antes de habilitar push.
   - Firma HMAC-SHA256 real generada por PostgreSQL y validada por `verifyInternalPushHeaders` de `phase_push.ts`; conservación de avisos internos cuando HTTP falla (`503`).
   - Deduplicación por dispositivo, limpieza de tokens inválidos (`404 UNREGISTERED` / `400 INVALID_ARGUMENT`) solo del titular en `dispositivos_fcm`, disparo inmediato tras reactivación y cancelación tras rechazo.
   - Verificación `READ ONLY`, chat/FCM existentes intactos e invariancia MD5 sobre las 9 tablas comerciales.
   - Pausa no destructiva manteniendo `agro_fase024_evaluacion_periodica` activo.
2. **Flutter (`--no-pub`):**
   - `flutter analyze --no-pub`: **0 incidencias (`No issues found!`)**.
   - `flutter test --no-pub --no-test-assets test/phase_proposals_integration_test.dart`: **9/9 pruebas aprobadas**.

### Simulado vs. pendiente en producción

> [!WARNING]
> **Bloqueo temporal registrado (FASE-06.1):** La activación y despliegue de `send-push` quedan temporalmente bloqueados por falta de permisos para administrar Supabase Edge Function Secrets. El transporte push permanece instalado pero apagado (`private.fase025_push_config.habilitado = false`); las pruebas en Android continuarán usando notificaciones internas y lectura persistente sin depender de push.

- **Simulado localmente:** `pg_net` (`net.http_post`, `net._http_response`), `vault.decrypted_secrets`, esquema `cron` y respuestas de FCM HTTP v1; no se realizó envío real hacia Firebase Cloud Messaging ni despliegue de `send-push`.
- **Pendiente para producción:** instalar `pg_net` (`0.20.4`), configurar `AGRO_PHASE_PUSH_INTERNAL_SECRET` + desplegar `send-push`, cargar secretos en Vault y probar con un dispositivo Android real en estado cerrado (`AGRO_ASSISTED_PHASES_ENABLED=true`) una vez existan reglas comerciales o cosechas por confirmar.

---

## 6. Riesgos pendientes

1. **Cliente móvil existente sin `AGRO_ASSISTED_PHASES_ENABLED=true`:** la navegación al pulsar el push requiere la compilación actualizada con `AGRO_ASSISTED_PHASES_ENABLED=true` y [app.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/app.dart) compilado (en builds antiguos sin `PhaseViewModel` el tap no abrirá el panel asistido).
2. **Sin reglas comerciales configuradas:** mientras `private.fase021_reglas` permanezca vacío, el flujo push solo se disparará ante propuestas de confirmación de cosecha desde Preventa hasta que el administrador configure los periodos en FASE-03.2.
3. **Política de JWT en Gateway al desplegar `send-push`:** confirmar si el proyecto usa `--use-api` con `verify_jwt=true`; de ser así, cargar la clave pública `anon` en `agro_fase052_gateway_jwt` dentro de Vault (sin usar `service_role` ni JWT de usuario).
