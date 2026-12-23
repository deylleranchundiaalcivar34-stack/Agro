# FASE-02.3 · Propuestas persistentes de cambio de fase y aprobación asistida

17 de diciembre de 2026 · `feature/products-crud` · base `d6019a4`

## 1. Alcance y archivos del módulo

Implementación local instalada sobre [FASE-02.1](fase021_motor_local.sql) y [FASE-02.2](fase022_cosecha_periodos_local.sql), mantenida en `agents/` fuera de `supabase/migrations` para conservar intactas las 49 migraciones locales y los 59 registros remotos conciliados. No se modificaron controles comerciales (`private.agro_operaciones_comerciales`), inventario, pedidos, Flutter ni Cron remoto.

| Archivo | Rol en FASE-02.3 |
| --- | --- |
| [fase023_propuestas_local.sql](fase023_propuestas_local.sql) | Esquema persistente, sincronizador por lote, bandeja de salida para avisos, bitácora de lote y seis RPC autenticadas. |
| [fase022_cosecha_periodos_local.sql](fase022_cosecha_periodos_local.sql) | Corrección: `agro_confirmar_cosecha` admite `preventa` además de `venta directa` y `canales alternativos`. |
| [fase021_motor_local.sql](fase021_motor_local.sql) | Corrección: `fase021_evaluar` reconoce `fecha_real_cosecha` confirmada en `preventa` como elegible (`cosecha_real_confirmada`). |
| [pruebas_fase022_local.cjs](pruebas_fase022_local.cjs) | Actualizado para probar confirmación de cosecha desde Preventa (`p(13)`) y rechazo persistente en orgánico (`p(12)`). |
| [pruebas_fase023_local.cjs](pruebas_fase023_local.cjs) | Suite local de 10 grupos sobre PostgreSQL 17 desechable. |

---

## 2. Corrección de FASE-02.1 y FASE-02.2 (cosecha real en Preventa)

- **Limitación detectada:** `public.agro_confirmar_cosecha` rechazaba `'preventa'` con `23514`, y `private.fase021_evaluar` clasificaba cualquier `real_confirmada IS NOT NULL` en `'preventa'` como `'fechas_inconsistentes'`.
- **Corrección aplicada:**
  1. `agro_confirmar_cosecha` admite `fase IN ('preventa','venta directa','canales alternativos')` y sigue rechazando `'aprovechamiento orgánico'` (`23514`). Confirmar cosecha en Preventa no crea movimientos de inventario ni altera la fase.
  2. `fase021_evaluar` admite `real_confirmada` en `preventa` siempre que `real_confirmada <= p_fecha` y `confirmado_en <= p_fecha` (en `America/Guayaquil`), evaluando la transición a `venta directa` con motivo `'cosecha_real_confirmada'` incluso si `fecha_estimada_cosecha` es futura o nula. Si no existe cosecha confirmada, conserva el comportamiento previo (`estimada <= p_fecha` -> `'confirmar_cosecha_estimada'`, `estimada IS NULL` -> `'sin_fecha_estimada'`).

---

## 3. Modelo persistente y auditoría

Todas las tablas residen en `private`, con RLS habilitada y `REVOKE ALL` para `PUBLIC`, `anon`, `authenticated`, `authenticator`, `service_role` y `agro_direct_sale_executor`.

### 3.1 `private.fase023_propuestas`
Almacena cada propuesta generada junto con su contexto de auditoría:
- **Identidad y propiedad:** `id_propuesta` (UUID PK), `id_producto`, `id_productor`.
- **Transición:** `id_fase_origen`, `fase_origen`, `id_fase_destino`, `fase_destino` (restringida a los tres saltos de un paso: `preventa -> venta directa`, `venta directa -> canales alternativos`, `canales alternativos -> aprovechamiento orgánico`).
- **Motivo y regla:** `motivo`, `id_regla`, `dias_umbral`, `fecha_evaluacion`, `fecha_estimada_cosecha`, `fecha_real_cosecha`, `revision_cosecha`.
- **Trazabilidad y huella:** `id_historial_origen`, `id_movimiento_origen`, `stock_evaluado`, `cantidad_estimada_evaluada`, `unidad_medida`, `huella_condiciones` (MD5 determinista del ciclo, regla, cosecha, movimiento, stock/estimación y unidad).
- **Ciclo de vida:** `generada_en`, `generada_por`, `estado IN ('pendiente','pospuesta','aceptada','rechazada','obsoleta')`, `proxima_evaluacion_en`, `pospuesta_por`, `pospuesta_en`, `veces_pospuesta`, `resuelta_por`, `resuelta_en`, `motivo_resolucion`, `motivo_invalidacion`, `datos_resolucion` (JSONB), `resultado_transicion` (JSONB), `actualizada_en`.
- **Unicidad activa:** índice parcial único `fase023_propuesta_activa_unica ON private.fase023_propuestas (id_producto) WHERE estado IN ('pendiente','pospuesta')`. Garantiza a lo sumo una propuesta activa por producto incluso bajo concurrencia.

### 3.2 `private.fase023_operaciones`
Recibo idempotente y bitácora de resoluciones claveado por `(id_actor, clave_operacion)` para `'aceptar'`, `'posponer'` y `'rechazar'`, guardando `argumentos`, estado `anterior` y `resultado`.

### 3.3 Preparación para Cron y avisos (`private.fase023_eventos_aviso`, `private.fase023_ejecuciones_lote`)
- `private.fase023_eventos_aviso`: bandeja de salida privada con `UNIQUE (id_propuesta)` que registra una fila en la misma transacción en que nace una nueva propuesta `'pendiente'`, lista para conectar en etapas futuras con el sistema de avisos (`alertas_notificaciones` / `send-push`) sin enviar notificaciones externas ahora.
- `private.fase023_ejecuciones_lote`: bitácora de corridas por lote (`completado` vs `omitido_solapamiento`) para futuro Supabase Cron (`pg_cron`).

---

## 4. Contratos SQL

### 4.1 Funciones internas (solo instalador / futuro ejecutor Cron)
- `private.fase023_evaluar_producto(p_fecha date, p_producto uuid)`: reevalúa un producto puntual reutilizando `private.fase021_evaluar` mediante cursor por UUID sin duplicar la lógica del motor.
- `private.fase023_sincronizar_propuestas(p_fecha date, p_productor uuid, p_despues uuid, p_limite integer, p_generado_por text)`:
  1. Invalida propuestas activas cuyos productos salieron del ámbito evaluable (por ejemplo transición manual o cambio de titular).
  2. Para cada producto del lote, bloquea `public.productos ... FOR UPDATE` y reevalúa bajo bloqueo.
  3. Si existe propuesta activa (`pendiente`/`pospuesta`) y cambió `id_historial_origen`, `fase_origen`, `fase_destino`, `id_regla` (fuera de Preventa) o dejó de ser candidato (`es_candidato = false`), la marca `'obsoleta'` con `motivo_invalidacion`.
  4. Si estaba `'pospuesta'` y sigue vigente: permanece `'pospuesta'` mientras `p_fecha < proxima_evaluacion_en`; al cumplirse `p_fecha >= proxima_evaluacion_en`, se reactiva a `'pendiente'` sin duplicar la fila ni el evento de aviso.
  5. Si no hay propuesta activa y `es_candidato = true`: revisa la última `'rechazada'` para `(id_producto, fase_origen, fase_destino)`. Si conserva la misma `huella_condiciones` y `(proxima_evaluacion_en IS NULL OR p_fecha < proxima_evaluacion_en)`, **suprime** la regeneración; solo reevalúa si cambian las condiciones (regla, cosecha, movimiento/stock, ciclo de historial) o si venció la fecha explícita de reevaluación.
- `private.fase023_ejecutar_lote(p_fecha date DEFAULT NULL, p_limite integer DEFAULT 100)`: serializa ejecuciones por lote con `pg_try_advisory_xact_lock('agro:fase023:lote')`, recorre páginas con cursor, registra resumen en `fase023_ejecuciones_lote` y nunca altera fases ni inventario.

### 4.2 RPC públicas (`SECURITY DEFINER`, `SET search_path = ''`, solo `authenticated` con rol `producer`)
1. `public.agro_sincronizar_mis_propuestas_fase(p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100) -> jsonb`: sincroniza las propuestas del titular autenticado con la fecha civil de `America/Guayaquil`.
2. `public.agro_listar_mis_propuestas_fase(p_estado text DEFAULT 'activas', p_producto uuid DEFAULT NULL, p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100) -> jsonb`: lectura pura (`STABLE`) de propuestas propias (`activas`, `pendiente`, `pospuesta`, `aceptada`, `rechazada`, `obsoleta`, `todas`) con `requiere_datos`.
3. `public.agro_consultar_propuesta_fase(p_propuesta uuid) -> jsonb`: devuelve la propuesta propia, `vigente`, `evaluacion_actual` en vivo y `requiere_datos`.
4. `public.agro_posponer_propuesta_fase(p_propuesta uuid, p_clave uuid, p_proxima_fecha date, p_motivo text DEFAULT NULL) -> jsonb`: idempotente; exige `p_proxima_fecha > hoy` y vigencia actual; pasa a `'pospuesta'`.
5. `public.agro_rechazar_propuesta_fase(p_propuesta uuid, p_clave uuid, p_motivo text DEFAULT NULL, p_reevaluar_en date DEFAULT NULL) -> jsonb`: idempotente; pasa a `'rechazada'` evitando reaparición bajo las mismas condiciones hasta cambio real o `p_reevaluar_en`.
6. `public.agro_aceptar_propuesta_fase(p_propuesta uuid, p_clave uuid, p_cantidad numeric DEFAULT NULL, p_precio numeric DEFAULT NULL, p_unidad text DEFAULT NULL, p_confirmado boolean DEFAULT false, p_fecha_real date DEFAULT NULL) -> jsonb`:
   - Idempotente por `(auth.uid(), p_clave)`.
   - Bloquea `public.productos` primero y `private.fase023_propuestas` después (orden compatible con PED-01/HAB-02).
   - Revalida identidad, titularidad, publicación activa, fase actual, historial (`id_historial_origen`), regla (`id_regla`), cosecha real, stock, reservas/pedidos abiertos y negociaciones sin convertir mediante `private.fase023_evaluar_producto`.
   - Exige `p_confirmado = true` y los datos explícitos de cada transición sin inventar valores:
     - `Preventa -> Venta directa`: exige `p_cantidad`, `p_precio`, `p_unidad` y, si no había cosecha confirmada, `p_fecha_real` (confirmada atómicamente vía `agro_confirmar_cosecha`); ejecuta `public.agro_pasar_a_venta_directa`.
     - `Venta directa -> Canales alternativos`: exige `p_cantidad`, `p_precio`, `p_unidad`; ejecuta `public.agro_pasar_a_canales_alternativos` (el integrador vigente exige conservar el saldo libre y la unidad).
     - `Canales alternativos -> Aprovechamiento orgánico`: ejecuta `public.agro_pasar_a_aprovechamiento_organico`.
   - Verifica fase e historial posteriores; ante cualquier error, toda la transacción (incluida eventual cosecha registrada en la misma llamada, transición y recibo) se revierte atómicamente sin marcar la propuesta como `'aceptada'`.

---

## 5. Resultados de pruebas locales (PostgreSQL 17)

Ejecución realizada en clúster temporal aislado de PostgreSQL 17 (`127.0.0.1:45464`, `wal_level=logical`), detenido al finalizar:

| Suite | Grupos aprobados | Omitidos | Fallidos |
| --- | ---: | ---: | ---: |
| `node --check` (3 archivos `.cjs`) | 3 | 0 | 0 |
| [pruebas_fase021_local.cjs](pruebas_fase021_local.cjs) | 8 | 0 | 0 |
| [pruebas_fase022_local.cjs](pruebas_fase022_local.cjs) | 7 | 0 | 0 |
| [pruebas_fase023_local.cjs](pruebas_fase023_local.cjs) | 10 | 0 | 0 |

Los 10 grupos de FASE-02.3 comprobaron:
1. Ausencia de periodos comerciales configurados sin fallos ni propuestas indebidas.
2. Confirmación de cosecha real desde Preventa sin generar libro hasta transicionar.
3. Generación de propuestas para las tres transiciones sin alterar fases, inventario ni controles.
4. Evaluaciones repetidas, detección de lote solapado (`omitido_solapamiento`) y sincronización concurrente sin duplicados.
5. Denegación a `anon`, `authenticated`/`service_role`/`authenticator`/`agro_direct_sale_executor` sin JWT, otro productor, comprador, administrador y acceso directo a tablas privadas.
6. Posposición, reactivación al vencer fecha, rechazo y supresión bajo condiciones idénticas con reevaluación al corregir cosecha.
7. Exigencia de confirmación y datos explícitos y rollback atómico ante fallos de transición (incluyendo fracción de saldo o unidad incompatible).
8. Aceptación end-to-end de las tres transiciones con integridad de inventario/historial, reintentos idempotentes y reintento concurrente serializado.
9. Detección e invalidación a `'obsoleta'` tras cambios manuales de fase.
10. Detección e invalidación a `'obsoleta'` tras negociación pendiente, reserva PED-01 abierta posterior y ocultación del producto, con recuperación tras entrega del pedido y controles comerciales apagados intactos.

---

## 6. Bloqueos y pendientes antes de desplegar

1. **Reglas productivas pendientes:** No existen periodos comerciales aprobados ni cargados en producción; la tabla `private.fase021_reglas` permanece vacía hasta aprobación agronómica.
2. **Migración formal y validación remota:** Los SQL `fase021`, `fase022` y `fase023` siguen en `agents/` fuera de `supabase/migrations` para no interferir con los despliegues de HAB-06.2/PED-01. Su paso a migración formal requiere conciliación previa con la inspección remota (`inspeccion_fase022.sql` / `inspeccion_automatizacion_fases_etapa_01_3.sql`) y autorización del equipo.
3. **Integración pendiente:** Quedan para etapas posteriores la conexión de `private.fase023_eventos_aviso` con `alertas_notificaciones`/`send-push`, la programación de `private.fase023_ejecutar_lote` en `pg_cron` con rol de mínimo privilegio y la interfaz Flutter de confirmación asistida.
4. **Confirmación de pedidos:** Sigue pendiente de activación y pruebas en producción; el flujo local conservó los tres controles comerciales apagados.
