# ORG-05 — Grupo B: Interfaces de aprovechamiento orgánico

**Fecha:** 18 de diciembre de 2026  
**Rama y HEAD:** `feature/products-crud` (`d6019a41919ffee36e8db7706a193f69ba5991c0`)  
**Estado de flags:**
- `AGRO_ORGANIC_OFFERS_ENABLED=false` (por defecto)
- `AGRO_AGRICULTURAL_TYPES_ENABLED=false` (conservado)

---

## 1. Archivos creados y modificados

### Archivos creados
- [organic_offers_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/viewmodels/organic_offers_viewmodel.dart):
  - `OrganicOfferDetailViewModel`: estado, carga, conciliación inicial, activación/reactivación y retiro de oferta orgánica de un lote propio con bloqueo anti doble pulsación (`busy`), aislamiento por cuenta y recarga automática tras conflicto de revisión (`40001`).
  - `OrganicCatalogViewModel`: paginación por cursor (`p_despues`, `p_limite = 20`) para `agro_listar_ofertas_organicas`, deduplicación por `productId`, refresco manual y estados explícitos de carga/error/vacío.
- [organic_offer_management_panel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/organic_offer_management_panel.dart): panel del titular (embebido en detalle y reutilizable vía `showOrganicOfferManagementSheet` desde Mis publicaciones), diálogos de confirmación explícita y `_ReconcileOrganicDialog` para conciliación histórica validada (`0..registrada`).
- [organic_offer_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/organic_offer_card.dart): `OrganicOfferCard` pública de 5 datos permitidos y `OrganicChatConsultButton` reservado en estado deshabilitado para el Grupo C.
- [organico05_grupo_b_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/organico05_grupo_b_test.dart): pruebas de widgets del Grupo B.

### Archivos modificados
- [products_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/viewmodels/products_viewmodel.dart): guarda de `_organicEnabled`, lectura de `myOrganicAvailabilities` en Mis publicaciones cuando el flag está activo, `updateMyOrganicAvailability` y fábricas `createOrganicDetailViewModel` / `createOrganicCatalogViewModel`.
- [product_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_card.dart): muestra disponibilidad orgánica acreditada, estado (`Oferta orgánica activa` / `Oferta privada`) y motivos de indisponibilidad en Mis publicaciones, más acceso rápido `Gestionar oferta orgánica` en menú contextual sin precio ni datos comerciales.
- [product_detail_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_detail_view.dart): integra `OrganicOfferManagementPanel` exclusivamente para el productor titular en fase orgánico cuando `organicOffersEnabled` está habilitado, conservando `_NonCommercialInventory`, `OrganicRecommendations` y `ProductPhaseSection`.
- [products_catalog_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/products_catalog_view.dart): integra la pestaña `Aprovechamiento orgánico` dentro de `Comprar` (para `buyer` y `producer` autenticados con flag activo), con listado paginado, exclusión de lotes propios, advertencia de alcance en búsqueda local, estados de carga/vacío/error y enlace de gestión orgánica en Mis publicaciones.

---

## 2. Descripción de las pantallas implementadas

### A. Interfaz del productor (`Mis publicaciones` y `ProductDetailView`)
- Muestra nombre, fotografía, fase (`Aprovechamiento orgánico · Fuera del catálogo comercial`), disponibilidad orgánica acreditada con unidad y estado (`Privada (sin oferta activa)` vs `Oferta orgánica activa` vs `Consentimiento pausado`).
- Presenta los motivos reales del servidor (`compromisos`, `libro_inconsistente`, `agotado`, `sin_origen`, etc.) y el enlace/desplazamiento hacia **Recomendaciones de abono y compostaje** (`OrganicRecommendations`).
- Todas las acciones (**Ofrecer producto**, **Reactivar oferta**, **Retirar oferta**) exigen diálogo de confirmación explícita, bloquean doble pulsación mientras `busy == true` y actualizan el estado visual únicamente tras confirmación del servidor.

### B. Conciliación de lotes históricos (`_ReconcileOrganicDialog`)
- Cuando el servidor responde `requiere_conciliacion`, la vista **no** asume que la cantidad registrada histórica es saldo orgánico disponible (`Disponibilidad orgánica acreditada: Sin acreditar`).
- Permite al titular confirmar la existencia física real (`0..registrada`, hasta 2 decimales o enteros en `unidad`) mediante `agro_conciliar_organico_historico`, conservando clave idempotente y revisión sin modificar el inventario comercial y dejando el lote privado hasta una acción explícita posterior.

### C. Catálogo público en `Comprar` (`Productos` / `Aprovechamiento orgánico`)
- Accesible para cuentas autenticadas `buyer` y `producer` cuando el flag está activo.
- Muestra exclusivamente: fotografía, etiqueta `Aprovechamiento orgánico`, nombre, `Disponible: <cantidad> <unidad>` y `Zona: <cantón, provincia>` cuando exista.
- No muestra precio, dirección exacta, coordenadas, titular ni botones comerciales.
- Excluye productos propios tanto en servidor (`p.id_productor <> actor_id`) como defensivamente en UI (`myProducts`).
- Mantiene paginación por cursor (`Ver más ofertas`), refresco manual y aviso explícito cuando el usuario filtra localmente mientras existan páginas sin cargar.

### D. Preparación para chat (`OrganicChatConsultButton`)
- Incluye el componente visual `Consultar por chat` explícitamente **deshabilitado** (`onPressed == null`) con nota informativa del Grupo C; no ejecuta `agro_consultar_oferta_organica`, `chat03_enviar_solicitud` ni modifica `ChatRoomView`.

---

## 3. Compatibilidad con producción y resultados de pruebas

- Con `AGRO_ORGANIC_OFFERS_ENABLED=false` (valor por defecto): `ProductDetailView` y `ProductsCatalogView` no emiten ninguna llamada a las RPC orgánicas nuevas ni muestran los controles dependientes, conservando el historial, recomendaciones y flujo comercial vigentes.
- **Análisis estático (`flutter analyze --no-pub`):** `No issues found!` (`0` errores, `0` advertencias).
- **Pruebas dirigidas (`test/organico05_grupo_b_test.dart`, `test/organico05_grupo_a_test.dart`, `test/my_publications_test.dart`, `test/product_organic_utilization_test.dart`, `test/fase074_agricultural_types_test.dart`):** **76 pruebas aprobadas, 0 fallidas**.
- **Suite completa de regresión Flutter (`flutter test --no-pub --no-test-assets`):** **561 pruebas aprobadas, 2 omitidas preexistentes, 0 fallidas**.

---

## 4. Dependencias pendientes para el Grupo C

1. Conectar `OrganicChatConsultButton` únicamente cuando se implemente el Grupo C mediante `ContactRequestsRepository.createOrganicWithRetry` (`agro_consultar_oferta_organica`), formulario orgánico sin precio y navegación a la conversación devuelta.
2. Integrar `agro_contexto_consulta`, `chat03_tarjetas_solicitud.contexto`, banner de oferta retirada y supresión de paneles comerciales (`NEG-01` / `COMP-01` / `PED-01`) dentro de `ChatRoomView` y `ConversationRequestCard`.
3. Mantener `AGRO_ORGANIC_OFFERS_ENABLED=false` y `AGRO_AGRICULTURAL_TYPES_ENABLED=false` hasta completar el despliegue formal de `ORG-03`/`ORG-04` en Supabase remoto.
