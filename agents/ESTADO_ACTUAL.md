# ESTADO ACTUAL · Agro+

**Fecha de corte:** 21 de diciembre de 2026 (`03:20 UTC`)  
**Directorio:** `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`  
**Rama:** `feature/products-crud` · **HEAD:** `12df3034df13399b9346329c56c4dac1709579b5`

Este documento distingue explícitamente entre:
1. Lo **implementado y validado localmente**.
2. Lo **desplegado o confirmado en Supabase remoto** (según reportes previos).
3. Lo **pendiente de inspección, despliegue y prueba en dispositivo real**.

---

## 1. Estado por frente de trabajo

### A. Automatización de fases (`FASE-02` a `FASE-07`)

| Etapa | Estado | Evidencia / Ubicación | Desplegado en Supabase |
|---|---|---|---|
| `FASE-02.1` a `FASE-02.5` | Completada | `supabase/migrations/20261218000001..000005` + `agents/fase021..025_*` | **Sí** (reportado en `fase051_cron.md`: `64` migraciones tras FASE-05.1) |
| `FASE-03.1` y `FASE-03.2` | Completada | Flutter (`PhaseRepository`, `AdminCommercialRulesView`, etc.) | Cliente bajo flag `AGRO_ASSISTED_PHASES_ENABLED` |
| `FASE-04.1` y `FASE-05.1` | Completada | `pg_cron` `1.6.4` activo (`0 5,11,17,23 * * *` UTC) | **Sí** (reportado en `fase051_cron.md` y `fase061_pruebas_android.md`) |
| `FASE-05.2` y `FASE-06.1` | En pausa parcial / discrepancia histórica | `send-push/handler.ts`, `phase_push.ts`, `supabase/reversion/send-push_v16/` | Reportado en pausa en `fase052_despliegue_send_push.md` (`v16`), pero reportado como activo (`v18`, despacho cada 2 min) en contexto de `fase071_analisis.md` — **verificar en remoto** |
| `FASE-07.1` y `FASE-07.2` | Completadas | `agents/fase071_analisis.md`, `agents/fase071_inspeccion.sql` | Inspección previa ejecutada por usuario (87 referencias, 36 alias, 13 productos) |
| `FASE-07.3` | **Cerrada históricamente en local y desplegada** | `agents/fase073_modelo_motor_local.sql`, `agents/fase073_modelo_motor.md`, `agents/pruebas_fase073_local.cjs`, `supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql` | **Sí (`FASE073=true` desde FASE-07.5.5.A)** |
| `FASE-07.4` | **Completada y cerrada funcionalmente en `FASE-07.6`** | `lib/features/products/*`, `lib/features/admin/*`, `test/fase074_agricultural_types_test.dart`, `agents/fase074_integracion_flutter.md`, [fase07_pendientes_finales.md](fase07_pendientes_finales.md) (terminología `"Tipo agrícola principal"`, vínculo fijo en variedades y fecha real al comprador implementadas posteriormente) | **Sí (`AGRO_AGRICULTURAL_TYPES_ENABLED` configurable por compilación; `false` por defecto en código)** |
| `FASE-07.5.1` | **Completada** | `agents/fase075_1_preparacion_despliegue.md`, `agents/inspeccion_previa_fase075_org06.sql` | Solo lectura (script preparado) |
| `FASE-07.5.2` | **Completada (07.5.2.A–E)** | Conciliación completa en [fase0752_c_firmas_dependencias.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0752_c_firmas_dependencias.md), [fase0752_d_compatibilidad_seguridad.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0752_d_compatibilidad_seguridad.md) y [fase0752_e_plan_migraciones.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0752_e_plan_migraciones.md) (`0` bloqueantes técnicos de esquema, `6` ajustes definidos, `64` migraciones remotas vs `54` locales) | **No** (sin migraciones nuevas en `supabase/migrations/`) |
| `FASE-07.5.3` | **Cerrada localmente en D.6** | [Dictamen, hashes y lista previa al despliegue](fase0753_d6_cierre_validacion_local.md). A–C formalizadas y D completada. | **No desplegada en esta etapa** |
| `FASE-07.5.4.A` | **Cerrada en local** | [Respaldo, recuperación y requisitos](fase0754_a_preparacion_despliegue.md). Respaldo externo completo (`Agro.zip`, `manifiesto.json`, `SHA256.txt`, `Recuperar.ps1`, `README_RECUPERACION.md`; 178 archivos verificados). [Consulta previa](fase0754_a_previa.sql) ejecutada en B. | **No aplica (solo código local)** |
| `FASE-07.5.4.B` | **Aprobada en remoto** | `64` migraciones (`20261218000005`, MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`), `8/8` funciones, `14` triggers, `13` productos (`1` orgánico histórico `5 lb`), `5` reservas (`1` abierta), `0` anomalías, `3` controles y `2` Cron activos. Usuario decidió continuar sin `pg_dump` (sin contraseña de BD). | **Línea base remota vigente** |
| `FASE-07.5.4.C` | **Aprobada y ejecutada** | [Guía de despliegue, postchecks y reversión](fase0754_c_despliegue_reversion.md). En remoto: `FASE-07.3` `5/5`, `ORG-03` `5/5`, `ORG-04` `6/6` (`16/16 OK_LISTO`), controles en `false`. | **Instalación pasiva completada** |
| `FASE-07.5.4.D` | **Cerrada y verificada en remoto** | Registro e historial cerrados (`67` migraciones, última `20261219000003`, `64` previas MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`, `22/22` checks). Sin respaldo `pg_dump` de datos remotos. | **Despliegue pasivo completo** |
| `FASE-07.5.5.A` | **Cerrada y verificada en remoto** | [Informe de activación](fase0755_a_activacion_progresiva.md). Postcheck remoto aprobado (`00_RESUMEN_GLOBAL = OK_LISTO`, `5/5`): `FASE073=true`, `ORG03=false`, `67` migraciones intactas (`20261219000003`), `64` previas MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`, `private.fase021_evaluar` delega al nuevo motor, `1` reserva abierta bloqueada, `id_regla=1` intacta, `3` controles comerciales `true`, `0` anomalías, `2` Cron activos y `0` no comerciales. **Excepción vigente sin `pg_dump` (Supabase Free / sin contraseña de BD).** | **Activación exclusiva completada** |
| `FASE-07.6` | **P1–P8 + flujo principal P9–P12 aprobados; cierre funcional + migración `70` desplegada; secundarias P9–P12 pendientes** | [Informe](fase076_pruebas_android.md), [20261221000001_fase076_fecha_cosecha_publica.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261221000001_fase076_fecha_cosecha_publica.sql), `test/fase076_real_harvest_public_test.dart`. Terminología `"Tipo agrícola principal"` / `"Definir como tipo principal"`, ajuste responsivo sin desbordamiento en admin, vínculo fijo en variedades y lectura acotada `agro_consultar_fecha_cosecha_publica(uuid)` diferenciada en detalle comprador. **Suite completa `592` aprobadas / `2` omitidas / `0` fallidas, `flutter analyze` `0`, PG17 `5/5`.** APK piloto previo pre-activación ORG07: `EE14D93116635EC02E2E0467AA3A141AC019DE147426BADE71BE354D3A955575` (`202,568,367` bytes). | **Sí: migración `70` (`20261221000001`) desplegada y registrada (`71` migraciones vigentes, `FASE073=true`, `ORG03=true`, `ORG07=true`, comercio activo). Verificación física de fecha real al comprador + secundarias P9–P12 pendientes en `ORG-07.5.4`. Excepción sin `pg_dump` vigente.** |

### B. Aprovechamiento orgánico (`ORG-01` a `ORG-07`)

| Etapa | Estado | Evidencia / Ubicación | Desplegado en Supabase |
|---|---|---|---|
| `ORG-01` y `ORG-02` | Completadas | `agents/organico01_analisis.md`, `agents/organico01_inspeccion.sql` | Solo inspección previa (1 lote orgánico de 5 lb sin libro) |
| `ORG-03` | **Completada y activa en producción** | `agents/organico03_ofertas_local.sql`, `agents/organico03_ofertas.md`, [20261219000002_org03_ofertas_aprovechamiento_organico.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql) | **Sí, activa (`ORG03=true` desde `ORG-06.5`, verificada en `71` migraciones)** |
| `ORG-04` | **Completada y activa en producción** | `agents/organico04_chat_local.sql`, `agents/organico04_chat.md`, [20261219000003_org04_chat_consultas_organicas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql) | **Sí (`16` solicitudes históricas en `'comercial'`, `ORG03=true`)** |
| `ORG-05` (Grupos A–D) | **Completada en Flutter (`false` por defecto en código)** | `lib/features/products/*`, `lib/features/chat/*`, `test/organico05_grupo_{a,b,c,d}_test.dart`, `agents/organico05_*.md` | **Cliente integrado en `feature/products-crud`; bandera `AGRO_ORGANIC_OFFERS_ENABLED` configurable en compilación (`false` por defecto)** |
| `ORG-06` | **ORG-06.5 cerrada (`OK_ACTIVACION` `12/12`) · ORG-06.6 integrada en matriz conjunta `ORG-07.5.4`** | **ORG-06.5 cerrada en producción** (`OK_ACTIVACION`, `12/12`, `0` alertas, `ORG03=true`, `FASE073=true`, Cron/comercio activos). **ORG-06.6** aprobada localmente (`flutter analyze` `0`, dirigidas `44/44`, general `592/2/0`), consolidada en [org07_despliegue_y_matriz_android.md](org07_despliegue_y_matriz_android.md) (`M1–M8`). | **`ORG03=true`, `FASE073=true` y `ORG07=true` en remoto. Pruebas físicas Android pendientes en `ORG-07.5.3` / `ORG-07.5.4` (ningún dispositivo Android conectado al corte).** |
| `ORG-07` | **ORG-07.4 y ORG-07.5.1–2 cerradas y verificadas en producción · ORG-07.5.3–4 preparadas** | [20261221000002_org07_entregas_organicas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261221000002_org07_entregas_organicas.sql), `OrganicDelivery*`, `OrganicDeliverySection`, `test/organico07_deliveries_test.dart`, PG17 `5/5` + `5/5`, [org07_despliegue_y_matriz_android.md](org07_despliegue_y_matriz_android.md). Evidencia remota: `OK_PREVIA_ORG07` (`4/4`) → `71` migraciones (`20261221000002`, huella `333cf66f3a1a35fae4f53e1505163e41`) → `OK_PASIVA_71` (`4/4`) → activación `21/12/2026 03:20:01.546769 UTC` → `OK_ACTIVA_ORG07` (`4/4`, `0` alertas, `FASE073=true`, `ORG03=true`, `ORG07=true`, `1` evento auditoría, `0` entregas iniciales). | **Sí, activa en remoto (`ORG07=true`). Pruebas físicas Android con 7 banderas pendientes (`ORG-07.5.3` / `ORG-07.5.4`, sin teléfono Android conectado).** |

---

## 2. Resultados de pruebas reportados vs verificados

- **D.6 · 19 de diciembre de 2026.** Cierre documental sin repetir suites. PostgreSQL 13/13 grupos individuales, 11/11 regresiones históricas y 5/5 conjuntos. Flutter 65/65 dirigidas, 581 aprobadas, 2 omisiones previas, 0 fallos y análisis limpio. Matrices independientes 4/4. Los tres SHA-256 coinciden y los cuatro valores iniciales son false. Pendientes la inspección remota actualizada y las pruebas reales de Android, APK anteriores, Cron y FCM.

- **[D.5.B.1 aprobada localmente](fase0753_d5b1_compatibilidad_controles.md), 19 de diciembre de 2026.** Corregidos los dos fallos de [D.5.B](fase0753_d5b_regresion_flutter.md) mediante SQLSTATE y DETAIL específicos. Flutter 3.47.6 y Dart 3.13.5. Análisis limpio, dirigidas 65/65, completa 581 aprobadas, 2 omisiones previas y 0 fallidas. Cuatro combinaciones simuladas y chat aceptado verificados. Flags por defecto apagados y hashes intactos. D.6 pendiente de autorización.

- **19 de diciembre de 2026.** El responsable confirmó D.2 con 5/5 grupos y la liberación de `57492` tras esa ejecución. Se conserva el auxiliar corregido por Antigravity.
- **D.3 (ORG-03) aprobada el 19 de diciembre de 2026.** Tras corregir el esquema de extensiones, la representación booleana y la lectura de fases por el invocador, el auxiliar ejecutó solo B en PostgreSQL 17 temporal. Primer intento de esta ronda, salida 0, 3/3 grupos. Se validaron instalación pasiva y ACL, conciliación explícita del histórico de 5 lb, concurrencia y desactivación/reactivación sin cambios comerciales. Se conservó la exigencia de SQLSTATE `23514`.
- **Evidencia.** `%TEMP%\agro_pg17_logs_20261219_012057_0a7a6c\1_pruebas_fase0753_b_local_stdout.log` y `pg_ctl_stop_stdout.log`. Puerto `57492` libre antes y después, servidor detenido y directorio temporal eliminado. B y C pasaron `node --check`.
- **D.4 (ORG-04) aprobada el 19 de diciembre de 2026.** Solo se ejecutó la suite C contra PostgreSQL 17 temporal. El primer intento falló en JavaScript por el alcance de `convHistorica`. Tras devolver el ID de la sala histórica desde `prepararEntorno()`, el primer reintento terminó con código 0 y 5/5 grupos. Se mantuvieron las aserciones y las tres migraciones conservaron sus SHA-256.
- **Cobertura de D.4.** Instalación pasiva, solicitudes históricas y lectura de las 13 columnas anteriores, consultas orgánicas y comerciales en una sala, permisos, idempotencia, aceptación y rechazo, privacidad, bloqueo comercial, retiro concurrente, separación de ciclos y continuidad de mensajes con ORG-03 apagado. FASE-07.3 permaneció desactivada. Se comprobó la autorización push en SQL, sin envío real ni prueba de APK.
- **Registro de D.4.** `%TEMP%\agro_pg17_logs_20261219_012452_e6163b\1_pruebas_fase0753_c_local_stdout.log` y `pg_ctl_stop_stdout.log`. Puerto 57492 libre antes y después, clúster temporal eliminado.
- **[D.5.A aprobada](fase0753_d5a_regresion_postgresql.md) el 19 de diciembre de 2026.** 11/11 suites históricas y 5/5 grupos conjuntos sobre A+B+C, con 4/4 combinaciones de controles. Primer intento 4/5 por asumir una fila de oferta antes de ofrecer. Primer reintento aprobado tras consultar el saldo orgánico mediante RPC. Integridad comercial local confirmada, SHA-256 sin cambios, clústeres eliminados y puerto 57493 libre. Sin validación remota ni Flutter en esa etapa.

- **Reportado por Codex al cierre de `ORG-05` Grupo D ([organico05_grupo_d.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_grupo_d.md)):**
  - `flutter analyze --no-pub`: **0 incidencias** (`No issues found!`).
  - `flutter test --no-pub --no-test-assets`: **576 pruebas aprobadas, 2 omitidas preexistentes, 0 fallidas** (incluye `fase074_agricultural_types_test.dart`, `organico05_grupo_a..d_test.dart`, `admin_commercial_rules_test.dart`, `phase_proposals_integration_test.dart` y 4 combinaciones de flags).
  - PostgreSQL 17 local (`pruebas_organico03_local.cjs`): **5/5 grupos aprobados**.
  - PostgreSQL 17 local (`pruebas_organico04_local.cjs`): **4/4 grupos aprobados**.
  - PostgreSQL 17 local (`pruebas_fase073_local.cjs`): **5/5 grupos aprobados**.
- **Verificación directa durante este reconocimiento (18/12/2026):**
  - Verificada la existencia y contenido de todos los archivos Flutter, migraciones (`54` archivos en `supabase/migrations/`), prototipos SQL locales, suites de prueba en `test/` y documentos en `agents/`.
  - **Limitación del entorno sandbox:** al intentar ejecutar `flutter analyze --no-pub` y `flutter test --no-pub --no-test-assets` desde el entorno restringido, el sistema devolvió `Acceso denegado` al binario externo `flutter`, por lo que las cifras de pruebas Flutter se mantienen como **reportadas por Codex** (no re-ejecutadas en esta sesión).
- **Pruebas reales pendientes en dispositivo Android:**
  - [fase074_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase074_pruebas_android.md): todas pendientes (requieren despliegue de `FASE-07.3`).
  - [organico05_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_pruebas_android.md): Bloques A y B marcados como `Pendiente`.

---

## 3. Estado del árbol Git (respaldo en `origin/feature/products-crud`)

- **Rama y último commit confirmado:** `feature/products-crud` en `12df3034df13399b9346329c56c4dac1709579b5` (`4a4f285`, `2d6f7e3`, `b7e6138`, `12df303` sobre `d6019a4`).
- **Modificados actuales sin commit:** únicamente esta actualización documental en `agents/ESTADO_ACTUAL.md`, `agents/HANDOFF.md` y `agents/org07_despliegue_y_matriz_android.md` (sin commit ni push todavía por instrucción expresa).
- **Exclusiones locales permanentes (sin seguimiento Git):** capturas `.csv` (incluidas `agents/resultados_fase0752.csv`, `agents/resultados_fase0752_d.csv` y `.agents/`), archivos `.zip` de respaldo y `.env*`.
