# AGRO+ · FASE-07.4 — Grupo C: Integración Flutter de tipos agrícolas y periodos comerciales

## 1. Resumen ejecutivo

Se implementó en Flutter la integración completa del Grupo C (FASE-07.4) sobre la rama `feature/products-crud`, conectando el modelo local validado en FASE-07.3 con los módulos de Administrador y Productor mediante el nuevo feature flag independiente **`AGRO_AGRICULTURAL_TYPES_ENABLED`** (desactivado por defecto: `false`).

Todos los cambios mantienen la operación intacta del cliente actual mientras el backend FASE-07.3 todavía no se despliega en Supabase remoto y conservan el trabajo concurrente de `ORG-04` y módulos existentes (`inventario`, `ventas externas`, `pedidos`, `reservas`, `propuestas`, `notificaciones` y `chat`).

---

## 2. Mecanismo de habilitación progresiva

- Constante agregada en [phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart):
  - `const agriculturalTypesEnabled = bool.fromEnvironment('AGRO_AGRICULTURAL_TYPES_ENABLED');`
- Estado por defecto: **`false`**.
- Degradación ante RPC ausentes (`PGRST202` / `42883`):
  - Si `AGRO_AGRICULTURAL_TYPES_ENABLED=true` pero FASE-07.3 aún no existe en Supabase:
    - `ProductCreateView` informa disponibilidad pendiente y permite publicar el lote normalmente.
    - `ProductEditView` conserva la edición completa sin bloquear el formulario.
    - `ProductCommercialIndicatorsCard` muestra aviso informativo y conserva el respaldo de `agro_consultar_cosecha` para cosecha real.
    - `AdminAgriculturalTypesView` presenta panel de reintento no destructivo sin romper `Categorías`, `Referencias` ni `Reglas`.

---

## 3. Contratos RPC integrados (FASE-07.3 y FASE-02.2)

| Contrato RPC | Uso en Flutter | Responsable |
| --- | --- | --- |
| `agro_listar_tipos_agricolas` | Lista referencias, tipos canónicos (`tipo == referencia`), variedades, estado y alias por `p_categoria` | `AdminCommercialRulesService`, `PhaseRepository` |
| `agro_admin_agrupar_referencia` | Define tipo canónico, agrupa variedad o habilita/deshabilita referencias con `p_clave`, `p_referencia`, `p_tipo`, `p_habilitada`, `p_revision` | `AdminCommercialRulesService` / `AdminAgriculturalTypesView` |
| `agro_admin_listar_periodos_tipo` | Consulta historial completo (vigente, futura, reemplazada) por tipo canónico (`p_tipo`) | `AdminCommercialRulesService` |
| `agro_admin_configurar_periodos_tipo` | Crea, sustituye o retira reglas por tipo agrícola con `p_clave` y `p_regla_esperada` | `AdminCommercialRulesService` / `_RulePeriodFormDialog` |
| `agro_clasificar_publicacion` | Asigna, cambia o quita referencia agrícola de una publicación (`p_clave`, `p_producto`, `p_referencia`, `p_revision`) | `PhaseRepository` / `ProductCreateView` / `ProductEditView` / `showClassifyPublicationDialog` |
| `agro_consultar_periodo_publicacion` | Fuente de verdad de fase actual, `ingreso`, `duracion`, `dias_en_fase`, `dias_restantes`, `fecha_revision`, `origen`, `bloqueos`, `error_historial` y cosecha | `PhaseRepository`, `AdminCommercialRulesService` |
| `agro_consultar_cosecha` y `agro_confirmar_cosecha` | Consulta y registro/corrección independiente de `fecha_real_cosecha` sin forzar cambio de fase | `PhaseRepository`, `ProductCommercialIndicatorsCard` |

---

## 4. Archivos creados y modificados

### Nuevos archivos
- [agricultural_type.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/agricultural_type.dart): `AgriculturalTypeItem`, `ProductPeriodStatus` y `RealHarvestInfo`, con búsqueda normalizada insensible a tildes sobre nombre, variedad, tipo y alias.
- [admin_agricultural_types_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_agricultural_types_view.dart): gestión administrativa por categoría sobre `productos_referencia` y `alias_producto_referencia` (sin crear catálogo paralelo), agrupación canónica/variedad, activación/desactivación y acceso directo a reglas por tipo.
- [agricultural_type_selector.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/agricultural_type_selector.dart): selector reutilizable filtrado por categoría y diálogo `showClassifyPublicationDialog`.
- [product_commercial_indicators_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_commercial_indicators_card.dart): indicadores por fase calculados por el servidor, estado de historial, restricciones/bloqueos, bloque orgánico sin contador de venta y registro/corrección independiente de cosecha real.
- [fase074_agricultural_types_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/fase074_agricultural_types_test.dart): batería unitaria y de widgets de FASE-07.4.

### Archivos modificados
- Modelos y estado compartido:
  - [phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart)
  - [admin_commercial_rule.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/data/models/admin_commercial_rule.dart)
- Servicios y repositorios:
  - [admin_commercial_rules_service.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/data/services/admin_commercial_rules_service.dart)
  - [admin_commercial_rules_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/data/repositories/admin_commercial_rules_repository.dart)
  - [phase_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/repositories/phase_repository.dart)
  - [products_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/repositories/products_repository.dart)
- ViewModels y UI:
  - [admin_commercial_rules_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/viewmodels/admin_commercial_rules_viewmodel.dart)
  - [admin_commercial_rules_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_commercial_rules_view.dart)
  - [admin_catalog_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_catalog_view.dart)
  - [admin_product_detail_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_product_detail_view.dart)
  - [phase_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/viewmodels/phase_viewmodel.dart)
  - [products_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/viewmodels/products_viewmodel.dart)
  - [product_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_card.dart)
  - [products_catalog_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/products_catalog_view.dart)
  - [product_create_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_create_view.dart)
  - [product_edit_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_edit_view.dart)
  - [product_detail_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_detail_view.dart)

---

## 5. Reglas funcionales y de UX verificadas

1. **Prioridad de reglas:** `Publicación específica > Tipo agrícola > Categoría > Sin regla`.
2. **Contadores independientes por fase:** cuando `AGRO_AGRICULTURAL_TYPES_ENABLED=true`, las vistas explican explícitamente que los días de **Venta directa** y **Canales alternativos** comienzan desde el ingreso efectivo a cada fase (`ingreso`), diferenciando `vigente_desde` de la regla, `fecha_real_cosecha` e `ingreso`.
3. **Calendario y teclado:** todos los selectores de fecha usan `Localizations.override(locale: Locale('es', 'EC'), delegates: GlobalMaterialLocalizations.delegates)` y preseleccionan la fecha actual de Ecuador (`phaseToday()`) al crear reglas; el diálogo usa `AnimatedPadding` con `viewInsets.bottom`, `scrollable: true` y `scrollPadding` para evitar desbordamientos en pantallas pequeñas con teclado abierto.
4. **Flujo seguro de alta y edición:** en `ProductCreateView`, al cambiar la categoría se limpia la selección incompatible del tipo agrícola; al publicar se guarda **primero** el producto y luego se clasifica (`agro_clasificar_publicacion`), ofreciendo reintento exclusivo de clasificación sin duplicar el alta si la segunda llamada falla.
5. **Cosecha real e historial:** el bloque de cosecha muestra de forma separada `fecha_estimada_cosecha`, `fecha_real_cosecha`, `dias_desde_cosecha` y estado (`Cosecha no confirmada` vs `Confirmada`), permitiendo confirmar o corregir (`expectedRevision > 0` con motivo obligatorio) sin forzar cambio de fase. En `historial_ausente` o `historial_inconsistente` se muestra el aviso correspondiente sin inventar fechas ni progreso. En `Aprovechamiento orgánico` no se muestra contador comercial de venta.

---

## 6. Limitaciones y dependencias pendientes para despliegue

1. **Despliegue de FASE-07.3 en Supabase remoto:** mientras las migraciones y las 6 RPC nuevas no se instalen en Supabase, `AGRO_AGRICULTURAL_TYPES_ENABLED` debe mantenerse en `false` en producción y las pruebas reales sobre dispositivo deben ejecutarse únicamente en entornos/cuentas autorizadas después de desplegar FASE-07.3.
2. **Consulta administrativa masiva de publicaciones asociadas a un tipo agrícola:** la RPC actual `agro_admin_listar_productos` únicamente acepta `p_busqueda`, `p_categoria`, `p_fase`, `p_visible`, `p_desplazamiento` y `p_limite`, sin parámetros `p_referencia` ni `p_tipo`. Conforme a las restricciones del proyecto, no se añadieron consultas directas a tablas desde el cliente; se documentó la dependencia en el botón **Publicaciones** de `AdminAgriculturalTypesView`, manteniendo operativa la inspección individual de regla efectiva y tipo en `AdminProductDetailView` mediante `agro_consultar_periodo_publicacion`.
3. **Reconocimiento de imágenes:** se verificó que en `lib/` del proyecto no existe ninguna integración ejecutable de clasificación automática por imagen (únicamente carga/validación de imagen en `ProductImagePicker` y autocompletado textual en `ProductNameField` vía `agro_buscar_productos_referencia`). Ambos se conservaron intactos sin sustituir la confirmación explícita del productor.

---

## 7. Resultados de verificación local

- `flutter analyze --no-pub` (desde `Agro/`): **`No issues found!`** (0 errores, 0 advertencias).
- `flutter test --no-pub --no-test-assets test/fase074_agricultural_types_test.dart test/admin_commercial_rules_test.dart test/phase_proposals_integration_test.dart test/product_create_autocomplete_test.dart`: **31 pruebas aprobadas, 0 fallidas**.
- `flutter test --no-pub --no-test-assets` (suite completa de Flutter en `Agro/`): **547 pruebas aprobadas, 2 omitidas preexistentes, 0 fallidas**.
