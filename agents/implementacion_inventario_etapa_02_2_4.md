# Agro+ · Etapa 02.2.4 · Inventario y fases comerciales

Trabajo local en `Agro`, rama `feature/products-crud`, HEAD `e3330f3`. Se conservaron los cambios preexistentes, incluidos los de RF-ADM06.3.1. Se revisaron el [diseño](diseno_inventario_etapa_02_1.md), la [conciliación](conciliacion_inventario_etapa_02_2_1.md), las implementaciones [02.2.2](implementacion_inventario_etapa_02_2_2.md) y [02.2.3](implementacion_inventario_etapa_02_2_3.md) y la [captura complementaria](inspeccion_inventario_complementaria_resultados.csv). El PDF de formalización no apareció en el espacio de trabajo.

## Contrato transaccional

| Operación | Producto sin apertura | Producto incorporado |
| --- | --- | --- |
| Alta en Preventa | Conserva el pronóstico y el comportamiento de intereses. | Preventa queda fuera del libro físico. |
| Alta en Venta directa | Sigue siendo legada mientras el corte esté vacío. | Con el corte habilitado, el alta del productor registra una apertura física positiva en la misma transacción. |
| Preventa → Venta directa | La RPC guarda la cosecha real. Con el corte habilitado, abre el libro con esa cantidad, no con la diferencia frente al pronóstico. | La fase esperada, el bloqueo de la fila y el índice de apertura única impiden repetir la incorporación. Una repetición de la RPC de fase informa que ya avanzó. |
| Venta directa → Canales alternativos | Conserva la validación legada y admite la cantidad confirmada dentro del disponible. | Exige saldo positivo y conserva el saldo completo y la unidad. La RPC conserva el historial de fase y el precio autorizado. El libro queda igual. |
| Canales alternativos → Aprovechamiento orgánico | Conserva la transición legada y oculta la publicación. | Requiere saldo libre positivo. `destino_organico` registra la cantidad destinada y deja saldo comercial cero. La columna histórica de cantidad conserva la cantidad orgánica para detalle y recomendaciones. |
| Ajuste, pérdida o reposición | Mantiene la edición legada bajo las reglas previas. | Las RPC bloquean la fila y escriben el libro y su proyección. La reposición puede recuperar un saldo cero en fase comercial. El destino orgánico cierra movimientos comerciales nuevos. |

La instalación deja vacía `private.agro_inventario_corte` y no incorpora filas preexistentes. La apertura manual de mantenimiento sigue siendo explícita y posterior a la conciliación de titular, unidad, fase y cantidad física. La apertura automática cubre nuevas altas físicas y cosechas que avanzan después del corte. Un histórico que ya está en una fase comercial necesita apertura explícita. Ambas rutas comparten el índice único.

El trigger de cambio de fase actúa como invocador y exige el rol efectivo `agro_direct_sale_executor`. La función interna usa una concesión de ejecución acotada a ese rol dentro del esquema dedicado existente. El chequeo de instalación rechaza acceso cliente por herencia o capacidad de asumir al ejecutor. Se conservan los cuerpos, permisos y validaciones de las tres RPC. PGlite compara sus MD5 contra las huellas archivadas y ejecuta sus cuerpos exactos. La transferencia orgánica, la fila de producto, su visibilidad y el historial de fase pertenecen a la misma transacción.

La guardia coteja cantidad y unidad con el último movimiento y bloquea cambios de titular para las filas incorporadas. La edición general conserva metadatos y el control de visibilidad existente. Un PATCH legado que conserve cantidad y unidad puede seguir funcionando. Si intenta cambiarlas sobre una fila incorporada, PostgreSQL lo rechaza. Los productos sin apertura admiten las ediciones legadas. La activación debe coordinarse con la versión de Flutter y los demás escritores.

## Agotamiento, chat y eliminación

- El saldo cero mantiene fase, fila, fotos e historial. Flutter muestra «Agotado», retira el inicio de contacto desde el detalle y bloquea el avance comercial hasta la reposición. El estado comercial y la cantidad destinada a orgánico se muestran por separado.
- La política histórica de solicitudes requiere publicación visible con cantidad positiva. El nuevo trigger toma `FOR SHARE` en el producto para serializar el alta de solicitudes frente a cambios de saldo o visibilidad y rechaza cantidades superiores al saldo incorporado. Las políticas locales de chat e intereses de preventa ya exigen cantidad positiva. Se conservan los recorridos de conversaciones y solicitudes existentes. Los intereses de preventa no constituyen pedidos ni reservas.
- La salida orgánica consume exclusivamente el saldo libre del libro. Antes de incorporar reservas, su propia transición deberá mantener libre y comprometido como saldos separados bajo el mismo bloqueo y resolver qué hacer con compromisos vigentes antes de permitir la salida de fase. La rama revisada conserva las recomendaciones y la exclusión del catálogo de ventas. La activación de ofertas orgánicas pertenece a un recorrido independiente del inventario.
- La FK `ON DELETE RESTRICT` protege incluso una apertura aislada. Con la interfaz de inventario disponible, el catálogo deriva el borrado definitivo al detalle y el detalle solo lo ofrece tras confirmar que el producto es legado. Para publicaciones con una sola apertura se puede ocultar y conservar el asiento. Una futura política podría incorporar archivado o una corrección auditada con referencias históricas. El movimiento se conserva y el borrado físico sigue protegido.

## Recuperación ante respuesta incierta

En memoria se conserva una operación pendiente por producto dentro de la cuenta activa. Los reintentos envían la misma clave y los mismos argumentos, incluso si el saldo del producto ya cambió. Tras cerrar la app se pierde esa clave. Introducir otra clave para repetir una operación incierta puede duplicar el movimiento.

Para una etapa posterior, guardar antes del envío el UUID, el tipo, la cantidad canónica y el motivo en almacenamiento local privado indexado por cuenta y producto. Al volver, mostrar la operación solo a la misma cuenta y requerir una acción expresa. Una consulta de recibo autorizada por propietario y clave permitiría reconciliarla sin escribir. Si se reintenta, enviar el mismo UUID y argumentos. Borrar la operación local solo al confirmar el recibo o un rechazo definitivo. El saldo actual por sí solo no confirma si una operación concreta se aplicó. Esta etapa conserva la recuperación en sesión.

## Archivos

- `supabase/migrations/20261204000000_base_inventario.sql` incorpora el corte, la salida orgánica, las guardias y la consulta extendida en la migración inédita. Las migraciones históricas se conservaron.
- `product_inventory.dart`, `product_inventory_viewmodel.dart` y `product_inventory_view.dart` representan el estado orgánico y sus operaciones disponibles.
- `product_detail_view.dart`, `products_catalog_view.dart` y `product_phase_section.dart` adaptan fases, agotamiento y borrado.
- `pruebas_inventario_etapa_02_2_2.sql`, `pruebas_inventario_etapa_02_2_4.sql` e `inventory_base_pglite.cjs` cubren el libro y su integración reversible. `product_inventory_test.dart` y `product_alternative_channels_test.dart` cubren representación y acciones Flutter.

## Validación local

- PGlite aprobó la matriz base y la de fases. Se verificaron el corte vacío, el alta, la cosecha, la apertura única, transiciones, preservación del saldo, traslado orgánico, simulación de metadatos de recomendaciones, reposición, agotamiento, solicitudes, escritura directa, terceros, reintentos, FK y reversión posterior al fallo de historial y al ROLLBACK.
- PGlite de RF-ADM06.3.1 aprobó 21 comprobaciones.
- `flutter analyze --no-pub` terminó sin incidencias. `flutter test --no-pub --no-test-assets --reporter expanded` aprobó 299 pruebas. La primera ejecución de pruebas se detuvo al comprobar que el manifiesto declara `.env` como activo y Flutter podía empaquetarlo. La ejecución definitiva omitió la preparación de activos y no se inspeccionó el contenido de `.env`.

## Orden de verificación en QA

1. Comparar definición, dueño, ACL, roles alcanzables, políticas, triggers y restricciones en PostgreSQL aislado. Verificar RPC de fases y solicitudes antes y después de instalar con el corte vacío.
2. Probar conexiones concurrentes para apertura frente a PATCH legado, transición frente a movimiento, pérdida a cero frente a solicitud y repetición de la misma clave. Cubrir READ COMMITTED y errores de serialización de clientes con instantánea previa. Verificar JWT reales, PostgREST y el rol dedicado.
3. Validar en Android clientes anterior y actualizado, con productor, comprador y administrador. Incluir creación, edición, cambio de fase, fotografías, recomendaciones, solicitudes, conversaciones existentes y RF-ADM06.3.1.
4. Validar el corte en QA tras distribuir el cliente compatible y conciliar una muestra. Mantener desactivada la bandera `AGRO_INVENTORY_ENABLED` en la entrega local. La activación requiere un despliegue coordinado y autorización independiente. Para detener nuevas aperturas durante un incidente, desactivar el corte y conservar libro, proyecciones e historial para corregir hacia adelante.
