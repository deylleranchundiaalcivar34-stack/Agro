# AGRO+ — FASE-03.2: Administración de reglas y periodos comerciales en Flutter

## 1. Alcance y estado verificado del entorno

- **Rama y revisión Git:** `feature/products-crud`, `HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`, conservando los cambios preexistentes en `agents/` y las entregas previas hasta FASE-03.1.
- **Restricciones cumplidas:** No se modificó `main`, no se cambió de rama, no se leyó `.env`, no se modificó `supabase/migrations/` ni `send-push`, no se ejecutaron escrituras ni migraciones en Supabase remoto, no se activó Cron ni `pg_net`, no se establecieron periodos agrícolas predeterminados, `AGRO_ASSISTED_PHASES_ENABLED` (`assistedPhasesEnabled`) permanece desactivado por defecto (`false`), ni se realizaron `commit` o `push`. Tampoco se repitieron pruebas PostgreSQL (`36/36` ya aprobadas previamente sin cambios en contratos SQL).

---

## 2. Archivos creados y modificados

### 2.1 Nuevos archivos en `lib/` y `test/`
- [admin_commercial_rule.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/data/models/admin_commercial_rule.dart): modelos `AdminRuleScope` (`product` / `category`), `AdminCommercialRule`, `AdminEffectiveSource` (`product`, `category`, `none`), `AdminRuleTimelineState` (`active`, `future`, `superseded`) y resolución `AdminEffectiveRule.resolve(...)` conforme a la prioridad exacta de FASE-02.1.
- [admin_commercial_rules_service.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/data/services/admin_commercial_rules_service.dart): consume las RPC `agro_admin_listar_periodos` y `agro_admin_configurar_periodos` con validación previa de autorización administrativa (`canAccessAdmin`, rechazando `42501` en cliente si no corresponde).
- [admin_commercial_rules_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/data/repositories/admin_commercial_rules_repository.dart): métodos `listForCategory`, `listForProduct`, `inspectProduct`, `savePeriod` y `withdrawPeriod`.
- [admin_commercial_rules_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/viewmodels/admin_commercial_rules_viewmodel.dart): carga panorámica de categorías (detectando `unconfiguredCategoriesCount`), filtros (`all`, `unconfigured`, `configured`), búsqueda de productos, validación de campos (`validateDaysInput`, `validatePeriodInputs`), mapeo de errores (`PGRST202`, `42883`, `42501`, `40001`, `22023`) y preservación de `p_clave` (`_pendingKeys` con UUID) para reintentos idempotentes.
- [admin_commercial_rules_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_commercial_rules_view.dart): vista principal `AdminCommercialRulesView`, sección embebida `AdminProductRulesSection`, diálogo de calendario y prioridad `showAdminScopeRulesDialog` (`_AdminScopeRulesDialog`) y formulario sin valores predeterminados `_RulePeriodFormDialog`.
- [admin_commercial_rules_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/admin_commercial_rules_test.dart): 9 pruebas unitarias y de widgets cubriendo contratos HTTP/RPC, prioridad, validaciones, permisos/modo productor, errores/reintentos, CRUD y feature flag desactivado.

### 2.2 Archivos existentes modificados en `lib/features/admin/`
- [admin_catalog_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_catalog_view.dart): incorpora la tercera pestaña **Reglas** (`AdminCommercialRulesView`) exclusivamente cuando `(rulesEnabled ?? assistedPhasesEnabled) && canAccessAdminCommercialRules(context)` es verdadero; conserva exactamente las pestañas **Categorías** y **Referencias** cuando el flag está desactivado.
- [admin_categories_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_categories_view.dart): agrega el acceso directo `Reglas comerciales de <categoría>` en cada tarjeta cuando las reglas están habilitadas y autorizadas.
- [admin_product.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/data/models/admin_product.dart): incorpora `categoryId` opcional desde `m['id_categoria']`.
- [admin_products_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_products_view.dart): resuelve `categoryId` desde `product.categoryId` o `page.categories` al abrir `AdminProductDetailView`.
- [admin_product_detail_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_product_detail_view.dart): presenta `AdminProductRulesSection` en el detalle administrativo del producto (oculto si el flag está desactivado o en modo productor).

---

## 3. Contratos reutilizados de FASE-02.2 y comportamiento real

1. **`agro_admin_listar_periodos(p_producto, p_categoria)`:**
   - Exige `auth.uid() IS NOT NULL AND private.has_role('admin') IS TRUE` y exactamente uno de `p_producto` o `p_categoria`.
   - Retorna el calendario ordenado por `vigente_desde DESC` con `id_regla`, `vigente_desde`, `dias_venta_directa` y `dias_canales_alternativos`.
2. **`agro_admin_configurar_periodos(p_clave, p_desde, p_dias_venta_directa, p_dias_canales_alternativos, p_producto, p_categoria, p_regla_esperada, p_retirar)`:**
   - **Alta de versión:** `p_regla_esperada = null`, `p_retirar = false`, fecha finita `p_desde`, enteros `>= 0` con suma `>= 1` y `<= 2147483647`.
   - **Sustitución en la misma fecha:** `p_regla_esperada = rule.id`, `p_retirar = false`, conservando la fecha original. Si la versión cambió en otro cliente, el servidor devuelve `40001`.
   - **Retiro:** `p_retirar = true`, `p_regla_esperada = rule.id`, `p_dias_venta_directa = null`, `p_dias_canales_alternativos = null`. Al retirar, vuelve a regir la versión anterior aplicable en el ámbito o la regla vigente de la categoría según la precedencia del motor.
   - **Auditoría e idempotencia:** Cada operación queda registrada en `private.fase022_operaciones` con el estado anterior y resultado; ante fallos inciertos de red, el cliente conserva el payload y reutiliza la misma `p_clave`.

### Prioridad, impacto y distinción frente a caducidad
- **Prioridad mostrada e implementada (`AdminEffectiveRule.resolve`):**
  1. **Producto específico** (`id_producto`, versión vigente `vigente_desde <= hoy EC` más reciente). Una excepción programada a fecha futura (`vigente_desde > hoy EC`) espera su fecha y no anula todavía la regla de categoría vigente.
  2. **Categoría** (`id_categoria`, versión vigente más reciente cuando no hay excepción activa del producto).
  3. **Sin configuración** (`sin_regla_vigente` en evaluación comercial de `Venta directa` / `Canales alternativos`).
- **Impacto real en backend:** Modificar o retirar reglas no cambia automáticamente fases, cantidades, precios, inventario ni pedidos. Aplica a futuras evaluaciones programadas o consultas en vivo desde su fecha `vigente_desde` (`America/Guayaquil`); si una propuesta pendiente de `Venta directa` o `Canales alternativos` queda con regla distinta (`id_regla`), se invalida con motivo `cambio_de_regla_comercial` (y `agro_aceptar_propuesta_fase` responde `23514` si el productor intenta aplicarla antes de resincronizar). Las propuestas en `Preventa` no dependen de estos periodos.
- **Sin valores predeterminados ni mezcla con caducidad:** Al crear una regla, tanto la fecha `Vigente desde` como ambos campos numéricos inician vacíos. La interfaz aclara explícitamente que estos plazos definen únicamente transiciones asistidas desde la cosecha real y **no representan fechas de caducidad, vida útil ni aptitud para el consumo**.

---

## 4. Feature flag, compatibilidad y aislamiento de modo productor

- Se reutiliza **`AGRO_ASSISTED_PHASES_ENABLED`** (`assistedPhasesEnabled` en [phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart), desactivado por defecto en `false`) sin añadir un segundo flag global, ya que la configuración de periodos alimenta directamente las propuestas asistidas de FASE-03.1.
- Cuando las RPC todavía no existen en remoto (`PGRST202` / `42883`), `AdminCommercialRulesViewModel` establece `unavailable = true` con mensaje informativo y permite reintentar sin afectar la gestión de categorías, referencias o listado administrativo de productos.
- En **Modo productor** (`auth.isAdminProducerMode == true`) o cuentas sin `isVerifiedAdministrator && selectedRole == UserRole.admin`:
  - `AppRouter.roleRedirect` sigue redirigiendo fuera de `/admin*`.
  - `AdminCatalogView`, `AdminCategoriesView`, `AdminProductDetailView` y `AdminCommercialRulesView` ocultan o bloquean las operaciones de reglas y `AdminCommercialRulesService` rechaza con `42501` antes de invocar Supabase.

---

## 5. Resultados de verificación

> [!NOTE]
> Las pruebas de FASE-03.2 se ejecutaron localmente contra servicios y repositorios simulados (`MockClient` / pasarela en memoria); no se ejecutaron escrituras contra Supabase remoto ni envíos push. No se repitieron pruebas PostgreSQL (`36/36` ya aprobadas previamente sin cambios SQL).

- **`flutter analyze`:** **`No issues found!`** (`6.7s`).
- **`flutter test` (suite completa del repositorio):** **`+537 ~2: All tests passed!`** (`537` pruebas aprobadas, `2` omitidas preexistentes en `test/my_publications_test.dart`, `0` fallidas en `2m12s`), incluyendo las `9` pruebas nuevas de [admin_commercial_rules_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/admin_commercial_rules_test.dart):
  1. Contratos HTTP `agro_admin_listar_periodos` y `agro_admin_configurar_periodos` (creación, reemplazo y retiro con parámetros exactos).
  2. Resolución de prioridad `Producto específico > Categoría > Sin configuración`, incluyendo versiones futuras no vigentes todavía.
  3. Validación de fecha obligatoria, enteros no negativos y suma `>= 1` (rechazo `0 + 0`, aceptación `0 + 3`).
  4. Reutilización de `p_clave` tras fallo de red, conflicto `40001` y degradación `PGRST202`.
  5. Bloqueo administrativo y en modo productor desde capa de servicio/ViewModel.
  6. Feature flag desactivado (`assistedPhasesEnabled == false`): oculta pestaña `Reglas`, botón en categorías y sección en detalle sin ejecutar RPC.
  7. Flujo completo en UI: listado con detección de categorías `Sin configuración`, filtro `Sin configuración`, alta sin valores predeterminados (`0 + 0` rechazado, `4 + 2` confirmado), edición (`6 + 2`) y retiro confirmado.
  8. Detalle administrativo del producto (`AdminProductDetailView`): visualización de regla heredada por categoría, alta de excepción de producto y actualización inmediata a prioridad `Producto específico`.
  9. Aislamiento en UI y `AppRouter` para modo productor y usuario productor no administrador.

---

## 6. Bloqueos y pasos pendientes

1. **Despliegue backend en Supabase:** Las tablas y RPC `agro_admin_listar_periodos` / `agro_admin_configurar_periodos` (FASE-02.1..02.5) continúan pendientes de despliegue en remoto; mientras tanto `AGRO_ASSISTED_PHASES_ENABLED` debe mantenerse en `false`.
2. **Carga inicial autorizada de reglas reales:** Una vez desplegadas las migraciones backend, un administrador verificado deberá ingresar manualmente los periodos aprobados por el negocio sin cargas automáticas predeterminadas.
