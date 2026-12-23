# AGRO+ — FASE-02.4: Evaluación programada de propuestas de transición comercial

## 1. Alcance y estado previo del repositorio

- **Rama verificada:** `feature/products-crud` (`HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`).
- **Cambios preexistentes conservados:** `agents/hab01_habilitacion_general.md`, `agents/hab062.cjs`, `agents/hab062_despliegue.md`, `agents/hab062_ventas_pedidos.md`.
- **Aislamiento de entregables:** Todo el trabajo permanece en `Agro/agents/`, sin tocar `main`, `supabase/migrations/`, código Flutter, `.env`, controles comerciales ni Supabase remoto (`pg_cron` no activado remotamente).

---

## 2. Reutilización de FASE-02.1, FASE-02.2 y FASE-02.3

FASE-02.4 **no duplica** lógica de evaluación ni de generación de propuestas; orquesta directamente los contratos locales previos:

1. **Motor comercial (`private.fase021_evaluar`):** Mantiene la lectura de vigencia de periodos (`private.fase021_reglas`), confirmación de cosecha real (`private.fase021_cosechas`), saldos disponibles y bloqueos por reservas/pedidos abiertos.
2. **Sincronización paginada (`private.fase023_sincronizar_propuestas(p_fecha, p_productor, p_despues, p_limite, p_generado_por)`):**
   - Evalúa páginas acotadas ordenadas por `id_producto` mediante cursor (`p_despues`).
   - Invalida propuestas obsoletas si cambió el titular, fase manual, regla comercial o fase terminal.
   - Respeta rechazo previo (mientras no cambie `huella_condiciones` ni venza `proxima_evaluacion_en`) y posposición activa (`p_fecha < proxima_evaluacion_en`).
   - Garantiza unicidad mediante el índice parcial único `fase023_propuesta_activa_unica` y eventos únicos de aviso en `private.fase023_eventos_aviso` (`ON CONFLICT (id_propuesta) DO NOTHING`).
3. **Exclusión mutua compartida con `private.fase023_ejecutar_lote`:**
   - Tanto `private.fase023_ejecutar_lote` como `private.fase024_ejecutar_programado` adquieren el mismo bloqueo asesor transaccional no bloqueante:
     `pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('agro:fase023:lote', 0))`.
   - Si existe otra corrida en curso (`cron`, lote manual `02.3` o recuperación `02.4`), la nueva invocación **no espera ni falla**: registra `omitido_solapamiento` en `private.fase024_historial_programacion` y retorna inmediatamente.

---

## 3. Frecuencia configurable y análisis de rendimiento

### Política de configuración (`private.fase024_configuracion`)

Tabla singleton (`id boolean PRIMARY KEY DEFAULT true CHECK (id)`), **deshabilitada por defecto (`habilitada = false`)**:

| Parámetro | Valor por defecto | Rango permitido | Propósito |
|---|---|---|---|
| `habilitada` | `false` | `true` / `false` | Interruptor maestro (consultado incluso si el job `pg_cron` sigue registrado) |
| `cron_expresion` | `'0 */6 * * *'` | 5 campos, intervalo >= 15 min | Expresión validada por `private.fase024_cron_valido(text)` |
| `tamano_lote` | `100` | `1..100` | Tamaño de página por subtransacción |
| `lock_timeout_ms` | `3000` | `500..15000` | Límite de espera de bloqueo por página (`SET LOCAL lock_timeout`) |
| `statement_timeout_ms` | `25000` | `5000..120000` | Límite de ejecución por corrida (`SET LOCAL statement_timeout`) |
| `max_fallos_consecutivos` | `3` | `1..10` | Disyuntor automático que pausa `habilitada = false` si `origen = 'cron'` |
| `nombre_tarea` | `'agro_fase024_evaluacion_periodica'` | `^[a-z0-9_]{5,64}$` | Nombre estable para `cron.schedule` / `cron.unschedule` |

### Justificación de la frecuencia por defecto (`'0 */6 * * *'`)

- **Semántica diaria del negocio:** Las reglas de `fase021_reglas`, la confirmación de cosecha y los vencimientos de posposición/rechazo evalúan por **fecha calendario en `America/Guayaquil`** (`(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date`). Ejecutar cada 1 minuto (`* * * * *`) o cada 5 minutos no descubre transiciones nuevas por fecha, pero sí multiplicaría escaneos e historial innecesario.
- **Impacto en bloqueos y recursos:** Cada página bloquea temporalmente (`FOR UPDATE`) solo los candidatos de su página (`<= 100` productos) para actualizar `fase023_propuestas`. Con `'0 */6 * * *'` (4 ejecuciones/día) se obtiene baja latencia ante confirmaciones de cosecha o bajas de stock hechas cuando Flutter está cerrado, manteniendo mínima contención con ventas directas o pedidos concurrentes.
- **Límite mínimo seguro (`>= 15` minutos):** `private.fase024_cron_valido(text)` rechaza explícitamente `* * * * *`, rangos de minuto (`1-5`) y pasos menores a 15 minutos (`*/5`, `*/14`), evitando saturar workers de `pg_cron` o competir constantemente por `FOR UPDATE` sobre `public.productos`.
- **Ajuste operativo sin migración:** Si la operación exige mayor inmediatez sin esperar el refresco al abrir Flutter, un administrador puede ajustar vía `public.agro_admin_configurar_programacion_fases(...)` a `'0 */2 * * *'` o `'*/15 * * * *'`.

---

## 4. Registro de ejecuciones, manejo de fallos y recuperación

1. **Bitácora persistente (`private.fase024_historial_programacion`):**
   Registra cada intento con `origen` (`'cron' | 'manual_admin' | 'recuperacion'`), `estado` (`'iniciado' | 'completado' | 'omitido_deshabilitada' | 'omitido_solapamiento' | 'error_controlado'`), contadores acumulados, `cursor_inicio`, `cursor_recuperacion`, `codigo_error`, `detalle_error`, `duracion_ms` e `id_ejecucion_lote`.
2. **Aislamiento de fallos por página y subtransacciones:**
   `private.fase024_ejecutar_programado` itera por páginas (`tamano_lote`) dentro de bloques `BEGIN ... EXCEPTION WHEN OTHERS`:
   - Si la página 1 completa y la página 2 falla (por ejemplo `55P03 lock_not_available` al expirar `lock_timeout_ms` o `57014` por `statement_timeout_ms`), el avance de la página 1 permanece persistido.
   - Se restauran `statement_timeout = '0'` y `lock_timeout = '5s'` de la transacción actual para garantizar que la bitácora y la configuración sí se guarden.
   - Se persiste `cursor_recuperacion` / `cursor_pendiente = v_cursor_pagina`, se incrementa `fallos_consecutivos` y se retorna `estado = 'error_controlado'`.
3. **Disyuntor automático (circuit breaker):**
   Si `p_origen = 'cron'` alcanza `max_fallos_consecutivos`, `habilitada` cambia automáticamente a `false` (`auto_pausada = true`), evitando reintentos ciegos en cada disparo del cron mientras persiste el bloqueo o error raíz.
4. **Recuperación controlada y alcance tras interrupciones:**
   - `public.agro_admin_recuperar_evaluacion_fases(p_clave, p_desde_cursor, p_forzar, p_motivo)` reanuda por defecto desde `cursor_pendiente` (`coalesce(p_desde_cursor, v_cfg.cursor_pendiente)`), permitiendo `p_forzar = true` si el disyuntor la pausó. Al completar, reinicia `fallos_consecutivos = 0`, limpia `cursor_pendiente` y `ultimo_error_*`.
   - Si `pg_cron` estuvo detenido varios días, la siguiente ejecución evalúa normalmente sin saltarse productos gracias a las comparaciones `<=` / `>=` en reglas y fechas de posposición/rechazo heredadas de FASE-02.1/02.3 (sin inventar periodos faltantes).
5. **Idempotencia y seguridad administrativa:**
   - Todas las tablas `private.fase024_*` tienen RLS habilitado y todos los privilegios revocados para `PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor`.
   - Las RPC públicas (`agro_admin_consultar_programacion_fases`, `agro_admin_configurar_programacion_fases`, `agro_admin_activar_programacion_fases`, `agro_admin_recuperar_evaluacion_fases`) exigen `auth.uid()` y `private.has_role('admin')`, y usan recibos idempotentes por `(id_actor, clave_operacion)` en `private.fase024_operaciones`.

---

## 5. Garantías comerciales y deduplicación

- **Cero cambios automáticos:** `private.fase024_ejecutar_programado` nunca modifica `public.productos`, `public.historial_fases_producto`, `public.movimientos_inventario`, `private.ventas_externas`, `public.pedidos`, `public.detalles_pedido`, `private.reservas_pedido`, `private.agro_operaciones_comerciales` ni `private.negociaciones_comerciales`. Únicamente crea, refresca, reactiva o invalida filas en `private.fase023_propuestas` y encola avisos en `private.fase023_eventos_aviso`.
- **Sin propuestas ni avisos duplicados:** Aun ejecutando múltiples corridas por día, recuperación parcial tras fallo de página o ejecución tras varios días caídos, `fase023_propuesta_activa_unica` y `ON CONFLICT (id_propuesta) DO NOTHING` en `private.fase023_eventos_aviso` garantizan como máximo una propuesta activa y un único evento de aviso por propuesta.

---

## 6. Procedimientos operativos (NO ejecutados en Supabase remoto)

> [!IMPORTANT]
> Todos los comandos siguientes son plantillas operativas documentadas para una etapa futura tras validar la inspección remota. **No han sido ejecutados en Supabase.**

### A. Paso previo obligatorio: Inspección de solo lectura

Ejecutar completo [inspeccion_fase024.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase024.sql) (`REPEATABLE READ READ ONLY`, termina en `ROLLBACK`) en el SQL Editor de Supabase y exportar a CSV para verificar:
- Disponibilidad y versión de `pg_cron` (`01_extension`).
- Zona horaria del servidor/cron (`02_config_cron` -> `TimeZone` y `cron.*`).
- Esquema `cron`, `cron.job`, `cron.job_run_details` y firmas exactas de `cron.schedule` / `cron.unschedule`.

### B. Activación futura (una vez aprobada la migración)

1. Configurar frecuencia y límites:
   ```sql
   SELECT public.agro_admin_configurar_programacion_fases(
     '<uuid-clave-operacion>'::uuid,
     '0 */6 * * *',
     100,
     3000,
     25000,
     3
   );
   ```
2. Habilitar interruptor y sincronizar con `pg_cron`:
   ```sql
   SELECT public.agro_admin_activar_programacion_fases(
     '<uuid-clave-operacion>'::uuid,
     true,
     'Habilitacion inicial controlada'
   );
   SELECT private.fase024_sincronizar_pg_cron();
   ```

### C. Desactivación / pausa inmediata

- **Pausa lógica inmediata (sin requerir permisos sobre esquema `cron`):**
  ```sql
  SELECT public.agro_admin_activar_programacion_fases(
    '<uuid-clave-operacion>'::uuid,
    false,
    'Pausa operativa'
  );
  ```
- **Desprogramación completa en `pg_cron` (con rol con permisos en `cron`):**
  ```sql
  SELECT private.fase024_sincronizar_pg_cron();
  -- Equivalente directo si fuera necesario:
  -- SELECT cron.unschedule('agro_fase024_evaluacion_periodica');
  ```

### D. Recuperación ante interrupciones o auto-pausa

1. Diagnosticar el último error y `cursor_pendiente`:
   ```sql
   SELECT public.agro_admin_consultar_programacion_fases();
   ```
2. Ejecutar recuperación controlada (reanuda desde `cursor_pendiente`; usar `true` en `p_forzar` si el disyuntor pausó `habilitada`):
   ```sql
   SELECT public.agro_admin_recuperar_evaluacion_fases(
     '<uuid-clave-operacion>'::uuid,
     NULL,
     true,
     'Recuperacion tras bloqueo o mantenimiento'
   );
   ```
3. Reactivar corridas periódicas (reinicia `fallos_consecutivos = 0`):
   ```sql
   SELECT public.agro_admin_activar_programacion_fases(
     '<uuid-clave-operacion>'::uuid,
     true,
     'Reactivacion tras recuperacion verificada'
   );
   ```

---

## 7. Entregables y pruebas ejecutadas

### Archivos creados en `Agro/agents/`

- [inspeccion_fase024.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase024.sql)
- [fase024_programacion_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase024_programacion_local.sql)
- [pruebas_fase024_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase024_local.cjs)
- [fase024_programacion.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase024_programacion.md)

### Distinción estricta entre pruebas reales locales, simulaciones y comprobaciones pendientes

1. **Verificado localmente en PostgreSQL 17 real (clúster temporal desechable en `127.0.0.1`):**
   - `pruebas_fase021_local.cjs`: **8/8 grupos aprobados** (regresión).
   - `pruebas_fase022_local.cjs`: **7/7 grupos aprobados** (regresión).
   - `pruebas_fase023_local.cjs`: **10/10 grupos aprobados** (regresión).
   - `pruebas_fase024_local.cjs`: **6/6 grupos aprobados**:
     1. Aislamiento de permisos, RLS en tablas `private.fase024_*`, rechazo a no administradores/sin JWT y validación de expresiones `cron` y límites.
     2. Estado inicial deshabilitado (`omitido_deshabilitada`), configuración, activación e idempotencia administrativa.
     3. Ejecución autónoma sin JWT (simulando app Flutter cerrada), cero duplicación de propuestas/avisos e invariancia total de huella comercial sobre 9 tablas.
     4. Protección ante ejecuciones simultáneas (`omitido_solapamiento`) entre `Cron vs Cron`, `Cron vs Lote 02.3` y `Lote 02.3 vs Cron`.
     5. Fallo inducido en página 2 por `lock_timeout` (`55P03`), persistencia de página 1, guardado de `cursor_recuperacion`, auto-pausa por disyuntor (`max_fallos_consecutivos`), recuperación desde cursor y alcance en fecha futura sin cambios comerciales.
     6. Ejecución válida de `inspeccion_fase024.sql` en PGlite y en PostgreSQL 17 (`REPEATABLE READ READ ONLY` + `ROLLBACK`).
   - **Total acumulado local:** **31/31 grupos aprobados**.
2. **Simulado localmente (NO equivalente a `pg_cron` real en Supabase):**
   - El grupo 6 de `pruebas_fase024_local.cjs` crea un esquema temporal `cron` simulado (`cron.job`, `cron.job_run_details`, `cron.schedule`, `cron.unschedule`) en PG17 y verifica que `private.fase024_sincronizar_pg_cron()` programa/desprograma la tarea y que el comando generado (`SELECT private.fase024_ejecutar_programado('cron');`) ejecuta correctamente al invocarse directamente.
   - Esto **no** prueba el scheduler en segundo plano real de `pg_cron` (background worker en C), permisos reales del rol administrador/postgres gestionado en Supabase Cloud ni parámetros reales de `cron.timezone` o `cron.max_running_jobs`.

---

## 8. Riesgos, bloqueos y siguientes pasos

- **Bloqueo principal pendiente:** No conocemos todavía la configuración real de `pg_cron` en Supabase remoto (extensión instalada/habilitada, esquema/permisos de `postgres` sobre `cron.schedule` y `cron.job_run_details`, ni la política exacta de `TimeZone`).
- **Riesgo de privilegios en migración futura:** En algunos entornos gestionados de Supabase, llamar `cron.schedule` requiere rol con `USAGE` en `cron`; por eso `private.fase024_configuracion` y `fase024_sincronizar_pg_cron()` desacoplan la lógica de negocio del scheduler para poder probar/pausar aun sin tocar `cron.job`.
- **Riesgo de latencia si no hay periodos configurados:** Mientras no existan periodos comerciales cargados en `private.fase021_reglas`, la evaluación programada funcionará sin errores pero no generará transiciones basadas en reglas (solo Preventa tras confirmación de cosecha).
- **Siguiente paso recomendado:**
  1. Ejecutar [inspeccion_fase024.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_fase024.sql) en el SQL Editor de Supabase remoto y compartir la salida CSV/JSON.
  2. Con base en esa inspección real, definir la migración consolidada de `FASE-02.1..02.4`, la activación controlada de `pg_cron` y el despacho de avisos desde `private.fase023_eventos_aviso` junto con la capa Flutter correspondiente.
