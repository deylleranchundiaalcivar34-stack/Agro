# ORG-05 — Grupo C: Integración del aprovechamiento orgánico con el sistema de chat

- **Fecha:** 2026-12-18
- **Rama activa:** `feature/products-crud`
- **HEAD base:** `d6019a41919ffee36e8db7706a193f69ba5991c0`
- **Estado de despliegue remoto:** Sin cambios remotos. Las nuevas RPC orgánicas de `ORG-03`/`ORG-04` aún no están instaladas en Supabase.
- **Feature flags por defecto:**
  - `AGRO_ORGANIC_OFFERS_ENABLED=false`
  - `AGRO_AGRICULTURAL_TYPES_ENABLED=false`

---

## 1. Archivos creados y modificados en Grupo C

### Creados
- `lib/features/chat/presentation/widgets/organic_consultation_form_sheet.dart`: Formulario `OrganicConsultationFormSheet` para consultar ofertas orgánicas mediante `ContactRequestsRepository.createOrganicWithRetry(...)`.
- `test/organico05_grupo_c_test.dart`: Suite automatizada de Grupo C (8 casos cubriendo flag desactivado, validaciones del formulario, idempotencia de UUID, navegación desde `Comprar`, conversaciones mixtas, retiro, reactivación de ciclo, lectura persistente, concurrencia `42501`, `ContactRequestsView` y rutas de notificación).

### Modificados
- `lib/features/products/presentation/widgets/organic_offer_card.dart`: Habilitación configurable de `OrganicChatConsultButton` (`onPressed` + `disabledCaption` opcional) y ajuste de `OrganicOfferCard.heightFor(...)`.
- `lib/features/products/presentation/views/products_catalog_view.dart`: Conexión de `Consultar por chat` en la pestaña `Aprovechamiento orgánico` cuando `organicFeatureEnabled && !readOnly && canBrowseOrganic`, bloqueo de doble pulsación (`_consultingOrganic`), navegación a `/chat/<id_conversacion>?solicitud=<id_solicitud>` y recarga del catálogo al regresar.
- `lib/features/chat/presentation/widgets/conversation_request_card.dart`: Diferenciación visual y funcional por contexto (`Consulta orgánica`, `comercial`, `Contexto no compatible`), insignia de disponibilidad (`Oferta disponible` / `Oferta ya no disponible`), mensaje de error/reintento de contexto, bloqueo preventivo de `Aceptar` cuando `offerAvailable == false` manteniendo `Rechazar`, y supresión garantizada de `commercialDetails` en contextos orgánicos o desconocidos.
- `lib/features/chat/presentation/views/chat_room_view.dart`: Inyección opcional de `requestsRepository` y `unifiedChanges`, carga y refresco de `agro_contexto_consulta` únicamente cuando `isOrganicEnabled && request.isOrganic`, propagación de contexto a la línea temporal y al modal `_focusRequestNotice`, bloqueo per-tarjeta de `UnifiedNegotiationDetails`, manejo específico de error `42501` por oferta retirada en `_respondInRoom` sin habilitar escritura, y reutilización de `_repository.supabaseService` en compras y negociación.
- `lib/features/chat/presentation/views/contact_requests_view.dart`: Diferenciación de `Consulta orgánica`, consulta de `agro_contexto_consulta` condicionada al flag, bloqueo de aceptación si la oferta fue retirada, manejo de errores `42501`, apertura de `/chat/<id>?solicitud=<id_solicitud>` y soporte de `unifiedChanges` para pruebas.
- `lib/features/chat/data/repositories/chat_repository.dart`: Exposición de getter `supabaseService` para compartir la sesión inyectada con componentes hijos sin recurrir a `Supabase.instance`.
- `lib/features/chat/data/repositories/canonical_purchases_repository.dart`: Parámetro opcional `{Stream<void>? changes}` en `watch(...)`.
- `lib/features/chat/data/repositories/unified_negotiations_repository.dart`: Inicialización perezosa de `SharedPreferencesAsync` y parámetro opcional `{Stream<void>? changes}` en `watch(...)`.
- `lib/features/chat/presentation/widgets/unified_negotiation_details.dart`: Parámetros opcionales `supabaseService`, `storage` y `changes`.
- `test/organico05_grupo_b_test.dart`: Actualización de la aserción histórica sobre `OrganicChatConsultButton.onPressed` en `ProductsCatalogView` tras habilitarse `Consultar por chat` en Grupo C.

---

## 2. Flujo funcional implementado

1. **Inicio de consulta orgánica desde `Comprar` -> `Aprovechamiento orgánico`:**
   - Visible para compradores y productores autenticados (`UserRole.buyer` / `UserRole.producer`) cuando `AGRO_ORGANIC_OFFERS_ENABLED=true`.
   - En modo administrador productor (`isAdminProducerMode == true` / `readOnly`), el botón permanece deshabilitado con `Solo lectura en modo productor.`.
   - Al pulsar `Consultar por chat`, se abre `OrganicConsultationFormSheet` mostrando únicamente nombre, fotografía, disponibilidad orgánica con unidad y zona pública aproximada (sin precio, dirección exacta, coordenadas ni `id_productor`).
   - El campo cantidad valida valores positivos con máximo 2 decimales, enteros para `ProductUnit.unidad` y límite máximo `offer.quantity`.
   - El mensaje sugerido se genera mediante `ContactRequest.buildOrganicInitialMessage(...)` sin mencionar precios ni moneda.
   - El envío usa `ContactRequestsRepository.createOrganicWithRetry(...)`, conservando un UUID por intención de consulta y reutilizándolo ante errores transitorios.
   - Tras confirmación del servidor, navega a `/chat/<id_conversacion>?solicitud=<id_solicitud>` reutilizando la conversación única entre ambos usuarios.

2. **Diferenciación por contexto y conversaciones mixtas:**
   - Cada `ConversationRequestCard` y `_ContactRequestCard` evalúa **su propio** `request.contextType` (`comercial`, `organico`, `unknown`) y `ConsultationContext`.
   - Nunca se usa una bandera global de la conversación para habilitar operaciones comerciales sobre solicitudes orgánicas o desconocidas.
   - En solicitudes orgánicas y desconocidas se ocultan `UnifiedNegotiationDetails`, precios, negociación, pagos, reservas y pedidos comerciales.
   - El campo `ConsultationContext.allowsOrganicDelivery` (`permite_entrega_organica`) se conserva en el modelo para ORG-07 sin mostrar botones ni flujos activos de entrega.

3. **Retiro, rechazo, aceptación tardía y reactivación de ciclos:**
   - Con `isOrganicEnabled && request.isOrganic`, `ChatRoomView` y `ContactRequestsView` consultan `agro_contexto_consulta(p_solicitud)`.
   - Si `oferta_disponible == false` en una solicitud `pendiente`, se muestra `Oferta ya no disponible`, se deshabilita `Aceptar` y se mantiene activo `Rechazar`.
   - Si ocurre un retiro concurrente entre la lectura y la pulsación de `Aceptar`, el servidor responde `42501`, el cliente informa que la oferta ya no está disponible, no habilita el compositor (`_unifiedWritable` permanece `false`) y refresca tarjeta y contexto.
   - En conversaciones previamente aceptadas (`puede_escribir == true`), al retirarse la oferta o reactivarse en un ciclo posterior (`ciclo_organico` nuevo), la consulta antigua muestra `Oferta ya no disponible`, mantiene el historial completo y conserva habilitado el chat existente.

4. **Notificaciones y lecturas:**
   - `ProfileNotificationsView` y `chatNotificationRoute(...)` continúan enrutando avisos de `solicitud_contacto` (`contact_request` / `contact_response`) hacia `/chat/<id_conversacion>?solicitud=<id_solicitud>`, abriendo `_focusRequestNotice` con la tarjeta diferenciada y su contexto orgánico actualizado mediante `ListenableBuilder`.
   - El marcado persistente de lectura (`chat04_marcar_lectura`) y las notificaciones solo se ejecutan al visualizar efectivamente la conversación o abrir el aviso.

---

## 3. Contratos utilizados

- `agro_consultar_oferta_organica(p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text) -> uuid` (vía `ContactRequestsRepository.createOrganicWithRetry`).
- `agro_contexto_consulta(p_solicitud uuid) -> jsonb` (vía `ContactRequestsRepository.readOrganicContext`, únicamente con `AGRO_ORGANIC_OFFERS_ENABLED=true`).
- `chat03_tarjetas_solicitud` (lectura autenticada por conversación/solicitud).
- `chat03_responder_solicitud(p_solicitud uuid, p_aceptar boolean) -> uuid` (vía `ContactRequestsRepository.respond`).
- `chat04_marcar_lectura(p_hilo uuid, p_leido_hasta timestamptz)` (sin modificaciones de contrato).

---

## 4. Verificación y resultados de pruebas

- `flutter analyze --no-pub`: **0 issues** (`No issues found!`).
- `flutter test --no-pub --no-test-assets test/organico05_grupo_c_test.dart`: **8 aprobadas, 0 fallidas**.
- Suite completa `flutter test --no-pub --no-test-assets`: **569 aprobadas, 2 omitidas preexistentes, 0 fallidas** (`+569 ~2`).

### Escenarios comprobados en `test/organico05_grupo_c_test.dart`
1. `AGRO_ORGANIC_OFFERS_ENABLED=false` oculta catálogo orgánico, evita llamadas a RPC nuevas y mantiene bloqueo preventivo de `commercialDetails` si recibe tarjetas orgánicas o desconocidas.
2. Validaciones del formulario orgánico (cantidad positiva, máximo 2 decimales, entero en `unidad`, límite de disponibilidad y mensaje inicial sin precio), prevención de doble envío, preservación de UUID en reintentos de red y ausencia de `id_productor` en el payload.
3. Flujo desde `Comprar -> Aprovechamiento orgánico` excluyendo productos propios del segundo productor, bloqueo de botón en modo `readOnly` (`solo lectura`) y navegación exacta a `/chat/:id?solicitud=`.
4. `ChatRoomView` con conversación mixta (`comercial` + `organico` aceptada de ciclo previo + `organico` pendiente retirada + contexto `futuro_v2` desconocido): conservación de escritura e historial en aceptación previa, bloqueo de `Aceptar` en oferta retirada, rechazo vía `chat03_responder_solicitud`, marcado de lectura `chat04_marcar_lectura` al visualizar, conservación de `permite_entrega_organica` en el modelo sin botones activos de ORG-07.
5. Error `PGRST202` en `agro_contexto_consulta` con reintento manual y manejo de concurrencia `42501` en `chat03_responder_solicitud` desde `_focusRequestNotice` sin habilitar el compositor.
6. Aislamiento por tarjeta de `ConversationRequestCard` (`commercialDetails` visible solo en `comercial`).
7. `ContactRequestsView` diferenciando `Consulta orgánica`, mostrando `Oferta ya no disponible`, bloqueando aceptación tardía y navegando a `/chat/:id?solicitud=`.
8. `chatNotificationRoute(...)` resolviendo consultas orgánicas con respaldo a `/contact-requests`.

---

## 5. Pendientes y preparación para Grupo D

- **Grupo D (pendiente de autorización):** Verificación e informe de despliegue/migración y pruebas Android end-to-end una vez que las migraciones de `ORG-03`/`ORG-04` sean instaladas en Supabase (con el flag `AGRO_ORGANIC_OFFERS_ENABLED=false` hasta confirmar instalación remota).
- **Dependencia externa:** Las RPC orgánicas (`agro_listar_ofertas_organicas`, `agro_consultar_oferta_organica`, `agro_contexto_consulta`, etc.) siguen implementadas localmente y pendientes de despliegue formal en Supabase remoto.
