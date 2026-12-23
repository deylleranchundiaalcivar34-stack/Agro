# FASE-07.5.2.C — Conciliación de firmas y dependencias

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Fuentes contrastadas:**
- Evidencia remota: [resultados_fase0752.csv](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/.agents/resultados_fase0752.csv) (`46` filas de inspección `READ ONLY`, `PG 17.11`, `64` migraciones, MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`).
- Prototipos SQL locales: [fase073_modelo_motor_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase073_modelo_motor_local.sql), [organico03_ofertas_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico03_ofertas_local.sql) y [organico04_chat_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico04_chat_local.sql).
- Contratos Flutter y migraciones locales: `Agro/lib/**` y `Agro/supabase/migrations/` (`54` archivos locales).

> **Alcance estricto:** Conciliación de solo lectura. No se modificaron prototipos, migraciones ni código Flutter, y no se inició `FASE-07.5.2.D`.

---

## 1. Conciliación de las 20 firmas remotas vs prototipos SQL y contratos Flutter

Todas las `20` funciones objetivo existen en Supabase con `owner = postgres` y `search_path = ""`. Los `7` reportes de "ausencia" de la inspección anterior correspondían a desajustes de orden/tipo de parámetros o de esquema en la consulta previa, no a funciones faltantes:

| Función remota (CSV `02_firmas_y_permisos`) | Estado remoto / ACL | Prototipos SQL locales | Contrato Flutter | Dictamen |
|---|---|---|---|---|
| `private.fase021_evaluar(date,uuid,uuid,integer)` | `PRESENTE`, `INVOKER`, `TABLE(18 cols)`, `execute_*=false` | Reemplazada por `fase073_modelo_motor_local.sql:243` con idéntica firma y columnas | Indirecto vía `agro_consultar_periodo_publicacion` y FASE-02.3 | **Compatible** (cambia criterio de `canales alternativos`: ingreso a fase + duración; hoy hay `0` lotes en alternativos y `0` propuestas) |
| `private.fase023_evaluar_producto(date,uuid)` | `PRESENTE`, `INVOKER`, `TABLE(18 cols)` | Invocada en `fase073_modelo_motor_local.sql:407` con `(date, uuid)` | Indirecto vía FASE-02.3 | **Compatible** (en `FASE-07.5.1` se buscó `(uuid, date)` invertido) |
| `private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text)` | `PRESENTE`, `INVOKER`, `jsonb` | Mantenida; complementada con triggers `fase073_espera` y `fase073_vinculo` | Indirecto vía FASE-02.3 y Cron | **Compatible** |
| `public.agro_admin_configurar_periodos(uuid,date,integer,integer,uuid,integer,bigint,boolean)` | `PRESENTE`, `DEFINER`, `jsonb`, `authenticated=true` | Conservada; `fase073_version` audita mutaciones en `fase021_reglas` | `AdminCommercialRulesService.configurePeriod` | **Compatible** |
| `public.agro_admin_listar_periodos(uuid,integer)` | `PRESENTE`, `DEFINER`, `jsonb`, `authenticated=true` | Conservada (devuelve producto/categoría) | `AdminCommercialRulesService.listPeriods` | **Compatible** |
| `public.agro_confirmar_cosecha(uuid,date,uuid,integer,text)` | `PRESENTE`, `DEFINER`, `jsonb`, `authenticated=true` | Conservada; `p_revision_esperada` es `integer` | `PhaseRepository.confirmHarvest` | **Compatible** |
| `public.agro_ajustar_inventario_libre(uuid,numeric,text,uuid)` | `PRESENTE`, `DEFINER`, `jsonb`, `authenticated=true` | No modificada; aislada de lotes orgánicos | `ProductInventoryService` | **Compatible** |
| `public.agro_registrar_venta_externa(uuid,numeric,text,text,uuid,date,numeric,numeric,text)` | `PRESENTE`, `DEFINER`, `jsonb`, `authenticated=true` | No modificada; bloqueada para orgánicos | `ProductInventoryService` | **Compatible** |
| `private.agro_inventario_validar_solicitud()` | `PRESENTE`, `DEFINER`, `trigger`, `execute_*=false` | Trigger recreado con `WHEN (NEW.contexto = 'comercial')` (`organico04_chat_local.sql:38-39`) | `ContactRequestsRepository` | **Requiere adaptación de trigger** (ver §2) |
| `private.agro_inventario_cambio_fase()`, `private.ped01_proteger_producto()`, `private.chat03_proteger_producto()` | `PRESENTE` (`cambio_fase` `INVOKER`; las otras `DEFINER`), `trigger` | Conviven con `fase073_edicion`, `org03_proteger` | Transiciones y pedidos | **Compatible** |
| `private.chat03_enviar_solicitud(uuid,uuid,numeric,text)` | `PRESENTE`, `DEFINER`, `uuid`, `authenticated=true` | Reemplazada en `organico04_chat_local.sql:150` delegando a `org04_enviar(..., 'comercial')` | `ContactRequestsRepository` (`chat03_enviar_solicitud`) | **Compatible** (conservar `GRANT EXECUTE TO authenticated`) |
| `public.chat03_responder_solicitud(uuid,boolean)` | `PRESENTE`, `INVOKER`, `uuid`, `authenticated=true`, `service_role=true` | Sin cambio; protegida en tabla por trigger `org04_validar` | `ContactRequestsRepository` | **Compatible** |
| `private.neg01_contexto(uuid)` | `PRESENTE`, `INVOKER`, `solicitudes_contacto`, `execute_*=false` | Reemplazada añadiendo `s.contexto = 'comercial'` (`organico04_chat_local.sql:236-258`) | `UnifiedNegotiationsRepository` | **Requiere adaptación** (ver §2) |
| `private.notify_contact_request()` | `PRESENTE`, `DEFINER`, `trigger`, `execute_*=false` | Reemplazada diferenciando texto por `new.contexto` (`organico04_chat_local.sql:162-195`) | `ProfileNotificationsView` y push | **Requiere adaptación** (ver §2) |
| `public.neg01_operar(...)`, `public.comp01_operar(...)`, `public.agro_confirmar_pedido(...)` | `PRESENTE`, `DEFINER`, `jsonb`, `authenticated=true` | Sin cambio de firma; `neg01_operar` y `agro_confirmar_pedido` heredan filtro de `neg01_contexto` | `UnifiedNegotiationsRepository`, `CanonicalPurchasesRepository`, `ChatOrdersRepository` | **Compatible** |
| `public.agro_resumir_mis_publicaciones(uuid[])` | `PRESENTE`, `DEFINER`, `jsonb`, `authenticated=true` | No tocada; lee `to_jsonb(d.producto)->'oferta_organica_activa'` (`null` en ORG-03) | `ProductsRepository` (solo resumen); `OrganicOffersService` usa RPC propia | **Compatible** (proyección `oferta_organica_activa` seguirá `null` mientras resida solo en `private.org03_lotes`) |

### Contratos nuevos esperados por Flutter (aún ausentes en Supabase)

El CSV confirma implícitamente su ausencia actual porque corresponden a las migraciones pendientes:
- **FASE-07.3 / FASE-07.4:** `agro_listar_tipos_agricolas(integer)`, `agro_admin_agrupar_referencia(uuid,bigint,bigint,boolean,bigint)`, `agro_clasificar_publicacion(uuid,uuid,bigint,bigint)`, `agro_admin_configurar_periodos_tipo(uuid,bigint,date,integer,integer,bigint,boolean)`, `agro_admin_listar_periodos_tipo(bigint)`, `agro_consultar_periodo_publicacion(uuid)`. Los nombres `p_*` y retornos `jsonb` (listas JSON o mapa) coinciden 1-a-1 con `AdminCommercialRulesService` y `PhaseRepository`.
- **ORG-03 / ORG-05:** `agro_consultar_mi_disponibilidad_organica(uuid)`, `agro_conciliar_organico_historico(uuid,uuid,bigint,numeric)`, `agro_ofrecer_organico(uuid,uuid,bigint)`, `agro_retirar_oferta_organica(uuid,uuid,bigint)`, `agro_listar_ofertas_organicas(uuid,integer)`. Coinciden en parámetros `p_*` y retorno con `OrganicOffersService`.
- **ORG-04 / ORG-05:** `agro_consultar_oferta_organica(uuid,uuid,numeric,text)` (`-> uuid`), `agro_contexto_consulta(uuid)` (`-> jsonb`) y columna `contexto` en la vista `public.chat03_tarjetas_solicitud`. Coinciden con `ContactRequestsRepository`.

### Datos que `resultados_fase0752.csv` no permite confirmar

1. **Nombres nominales de parámetros (`p_*`)** de las funciones listadas solo en `02_firmas_y_permisos` (donde `regprocedure` muestra únicamente tipos), excepto las `3` funciones de `03_definiciones_criticas` cuya definición completa sí aparece. Para las demás existentes se infieren por las migraciones locales `20261208*`–`20261218*`.
2. **Definición remota de `public.agro_consultar_cosecha(uuid)`, `public.chat03_enviar_solicitud(...)`, `private.chat03_acceso(...)`, `private.chat03_responder_solicitud(...)`, `private.ped01_comprometido(...)`, `private.agro_negociacion_elegible(...)` y `public.agro_impedir_venta_organica()`** (esta última aparece activa como trigger en `public.productos`, fila 31, y **no figura en las 54 migraciones locales**).
3. **Políticas RLS, grants de tablas y triggers de `public.productos_referencia`, `public.fotografias_producto` y `public.ubicaciones_productores_publicas`** (el CSV solo inspeccionó `solicitudes_contacto`, `chat03_tarjetas_solicitud`, `fase021_reglas` y `fase023_propuestas`, además de `alternativas_aprovechamiento`).
4. **Listado completo de las 64 migraciones remotas** (solo se devolvieron las últimas 5 y el hash MD5 global).

---

## 2. Comparación de definiciones remotas críticas vs adaptaciones de `ORG-04`

| Objeto crítico | Definición remota confirmada (CSV `03_definiciones_criticas` / `04`) | Adaptación en `organico04_chat_local.sql` | Diagnóstico |
|---|---|---|---|
| `private.agro_inventario_validar_solicitud()` y su trigger | Trigger `BEFORE INSERT ON solicitudes_contacto` **sin cláusula `WHEN`**. Exige `estado_publicacion = true`, `cantidad_disponible > 0` y stock libro. | Mantiene intacta la función y recrea el trigger con `WHEN (NEW.contexto = 'comercial')` (`:38-39`), complementado por `org04_validar` (`BEFORE INSERT OR UPDATE`). | **Adaptación indispensable y segura:** sin `WHEN`, toda inserción orgánica (`estado_publicacion = false`) fallaría con `23514`. Alfabéticamente, `agro_inventario_validar_solicitud` sigue ejecutándose antes que `org04_validar` para `'comercial'`. |
| `private.neg01_contexto(uuid)` | Idéntica a `20261208000005`: valida `estado_solicitud = 'aceptada'`, conversación habilitada y roles, **sin filtrar `s.contexto`**. | Reemplaza la función agregando `WHERE s.contexto = 'comercial'` (`:245`), manteniendo `STABLE`, `SECURITY INVOKER`, `search_path = ''` y `postgres`. | **Adaptación indispensable y segura:** impide que `neg01_operar`, `neg01_consultar` y `agro_confirmar_pedido` acepten una `id_solicitud` orgánica. |
| `private.notify_contact_request()` | Idéntica a `20261208000002`: inserta en `alertas_notificaciones` con `'solicitud_contacto'`, `new.id_solicitud` y texto comercial único. | Reemplaza diferenciando título/cuerpo cuando `new.contexto = 'organico'`; conserva `referencia_tipo/id`, `SECURITY DEFINER`, `search_path = ''` y ACL (`execute_* = false`). | **Adaptación compatible:** preserva notificaciones comerciales y compatibilidad con `chat05_reclamar_push`. |

---

## 3. Incompatibilidades, estado de datos remotos y correcciones necesarias antes de migrar

Sin implementar cambios todavía, el contraste entre los prototipos y el CSV identifica los siguientes puntos a considerar en la futura formalización (`FASE-07.5.2.D` / migraciones):

1. **Índice único en `public.solicitudes_contacto` (`solicitudes_contacto_unica_pendiente_idx`):**
   - Remoto tiene `16` solicitudes (`13` aceptadas, `2` pendientes, `1` rechazada) y el índice `solicitudes_contacto_unica_pendiente_idx`.
   - `organico04_chat_local.sql:14-18` lo elimina (`DROP INDEX`) y crea `org04_pendiente_comercial` + `org04_consulta_vigente`. En formalización debe conservarse ese reemplazo bajo `LOCK TABLE` breve (`lock_timeout` acotado); las `2` pendientes actuales reciben `contexto = 'comercial'` sin colisión.
2. **Vista `public.chat03_tarjetas_solicitud`:**
   - Remoto tiene `13` columnas (fila 28). Añadir `contexto` como **columna 14 al final** en `organico04_chat_local.sql:22-26` permite `CREATE OR REPLACE VIEW` sin `DROP VIEW` ni perder `GRANT SELECT TO authenticated`.
3. **Endurecimiento de roles en `REVOKE` de `ORG-03` y `FASE-07.3`:**
   - `organico03_ofertas_local.sql:25, 212-217` revoca `FROM PUBLIC, anon, authenticated, service_role`, omitiendo `authenticator` y `agro_direct_sale_executor` (que sí aparecen en `FASE-02.*`, `fase073` funciones y `organico04`).
   - `fase073_modelo_motor_local.sql:34` omite `authenticator, agro_direct_sale_executor` en el `REVOKE` de la secuencia `private.fase073_historia_evento_seq`.
   - **Corrección futura:** estandarizar la lista completa de roles en los `REVOKE` y usar `SET LOCAL search_path = pg_catalog, pg_temp;` + bloques `DO $preflight$` de precondiciones antes de desplegar.
4. **`REVOKE`/`GRANT` al reemplazar `private.chat03_enviar_solicitud`:**
   - En remoto, `private.chat03_enviar_solicitud` tiene `execute_authenticated = true` (necesario porque `public.chat03_enviar_solicitud` es `SECURITY INVOKER`). La migración formal de `ORG-04` debe reafirmar explícitamente sus permisos (y no revocar `authenticated` en la función privada mientras el wrapper público sea `SECURITY INVOKER`).
5. **Confirmaciones remotas favorables sin requerir corrección del diseño:**
   - **Fotografías:** `13/13` cumplen ya el regex estricto de `organico03_ofertas_local.sql:201` (`https://res.cloudinary.com/.../image/upload/v[0-9]+/...[.]jpg`).
   - **Lote orgánico histórico:** `1` producto en `id_fase = 4` (`Aprovechamiento orgánico`, UTF-8 `4170...c3a1...`), `5 lb`, `estado_publicacion = false`, `0` movimientos, `0` pedidos, `0` reservas, `4` eventos de historial, `tiene_ubicacion_publica = true`. Elegible limpio para el backfill histórico de `ORG-03` (`historico = true`).
   - **Reglas y propuestas `FASE-02`:** `private.fase021_reglas` tiene exactamente el `CHECK` esperado (`fase021_reglas_check`) y `1` regla (`id_regla = 1`, categoría, `2026-12-01`, `120` directa / `60` alternativos = `180` acumulados). `private.fase023_propuestas` tiene `0` filas y `Canales alternativos` tiene `0` productos, por lo que no hay propuestas activas afectadas por el cambio de reloj de `FASE-07.3`.

---

## 4. Comparación de versiones de migraciones locales y remotas

- **Local (`Agro/supabase/migrations/`):** `54` archivos `.sql` (`20261030210826_security_foundation.sql` hasta `20261218000005_fase025_notificaciones_avisos.sql`).
- **Remoto (`resultados_fase0752.csv`, fila 2):** `64` migraciones registradas, huella MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`, últimas `5` coincidentes (`20261218000001` a `20261218000005`).
- **Pendiente documentado:** No existe en el repositorio el listado completo de las `64` versiones remotas (el CSV actual capturó únicamente `ultimas_5_migraciones`, y el CSV previo de `inspeccion_previa_fase075_org06.sql` no se encuentra guardado en `agents/`). Quedan `10` migraciones históricas presentes en Supabase sin archivo espejo en `Agro/supabase/migrations/` (consistente con la existencia remota de `public.agro_impedir_venta_organica()`).
