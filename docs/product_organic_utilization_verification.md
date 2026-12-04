# Aprovechamiento orgánico

Migración local pendiente: supabase/migrations/20261112_product_organic_utilization.sql.
No se ejecutó en Supabase. Requiere postgres y PostgreSQL 16, igual que el parche de Canales alternativos. Conserva la identidad JWT privada y el rol agro_direct_sale_executor; restaura sus permisos temporales. No reemplaza ninguna de las RPC anteriores.

La RPC bloquea el producto, valida rol persistido y propietario, resuelve ambas fases por nombre, cambia únicamente fase y estado_publicacion, y exige exactamente una entrada adicional de historial. Repetir o concurrir con la misma fase esperada falla tras adquirir el bloqueo. No modifica fotografías. El trigger rechaza publicaciones orgánicas activas y el regreso a fases de venta, incluso mediante PATCH o futuras RPC.

La lectura de recomendaciones usa alternativas_aprovechamiento, con id_categoria del producto OR id_categoria IS NULL. No escribe en esa tabla ni la utiliza como historial. Carga, vacío y error se presentan por separado y el error permite reintentar.

## Acceso mínimo de recomendaciones

No se puede determinar el estado remoto de ACL/RLS desde los archivos locales. La migración no concede acceso a esta tabla automáticamente. Para usuarios autenticados la app necesita USAGE de public y SELECT de titulo_recomendacion, descripcion_proceso e id_categoria en public.alternativas_aprovechamiento, además de una política SELECT TO authenticated si RLS está habilitado. La política debe permitir las recomendaciones generales y las de categorías consultables. Si todas las recomendaciones son públicas para usuarios autenticados, USING (true) es suficiente. No necesita INSERT, UPDATE, DELETE, permisos de historial ni acceso anónimo. Una política que filtre silenciosamente todas las filas puede producir lista vacía; revisar con la sesión real tras instalar.

## Validación remota pendiente

Tras revisar y ejecutar el SQL, con un productor y un lote en Canales alternativos: confirmar salida del catálogo y conservación en Mis publicaciones; verificar fase por nombre, estado false, cantidad/unidad/precio/fotos intactos y un solo historial. Repetir solicitud y probar desde comprador/otro propietario: deben fallar sin nuevos historiales. Intentar reactivación mediante edición y PATCH: debe fallar. Comprobar recomendaciones específicas, generales y una categoría sin específicas. Verificar lectura con RLS usando la sesión de la app, no postgres. Repetir Preventa → Venta directa y Venta directa → Canales alternativos en el teléfono. Las pruebas locales con HTTP simulado no sustituyen estas comprobaciones de PostgreSQL/RLS y dispositivo.

## Resultados locales

- flutter analyze: No issues found.
- Suite completa test/product*_test.dart: 145 pruebas aprobadas, incluyendo Preventa → Venta directa y Venta directa → Canales alternativos.
- Tras agregar la defensa final de reactivación en el servicio: product_organic_utilization_test.dart y product_delete_test.dart, 33 pruebas aprobadas.
- git diff --check: sin errores.

## Archivos de esta implementación

- lib/features/products/data/models/agricultural_product.dart
- lib/features/products/data/repositories/products_repository.dart
- lib/features/products/data/services/product_service.dart
- lib/features/products/presentation/viewmodels/products_viewmodel.dart
- lib/features/products/presentation/views/product_detail_view.dart
- lib/features/products/presentation/views/product_edit_view.dart
- lib/features/products/presentation/widgets/product_delete_button.dart
- lib/features/products/presentation/widgets/product_phase_section.dart
- lib/features/products/presentation/widgets/organic_recommendations.dart (nuevo)
- test/product_organic_utilization_test.dart (nuevo)
- supabase/migrations/20261112_product_organic_utilization.sql (nuevo)
- docs/product_organic_utilization_verification.md (nuevo)

Los cambios previos de archivos generados y otros documentos se conservaron. Sin commit, push ni ejecución remota de SQL.
