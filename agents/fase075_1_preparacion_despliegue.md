# FASE-07.5.1 — Preparación del despliegue e inspección remota conjunta (`FASE-07.3` + `ORG-03` + `ORG-04`)

**Fecha:** 18 de diciembre de 2026  
**Rama:** `feature/products-crud`  
**HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Feature flags en Flutter (por defecto):**
- `AGRO_AGRICULTURAL_TYPES_ENABLED=false`
- `AGRO_ORGANIC_OFFERS_ENABLED=false`

> [!IMPORTANT]
> Etapa exclusivamente preparatoria y de solo lectura. No se ha ejecutado SQL remoto, no se han modificado migraciones en `supabase/migrations/`, no se han activado flags ni se han alterado controles comerciales.

---

## 1. Diagnóstico local verificado

- **Estado Git:** Trabajo sobre `feature/products-crud` con `HEAD d6019a41919ffee36e8db7706a193f69ba5991c0` y todos los artefactos previos conservados.
- **Migraciones locales actuales:** `54` archivos `.sql` en `Agro/supabase/migrations/` (desde `20261030210826_security_foundation.sql` hasta `20261218000005_fase025_notificaciones_avisos.sql`). La última referencia remota documentada fue de `64` migraciones tras FASE-05.1 (diferencia histórica ya conocida respecto a `59` remotas / `49` locales previas a FASE-04.1), por lo que **no se asume** que sigan siendo `64` sin ejecutar la inspección remota.
- **Implementación local validada en PostgreSQL 17 y Flutter:**
  - `FASE-07.3` (`agents/fase073_modelo_motor_local.sql`): 5/5 grupos aprobados en PG17.
  - `FASE-07.4`: integrado en Flutter bajo `AGRO_AGRICULTURAL_TYPES_ENABLED=false`.
  - `ORG-03` (`agents/organico03_ofertas_local.sql`): 5/5 grupos aprobados en PG17.
  - `ORG-04` (`agents/organico04_chat_local.sql`): 4/4 grupos aprobados en PG17.
  - `ORG-05` (Grupos A, B, C y D): **576 pruebas Flutter aprobadas, 2 omitidas preexistentes, 0 fallidas**, `flutter analyze --no-pub` con **0 incidencias**, 4 combinaciones de flags verificadas.

---

## 2. Objetivo de cada sección en `agents/inspeccion_previa_fase075_org06.sql`

El script [inspeccion_previa_fase075_org06.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_previa_fase075_org06.sql) abre una transacción `BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;`, fija `statement_timeout = '30s'`, devuelve un único conjunto tabular `(seccion, objeto, estado, detalle)` exportable a CSV y termina con `ROLLBACK;`. Todas las lecturas sobre tablas opcionales se protegen mediante `to_regclass(...)` y `query_to_xml(...)`, sin invocar RPC ni exponer PII, tokens FCM, contraseñas, secretos de Vault, mensajes ni coordenadas.

| Sección | Propósito específico |
| --- | --- |
| `00_sesion_y_extensiones` | Verifica versión de PostgreSQL, `TimeZone`, `cron.timezone`, `hoy_ecuador`, overrides por rol/BD, estado de extensiones (`pg_cron`, `pg_net`, `pgcrypto`, `supabase_vault`, `unaccent`, `pg_trgm`) y trabajos/resumen de ejecuciones en `cron.job` / `cron.job_run_details`. |
| `01_migraciones` | Inspecciona `supabase_migrations.schema_migrations` completo (total, última versión, MD5 y listado versión/nombre) para detectar cualquier migración del equipo posterior a `20261218000005`. |
| `02_fase073_y_automatizacion` | Audita tablas base de productos/referencias/fases/reglas, el nombre y definición exacta de las restricciones `CHECK` en `private.fase021_reglas`, ausencia/colisión de `private.fase073_*` y de las 6 RPC nuevas, más conteos agregados de referencias, alias, reglas, cosechas, propuestas, empates y distribución por fase. |
| `03_organico_y_catalogo` | Revisa estructura de `public.productos` (incluida presencia o ausencia de `oferta_organica_activa`), conteo y estado contable agregado (`SIN_LIBRO` / `CONCILIA` / `REVISAR` por agregación SQL pura) de productos en `Aprovechamiento orgánico`, `public.alternativas_aprovechamiento`, estructura/patrones Cloudinary agregados en `fotografias_producto`, `ubicaciones_productores_publicas`, y ausencia/colisión de `private.org03_lotes`/`org03_recibos`. |
| `04_inventario_y_triggers` | Extrae `pg_get_triggerdef(oid, true)` de todos los triggers no internos sobre `productos`, `solicitudes_contacto`, `conversaciones_privadas`, `mensajes`, `movimientos_inventario` y `fase021_reglas` —incluyendo **`agro_inventario_validar_solicitud`**— además del resumen agregado de `private.agro_operaciones_comerciales`, reservas abiertas/cerradas/anómalas (por suma de `movimientos_inventario`), pedidos y negociaciones. |
| `05_chat_y_notificaciones` | Inspecciona columnas, `CHECK`, índices únicos y pertenencia a `supabase_realtime` de `solicitudes_contacto`, `conversaciones_privadas`, `mensajes`, `chat03_tarjetas_solicitud`, `chat04_lecturas`, `chats_lecturas`, `alertas_notificaciones`, `dispositivos_fcm` y tablas privadas push, confirmando ausencia o presencia de `contexto` y `ciclo_organico`. |
| `06_seguridad_rutinas` y `06_seguridad_politicas_y_acl` | Comprueba ausencia/presencia, propietario, `SECURITY DEFINER`, `search_path` (`proconfig`), privilegios `EXECUTE` (`public`/`anon`/`authenticated`) y referencias internas de todas las funciones existentes y nuevas, además de RLS, `FORCE RLS`, `GRANT` y políticas de las tablas y vistas afectadas. |

**Validación local del script SQL:**
- Comprobación estática: sin sentencias de escritura, DDL ni invocaciones RPC; únicamente `BEGIN ... READ ONLY`, CTEs de catálogo (`SELECT`) y `ROLLBACK`.
- Ejecución real en PostgreSQL 17 temporal: probado con éxito tanto sobre el esquema base previo (`154` filas devueltas, 0 errores) como tras aplicar `ORG-03 + ORG-04 + FASE-07.3` (`166` filas devueltas, 0 errores).

---

## 3. Dependencias y orden preliminar de instalación

1. **Dependencias base previas (deben existir en remoto):**
   - `CHAT-03/04/05`, `NEG-01`, `COMP-01`, `PED-01`, inventario (`20261204..20261208`), catálogo de referencia (`20261205223622`, `20261206221936`) y `FASE-02.1..02.5` (`20261218000001..000005`).
2. **Acoplamiento entre módulos nuevos:**
   - `FASE-07.3` y `ORG-03` no comparten tablas privadas nuevas, aunque ambas interactúan con `public.productos`, transiciones y el bloque `Aprovechamiento orgánico`.
   - `ORG-04` **depende estrictamente** de `ORG-03` (`private.org03_lotes`, `private.org03_recibos`, `private.org03_saldo`) y de `CHAT-03/04/05`, y requiere adaptar condicionalmente `agro_inventario_validar_solicitud` (`WHEN (NEW.contexto = 'comercial')`).
   - `FASE-07.3` modifica `private.fase021_reglas` y reemplaza `private.fase021_evaluar` manteniendo compatibilidad con `private.fase023_evaluar_producto` y el trabajo Cron activo (`agro_fase024_evaluacion_periodica`).
3. **Orden preliminar propuesto (separado en migraciones independientes y transaccionales):**
   - **Paso 0:** Ejecutar [inspeccion_previa_fase075_org06.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_previa_fase075_org06.sql) en Supabase y analizar el CSV.
   - **Paso 1 (`FASE-07.5.2` — Migración A: `FASE-07.3`):** Tablas privadas `fase073_*`, columna `id_tipo` y constraint en `fase021_reglas`, funciones `fase073_*`, reemplazo de `private.fase021_evaluar` y las 6 RPC nuevas (`AGRO_AGRICULTURAL_TYPES_ENABLED` sigue en `false` hasta probar en Android).
   - **Paso 2 (`ORG-06` — Migración B: `ORG-03`):** `private.org03_lotes`, `private.org03_recibos`, trigger `org03_proteger` sobre `productos`, auxiliares `private.org03_*` y las 5 RPC públicas de ofertas orgánicas.
   - **Paso 3 (`ORG-06` — Migración C: `ORG-04`):** Columnas `contexto` y `ciclo_organico` en `solicitudes_contacto`, reemplazo de índice único pendiente por `org04_pendiente_comercial` + `org04_consulta_vigente`, vista `chat03_tarjetas_solicitud`, trigger condicional `agro_inventario_validar_solicitud`, trigger `org04_validar`, actualización de `private.neg01_contexto` y `private.notify_contact_request`, más `agro_consultar_oferta_organica` y `agro_contexto_consulta`.

---

## 4. Matriz preliminar de compatibilidad

| Objeto SQL | Estado esperado | Estado remoto por verificar | Dependencia | Riesgo | Migración propuesta | Impacto sobre APK anteriores |
| --- | --- | --- | --- | --- | --- | --- |
| `private.fase073_mapa`, `clasificacion`, `recibos`, `historia` | `LIBRE_PARA_INSTALAR` | Ausencia de colisiones y RLS | `productos_referencia`, `productos`, `fase021_reglas` | Bajo (objetos privados nuevos) | `FASE-07.5.2` (`FASE-07.3`) | Ninguno (`AGRO_AGRICULTURAL_TYPES_ENABLED=false`) |
| `private.fase021_reglas` (`id_tipo`, `DROP CONSTRAINT` + `fase073_ambito`) | `PRESENTE` (CHECK previo único) | Nombre exacto del CHECK actual en remoto | `FASE-02.1`, `FASE-02.2`, `fase073_mapa` | Medio (bloqueo `ALTER TABLE` si hay regla concurrente o CHECK distinto) | `FASE-07.5.2` (`FASE-07.3`) | Ninguno (reglas por categoría/producto conservan lectura) |
| `private.fase021_evaluar` + 6 RPC `agro_*` de FASE-07.3 | Firma previa de `fase021_evaluar` presente; 6 RPC nuevas `LIBRE_PARA_INSTALAR` | Firma/owner de `fase021_evaluar` y ausencia de colisiones | `fase023_evaluar_producto`, `pg_cron` activo | Medio (evaluador periódico activo cada 6h en UTC) | `FASE-07.5.2` (`FASE-07.3`) | Compatible (clientes antiguos leen `fase023_propuestas` intacta) |
| `public.productos` (ausencia/presencia `oferta_organica_activa`) + `org03_proteger` | `PRESENTE`; verificar columna opcional | Si existe `oferta_organica_activa` y triggers actuales en `productos` | `HAB-03.1`, `inventario`, `fases_comercializacion` | Medio (trigger en `productos` se dispara en `INSERT/UPDATE`) | `ORG-06` (`ORG-03`) | Compatible si sigue exigiendo `estado_publicacion = false` en orgánico |
| `private.org03_lotes`, `private.org03_recibos` + 5 RPC `agro_*` orgánicas | `LIBRE_PARA_INSTALAR` | Ausencia de colisiones y formato real de `fotografias_producto` | `productos`, `reservas_pedido`, `movimientos_inventario`, `ubicaciones_productores_publicas` | Bajo en esquema; Medio si URLs Cloudinary difieren | `ORG-06` (`ORG-03`) | Ninguno (lotes orgánicos siguen ocultos al catálogo comercial) |
| `public.solicitudes_contacto` (`contexto`, `ciclo_organico`, índices `org04_*`) | `PRESENTE` sin `contexto`/`ciclo_organico` | Índice exacto `solicitudes_contacto_unica_pendiente_idx` y filas previas | `CHAT-03`, `ORG-03` | Medio-Alto (`ALTER TABLE` + `DROP/CREATE INDEX` sobre tabla activa de chat) | `ORG-06` (`ORG-04`) | Compatible (`DEFAULT 'comercial'` mantiene `chat03_enviar_solicitud`) |
| Trigger `agro_inventario_validar_solicitud` | `PRESENTE` | **Definición exacta remota, esquema (`private`/`public`) y condición `WHEN`** | Inventario (`20261208`/`20261214`) y `solicitudes_contacto` | **Alto** si difiere o si bloquea `contexto='organico'` | `ORG-06` (`ORG-04`) | Crítico: debe conservar validación íntegra para `NEW.contexto = 'comercial'` |
| `public.chat03_tarjetas_solicitud` | `PRESENTE` con `security_invoker=true` | Columnas exactas actuales antes de añadir `contexto` al final | `solicitudes_contacto` | Medio (PostgreSQL exige mantener orden/tipos previos al reemplazar vista) | `ORG-06` (`ORG-04`) | Compatible (clientes antiguos leen columnas previas por nombre) |
| `private.neg01_contexto`, `private.notify_contact_request` | `PRESENTE` | Definición y privilegios vigentes en remoto | `NEG-01`, `CHAT-03/05`, `alertas_notificaciones` | Medio (debe conservar textos/autorización comerciales) | `ORG-06` (`ORG-04`) | Compatible sin cambios para consultas comerciales |
| `agro_consultar_oferta_organica`, `agro_contexto_consulta` | `LIBRE_PARA_INSTALAR` | Ausencia de colisiones y `EXECUTE` restringido a `authenticated` | `ORG-03`, `solicitudes_contacto`, `conversaciones_privadas` | Bajo | `ORG-06` (`ORG-04`) | Ninguno (`AGRO_ORGANIC_OFFERS_ENABLED=false`) |

---

## 5. Riesgos identificados y comprobaciones repetibles antes del despliegue

### Riesgos principales
1. **Desfase entre historial local y remoto:** Ya existe precedencia de migraciones remotas adicionales del equipo; instalar sin verificar `01_migraciones` puede generar conflictos de versión o sobrescritura.
2. **Trigger `agro_inventario_validar_solicitud`:** No figura en el mismo script de ensayo si su nombre/esquema remoto o cuerpo difiere de lo esperado; debe inspeccionarse línea por línea antes de escribir la migración formal de `ORG-04`.
3. **Bloqueos en tablas activas durante ventana de corte:** `ALTER TABLE public.productos`, `private.fase021_reglas`, `public.solicitudes_contacto` y reemplazo de `chat03_tarjetas_solicitud` deben ejecutarse con `SET LOCAL lock_timeout = '5s'`, ventana controlada y fuera de la ejecución horaria de `pg_cron` (`0 5,11,17,23 * * *` UTC).
4. **URLs reales de fotografías y referencias históricas:** Si `fotografias_producto` contiene dominios o parámetros inesperados, `agro_listar_ofertas_organicas` devolverá `null` para esas fotos hasta confirmar dominio permitido; en `FASE-07.3`, la falta de `fecha_real_cosecha` o `historial_ausente` mantiene bloqueos esperados sin inventar datos.

### Comprobaciones que deben repetirse inmediatamente antes del despliegue definitivo
- Reconfirmar que el total y última versión de `supabase_migrations.schema_migrations` coincidan con los observados tras esta inspección.
- Confirmar ausencia de reservas anomalías, bloqueos activos en `pg_stat_activity` y estado pasivo de `cron.job` en la ventana elegida.
- Respaldar definiciones actuales (`pg_get_functiondef`, triggers, vistas, políticas y constraints) inmediatamente antes de aplicar migraciones.

---

## 6. Instrucciones para ejecutar la inspección manualmente y exportar a CSV

1. En PowerShell (desde `C:\Users\saqui\Desktop\Proyecto_agro+`), copia el script SQL limpio al portapapeles:

```powershell
Get-Content -Raw 'Agro\agents\inspeccion_previa_fase075_org06.sql' | Set-Clipboard
```

2. Abre **Supabase Dashboard → SQL Editor** en una pestaña nueva.
3. Pega el contenido completo (`Ctrl+V`) verificando que incluya desde `BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;` hasta `ROLLBACK;`.
4. Pulsa **Run** (o `Ctrl+Enter`).
5. Una vez completada la consulta única en pantalla, abre el menú de resultados del SQL Editor (**Export → Download CSV**) y guarda el archivo CSV.
6. Adjunta o comparte el CSV (o su tabla de resultados) para analizar cada hallazgo en **FASE-07.5.2**.

---

## 7. Información necesaria para continuar con FASE-07.5.2

Para redactar con seguridad las migraciones formales en **FASE-07.5.2** (y preparar **ORG-06**) se necesita el resultado CSV de `inspeccion_previa_fase075_org06.sql` confirmando especialmente:
1. Listado completo y hash actual de `supabase_migrations.schema_migrations`.
2. Definición completa remota de `agro_inventario_validar_solicitud` (`04_inventario_y_triggers`) y triggers activos en `public.solicitudes_contacto` y `public.productos`.
3. Restricciones `CHECK` actuales de `private.fase021_reglas`, columna `id_tipo` ausente y ausencia de colisiones en `fase073_*` y `org03_*` / `org04_*`.
4. Columnas exactas actuales de `public.chat03_tarjetas_solicitud`, `public.solicitudes_contacto` y `public.productos` (incluida `oferta_organica_activa`).
5. Estado de `public.fotografias_producto` (conteo `cloudinary_validas` vs `total`), `alternativas_aprovechamiento`, reservas e historial.
