# ORG-05 — Grupo A: Modelos y capa de datos para aprovechamiento orgánico

**Fecha:** 18 de diciembre de 2026  
**Rama y HEAD:** `feature/products-crud` (`d6019a41919ffee36e8db7706a193f69ba5991c0`)  
**Estado de flags:**
- `AGRO_ORGANIC_OFFERS_ENABLED=false` (por defecto)
- `AGRO_AGRICULTURAL_TYPES_ENABLED=false` (conservado)

---

## 1. Diagnóstico inicial

- **Estado Git y artefactos previos:** Rama `feature/products-crud` con todos los cambios preexistentes conservados (FASE-07.4, ORG-01, ORG-03 y ORG-04 en `agents/`). No existe un feature flag orgánico previo en el proyecto; los flags existentes pertenecen a chat (`AGRO_UNIFIED_CHAT_ENABLED`, `AGRO_COMP01_ENABLED`, `AGRO_NEG01_ENABLED`, `AGRO_PED01_ENABLED`), perfil admin y fases (`AGRO_ASSISTED_PHASES_ENABLED`, `AGRO_AGRICULTURAL_TYPES_ENABLED`).
- **Contratos locales revisados:** [organico03_ofertas_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico03_ofertas_local.sql) (5 RPC de oferta, conciliación histórica y listado público de 6 columnas) y [organico04_chat_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico04_chat_local.sql) (`agro_consultar_oferta_organica`, `agro_contexto_consulta`, `chat03_tarjetas_solicitud` extendida con `contexto` y bloqueo comercial en `private.neg01_contexto`).
- **Componentes reutilizables identificados:**
  - `ProductUnit`, `ProductQuantity` y `ProductsRepository` (en `lib/features/products/data/`).
  - `ContactRequestsRepository`, `ContactRequest`, `UnifiedChat`, `ChatRepository` / `UnifiedChatQueries` y flujo de push `send-push` (en `lib/features/chat/data/`).
  - Patrón de diario de idempotencia mediante `SharedPreferencesAsync` con UUID por intención antes de invocar la RPC.

---

## 2. Archivos creados y modificados

### Archivos creados
- [organic_offer.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/organic_offer.dart): constante `organicOffersEnabled` (`AGRO_ORGANIC_OFFERS_ENABLED`), modelos `OrganicOffer`, `OrganicAvailability`, enums `OrganicAvailabilityOrigin`, `OrganicAvailabilityReason`, `OrganicErrorKind` y excepción tipada `OrganicOfferException`.
- [organic_offers_service.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/services/organic_offers_service.dart): `OrganicOffersService` con llamadas exclusivas a las 5 RPC de ORG-03, comprobación de sesión antes y después de cada RPC y mapeo compartido `mapFailure(...)`.
- [organic_offers_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/repositories/organic_offers_repository.dart): `OrganicOffersRepository` con guarda de feature flag y diario persistente de claves UUID para `reconcileHistorical`, `offer` y `withdraw`.
- [consultation_context.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/models/consultation_context.dart): `ConsultationContextType` y `ConsultationContext` con los 14 campos exactos de `agro_contexto_consulta`.
- [organico05_grupo_a_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/organico05_grupo_a_test.dart): batería unitaria de ORG-05 Grupo A.

### Archivos modificados
- [products_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/repositories/products_repository.dart): expone `organicOffers` (`OrganicOffersRepository`) siguiendo el mismo patrón de `directPurchases` e inventario.
- [contact_request.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/models/contact_request.dart): incorpora `contextType`, `rawContext`, `organicCycle`, `isCommercial`, `isOrganic`, `isUnknownContext`, `allowsCommercialOperations` y `buildOrganicInitialMessage`.
- [unified_chat.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/models/unified_chat.dart): incorpora `hasCommercialRequests`, `hasOrganicRequests`, `hasUnknownContextRequests`, `hasMixedContexts`, `isOrganicOnly` y `allowsCommercialOperations`.
- [unified_chat_queries.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/repositories/unified_chat_queries.dart): propaga resumen de contextos a `UnifiedChat` y distingue vistas previas orgánicas sin alterar las comerciales.
- [contact_requests_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/repositories/contact_requests_repository.dart): reutiliza e incorpora `createOrganicWithRetry` (`agro_consultar_oferta_organica`) y `readOrganicContext` (`agro_contexto_consulta`) con preservación idempotente de UUID y aislamiento por feature flag.

---

## 3. Contratos RPC utilizados

| RPC / Vista | Parámetros exactos | Retorno y uso |
| --- | --- | --- |
| `agro_listar_ofertas_organicas` | `p_despues` (uuid?), `p_limite` (1..50) | `List<OrganicOffer>` con los 6 campos públicos (`id_producto`, `nombre`, `fotografia`, `cantidad`, `unidad`, `zona`). |
| `agro_consultar_mi_disponibilidad_organica` | `p_producto` (uuid) | `OrganicAvailability` del lote propio (`disponible`, `registrada`, `origen`, `id_movimiento`, `motivo`, `revision`, `activa`, `visible`). |
| `agro_conciliar_organico_historico` | `p_producto`, `p_clave`, `p_revision`, `p_cantidad` | `OrganicAvailability` tras confirmar existencia física inicial sin movimientos. |
| `agro_ofrecer_organico` | `p_producto`, `p_clave`, `p_revision` | `OrganicAvailability` al activar oferta orgánica privada. |
| `agro_retirar_oferta_organica` | `p_producto`, `p_clave`, `p_revision` | `OrganicAvailability` al retirar oferta conservando producto e historial. |
| `agro_consultar_oferta_organica` | `p_solicitud`, `p_producto`, `p_cantidad`, `p_mensaje` | Devuelve `id_conversacion` (`String`); el servidor identifica al propietario sin recibir `id_productor`. |
| `agro_contexto_consulta` | `p_solicitud` | `ConsultationContext` con los 14 campos exactos y banderas `permite_operaciones_comerciales` y `permite_entrega_organica`. |
| `chat03_tarjetas_solicitud` (reutilizada) | Filtros existentes (`id_solicitud`, `id_conversacion`) | Lee `ContactRequest` interpretando `contexto` con compatibilidad retroactiva. |

---

## 4. Modelos, repositorios y estrategia de compatibilidad

1. **Feature flag independiente (`AGRO_ORGANIC_OFFERS_ENABLED=false`):**
   - Cuando está desactivado, `OrganicOffersRepository.listOffers` devuelve `const []`, `OrganicOffersRepository.readMyAvailability` y `ContactRequestsRepository.readOrganicContext` devuelven `null`, y las mutaciones lanzan `OrganicOfferException(kind: OrganicErrorKind.unavailable)` **antes** de tocar Supabase (`0` llamadas RPC).
2. **Privacidad en modelos públicos:**
   - `OrganicOffer` modela únicamente `(id_producto, nombre, fotografia, cantidad, unidad, zona)` y descarta cualquier dato comercial o geográfico privado (`precio_unitario`, dirección exacta, coordenadas o `id_productor`).
3. **Compatibilidad con producción sin esquema nuevo:**
   - En `ContactRequest.fromMap`: si la columna `contexto` está ausente o es `null` (esquema anterior a ORG-04 o filas legadas), se interpreta como `ConsultationContextType.commercial` para no romper consultas comerciales existentes. Si `contexto` contiene un texto no reconocido, se clasifica como `ConsultationContextType.unknown` y `allowsCommercialOperations` devuelve `false`.
   - En `ConsultationContext.fromMap`: solo valores explícitos `'comercial'` o `'organico'` habilitan `allowsCommercialOperations` o `allowsOrganicDelivery`; cualquier contexto desconocido desactiva ambos por defecto.
   - Inicialización perezosa de `SharedPreferencesAsync` en repositorios para no afectar pruebas ni rutas de lectura que no ejecutan mutaciones.
   - Sin datos sintéticos ni escrituras directas a tablas privadas, inventario, reservas, negociaciones o pedidos comerciales.

---

## 5. Gestión de idempotencia y tratamiento de errores

- **Consultas orgánicas (`ContactRequestsRepository.createOrganicWithRetry`):**
  - Calcula un identificador determinista v5 sobre `[account, 'organico', productId, quantity, mensaje]` bajo la clave `'agro.org04.pending.<hash>'`.
  - Genera un UUID v4 (`p_solicitud`) y lo persiste antes de invocar `agro_consultar_oferta_organica`.
  - Ante error de red/tiempo de espera (`preserveRetryKey == true`) o si falla la lectura posterior de la tarjeta, **no elimina** el UUID guardado; el siguiente reintento envía exactamente el mismo `p_solicitud`. Ante confirmación exitosa o error definitivo de servidor (`42501`, `23505`, `23514`, `22023`, `40001`), limpia la clave pendiente.
- **Gestión de ofertas (`OrganicOffersRepository`):**
  - Aplica el mismo esquema de diario bajo `'agro.org03.pending.<hash>'` vinculado a `[account, action, productId, revision, quantity]` para `conciliar`, `ofrecer` y `retirar`.
- **Distinción de errores (`OrganicOffersService.mapFailure`):**
  - `PGRST202` / `42883` -> `OrganicErrorKind.unavailable` (RPC aún no instalada).
  - `42501` / `PGRST301` / `PGRST303` -> `OrganicErrorKind.unauthorized` (sesión, rol o oferta no disponible).
  - `40001` -> `OrganicErrorKind.revisionConflict`.
  - `23505` -> `OrganicErrorKind.duplicateCycle`.
  - `22023` / `23514` -> `OrganicErrorKind.validation`.
  - `TimeoutException` / `SocketException` / `http.ClientException` -> `OrganicErrorKind.network` (`preserveRetryKey = true`).

---

## 6. Resultados de pruebas verificados

- **Análisis estático (`flutter analyze --no-pub`):** `No issues found!` (`0` errores, `0` advertencias).
- **Pruebas dirigidas (`flutter test --no-pub --no-test-assets test/organico05_grupo_a_test.dart test/unified_chat_test.dart test/product_organic_utilization_test.dart`):** **46 pruebas aprobadas, 0 fallidas**.
- **Suite completa de regresión Flutter (`flutter test --no-pub --no-test-assets`):** **556 pruebas aprobadas, 2 omitidas preexistentes, 0 fallidas**.

---

## 7. Dependencias pendientes y propuesta para Grupo B

- **Dependencias remotas pendientes:** Despliegue formal en Supabase de `ORG-03` y `ORG-04` (pendiente para etapa posterior con autorización e inspección previa del trigger `agro_inventario_validar_solicitud`); mientras tanto, `AGRO_ORGANIC_OFFERS_ENABLED` debe mantenerse en `false`.
- **Propuesta para ORG-05 — Grupo B (Interfaces de aprovechamiento orgánico):**
  1. **Productor en Mis publicaciones y Detalle:** integrar `ProductsRepository.organicOffers` detrás de `organicOffersEnabled` para consultar disponibilidad (`readMyAvailability`), confirmar existencia histórica cuando `requiresReconciliation` aplique (`reconcileHistorical`), ofrecer y retirar con recarga ante `40001`, diferenciando claramente privado vs. oferta activa y conservando `OrganicRecommendations`.
  2. **Compradores y otros productores en Comprar:** habilitar acceso orgánico paginado mediante `agro_listar_ofertas_organicas` con modelo `OrganicOffer` (nombre, fotografía, cantidad, unidad y zona pública, sin precio ni coordenadas) y botón **Consultar por chat** reutilizando las protecciones contra consultas propias.
