# AGRO+ — FASE-04.1: Preparación de migraciones formales y despliegue seguro

## 1. Estado verificado del repositorio y restricciones cumplidas

- **Rama y revisión Git:** `feature/products-crud`, `HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`, conservando intactos todos los cambios preexistentes en `agents/` y `lib/`.
- **Migraciones históricas conservadas:** Las `49` migraciones previas en `Agro/supabase/migrations/` permanecen sin cambios. Se incorporaron únicamente `5` migraciones formales posteriores (`20261218000001` a `20261218000005`, todas posteriores a la referencia conocida `20261216221007`).
- **Restricciones cumplidas:** No se ejecutaron escrituras ni migraciones en Supabase remoto, no se ejecutó `supabase db push` ni reparación de historial remoto, no se instaló ni activó `pg_cron` o `pg_net` en producción, no se modificó `send-push`, no se modificaron los controles comerciales (`private.agro_operaciones_comerciales`), no se cargaron periodos agrícolas, no se activó `AGRO_ASSISTED_PHASES_ENABLED` (`false` por defecto), no se leyó `.env`, no se usó Docker y no se realizó `commit` o `push`.

---

## 2. Migraciones formales preparadas y separación por capas

Las migraciones contienen **exclusivamente** esquema, índices, triggers, RLS, privilegios estrictos y RPC (sin fixtures, sin datos sintéticos, sin carga de periodos comerciales ni tareas activas):

| Orden | Archivo | Dependencias previas | Estado operativo inicial tras instalar |
|---:|---|---|---|
| 1 | [20261218000001_fase021_motor_evaluacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261218000001_fase021_motor_evaluacion.sql) | Esquema base, HAB (`agro_motivo_inventario`), PED (`ped01_comprometido`), `private.has_role` | `private.fase021_reglas` vacía (0 reglas); evaluador pasivo bajo demanda. |
| 2 | [20261218000002_fase022_cosecha_periodos.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261218000002_fase022_cosecha_periodos.sql) | Migración `20261218000001` + `public.categorias_agricolas` | Sin cosechas ni periodos predeterminados. |
| 3 | [20261218000003_fase023_propuestas_asistidas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261218000003_fase023_propuestas_asistidas.sql) | Migraciones `01`–`02` + `agro_pasar_a_venta_directa`, `agro_pasar_a_canales_alternativos`, `agro_pasar_a_aprovechamiento_organico`, `jwt_user_id()` | 0 propuestas; nunca altera fases, inventario, reservas ni pedidos automáticamente. |
| 4 | [20261218000004_fase024_programacion_control.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261218000004_fase024_programacion_control.sql) | Migración `20261218000003` | **`private.fase024_configuracion.habilitada = false`**; no invoca ni instala `cron`. |
| 5 | [20261218000005_fase025_notificaciones_avisos.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261218000005_fase025_notificaciones_avisos.sql) | Migración `20261218000003` + `public.alertas_notificaciones` | Cola push en `'pendiente_configuracion_remota'`; sin `pg_net` ni envíos externos. |

### Separación explícita respecto a fases operativas posteriores
1. **Esquema y RPC:** Cubierto por las 5 migraciones anteriores (seguras para instalar primero en modo pasivo).
2. **Extensiones (`pg_cron`, `pg_net`):** Paso separado e independiente mediante habilitación controlada en Supabase Dashboard / SQL autorizado tras validar la inspección remota.
3. **Evaluador periódico:** Se configura y enciende únicamente después de cargar reglas reales aprobadas desde Flutter Admin / RPC `agro_admin_configurar_periodos`, configurando luego `agro_admin_configurar_programacion_fases`, `agro_admin_activar_programacion_fases(..., true, ...)` y `SELECT private.fase024_sincronizar_pg_cron();`.
4. **Notificaciones push móviles:** Bloqueadas hasta adaptar `send-push` para emisores de servidor + configurar `pg_net`/Vault en una etapa posterior.

---

## 3. Compatibilidad con Flutter, permisos e integridad

- **Integridad de datos existentes:** Verificado mediante huella MD5 antes y después sobre `public.productos`, `historial_fases_producto`, `movimientos_inventario`, `private.ventas_externas`, `public.pedidos`, `public.detalles_pedido`, `private.reservas_pedido`, `private.agro_operaciones_comerciales` y `private.negociaciones_comerciales`: **0 filas modificadas** durante la instalación.
- **Permisos e aislamiento:**
  - Las 12 tablas privadas (`private.fase021_*`..`fase025_*`) y sus secuencias tienen RLS habilitado y `REVOKE ALL FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor`.
  - Las 13 RPC de productor/notificaciones y las 6 RPC administrativas están en `SECURITY DEFINER SET search_path = ''`, ejecutables solo por `authenticated` con validación interna de `auth.uid()` + `private.has_role(...)` + titularidad del producto.
- **Contratos Flutter verificados en PG17 real:**
  - FASE-03.1 (`agro_contar_notificaciones_fase`, `agro_listar_notificaciones_fase`, `agro_marcar_notificaciones_fase_leidas`, `agro_resolver_notificacion_fase`, `agro_sincronizar_mis_propuestas_fase`, `agro_listar_mis_propuestas_fase`, `agro_consultar_propuesta_fase`, `agro_aceptar_propuesta_fase`, `agro_posponer_propuesta_fase`, `agro_rechazar_propuesta_fase`).
  - FASE-03.2 (`agro_admin_listar_periodos`, `agro_admin_configurar_periodos`).

---

## 4. Consultas de inspección previa y verificación posterior (READ ONLY)

### 4.1 Antes de instalar: [inspeccion_fase041_remota.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase041_remota.sql)
Ejecutar completo en el **SQL Editor** del proyecto compartido (`REPEATABLE READ READ ONLY`, termina en `ROLLBACK`, sin PII ni secretos) y exportar a CSV. Verifica:
- Conteo actual, última versión y huella MD5 de `supabase_migrations.schema_migrations` (alerta `CAMBIO_DETECTADO_REVISAR` si dejó de ser `59` / `20261216221007` por cambios recientes del equipo).
- Tablas, columnas, tipos y políticas RLS de inventario, pedidos, `alertas_notificaciones`, `dispositivos_fcm` y publicación `supabase_realtime`.
- Presencia de roles (`anon`, `authenticated`, `authenticator`, `service_role`, `agro_direct_sale_executor`, `postgres`), disponibilidad de `pg_cron`/`pg_net`, zona horaria (`TimeZone`, `cron.timezone`), estado de `private.agro_operaciones_comerciales`, posibles colisiones de nombres y métricas agregadas de historial/pedidos.

### 4.2 Después de instalar: [verificacion_fase041_post.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/verificacion_fase041_post.sql)
Ejecutar en modo `REPEATABLE READ READ ONLY` tras aplicar las migraciones para confirmar el registro de `20261218000001`..`20261218000005`, aislamiento de las 12 tablas privadas, firma/privilegios de las 19 RPC públicas y estado pasivo (`reglas_creadas = 0`, `programacion_habilitada = false`, `cola_push_no_pasiva = 0`).

---

## 5. Procedimiento de despliegue por etapas (NO ejecutar sin autorización)

### 5.1 Respaldo y ventana controlada
1. Obtener respaldo lógico / snapshot recuperable de la base de datos en Supabase antes de iniciar la ventana de mantenimiento (idealmente ventana de baja actividad para evitar esperas sobre `lock_timeout = '10s'` en `productos` / `alertas_notificaciones`).
2. Confirmar que el cliente móvil desplegado mantiene `AGRO_ASSISTED_PHASES_ENABLED=false` (comportamiento por defecto).

### 5.2 Criterios para DETENER el despliegue (Stop-the-line)
Detener inmediatamente **antes de aplicar migraciones** si la inspección previa arroja cualquiera de estos hallazgos:
- `01_migraciones` muestra `CAMBIO_DETECTADO_REVISAR` y alguna migración reciente del equipo alteró `productos`, `historial_fases_producto`, `alertas_notificaciones`, `agro_pasar_a_*` o `private.has_role` sin conciliar localmente.
- Alguna rutina o tabla de `06_funciones_req` o `04_tablas` reporta `FALTANTE` (por ejemplo, si el esquema base en remoto diverge del esperado).
- Aparece alguna fila en `06_colisiones_rutinas` o `COLISION_YA_EXISTE` en `04_tablas`.
- `private.agro_operaciones_comerciales` presenta un estado inesperado distinto del acordado (`inventario`, `ventas_externas`, `confirmar_pedidos`).

### 5.3 Orden exacto de ejecución (solo cuando sea autorizado)
1. Conciliar primero localmente cualquier migración nueva del equipo en `supabase/migrations/` (si `01_migraciones` mostró cambios posteriores a `20261216221007`).
2. Ejecutar una a una en orden estricto (o mediante `supabase db push` únicamente tras conciliar historial):
   1. `20261218000001_fase021_motor_evaluacion.sql`
   2. `20261218000002_fase022_cosecha_periodos.sql`
   3. `20261218000003_fase023_propuestas_asistidas.sql`
   4. `20261218000004_fase024_programacion_control.sql`
   5. `20261218000005_fase025_notificaciones_avisos.sql`
3. Confirmar registro en `supabase_migrations.schema_migrations` para las 5 versiones y ejecutar [verificacion_fase041_post.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/verificacion_fase041_post.sql).
4. En etapas posteriores independientes y con aprobación expresa: instalar `pg_cron`/`pg_net`, cargar reglas comerciales autorizadas por administración, activar `fase024` y, finalmente, adaptar `send-push`.

### 5.4 Pausa y recuperación no destructiva
- **Prohibido aplicar rollback destructivo (`DROP TABLE`, `TRUNCATE`, `DELETE`)** sobre tablas de automatización una vez en uso, porque eliminaría propuestas persistentes, auditoría (`fase022_operaciones`, `fase023_operaciones`) o avisos generados.
- **Pausa inmediata segura (sin pérdida de datos):**
  ```sql
  -- 1. Apagar evaluador programado (conserva historial, reglas, propuestas y avisos):
  -- Vía administrador autenticado o mantenimiento autorizado:
  UPDATE private.fase024_configuracion SET habilitada = false;
  SELECT private.fase024_sincronizar_pg_cron(); -- desprograma tarea cron si existe
  -- 2. Si fuese necesario retirar temporalmente llamadas nuevas de UI, mantener compilación Flutter con:
  -- AGRO_ASSISTED_PHASES_ENABLED=false
  ```
- **Recuperación tras caída o bloqueo de página:** Reanudar con `public.agro_admin_recuperar_evaluacion_fases(p_clave, NULL, ...)` desde `cursor_pendiente`, y en caso de fallo de una migración individual en transacción (`BEGIN; ... COMMIT;`), corregir la causa y reintentar limpiamente sin residuos parciales.

---

## 6. Resultados de validación local en PostgreSQL 17 (sin Docker)

- **Script ejecutado:** [pruebas_fase041_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase041_local.cjs) sobre servidor temporal `PostgreSQL 17.12` en `127.0.0.1:45471` (`initdb` + `pg_ctl` locales).
- **Resultado:** **`7/7` grupos aprobados (`ok: true`, salida `0` en `30s`):**
  1. Preflight rechaza migración `02` sin `01` (`ERRCODE 55000`) sin dejar objetos residuales.
  2. Instalación ordenada de las 5 migraciones formales (`20261218000001`..`000005`) desde esquema base con huella MD5 comercial idéntica antes/después; ejecución limpia de `inspeccion_fase041_remota.sql` y `verificacion_fase041_post.sql`.
  3. Recuperación atómica ante transacción fallida simulada (rollback sin objetos huérfanos).
  4. Prevención de activaciones accidentales: `fase021_reglas` vacía, `fase024_configuracion.habilitada = false`, ejecución `cron` devuelve `omitido_deshabilitada`, `cola_push` en `'pendiente_configuracion_remota'`, sin `pg_cron`.
  5. Permisos y aislamiento: `42501` / denegación para `anon`, `service_role`, comprador, productor no propietario, acceso productor a RPC admin y lectura directa de tablas privadas.
  6. Contratos Flutter FASE-03.1 y FASE-03.2 validados punta a punta (`agro_admin_configurar_periodos`, `agro_admin_listar_periodos`, `agro_contar_notificaciones_fase`, `agro_listar_notificaciones_fase`, `agro_resolver_notificacion_fase`, `agro_marcar_notificaciones_fase_leidas`, `agro_aceptar_propuesta_fase` en Preventa).
  7. Cambio de regla comercial (`cambio_de_regla_comercial` + `23514`), `agro_posponer_propuesta_fase`, `agro_rechazar_propuesta_fase` y tercera transición `Canales alternativos → Aprovechamiento orgánico` manteniendo reservas e inventario intactos.

---

## 7. Hallazgos de inspección remota y resolución (FASE-04.2.1)

La ejecución en Supabase de [inspeccion_fase041_remota.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase041_remota.sql) confirmó:
- PostgreSQL `17.11`, `TimeZone = UTC`, `59` migraciones conciliadas hasta `20261216221007` (huella MD5 `7b5d3f855390bd70d1e72b4a59ca3245`).
- Las `12` tablas `private.fase02*` están libres para instalar y todas las RPC requeridas existen (`pg_cron` y `pg_net` disponibles, no instalados).
- Controles comerciales vigentes: `inventario = true`, `ventas_externas = true`, `confirmar_pedidos = false`; `13` productos (`3` Preventa, `9` Venta directa, `1` Aprovechamiento orgánico), `3` pedidos y `0` empates temporales.

### 7.1 Diagnóstico de observaciones y correcciones aplicadas
1. **`private.agro_inventario_cambio_fase()` (`FALSO POSITIVO`):**
   - No es una colisión: corresponde al trigger histórico de inventario sobre `public.productos` exigido por `20261214000000_inventario_automatico.sql` (`SECURITY INVOKER`, `owner postgres`, `REVOKE ALL FROM PUBLIC, anon, authenticated, service_role`, exige `current_user = 'agro_direct_sale_executor'`).
   - Ninguna de las `5` migraciones formales (`20261218000001`..`000005`) redefine ni altera esa función; FASE-02.3 la respeta al pasar únicamente por las RPC oficiales `agro_pasar_a_*`.
   - Se corrigió [inspeccion_fase041_remota.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase041_remota.sql) moviendo `private.agro_inventario_cambio_fase()` a `06_funciones_req` (`OK`) y restringiendo `06_colisiones_rutinas` a `^fase02[1-5]_` y los 19 nombres exactos nuevos.
2. **Conteo de reservas (`reservas_activas = 3` en reporte previo):**
   - La primera versión contaba `count(*) FROM private.reservas_pedido` (histórico total, incluidas las `3` cerradas) sin filtrar saldo comprometido (`private.ped01_comprometido(id_producto, id_reserva) > 0`).
   - Se actualizó [inspeccion_fase041_remota.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase041_remota.sql) (`reservas_resumen_ped01`) distinguiendo `totales`, `abiertas`, `cerradas`, `anomalas` y `cantidad_comprometida_abierta`.
3. **Privilegios granulares de `public.alertas_notificaciones` y verificación compacta:**
   - Según las capturas remotas previas (`inspeccion_admin_etapa_06_1_resultados.csv` y `resultado_inspeccion_pre_despliegue_qa_01.csv`), `authenticated` no posee `UPDATE` global de tabla y tiene permiso `UPDATE` restringido por columna únicamente sobre `leida` (protegido por políticas RLS `alertas_select_self` y `alertas_update_self` con `id_usuario_receptor = auth.uid()`); el trigger `fase025_alertas_publicas_marcar_leida` respeta ese flujo.
   - Se creó la consulta compacta READ ONLY [inspeccion_fase0421_confirmacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase0421_confirmacion.sql) para confirmar en vivo `colisiones_reales_fase02 = 0`, `abiertas = 0` / `cerradas = 3` y los privilegios por columna exactos de `public.alertas_notificaciones`.

### 7.2 Dictamen y siguiente paso
- **Estado de las 5 migraciones formales (`20261218000001`..`20261218000005`):** **Listas para instalar en etapa pasiva**, sin modificaciones necesarias tras no detectarse colisión ni alteraciones al inventario.
- **Confirmación previa recomendada:** Ejecutar [inspeccion_fase0421_confirmacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase0421_confirmacion.sql) en Supabase (solo lectura) para certificar `abiertas = 0`, `colisiones_reales_fase02 = 0` y privilegios exactos de `alertas_notificaciones` antes de autorizar la ventana controlada de instalación.


---

## 8. Validación final de permisos, dictamen y preparación inmediata (FASE-04.2.2)

### 8.1 Resultados remotos confirmados y análisis de `public.alertas_notificaciones`
Confirmado en Supabase:
- `private.agro_inventario_cambio_fase()`: `OK_DEPENDENCIA_INVENTARIO`, `0` colisiones reales y trigger de inventario habilitado.
- Reservas PED01: `3` totales, `0` abiertas, `3` cerradas, `0` cantidad comprometida abierta, `0` anomalías (`2` pedidos cancelados y `1` entregado).
- **`public.alertas_notificaciones`:** RLS habilitado con `alertas_select_self` y `alertas_update_self` para `authenticated`; `authenticated` solo puede actualizar `leida`; `anon` conserva `SELECT`/`UPDATE` y `authenticated` conserva `INSERT`/`DELETE` sin políticas RLS para dichas operaciones.

#### Dictamen sobre los privilegios observados y dependencias
1. **Compatibilidad con FASE-02.1..02.5:** Total. `private.fase025_proyectar_alerta_publica` es `SECURITY DEFINER` (`postgres`) y no usa privilegios cliente; las operaciones cliente (`ProfileNotificationsRepository`) utilizan únicamente `SELECT` y `UPDATE (leida)` como `authenticated`.
2. **Riesgo efectivo vs defensa en profundidad:** En PostgreSQL, con `RLS` habilitado y sin políticas `INSERT`/`DELETE` ni políticas `TO anon`, `anon` no puede leer ni actualizar filas y `authenticated` no puede insertar ni borrar directamente (`42501`). Aun así, son permisos redundantes innecesarios si en algún cambio futuro se relajara RLS.
3. **Dependencias comprobadas (Flutter, Edge Functions, Chat, Negociaciones, Pedidos, FCM):**
   - `ProfileNotificationsRepository.watchMine` (`SELECT`) y `markAsRead` (`SELECT` + `UPDATE (leida)`).
   - Edge Function `send-push` opera sobre `dispositivos_fcm` / `chat05_*` con `service_role`.
   - Chat (`20261118032308`, `20261122040126`, `20261208000002`), Negociaciones (`20261208000005`) y Pedidos (`20261210001320`) insertan en `alertas_notificaciones` únicamente desde funciones `SECURITY DEFINER` (`postgres`).
   - Por tanto, retirar `SELECT/INSERT/UPDATE/DELETE` a `anon` y `INSERT/DELETE/UPDATE(otras columnas)` a `authenticated` conservando `SELECT` y `UPDATE (leida)` para `authenticated` **no afecta ninguna funcionalidad existente**.
4. **Seguridad del trigger `fase025_trg_alerta_publica_leida()`:** Ejecuta en `SECURITY DEFINER SET search_path = ''` con `REVOKE ALL` para roles de aplicación, tras `AFTER UPDATE OF leida` validado previamente por `alertas_update_self` (`id_usuario_receptor = auth.uid()`), y actualiza únicamente `private.fase025_notificaciones WHERE id_alerta_publica = NEW.id_notificacion AND id_productor = NEW.id_usuario_receptor AND leida_en IS NULL`. No altera fases, propuestas, stock, pedidos ni admite elevar privilegios o tocar avisos ajenos.
5. **Propuesta SQL independiente de endurecimiento:** [propuesta_endurecimiento_alertas_fase0422.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/propuesta_endurecimiento_alertas_fase0422.sql) (separada de las 5 migraciones validadas). Comprobada en PostgreSQL `17.12` local junto al trigger `fase025_trg_alerta_publica_leida` y el flujo `chat03_enviar_solicitud` (`{"ok":true,"alertas_trigger_y_endurecimiento":"VERIFICADO"}`).

### 8.2 Dictamen final de instalación
> **`APTO PARA INSTALAR`** (etapa pasiva: migraciones `20261218000001` a `20261218000005`).
>
> La instalación inicial mantiene `private.fase024_configuracion.habilitada = false` (sin `pg_cron`), deja `private.fase025_cola_push` en `'pendiente_configuracion_remota'` (sin `pg_net` ni FCM) y conserva intactos los controles comerciales actuales (`inventario = true`, `ventas_externas = true`, `confirmar_pedidos = false`). No iniciar ninguna ejecución remota hasta recibir autorización expresa.

### 8.3 Comandos PowerShell listos para instalación ordenada y verificación (NO ejecutar sin autorización)

Desde la carpeta `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`:

```powershell
# 1/5 · Copiar FASE-02.1 (motor de evaluación)
Get-Content -Raw -Encoding UTF8 .\supabase\migrations\20261218000001_fase021_motor_evaluacion.sql | Set-Clipboard
```
```powershell
# 2/5 · Copiar FASE-02.2 (cosecha real y periodos comerciales)
Get-Content -Raw -Encoding UTF8 .\supabase\migrations\20261218000002_fase022_cosecha_periodos.sql | Set-Clipboard
```
```powershell
# 3/5 · Copiar FASE-02.3 (propuestas persistentes)
Get-Content -Raw -Encoding UTF8 .\supabase\migrations\20261218000003_fase023_propuestas_asistidas.sql | Set-Clipboard
```
```powershell
# 4/5 · Copiar FASE-02.4 (control operativo apagado por defecto)
Get-Content -Raw -Encoding UTF8 .\supabase\migrations\20261218000004_fase024_programacion_control.sql | Set-Clipboard
```
```powershell
# 5/5 · Copiar FASE-02.5 (bandeja interna y cola push pasiva)
Get-Content -Raw -Encoding UTF8 .\supabase\migrations\20261218000005_fase025_notificaciones_avisos.sql | Set-Clipboard
```
```powershell
# Verificación posterior READ ONLY en SQL Editor
Get-Content -Raw -Encoding UTF8 .\agents\verificacion_fase041_post.sql | Set-Clipboard
```

### 8.4 Comandos para registrar exclusivamente las 5 migraciones tras verificar su instalación
*(No ejecutar `db push` ni ejecutar antes de confirmar `verificacion_fase041_post.sql` y autorización expresa.)*

```powershell
$proyecto = 'tatxjpawpldvlfsxozxd'
npx.cmd supabase@3 migration list --remote=$proyecto
npx.cmd supabase@3 migration repair 20261218000001 20261218000002 20261218000003 20261218000004 20261218000005 --status applied --remote=$proyecto
if ($LASTEXITCODE -ne 0) { throw 'Revisar el historial remoto antes de continuar' }
npx.cmd supabase@3 migration list --remote=$proyecto
```
