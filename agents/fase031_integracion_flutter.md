# AGRO+ — FASE-03.1: Integración de automatización asistida de fases con Flutter

## 1. Alcance y estado verificado del entorno

- **Rama y revisión Git:** `feature/products-crud`, `HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`, conservando los cambios preexistentes en `agents/` (`agents/hab01_habilitacion_general.md`, `agents/hab062.cjs`, `agents/hab062_despliegue.md`, `agents/hab062_ventas_pedidos.md`).
- **Restricciones cumplidas:** No se modificó `main`, no se cambió de rama, no se leyó `.env`, no se alteró `supabase/migrations/`, no se modificó `send-push`, no se ejecutaron escrituras ni migraciones en Supabase remoto, no se activó `pg_cron`/`pg_net` ni se habilitó el feature flag por defecto (`assistedPhasesEnabled == false`), ni se repitieron las pruebas PostgreSQL (`36/36` ya aprobadas en FASE-02.1..02.5).

---

## 2. Archivos creados y modificados

### 2.1 Nuevos archivos en Flutter (`lib/` y `test/`)
- [phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart): feature flag `assistedPhasesEnabled`, clase de ruta segura `PhaseTarget`, modelo `PhaseProposal` (`matches`, `targetLabel`, `obsoleteReason`, `blockerLabel`, `reason`, `revision`), enumeración `PhaseAction` (`accept`, `postpone`, `reject`) y fechas civiles EC (`phaseDate`, `phaseToday`).
- [phase_service.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/services/phase_service.dart): servicio autenticado `PhaseService.call` que valida la sesión del titular antes y después de invocar cada RPC con timeout de 18 s.
- [phase_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/repositories/phase_repository.dart): consumo de los contratos RPC (`inbox`, `resolve`, `mark`, `detail`, `submit`) y paginación por cursor cronológico `(creado_en, id_notificacion)`.
- [phase_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/viewmodels/phase_viewmodel.dart): estado de bandeja por época de cuenta (`setAccount`, `refresh`, `open`, `detail`, `viewed`, `decide`), manejo de códigos PostgreSQL/PostgREST (`PGRST202`, `42883`, `42501`, `23514`, `40001`, `55000`, `22023`, `P0001`), bloqueo por operación en curso (`_working`) y claves de idempotencia por intención (`_keys` con `Uuid().v4()`).
- [phase_proposal_panel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/phase_proposal_panel.dart): panel de revisión de propuesta en el detalle del lote con confirmación de lectura solo tras renderizado visible en primer plano, confirmación de fecha real de cosecha (`showDatePicker` localizado `es_EC`), reutilización del formulario de transición existente y acciones posponer/rechazar.
- [phase_proposals_integration_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/phase_proposals_integration_test.dart): 9 pruebas unitarias, de contratos HTTP simulados (`MockClient`), navegación por notificaciones, «Mis publicaciones», panel en detalle y enrutamiento (`AppRouter`).

### 2.2 Archivos existentes modificados en `lib/`
- [main.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/main.dart#L170-L196): registra `PhaseViewModel` únicamente cuando `assistedPhasesEnabled` está habilitado y el usuario autenticado está en rol `UserRole.producer` (sin modo administrador); conecta opcionalmente `PhaseViewModel?` con `ProfileNotificationsViewModel`.
- [app.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/app.dart#L96-L105): resuelve avisos push entrantes con `kind == 'phase_proposal'` mediante `PhaseViewModel.open(...)` sin abrir rutas no validadas.
- [app_router.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/core/router/app_router.dart#L451-L460): extrae el query parameter `?propuesta=` y `state.extra` (`PhaseTarget`) hacia `ProductDetailView` en `/products/:id`.
- [products_catalog_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/products_catalog_view.dart#L172-L189): refresca propuestas al cargar o volver desde detalle (`_openDetail` verificando `MarketplaceRevision.value`), muestra el chip resumen `Requieren atención: N` y reintento ante errores.
- [product_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_card.dart#L380-L410): incorpora el acceso visible `Revisar propuesta` cuando el lote del propietario tiene propuesta pendiente.
- [product_detail_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_detail_view.dart#L239-L335): muestra `PhaseProposalPanel` en el detalle del propietario (con sincronización de stock desde `inventory?.stock` y conservación controlada del ID mediante `_latchedProposalId` al posponer/rechazar), refrescando producto y fases tras confirmación.
- [product_phase_section.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_phase_section.dart#L1-L494): adapta `showPhaseApproval` para aceptar un callback opcional `approve` desde `PhaseProposalPanel`, reutilizando `_PhaseTransitionForm` y `_OrganicTransitionDialog` sin duplicar validaciones.
- [profile_notifications_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/profile/presentation/viewmodels/profile_notifications_viewmodel.dart#L14-L100): fusiona las alertas de `PhaseViewModel` cuando `phases` está activo y filtra los espejos públicos `referencia_tipo == 'propuesta_fase'` para evitar duplicados en campana y contadores.
- [profile_notifications_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/profile/presentation/views/profile_notifications_view.dart#L87-L115): enruta notificaciones `propuesta_fase` mediante `phases.open(item.id)` hacia `/products/:id?propuesta=<id_propuesta>` sin marcarlas leídas al pulsar, e informa con `SnackBar` si las propuestas aún no están disponibles.

---

## 3. Contratos SQL/RPC utilizados

1. **Bandeja y lectura (FASE-02.5):**
   - `agro_contar_notificaciones_fase` → conteo `no_leidas`.
   - `agro_listar_notificaciones_fase` → listado paginado (`p_estado: 'activas'`, `p_limite: 100`, cursor `p_despues` / `p_despues_id`).
   - `agro_marcar_notificaciones_fase_leidas` → registro persistente de lectura (`p_ids`, `p_todas_pendientes: false`), devolviendo `no_leidas_restantes`.
   - `agro_resolver_notificacion_fase` → validación de pertenencia y destino seguro (`/products/:id?propuesta=<id_propuesta>`) mediante `p_referencia`.
2. **Propuestas y resolución asistida (FASE-02.3):**
   - `agro_listar_mis_propuestas_fase` (`p_estado: 'pendiente'`, `p_limite: 100`).
   - `agro_consultar_propuesta_fase` (`p_propuesta`).
   - `agro_aceptar_propuesta_fase`, `agro_posponer_propuesta_fase`, `agro_rechazar_propuesta_fase` (con clave idempotente `p_clave` por intención y parámetros de confirmación/transición del servidor).

---

## 4. Descripción funcional de la interfaz e integración

- **Feature flag off por defecto:** `const assistedPhasesEnabled = bool.fromEnvironment('AGRO_ASSISTED_PHASES_ENABLED')` vale `false` en compilaciones estándar. Sin él (y sin que las RPC existan en remoto), `PhaseViewModel` no se instancia o marca `unavailable = true` de forma silenciosa ante `PGRST202`/`42883`, dejando intactos el catálogo, «Mis publicaciones», notificaciones y transiciones manuales actuales.
- **Mis publicaciones (`ProductsCatalogView` + `ProductCard`):** Muestra el indicador global `Requieren atención: N` para lotes con propuesta pendiente del titular, el acceso directo `Revisar propuesta` sobre cada tarjeta afectada y refresca la lista e inbox al regresar si hubo cambio de fase o `MarketplaceRevision.value`.
- **Detalle del producto (`ProductDetailView` + `PhaseProposalPanel`):**
  - Presenta fase actual, fase sugerida (`Preventa → Venta directa`, `Venta directa → Canales alternativos`, `Canales alternativos → Aprovechamiento orgánico`), motivo en español y bloqueos comerciales traducidos (por ejemplo pedidos abiertos o stock reservado).
  - Soporta lotes ocultos en Preventa/Venta directa (`isPublished == false`), conservando su visibilidad publicada en las transiciones autorizadas.
  - Cuando falta fecha real de cosecha (`needsHarvest`), solicita la fecha en calendario localizado `es_EC` y abre `showPhaseApproval` (reutilizando `_PhaseTransitionForm` para cantidad/unidad/precio/confirmación o `_OrganicTransitionDialog` para aprovechamiento orgánico).
  - Ofrece también **Posponer** (selector de próxima fecha de evaluación) y **Rechazar** (diálogo de confirmación), mostrando el resultado únicamente tras respuesta confirmada del servidor.
  - Si la propuesta quedó `obsoleta` o cambiaron las condiciones de stock/fase/regla, deshabilita la aceptación, explica el motivo (`obsoleteReason` / bloqueos) y ofrece `Actualizar producto`.
- **Notificaciones (`ProfileNotificationsView` + `AppRouter`):** Deduplica el espejo de `alertas_notificaciones`, resuelve `/products/:id?propuesta=<id_propuesta>` y solo llama `agro_marcar_notificaciones_fase_leidas` cuando `PhaseProposalPanel` está montado, en ruta activa, con ticker habilitado, ciclo de vida `AppLifecycleState.resumed` (garantizando un frame mediante `ensureVisualUpdate()`) y dentro del viewport visible.

---

## 5. Resultados de verificación

> [!NOTE]
> Todas las pruebas Flutter de FASE-03.1 se ejecutaron localmente contra repositorios y clientes HTTP (`MockClient`) simulados; no se ejecutaron llamadas contra Supabase remoto ni envíos push FCM reales. No se repitieron las pruebas PostgreSQL de FASE-02.1..02.5 (`36/36` ya aprobadas previamente sin cambios en contratos SQL).

- **Análisis estático (`flutter analyze`):** `No issues found! (ran in 6.9s)`.
- **Suite completa (`flutter test`):** **`+528 ~2: All tests passed!`** (`528` pruebas aprobadas, `2` omitidas preexistentes, `0` fallidas en `1m55s`), incluyendo la verificación UTF-8 (`test/source_text_policy_test.dart`) y los `9` casos nuevos en `test/phase_proposals_integration_test.dart`:
  1. `feature flag está desactivado por defecto` y generación de ruta `/products/prod-1?propuesta=prop-1`.
  2. `PhaseProposal.matches` admite lotes ocultos y valida propietario, fase, unidad, stock y bloqueos/motivos de invalidación.
  3. `PhaseRepository` invoca las 4 RPC de FASE-02.5 y pagina notificaciones por cursor (`n-000` / `n-100`).
  4. Degradación segura sin errores visibles cuando remoto responde `PGRST202`.
  5. Bloqueo de doble pulsación en `decide`, reutilización de `p_clave` tras fallo de red e invalidación de `MarketplaceRevision`.
  6. Navegación desde `ProfileNotificationsView` sin marcar lectura mientras el lifecycle no está en `resumed`, y registro único de lectura tras pasar a primer plano.
  7. `ProductsCatalogView` («Mis publicaciones») con contador `Requieren atención: 1`, botón `Revisar propuesta` y flujo `Rechazar`.
  8. `PhaseProposalPanel`: propuesta `obsoleta` con bloqueos (`pedido_abierto`, `reserva_abierta`), aceptación en Preventa con selector de fecha real reutilizando `_PhaseTransitionForm` (`Revisar cambio` → `Confirmar cambio`), y posposición (`Posponer`).
  9. Configuración de `AppRouter` para deep-link `/products/:id?propuesta=<id>`.

---

## 6. Bloqueos y pasos pendientes

1. **Despliegue remoto pendiente en Supabase:** Las tablas/RPC de FASE-02.1 a FASE-02.5 (`pg_cron`, `pg_net` y funciones `agro_*`) todavía no existen en el proyecto remoto; por ello `assistedPhasesEnabled` debe seguir en `false` hasta desplegar y auditar esas migraciones.
2. **Notificaciones push del teléfono (`send-push`):** Sigue pendiente adaptar `send-push` en una etapa posterior para notificaciones originadas por servidor (`cron`/outbox) sin emisor humano; en FASE-03.1 quedó lista únicamente la recepción cliente (`kind == 'phase_proposal'`) sin tocar la Edge Function.
3. **Confirmación de pedidos y pruebas E2E en dispositivo:** La validación final con Supabase en vivo requiere activar primero los contratos backend de FASE-02.x y compilar con `--dart-define=AGRO_ASSISTED_PHASES_ENABLED=true` en ambiente de pruebas.
