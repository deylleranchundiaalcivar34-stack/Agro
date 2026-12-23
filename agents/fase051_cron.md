# AGRO+ · FASE-05.1: Configuración y habilitación manual de Supabase Cron

## 1. Alcance y estado verificado del repositorio

- **Rama verificada:** `feature/products-crud` (`HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`).
- **Estado remoto confirmado por la usuaria (antes de FASE-05.1):**
  - Migraciones `20261218000001` a `20261218000005` instaladas y registradas (`OK_PASIVA`, `12/12` tablas privadas con RLS, `19/19` RPC verificadas).
  - Programación desactivada (`habilitada = false`), `0` reglas agrícolas, `0` propuestas activas y `0` notificaciones.
  - Controles comerciales vigentes: `inventario = true`, `ventas_externas = true`, `confirmar_pedidos = false`.
  - En la inspección remota previa: PostgreSQL `17.11`, `TimeZone = UTC`, `cron.timezone = GMT`, `pg_cron` `1.6.4` disponible pero no instalado.
- **Restricciones respetadas:** No se modificó `main`, no se realizó `commit`/`push`, no se consultó `.env`, no se utilizó Docker, no se ejecutó SQL remoto ni `db push` / `migration repair`, no se habilitó `pg_net` ni envíos push, no se habilitaron pedidos ni se inventaron periodos comerciales.

---

## 2. Reutilización de FASE-02.4 y política de horarios

FASE-05.1 reutiliza íntegramente los objetos ya instalados por [20261218000004_fase024_programacion_control.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261218000004_fase024_programacion_control.sql):

- Tabla singleton `private.fase024_configuracion` (job único `nombre_tarea = 'agro_fase024_evaluacion_periodica'`, validador `private.fase024_cron_valido(text)` que exige intervalo mínimo de 15 minutos).
- Punto de entrada `private.fase024_ejecutar_programado('cron')` con bloqueo asesor no bloqueante `pg_try_advisory_xact_lock(hashtextextended('agro:fase023:lote', 0))`, registro de corridas en `private.fase024_historial_programacion`, disyuntor automático (`max_fallos_consecutivos = 3`) y cero escrituras sobre tablas comerciales (`productos`, `historial_fases_producto`, `movimientos_inventario`, `ventas_externas`, `pedidos`, `detalles_pedido`, `reservas_pedido`, `agro_operaciones_comerciales`, `negociaciones_comerciales`).
- Adaptador `private.fase024_sincronizar_pg_cron()`, que invoca `cron.schedule(nombre_tarea, cron_expresion, 'SELECT private.fase024_ejecutar_programado(''cron'');')` cuando `habilitada = true` y `cron.unschedule(jobid)` cuando `habilitada = false`.

### Horario inicial (`00:00, 06:00, 12:00 y 18:00 America/Guayaquil`) y reconfiguración futura

- Ecuador (`America/Guayaquil`) permanece todo el año en `UTC-5`.
- Con `TimeZone = UTC` y `cron.timezone = GMT` verificados en Supabase:
  - `00:00, 06:00, 12:00, 18:00 America/Guayaquil` equivalen exactamente a `05:00, 11:00, 17:00, 23:00 UTC/GMT`, por lo que la expresión aplicada es **`0 5,11,17,23 * * *`**.
  - [fase051_configurar_activar_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_configurar_activar_cron.sql) comprueba en tiempo de ejecución `cron.timezone` (y `TimeZone` si fuese necesario): aplica `'0 5,11,17,23 * * *'` en `GMT`/`UTC` y `'0 0,6,12,18 * * *'` solo si `cron.timezone = 'America/Guayaquil'`, abortando ante cualquier otro valor inesperado.
- Para cambiar posteriormente la frecuencia (por ejemplo a evaluación cada 60 minutos con **`'0 * * * *'`**) sin duplicar trabajos en `cron.job`, se emplea [fase051_cambiar_frecuencia_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_cambiar_frecuencia_cron.sql): actualiza `private.fase024_configuracion.cron_expresion` y llama a `private.fase024_sincronizar_pg_cron()`, que actualiza el mismo `jobname` (`agro_fase024_evaluacion_periodica`) en sitio y verifica `count(*) <= 1`.

---

## 3. Inventario de entregables

### Scripts SQL manuales (`Agro/agents/`)

| Paso | Archivo | Modo | Propósito y resultado esperado |
| --- | --- | --- | --- |
| 0 | [fase051_inspeccion_previa.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_inspeccion_previa.sql) | `REPEATABLE READ READ ONLY` + `ROLLBACK` | Verifica zona horaria, disponibilidad de `pg_cron`, historial remoto completo (exige `CONFORME_64`), configuración `LISTA_PARA_CONFIGURAR` y ausencia de trabajos previos. |
| 1 | [fase051_instalar_pg_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_instalar_pg_cron.sql) | `BEGIN ... COMMIT` | Ejecuta `CREATE EXTENSION IF NOT EXISTS pg_cron;` verificando `cron.job`, `cron.job_run_details`, `cron.schedule`, `cron.unschedule`, `TimeZone = UTC`, `habilitada = false` y controles intactos. |
| 2 | [fase051_configurar_activar_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_configurar_activar_cron.sql) | `BEGIN ... COMMIT` | Retira duplicados legados si existieran, fija `0 5,11,17,23 * * *` (`UTC/GMT`), activa `habilitada = true`, sincroniza un único job activo (`agro_fase024_evaluacion_periodica`) y exige controles intactos. |
| 3 | [fase051_prueba_controlada.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_prueba_controlada.sql) | `BEGIN ... COMMIT` | Ejecuta `private.fase024_ejecutar_programado('manual_admin', NULL, NULL, false)` y verifica mediante huella MD5 de 9 tablas comerciales que `huella_comercial_intacta = true` y `confirmar_pedidos = false`. |
| 4 | [fase051_verificar_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_verificar_cron.sql) | `REPEATABLE READ READ ONLY` + `ROLLBACK` | Audita `cron.job` (`ACTIVO_UNICO` o `PAUSADO_LIMPIO`), últimas 20 corridas en `cron.job_run_details`, últimas 15 en `fase024_historial_programacion`, `fallos_consecutivos`, `cursor_pendiente`, deduplicación e integridad de controles. |
| Opc. | [fase051_cambiar_frecuencia_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_cambiar_frecuencia_cron.sql) | `BEGIN ... COMMIT` | Plantilla para cambiar la cadencia (p. ej. a `'0 * * * *'` cada 60 min) conservando un único registro en `cron.job`. |
| Pausa | [fase051_pausar_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_pausar_cron.sql) | `BEGIN ... COMMIT` | Pone `habilitada = false` y desprograma la tarea en `cron.job` (`trabajos_cron_activos = 0`) sin borrar reglas, propuestas, avisos ni historial. |

### Actualización de HAB-06.2

- [hab062.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/hab062.cjs): incorpora las cinco migraciones formales `20261218000001` a `20261218000005` en el grupo `'fase02'`, elevando `totalEsperado` de `59` a `64` (exige versión presente y acepta `r.name` nulo/vacío o coincidente tras `migration repair`, rechazando nombres distintos). Mantiene `confirmar_pedidos = false` sin generar ni autorizar su activación en FASE-05.1.
- [pruebas_hab062_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_hab062_local.cjs): ampliado a **30 casos** cubriendo las 64 migraciones, `name NULL` en `fase02`, faltantes, sustituciones y renombres en `20261218*`.
- [hab062_ventas_pedidos.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/hab062_ventas_pedidos.md): actualiza la nota de lectura previa de `59` a `64` versiones tras ejecutar `fase051_inspeccion_previa.sql`, aclarando expresamente no habilitar `confirmar_pedidos` en FASE-05.1.

---

## 4. Comandos PowerShell (copiar al portapapeles y pegar manualmente en SQL Editor)

Ejecutar desde `C:\Users\saqui\Desktop\Proyecto_agro+\Agro` en el orden exacto siguiente (pegar **un bloque por vez** en una pestaña nueva del SQL Editor de Supabase):

### Paso 0 · Inspección previa obligatoria (solo lectura)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase051_inspeccion_previa.sql | Set-Clipboard
```
- **Esperado:** `01_entorno = OK` (`cron_recomendado_00_06_12_18_gye = "0 5,11,17,23 * * *"`), `02_extension_pg_cron = DISPONIBLE_NO_INSTALADA` (o `INSTALADA`), `03_historial_migraciones = CONFORME_64`, `05_estado_fase024 = LISTA_PARA_CONFIGURAR` (`controles_comerciales = {"inventario": true, "ventas_externas": true, "confirmar_pedidos": false}`). Si `03_historial_migraciones` reporta `DIFERENCIA_HISTORIAL`, **detenerse** y revisar `04_historial_completo` antes de continuar.

### Paso 1 · Instalar `pg_cron`
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase051_instalar_pg_cron.sql | Set-Clipboard
```
- **Esperado:** 1 fila con `extension = pg_cron`, `version = 1.6.4`, `timezone_bd = UTC`, `cron_timezone = GMT`, `uso_esquema_cron = true`, `programacion_habilitada = false`, `controles_comerciales` sin cambios.

### Paso 2 · Configurar horario Ecuador (`0 5,11,17,23 * * *` UTC) y activar trabajo único
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase051_configurar_activar_cron.sql | Set-Clipboard
```
- **Esperado:** 1 fila con `jobname = agro_fase024_evaluacion_periodica`, `schedule = 0 5,11,17,23 * * *`, `command = SELECT private.fase024_ejecutar_programado('cron');`, `active = true`, `habilitada = true`, `fallos_consecutivos = 0`, `confirmar_pedidos = false`.

### Paso 3 · Ejecución controlada de prueba (invariancia comercial)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase051_prueba_controlada.sql | Set-Clipboard
```
- **Esperado:** 1 fila con `estado = completado`, `origen = manual_admin`, `huella_comercial_intacta = true`, `controles_comerciales = {"inventario": true, "ventas_externas": true, "confirmar_pedidos": false}`. Sin reglas configuradas se esperan `generadas = 0`, `reactivadas = 0`, `invalidadas = 0`.

### Paso 4 · Verificar trabajo programado, historial y deduplicación (solo lectura)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase051_verificar_cron.sql | Set-Clipboard
```
- **Esperado:**
  - `01_trabajo_pg_cron | ACTIVO_UNICO` (`trabajos_cron` con exactamente 1 elemento, `fallos_consecutivos = 0`).
  - `02_historial_pg_cron | SIN_ERRORES_CRON`.
  - `03_historial_fase024 | OK`.
  - `04_deduplicacion_y_controles | INTEGRO` (`propuestas_activas_duplicadas = 0`, `avisos_duplicados = 0`, `notificaciones_duplicadas = 0`, `confirmar_pedidos = false`).

### Paso 5 · Verificar HAB-06.2 actualizado (solo lectura, opcional de conciliación)
```powershell
node .\agents\hab062.cjs verificar --base64 | ForEach-Object { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($_)) } | Set-Clipboard
```
- **Esperado:** `total = 64`, `registradas = 3`, `pendientes` y `diferencias` nulos, `historial_conforme = true`, `confirmar_pedidos = false`. **No ejecutar** `hab062.cjs activar confirmar_pedidos`.

### Procedimiento de cambio de frecuencia (solo si se requiere en el futuro, p. ej. cada 60 min `'0 * * * *'`)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase051_cambiar_frecuencia_cron.sql | Set-Clipboard
```

### Procedimiento seguro de pausa (no destructivo)
```powershell
Get-Content -Raw -Encoding UTF8 .\agents\fase051_pausar_cron.sql | Set-Clipboard
```
- **Esperado:** `habilitada = false`, `trabajos_cron_activos = 0`, conservando `historial_preservado`, `propuestas_preservadas` y `controles_comerciales`.

---

## 5. Pruebas ejecutadas y límites de cobertura

Ejecutadas sobre clúster PostgreSQL `17.12` local desechable en `127.0.0.1` con `TimeZone = UTC` (sin Docker, sin tocar producción):

1. **`agents/pruebas_hab062_local.cjs`:** **30/30 casos aprobados** (manifiesto actualizado de `64` versiones = `46 base + 8 mapas + 3 hab + 2 reconocimiento + 5 fase02`, soporte de `name NULL` tras `migration repair`, rechazo de versiones faltantes/sustituidas/renombradas y pausas independientes).
2. **`agents/pruebas_fase051_local.cjs`:** **5/5 grupos aprobados**:
   - Inspección previa `READ ONLY` (`CONFORME_64`, `LISTA_PARA_CONFIGURAR`) y `hab062.cjs verificar` con `confirmar_pedidos = false`.
   - Configuración y activación en `UTC` (`0 5,11,17,23 * * *`) con limpieza de un job legado duplicado, garantizando `count(*) = 1`.
   - Reconfiguración ida y vuelta (`0 * * * *` ↔ `0 5,11,17,23 * * *`) conservando el mismo `jobid` único y rechazando `*/5 * * * *`.
   - Prueba controlada (`fase051_prueba_controlada.sql`), corridas repetidas sin duplicados en `fase023_propuestas`/`fase023_eventos_aviso`, exclusión mutua ante solapamiento (`omitido_solapamiento`), verificación `READ ONLY` (`fase051_verificar_cron.sql`) e invariancia MD5 de las 9 tablas comerciales.
   - Pausa segura no destructiva (`fase051_pausar_cron.sql`) dejando `0` jobs y conservando historial, propuestas y controles.

### Diferencia entre comprobación local/simulada y comprobación real pendiente

- **Local real (PostgreSQL 17.12):** se ejecutaron los SQL literales de inspección, configuración, prueba controlada, verificación, pausa y `HAB-06.2`, además de toda la lógica `private.fase024_*` y su bloqueo asesor real entre dos conexiones concurrentes.
- **Simulado en local:** el esquema `cron` (`cron.job`, `cron.job_run_details`, `cron.schedule`, `cron.unschedule`) se simuló con tablas y funciones PL/pgSQL en PG17 local porque la instalación local en Windows no incluye los binarios C de `pg_cron`.
- **Pendiente de verificación real en Supabase Cloud:** ejecución manual de `CREATE EXTENSION IF NOT EXISTS pg_cron;` ([fase051_instalar_pg_cron.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase051_instalar_pg_cron.sql)), permisos efectivos de ejecución en background worker gestionado por Supabase y confirmación del primer disparo automático de `cron.job_run_details` en el horario `05:00/11:00/17:00/23:00 UTC`.

---

## 6. Riesgos y bloqueos conocidos

1. **Bloqueo funcional de evaluación sin reglas agrícolas:** mientras no se configuren periodos comerciales desde FASE-03.2 (`agro_admin_configurar_periodos`), `pg_cron` ejecutará sin errores pero evaluará únicamente cosechas confirmadas/preventa, no transiciones por días en Venta directa o Canales alternativos.
2. **Despacho push aún deshabilitado (`pg_net` / `send-push`):** la automatización podrá generar propuestas y avisos internos cuando existan reglas o cosechas, pero los envíos push externos permanecen pasivos hasta una fase posterior autorizada.
3. **Permisos gestionados de `pg_cron` en Supabase SQL Editor:** el rol estándar del SQL Editor (`postgres`) puede instalar y programar `cron`, pero no debe modificarse ni transferirse propiedad de objetos `cron` ni cambiar `TimeZone` global.

---

## 7. Resultado aprobado en producción (registrado al cierre de FASE-05.1)

- **Migraciones y esquema:** `64` migraciones remotas conciliadas (`20261218000001` a `20261218000005` instaladas y registradas), `12` tablas privadas y `19` RPC verificadas.
- **Programación periódica:** `pg_cron 1.6.4` instalado en producción con trabajo único `agro_fase024_evaluacion_periodica` activo y frecuencia `0 5,11,17,23 * * *` (`UTC`, equivalente a cada seis horas `00:00, 06:00, 12:00 y 18:00 America/Guayaquil`).
- **Primera evaluación manual controlada:** completada sobre `12` productos en `177 ms`, con cero errores y huella comercial intacta (`inventario = true`, `ventas_externas = true`, `confirmar_pedidos = false`).
- **Pendiente al cierre de FASE-05.1:** primera ejecución automática programada por horario y configuración posterior de reglas comerciales en `private.fase021_reglas`.
