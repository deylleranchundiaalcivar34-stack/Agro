# FASE-07.5.5.A — Preparación de activación progresiva (`FASE-07.3`)

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Estado:** Preparación y validación local PG17 completadas. Activación remota detenida hasta ejecución previa `READ ONLY` y autorización explícita.

---

## 1. Cierre documental de FASE-07.5.4

Se declara cerrada satisfactoriamente **FASE-07.5.4** tras confirmar en Supabase:

- `3` migraciones instaladas y registradas (`20261219000001`, `20261219000002`, `20261219000003`), total **`67`** migraciones remotas.
- `64` migraciones anteriores intactas (MD5 histórico `91ed275c37adf1b6e1d72e0c5d36daf1`).
- **`22/22`** comprobaciones remotas aprobadas (`16/16` de instalación + `6/6` de cierre de registro).
- Controles `private.fase073_control.habilitada = false` y `private.org03_control.habilitada = false`; controles comerciales (`inventario`, `ventas_externas`, `confirmar_pedidos`) en `true`; `1` reserva abierta sin anomalías; `2` trabajos Cron activos; `16` solicitudes históricas conservadas como `'comercial'`.

> [!WARNING]
> **Sin respaldo completo recuperable de BD remota:** no se generó `pg_dump` de PostgreSQL remoto. La recuperación física ante incidentes externos depende de las copias/PITR de Supabase, mientras [Agro.zip](file:///C:/Users/saqui/Desktop/Proyecto_agro+/Agro-respaldo-FASE0754A-20261219-d6019a4/Agro.zip) cubre únicamente código fuente e informes locales.

---

## 2. Análisis de activación exclusiva de `FASE073` (`habilitada = true`)

Al activar exclusivamente `private.fase073_control.habilitada = true` (manteniendo `private.org03_control.habilitada = false` y `ORG-04` cerrado para nuevas consultas):

1. **Sin transiciones automáticas ni mutaciones inmediatas:** cambiar `habilitada = true` ejecuta `0` evaluaciones, `0` candidatos, `0` avisos y `0` cambios en fases, inventario, stock, precios, publicaciones, pedidos o reservas. Las sugerencias generadas posteriormente requieren siempre revisión y confirmación explícita del productor.
2. **Evaluación en Cron y notificaciones:** `agro_fase024_evaluacion_periodica` (`0 5,11,17,23 * * *` UTC) y `agro_fase025_despacho_push` (`*/2 * * * *`) mantienen intacta su programación. En la siguiente ejecución automática tras activar, `private.fase021_evaluar` delegará a `private.fase073_evaluar_nuevo`:
   - **Preventa:** conserva el umbral por `fecha_real_cosecha <= hoy` o `fecha_estimada_cosecha <= hoy`, añadiendo validación estricta de secuencia en `historial_fases_producto`.
   - **Venta directa y Canales alternativos:** reemplaza el acumulado desde cosecha por contadores independientes desde el ingreso efectivo a cada fase (`ingreso`), conservando el bloqueo obligatorio `sin_cosecha_confirmada` si falta `fecha_real_cosecha`.
   - Cualquier diferencia puntual (`cand_legado` vs `cand_nuevo` o `bloqueos`) debe inspeccionarse **antes de activar** mediante [fase0755_a_previa_activacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_previa_activacion.sql) (`STABLE READ ONLY`). Si un producto pasara a `es_candidato = true` en `evaluar_nuevo`, la siguiente corrida de Cron generaría propuesta en `private.fase023_propuestas` y su aviso correspondiente, nunca una transición automática.
3. **Productos sin clasificación y regla histórica `120/60`:** productos sin fila en `private.fase073_clasificacion` heredan automáticamente `id_regla = 1` (`120` días en Venta directa y `60` en Canales alternativos).
4. **Reservas abiertas, inventario y pedidos:** productos con reserva abierta (`reserva_abierta`), pedido abierto (`pedido_abierto`) o libro inconsistente permanecen bloqueados (`es_candidato = false`). Los flujos comerciales activos no se alteran.
5. **Reversión no destructiva ante incidentes:** [fase0755_a_desactivar_fase073.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_desactivar_fase073.sql) devuelve `private.fase021_evaluar` al motor legado FASE-02.1 y bloquea las `6` RPC nuevas con `55000`, conservando intactos tipos, clasificaciones, reglas por tipo, propuestas, inventario, reservas abiertas y Cron (verificado en PG17 con reactivación posterior).

---

## 3. Compatibilidad con APKs anteriores y orden seguro del flag Flutter

- **APKs anteriores (`AGRO_AGRICULTURAL_TYPES_ENABLED=false`):** compatibilidad total sin errores ni roturas:
  - `private.fase021_evaluar` y `agro_evaluar_mis_fases` conservan su firma y estructura de retorno.
  - `agro_admin_listar_periodos` filtra `WHERE r.id_producto = p_producto OR r.id_categoria = p_categoria`, omitiendo reglas `id_tipo` sin devolver nulos a pantallas administrativas previas.
  - Los clientes anteriores no invocan las `6` RPC nuevas y continúan recibiendo propuestas y confirmando cosechas, inventario, pedidos y chat con normalidad. Limitación esperada: no muestran indicadores por fase ni gestión por tipo hasta actualizar la app.
- **Orden seguro de habilitación del flag `AGRO_AGRICULTURAL_TYPES_ENABLED`:**
  1. Ejecutar [fase0755_a_previa_activacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_previa_activacion.sql) (`READ ONLY`) y revisar la simulación `legado vs nuevo`.
  2. Activar únicamente `FASE073` en servidor con [fase0755_a_activar_fase073.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_activar_fase073.sql) y validar con [fase0755_a_verificar_activacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_verificar_activacion.sql).
  3. Confirmar una corrida limpia de `agro_fase024_evaluacion_periodica` (o verificación controlada).
  4. Compilar **APK piloto Android** con `--dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true` manteniendo **`--dart-define=AGRO_ORGANIC_OFFERS_ENABLED=false`** (ver [fase074_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase074_pruebas_android.md)). Conservar `AGRO_AGRICULTURAL_TYPES_ENABLED=false` por defecto en el repositorio hasta cerrar las pruebas Android reales.

---

## 4. Matriz de pruebas reales Android (Administrador y Productor)

| Rol / Escenario | Objetivo de verificación en teléfono | Resultado esperado | Referencia |
|---|---|---|---|
| **Admin → Modo Productor** | Confirmar aislamiento de vistas y RPC administrativas al cambiar a Modo Productor | Tipos agrícolas y Reglas por tipo permanecen ocultos/bloqueados | [fase074_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase074_pruebas_android.md) |
| **Admin · Catálogo → Tipos agrícolas** | Buscar/filtrar referencias por categoría y agrupar un tipo de ensayo sin alterar las `87` referencias existentes | Distinción entre canónico, variedad y desactivada; persistencia al recargar | [admin_agricultural_types_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_agricultural_types_view.dart) |
| **Admin · Reglas por tipo y prioridad** | Crear/editar regla por tipo en `es_EC` con teclado abierto y verificar prioridad en detalle | Prioridad visible `Publicación específica > Tipo agrícola > Categoría > Sin regla`; `0` desbordamientos | [admin_commercial_rules_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_commercial_rules_view.dart) |
| **Productor · Alta y edición** | Crear y editar producto eligiendo tipo filtrado por categoría; cambiar categoría limpia selección incompatible | Autocompletado textual y carga de imagen intactos; clasificación guardada sin reinicio indebido | [product_create_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_create_view.dart) |
| **Productor · Indicadores y cosecha real** | Revisar Preventa, Venta directa, Canales alternativos y lote orgánico en `ProductDetailView` | Muestra `ingreso`, duración, días restantes, barra, bloqueos (`reserva_abierta`, `sin_cosecha_confirmada`) y registro de cosecha sin cambiar fase | [product_commercial_indicators_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_commercial_indicators_card.dart) |
| **Regresión paralela y `ORG03` apagado** | Probar APK previo (`flag=false`), inventario, venta externa, pedidos, chat comercial y pantalla orgánica | Flujos comerciales y chat intactos; `ORG-03`/`ORG-04` siguen cerrados (`55000` / oculto) | [ModuleControls](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/core/network/module_controls.dart) |

---

## 5. Validación local en PostgreSQL 17, riesgos y comandos

- **Suite ejecutada:** [pruebas_fase0755_a_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0755_a_local.cjs) mediante [ejecutar_validacion_pg17_local.ps1](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/ejecutar_validacion_pg17_local.ps1) en clúster temporal (puerto `57492`, duración `39s`, código de salida `0`):
  1. `1. Inspección previa READ ONLY y simulación legado vs nuevo OK.`
  2. `2. Activación exclusiva idempotente y postcheck OK_LISTO (5/5).`
  3. `3. FASE073 activa + ORG03 apagado + reserva abierta + APK previos OK.` (producto clasificado en canales alternativos pasa de `180d` acumulados a `25d` del reloj independiente; `agro_admin_listar_periodos` omite reglas `id_tipo`; `ORG03`/`ORG04` rechazan `55000`).
  4. `4. Desactivación exclusiva sin pérdida de datos e idempotente OK.` (regresa al motor legado manteniendo tipos, clasificaciones y reglas por tipo intactas).
  5. `5. Reactivación limpia y recuperación de configuración preservada OK.`
- **Riesgos y bloqueos antes de activar:**
  1. No existe respaldo completo recuperable de BD remota (`pg_dump` omitido).
  2. Falta ejecutar [fase0755_a_previa_activacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_previa_activacion.sql) para confirmar que ningún producto remoto presente anomalía histórica ni genere candidatos inesperados al cambiar al nuevo motor.
  3. Bloqueante: autorización expresa del usuario para activar `FASE073` tras revisar el resultado de la inspección previa.

```powershell
# Desde C:\Users\saqui\Desktop\Proyecto_agro+\Agro
# 1. Inspección previa READ ONLY (simula evaluar_legado vs evaluar_nuevo sin mutar datos)
Get-Content -LiteralPath '.\agents\fase0755_a_previa_activacion.sql' -Raw -Encoding UTF8 | Set-Clipboard

# 2. Activación exclusiva de FASE073 (solo tras revisar el paso 1 y autorizar)
Get-Content -LiteralPath '.\agents\fase0755_a_activar_fase073.sql' -Raw -Encoding UTF8 | Set-Clipboard

# 3. Verificación posterior READ ONLY (00_RESUMEN_GLOBAL = OK_LISTO, 5/5)
Get-Content -LiteralPath '.\agents\fase0755_a_verificar_activacion.sql' -Raw -Encoding UTF8 | Set-Clipboard

# 4. Contención exclusiva de FASE073 (desactivar sin pérdida de datos ante incidente)
Get-Content -LiteralPath '.\agents\fase0755_a_desactivar_fase073.sql' -Raw -Encoding UTF8 | Set-Clipboard
```

---

## 6. Inspección previa confirmada y excepción explícita de respaldo (Supabase Free)

### Resultados remotos confirmados (`fase0755_a_previa_activacion.sql`)

- `FASE073 = false`, `ORG03 = false`.
- `67` migraciones intactas; huella MD5 de las `64` migraciones anteriores sin cambios (`91ed275c37adf1b6e1d72e0c5d36daf1`).
- Simulación conjunta (`fase073_evaluar_legado` vs `fase073_evaluar_nuevo`): `12` productos evaluados por ambos motores, **`0` candidatos y `0` diferencias**.
- `1` reserva abierta correctamente protegida; `0` propuestas activas; `0` solicitudes no comerciales; `3` controles comerciales activos (`inventario`, `ventas_externas`, `confirmar_pedidos`); `2` trabajos Cron activos.

### Excepción documentada y riesgos aceptados

La propietaria autorizó expresamente continuar **sin respaldo completo recuperable `pg_dump`** de PostgreSQL remoto debido a que el proyecto opera en **Supabase Free** y no se dispone de la contraseña de base de datos.

- **Riesgos documentados:**
  1. Sin `pg_dump` ni PITR garantizado en plan gratuito, no existe un punto local de restauración completa de filas ante un incidente físico o error ajeno al cambio del control.
  2. Las configuraciones que posteriormente se creen (`fase073_mapa`, `fase073_clasificacion`, reglas por tipo o cosechas) tampoco contarán con copia lógica local automatizada hasta disponer de respaldo de BD.
- **Mitigaciones activas:**
  1. La activación de `FASE073` solo cambia `private.fase073_control.habilitada = true` sin mutar tablas de negocio y tuvo `0` diferencias en la simulación remota previa.
  2. Permanecen disponibles [Agro.zip](file:///C:/Users/saqui/Desktop/Proyecto_agro+/Agro-respaldo-FASE0754A-20261219-d6019a4/Agro.zip) (código), [fase0754_c_definiciones_originales.csv](file:///C:/Users/saqui/Desktop/Proyecto_agro+/Agro-respaldo-FASE0754A-20261219-d6019a4/fase0754_c_definiciones_originales.csv) (DDL original) y [fase0755_a_desactivar_fase073.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_desactivar_fase073.sql) para volver al motor legado FASE-02.1 sin pérdida de datos.

### Verificación de precondiciones del script de activación

Se auditó línea por línea [fase0755_a_activar_fase073.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_activar_fase073.sql): dentro de `DO $preflight$` exige antes de actualizar `private.fase073_control`: `67+` migraciones con `20261219000001..000003` presentes y `64` previas con MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`, `private.org03_control.habilitada = false`, `3/3` controles comerciales en `true`, `2/2` trabajos Cron activos, `0` anomalías en reservas y `0` solicitudes no comerciales; además valida `fase073 = true` y `org03 = false` en `DO $postcheck$` antes del `COMMIT`. Si detectara cualquier anomalía, aborta sin aplicar cambios.

### Resultado remoto confirmado — Cierre de FASE-07.5.5.A

Tras la ejecución manual de [fase0755_a_activar_fase073.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_activar_fase073.sql) y [fase0755_a_verificar_activacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0755_a_verificar_activacion.sql), se confirmó en Supabase:

- `00_RESUMEN_GLOBAL = OK_LISTO` (`5/5` controles posteriores aprobados).
- `private.fase073_control.habilitada = true` (auditado) y `private.org03_control.habilitada = false`.
- `67` migraciones intactas (`20261219000003` última; `64` previas con MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`).
- `private.fase021_evaluar` delega al nuevo motor con reserva abierta protegida e `id_regla = 1` intacta.
- `3/3` controles comerciales en `true`, `0` anomalías de reserva, `2` trabajos Cron activos y `0` solicitudes no comerciales.
- Se mantiene documentada la excepción de ausencia de `pg_dump` completo recuperable (Supabase Free / sin contraseña de BD).

**Etapa FASE-07.5.5.A cerrada formalmente.** Continúa en [fase076_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase076_pruebas_android.md).
