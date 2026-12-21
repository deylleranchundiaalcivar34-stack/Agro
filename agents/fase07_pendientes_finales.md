# FASE-07 · Informe de pendientes reales (corte previo a implementación)

20/12/2026 · `feature/products-crud` · `d6019a41919ffee36e8db7706a193f69ba5991c0`

*(Excluye pruebas físicas en dispositivo Android según el alcance solicitado.)*

---

## 1. Terminología solicitada en Tipos agrícolas

| Término solicitado | Estado actual en código | Evidencia exacta |
|---|---|---|
| `Tipo canónico` → `Tipo agrícola principal` | **Pendiente (sin aplicar)** | [admin_agricultural_types_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_agricultural_types_view.dart): badge `'Tipo canónico'` (`L481`), campo `'Tipo agrícola canónico'` (`L193`), snackbar `'Primero define un tipo canónico activo...'` (`L167`), descripción `'Agrupa referencias aprobadas en tipos canónicos...'` (`L351`) y chip `'Canónicos: ...'` (`L399`). También en docstrings de `agricultural_type.dart` (`L60`, `L84`, `L87`, `L114`) y `admin_commercial_rules_service.dart` (`L121`, `L132`), y aserciones en [fase074_agricultural_types_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/fase074_agricultural_types_test.dart). |
| `Definir como tipo canónico` → `Definir como tipo principal` | **Pendiente (sin aplicar)** | [admin_agricultural_types_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_agricultural_types_view.dart#L542) (`const Text('Definir como tipo canónico')`) y [fase074_agricultural_types_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/fase074_agricultural_types_test.dart#L940), `L1898`. |
| `Cambiar tipo padre` → `Cambiar tipo principal` | **Botón retirado en UI; solo queda en comentario/test** | No existe botón en `admin_agricultural_types_view.dart` porque la agrupación en servidor es fija tras crearse. Únicamente aparece como texto esperado ausente (`findsNothing`) en [fase074_agricultural_types_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/fase074_agricultural_types_test.dart#L1896-L1897). Si se decide permitir reasignación de tipo en el futuro o unificar textos de prueba/código, aplicar también ahí `Cambiar tipo principal`. |

---

## 2. Acciones en variedades agrupadas vs restricciones del backend

- **Backend ([20261219000001_fase073_tipos_agricolas_relojes.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql#L241-L242)):** `public.agro_admin_agrupar_referencia(...)` impide reasignar `tipo` una vez asignado (`(prev.tipo IS NOT NULL AND prev.tipo <> p_tipo)` → `SQLSTATE 23514: Agrupación incompatible`). Tampoco existe RPC para desagrupar o mover una variedad a otro tipo principal.
- **UI ([admin_agricultural_types_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_agricultural_types_view.dart#L510-L560)):** Para referencias ya agrupadas (`item.isVariety`), oculta `Definir como tipo canónico` y `Agrupar en tipo`, muestra la nota `"Vínculo fijo bajo ...; solo se admite activar o desactivar."` y permite únicamente `Desactivar` / `Reactivar`.
- **Conclusión:** Existe **coherencia total entre UI y backend**. No hay acción faltante por error; si el equipo desea permitir reasignar variedades (`Cambiar tipo principal`) más adelante, requiere una **decisión de diseño + nueva migración SQL**, no solo un cambio de UI.

---

## 3. Formulario `Nueva versión de periodos` (`P8`)

- **Estado:** **RESUELTO Y APROBADO.**
- **Evidencia:** En [admin_commercial_rules_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_commercial_rules_view.dart#L1405-L1565) ya se corrigió `_RulePeriodFormDialog` (`UI-01`..`UI-05`): eliminada la resta doble de `viewInsets`, `ConstrainedBox(maxHeight: availableHeight)` + `Flexible(SingleChildScrollView)` con barra inferior fija (`Cancelar`, `Guardar regla`), encabezados de 2 líneas y fechas `dd/MM/yyyy` (`formatPhaseDateEs`). Además validado físicamente en **P8** sobre `Papa` y verificado en Supabase.

---

## 4. Inventario clasificado de pendientes reales de FASE-07

### A. Visuales
1. **Unificar terminología visible de Tipos agrícolas** en [admin_agricultural_types_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_agricultural_types_view.dart) (`Tipo canónico` → `Tipo agrícola principal`, `Tipo agrícola canónico` → `Tipo agrícola principal`, `Definir como tipo canónico` → `Definir como tipo principal`, `Canónicos:` → `Tipos principales:` / equivalente, y mensajes descriptivos relacionados) junto con sus pruebas en [fase074_agricultural_types_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/fase074_agricultural_types_test.dart).
2. **Mostrar fecha real de cosecha al comprador cuando esté confirmada** ([product_detail_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_detail_view.dart#L476-L486), `#L750-L765`): actualmente `ProductCommercialIndicatorsCard` solo renderiza cuando `canManage == true`, y `_ProductFacts` para comprador únicamente muestra `estimatedHarvestDate` (`!product.isOrganic`).

### B. Funcionales *(sujetos a decisión)*
1. *(Opcional / bajo aprobación)* **Reasignar o desagrupar variedades agrupadas (`Cambiar tipo principal`):** hoy bloqueado deliberadamente por `agro_admin_agrupar_referencia` (`prev.tipo <> p_tipo`). Si se quiere habilitar, exige definir reglas de migración/reglas comerciales heredadas en servidor. *(Si se mantiene el vínculo fijo actual, este punto se cierra como decisión de diseño sin implementación adicional).*

### C. Técnicos
1. **Exposición segura de `fecha_real_cosecha` para compradores:** actualmente la lectura detallada vive en RPC/indicadores de gestión del productor (`agro_consultar_periodo_publicacion` / `agro_consultar_cosecha`). Para mostrarla al comprador sin exponer controles privados ni ampliar RLS indebidamente, se requiere definir si se proyecta en la consulta pública/detalle o vía función acotada solo para productos visibles en fases comerciales.
2. **Actualización de banderas por defecto al cierre final:** `AGRO_ASSISTED_PHASES_ENABLED` y `AGRO_AGRICULTURAL_TYPES_ENABLED` permanecen `false` por defecto en código hasta completar las validaciones pendientes.
