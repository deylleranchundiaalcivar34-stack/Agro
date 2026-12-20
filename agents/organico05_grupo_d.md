# ORG-05 — Grupo D: Validación integral, cierre local y preparación de despliegue

**Fecha:** 18 de diciembre de 2026  
**Rama:** `feature/products-crud`  
**HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Feature flags en código (valores por defecto):**
- `AGRO_ORGANIC_OFFERS_ENABLED=false`
- `AGRO_AGRICULTURAL_TYPES_ENABLED=false`

---

## 1. Conciliación Git y documentos base (D.1)

Se verificaron rama (`feature/products-crud`), `HEAD` (`d6019a41919ffee36e8db7706a193f69ba5991c0`) y cambios preexistentes en `Agro/agents/`, `Agro/supabase/migrations/` y `Agro/lib/`, conservando intactos todos los artefactos de `CHAT-NL02`, `HAB-06.2`, `FASE-02.1..07.4`, `ORG-03` y `ORG-04`.

La matriz de trazabilidad completa entre requisitos, SQL local, Flutter, pruebas y brechas se entrega en:
- [organico05_matriz_trazabilidad.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_matriz_trazabilidad.md)

---

## 2. Validación integral del flujo orgánico y aislamiento comercial (D.2)

Validado mediante las suites PostgreSQL 17 (`pruebas_organico03_local.cjs`, `pruebas_organico04_local.cjs`) y la nueva batería Flutter `test/organico05_grupo_d_test.dart`:

1. **Transición Canales alternativos → Aprovechamiento orgánico y catálogo:** El producto pasa a `estado_publicacion = false`, se excluye del catálogo comercial de `Comprar -> Productos`, conserva `OrganicRecommendations` y nace privado en `private.org03_lotes`.
2. **Conciliación, oferta y catálogo orgánico:** El productor titular concilia un lote histórico (`requiere_conciliacion`) sin modificar el inventario comercial, ofrece el lote con clave idempotente y revisión, y compradores/otros productores lo listan paginado sin precio, dirección exacta, coordenadas ni `id_productor` (excluyendo lotes propios).
3. **Consulta, aceptación/rechazo, mensajería, retiro y nuevo ciclo:** Comprador o segundo productor inicia consulta por chat mediante `agro_consultar_oferta_organica`, el productor acepta o rechaza vía `chat03_responder_solicitud`, intercambian mensajes con lectura persistente (`chat04_marcar_lectura`), y al retirar la oferta (`agro_retirar_oferta_organica`):
   - Las consultas pendientes posteriores quedan bloqueadas para aceptar (`42501`), conservando `Rechazar`.
   - Las conversaciones aceptadas conservan su historial y escritura (`puede_escribir = true`) mostrando `Oferta ya no disponible`.
   - Al reactivar en un nuevo ciclo, las consultas del ciclo previo no recuperan elegibilidad automáticamente.
4. **Cero impacto comercial:** Comprobado en PG17 por comparación de instantáneas completas de tablas (`productos`, `movimientos_inventario`, `historial_fases_producto`, `reservas_pedido`, `pedidos`, `detalles_pedido`, `ventas_externas`, `fase023_propuestas`, `agro_operaciones_comerciales`) y en Flutter verificando ausencia total de llamadas a `neg01_operar`, `neg01_consultar`, `comp01_operar`, `agro_registrar_venta_externa`, `agro_ajustar_inventario_libre` y `agro_confirmar_pedido`.

---

## 3. Compatibilidad entre FASE-07.4 y ORG-05 (D.3)

En [organico05_grupo_d_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/organico05_grupo_d_test.dart) se verificaron explícitamente ambos defaults en `false` y las **4 combinaciones** `(typesEnabled, organicEnabled)` en `ProductDetailView` y `ProductsCatalogView`:

| Combinación (`types`, `organic`) | `ProductDetailView` (lote orgánico propio) | `ProductsCatalogView` (`Comprar`) | Llamadas RPC verificadas |
| --- | --- | --- | --- |
| `(false, false)` | Sin `OrganicOfferManagementPanel` ni `ProductCommercialIndicatorsCard`; recomendaciones intactas. | Oculta pestaña `Aprovechamiento orgánico`; producto orgánico excluido de `Productos`. | `0` llamadas a `ORG-03`/`ORG-04`/`FASE-07.3`. |
| `(true, false)` | Muestra `ProductCommercialIndicatorsCard` con `En Aprovechamiento orgánico: sin contador comercial de venta.` y cosecha real independiente (`15 días`); sin gestión de ofertas. | Oculta pestaña `Aprovechamiento orgánico`. | Llama `agro_consultar_periodo_publicacion`; `0` llamadas `ORG-03`. |
| `(false, true)` | Muestra `OrganicOfferManagementPanel`; oculta indicadores FASE-07.3. | Habilita pestaña `Aprovechamiento orgánico` con exclusión de propios. | Llama `agro_consultar_mi_disponibilidad_organica`; `0` llamadas `FASE-07.3`. |
| `(true, true)` | Coexisten `OrganicOfferManagementPanel`, `ProductCommercialIndicatorsCard` (sin contador comercial de venta), cosecha real independiente y recomendaciones sin conflicto. | Pestaña `Aprovechamiento orgánico` activa sin exponer precios ni lotes propios en catálogo comercial. | Ambos conjuntos independientes sin interferencia. |

Asimismo, en PostgreSQL 17 `pruebas_fase073_local.cjs` (5/5 grupos) confirmó bloqueo de transiciones ante reservas incompatibles, conservación de esperas (`fase073_espera`), cosecha real independiente y coexistencia íntegra con `ORG-03`.

---

## 4. Auditoría del chat, permisos y hallazgo corregido en Grupo D (D.4 y D.5)

### Auditoría sobre archivos del Grupo C
- **`ChatRoomView` ([chat_room_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/presentation/views/chat_room_view.dart)):**
  - **Mejora detectada durante D.2:** Durante las pruebas extremo a extremo del flujo completo en `organico05_grupo_d_test.dart`, se observó que `watchUnified` únicamente pasaba `force: true` a `_syncOrganicContexts` cuando cambiaba el resumen de estado de `_requests`. Si el productor retiraba la oferta desde fuera de la sala y un evento Realtime actualizaba la conversación estando la solicitud ya `aceptada`, `agro_contexto_consulta` no se reconsultaba. Se corrigió invocando `_syncOrganicContexts(snapshot.requests, generation, force: true)` en cada emisión de `watchUnified`, garantizando que el banner `Oferta ya no disponible` se actualice en vivo al instante.
  - **Inyección de dependencias y Realtime:** `unifiedChanges` y `requestsRepository` son opcionales y `null` por defecto, conservando intacto `ChatRealtime.changes(...)` en producción.
- **`ChatRepository` y `CanonicalPurchasesRepository`:** El getter `supabaseService` y el parámetro `{Stream<void>? changes}` en `watch(...)` no alteran ningún flujo de producción cuando se omiten.
- **`UnifiedNegotiationsRepository` y `UnifiedNegotiationDetails`:** La obtención perezosa de `SharedPreferencesAsync` y los parámetros opcionales `supabaseService`, `storage` y `changes` mantienen comportamiento idéntico en ejecución real y eliminan dependencias implícitas de plataforma en pruebas de widgets.
- **`ConversationRequestCard` y `ContactRequestsView`:** Evalúan permisos **por tarjeta/solicitud** (`request.allowsCommercialOperations && (ctx?.allowsCommercialOperations ?? true)`), bloqueando comercio en contextos `'organico'` y `'unknown'` incluso con el flag desactivado, conservando compatibilidad comercial en filas históricas sin columna `contexto` y evitando duplicar contadores (`UnifiedChat.unread` + `UnifiedChat.pending`).

### Compatibilidad con producción y seguridad (D.5)
- `AGRO_ORGANIC_OFFERS_ENABLED` y `AGRO_AGRICULTURAL_TYPES_ENABLED` permanecen en `false`.
- Manejo de `PGRST202` y `42883` validado (`OrganicErrorKind.unavailable`) tanto en `OrganicOffersRepository` como en `ContactRequestsRepository.readOrganicContext`.
- Protección de datos privados, ausencia de precios en `OrganicOffer`/`OrganicOfferCard`, preservación del UUID en `SharedPreferencesAsync` ante fallos transitorios de red, aislamiento entre cuentas y modo solo lectura de administrador productor verificados.

---

## 5. Resultados de regresión automatizada (D.6)

### A. Flutter (ejecutado tras el último ajuste de código en `ChatRoomView`)
1. `flutter analyze --no-pub`: **`No issues found!`** (`0` errores, `0` advertencias).
2. `test/organico05_grupo_d_test.dart` (incluye 4 combinaciones de flags, flujo extremo a extremo y degradación `PGRST202`/`42883`): **7 aprobadas, 0 fallidas**.
3. Suite completa `flutter test --no-pub --no-test-assets` (incluye `organico05_grupo_a_test.dart`, `organico05_grupo_b_test.dart`, `organico05_grupo_c_test.dart`, `organico05_grupo_d_test.dart`, `fase074_agricultural_types_test.dart`, `admin_commercial_rules_test.dart`, `phase_proposals_integration_test.dart`, `my_publications_test.dart`, `product_organic_utilization_test.dart`, `unified_chat_test.dart`, `chat_repository_test.dart`, `chat05_realtime_test.dart`, `chat_flow_test.dart`, `neg01_proposal_history_test.dart`, `ped01_chat_order_test.dart`, inventario, reservas y notificaciones):
   - **576 aprobadas, 2 omitidas preexistentes, 0 fallidas**.

### B. PostgreSQL 17 local (clúster temporal `127.0.0.1:57491`, `wal_level = logical`, detenido y eliminado al finalizar)
1. `node agents/pruebas_organico03_local.cjs`: **5/5 grupos aprobados** (`exit 0`).
2. `node agents/pruebas_organico04_local.cjs`: **4/4 grupos aprobados** (`exit 0`).
3. `node agents/pruebas_fase073_local.cjs`: **5/5 grupos aprobados** (`exit 0`).

---

## 6. Preparación de pruebas reales Android (D.7)

Documentada la matriz completa (Bloque A sin migraciones y Bloque B posterior al despliegue de `ORG-03`/`ORG-04`) con roles comprador, productor titular, segundo productor y administrador en modo productor, escenarios offline/reintentos, cierre/reapertura, push FCM real, retiro concurrente, ciclos y combinación de flags en:
- [organico05_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_pruebas_android.md) *(todas marcadas como `Pendiente` hasta su ejecución física)*.

---

## 7. Preparación para despliegue remoto — sin cambios aplicados (D.8)

### A. Dependencias y orden de instalación
1. **Prerrequisitos ya presentes en Supabase remoto:** `CHAT-03/04/05`, inventario (`20261204..20261208`), `FASE-02.1..02.5` (`20261218000001..000005`).
2. **Orden estricto del bloque orgánico:**
   - **Paso 1:** Inspección remota `READ ONLY` previa (ver sección C).
   - **Paso 2:** Migración formal **ORG-03** (`private.org03_lotes`, `private.org03_recibos`, `org03_proteger`, `private.org03_libre`, `private.org03_saldo`, `agro_consultar_mi_disponibilidad_organica`, `agro_conciliar_organico_historico`, `agro_ofrecer_organico`, `agro_retirar_oferta_organica`, `agro_listar_ofertas_organicas`).
   - **Paso 3:** Migración formal **ORG-04** (`solicitudes_contacto.contexto/ciclo_organico` + `CHECK org04_contexto`, índices `org04_pendiente_comercial` / `org04_consulta_vigente`, recreación de `chat03_tarjetas_solicitud`, trigger condicional `agro_inventario_validar_solicitud`, `private.org04_ciclo`, `private.org04_validar`, `agro_consultar_oferta_organica`, `agro_contexto_consulta`, endurecimiento de `private.neg01_contexto` y actualización de `private.notify_contact_request`).
   - **Independencia respecto a FASE-07.3:** Las migraciones de `ORG-03` y `ORG-04` **no dependen** de `FASE-07.3`, por lo que `FASE-07.3` (y `AGRO_AGRICULTURAL_TYPES_ENABLED`) y `ORG-03/04` (y `AGRO_ORGANIC_OFFERS_ENABLED`) pueden desplegarse y activarse de forma independiente.

### B. Compatibilidad con APK anteriores y objetos nuevos/modificados
- **APK antiguos (`ORG-05` desactivado o versiones previas):** Siguen llamando a `chat03_enviar_solicitud` (`contexto` toma valor `DEFAULT 'comercial'`), leen `chat03_tarjetas_solicitud` (columna `contexto` agregada al final) y mantienen bloqueados productos orgánicos privados en `productos`.
- **Objetos nuevos/modificados:**
  - Tablas privadas con RLS sin políticas de cliente y privilegios revocados: `private.org03_lotes`, `private.org03_recibos`.
  - Funciones `SECURITY DEFINER`, `SET search_path = ''`, `EXECUTE` exclusivo para `authenticated` (revocado a `PUBLIC` y `anon`): `agro_consultar_mi_disponibilidad_organica`, `agro_conciliar_organico_historico`, `agro_ofrecer_organico`, `agro_retirar_oferta_organica`, `agro_listar_ofertas_organicas`, `agro_consultar_oferta_organica`, `agro_contexto_consulta`.
  - Vista `public.chat03_tarjetas_solicitud` (`WITH (security_invoker = true)`).
  - Triggers/funciones internas actualizadas: `org03_proteger` (en `productos`), `org04_validar` y `agro_inventario_validar_solicitud` (en `solicitudes_contacto`), `private.neg01_contexto`, `private.notify_contact_request`.

### C. Inspecciones remotas `READ ONLY` pendientes antes de generar migraciones formales
1. Verificar definición exacta, esquema (`private` vs `public`) y condición actual del trigger remoto **`agro_inventario_validar_solicitud`** sobre `public.solicitudes_contacto`.
2. Verificar estado del historial remoto de migraciones (confirmando cambios posteriores a las 64 migraciones registradas tras FASE-05.1), permisos y políticas de `public.productos`, `public.solicitudes_contacto`, `public.fotografias_producto` (URLs reales Cloudinary) y el lote orgánico histórico de 5 lb identificado en `ORG-02`.
3. Verificar la firma vigente en remoto de `private.neg01_contexto`, `private.notify_contact_request` y `public.chat03_tarjetas_solicitud` para evitar colisiones de nombres o firmas.

### D. Riesgos, respaldo, recuperación y criterios de activación/detención
- **Riesgos principales:**
  1. `agro_inventario_validar_solicitud` en remoto difiera del fixture local y bloquee inserciones con `contexto = 'organico'`.
  2. Contención breve (`ALTER TABLE public.solicitudes_contacto`, reemplazo de índice único y vista `chat03_tarjetas_solicitud`) si no se acota `lock_timeout`.
  3. URLs de `fotografias_producto` en producción no coincidan con el patrón Cloudinary esperado por `agro_listar_ofertas_organicas` (mostrarían foto nula).
- **Respaldo y recuperación:** Realizar respaldo previo recuperable de definiciones (`pg_get_functiondef`, políticas, triggers e índices afectados). Ante una anomalía funcional tras el corte, mantener `AGRO_ORGANIC_OFFERS_ENABLED=false` y suspender exposición/nuevas activaciones en RPC sin eliminar filas históricas de `solicitudes_contacto`, `mensajes`, `private.org03_lotes` ni tocar inventario comercial.
- **Criterios para habilitar flags:**
  - `AGRO_ORGANIC_OFFERS_ENABLED=true`: únicamente tras instalar migraciones `ORG-03` y `ORG-04`, validar permisos/JWT reales y completar las pruebas físicas del Bloque B en [organico05_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_pruebas_android.md).
  - `AGRO_AGRICULTURAL_TYPES_ENABLED=true`: únicamente tras desplegar `FASE-07.3` y aprobar sus pruebas reales (`fase074_pruebas_android.md`).
- **Criterios para detener el despliegue:** Diferencia no resuelta en `agro_inventario_validar_solicitud`, colisión de firmas/triggers en remoto, fallo de `lock_timeout`/contención o cualquier afectación a `productos`, `inventario`, `ventas_externas`, `pedidos` o `chat` comercial.

---

## 8. Dictamen de cierre local de ORG-05

> **DICTAMEN:** **ORG-05 CERRADO LOCALMENTE (APTO PARA PREPARACIÓN DE DESPLIEGUE TRAS INSPECCIÓN REMOTA).**  
> Toda la implementación Flutter de los Grupos A, B, C y D, el análisis estático (`0` incidencias), las pruebas Flutter (`576` aprobadas, `2` omitidas preexistentes, `0` fallidas) y la validación SQL local en PostgreSQL 17 (`ORG-03` `5/5`, `ORG-04` `4/4`, `FASE-07.3` `5/5`) han finalizado satisfactoriamente conservando intactos los controles de producción y los feature flags en `false`.

---

## 9. Dependencias y propuesta para las siguientes etapas (`FASE-07.5` y `ORG-06`)

1. **Inspección remota unificada (`READ ONLY`) previa al despliegue:** Comprobar en Supabase el estado actual de `agro_inventario_validar_solicitud`, historial de migraciones, definiciones vigentes de chat/negociación/catálogo de referencia y datos del lote histórico orgánico de `ORG-02`.
2. **FASE-07.5 (Preparación y despliegue formal de `FASE-07.3`):** Empaquetar las migraciones formales de tipos agrícolas/periodos independientes tras contrastar esquema remoto, instalar y ejecutar verificación Android con `AGRO_AGRICULTURAL_TYPES_ENABLED=true` antes de habilitar en producción.
3. **ORG-06 (Preparación y despliegue formal de `ORG-03` + `ORG-04`):** Con los resultados de la inspección remota (especialmente `agro_inventario_validar_solicitud`), empaquetar las migraciones formales independientes de `ORG-03` y `ORG-04` en `supabase/migrations/`, validar con JWT reales y ejecutar la matriz física de [organico05_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_pruebas_android.md) antes de habilitar `AGRO_ORGANIC_OFFERS_ENABLED` ni iniciar `ORG-07`.
