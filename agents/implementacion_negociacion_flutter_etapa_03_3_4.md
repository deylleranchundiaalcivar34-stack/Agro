# Agro+ · Etapa 03.3.4 · Propuestas comerciales dentro del chat

Implementación local en `feature/products-crud`, HEAD `e3330f3`. Se conservan los cambios preexistentes y RF-ADM06.3.1. Referencias: [diseño de negociación](diseno_negociacion_comercial_etapa_03_1.md), [matriz de estados](matriz_estados_negociacion.md), [backend 03.2](implementacion_negociacion_etapa_03_2.md), [compra directa Flutter](implementacion_compra_directa_flutter_etapa_03_3_3.md), [modelo híbrido](diseno_inventario_hibrido_etapa_03_2_1.md) y [contratos de integración](contratos_integracion_inventario.md).

## Recorridos y estados

«Negociar precio» está disponible en el detalle elegible y en «Propuestas comerciales» para el comprador de una conversación autorizada. Reutiliza el formulario de contacto cuando se abre desde el detalle sin chat y el mismo formulario comercial con precio editable de hasta cuatro decimales. Muestra el producto, productor y precio público de referencia, fase, unidad y disponibilidad comercial o proyectada. La confirmación explícita precede al envío. El total estimado se calcula con enteros y la tarjeta usa el total definitivo de PostgreSQL.

El chat añade un panel separado. El historial de texto/imágenes, el compositor, las suscripciones, los avisos y la navegación de los mensajes se conservan. El panel lista negociaciones por cursor compuesto de fecha/ID mediante `agro_listar_negociaciones_chat`, deduplica IDs y consulta cada acuerdo con `agro_consultar_negociacion`. Conserva el orden de las negociaciones dado por el servidor y muestra cada versión de la más nueva a la más antigua dentro de su negociación. Cada tarjeta presenta producto, origen, versión, autor, cantidad/unidad, precio, total, fecha, observación y estado.

Solo se ofrecen acciones sobre la versión pendiente vigente. El autor puede cancelar. El destinatario puede rechazar o, si la propuesta es elegible, aceptar. La contraoferta requiere disponibilidad comercial, crea otra versión de la misma negociación y conserva el origen de compra directa o negociada. La aceptación presenta «Acuerdo alcanzado · pedido sin confirmar». El stock, las reservas y los pedidos no se modifican en estas operaciones. Un producto agotado u oculto puede impedir nuevas condiciones y la aceptación; las tarjetas accesibles y los mensajes siguen disponibles según el servidor.

La primera carga ocurre al abrir el panel. Se vuelve a consultar al ejecutar una acción, al regresar del formulario dentro del panel y con «Actualizar propuestas». Para ver cambios hechos por la contraparte con el panel ya abierto, se necesita actualizar manualmente o cerrarlo y abrirlo de nuevo. No se agregan políticas Realtime ni tipos de mensajes. Las respuestas tardías se descartan al cambiar de cuenta, cerrar el panel o iniciar una consulta posterior. Con `AGRO_COMMERCIAL_NEGOTIATION_ENABLED` apagada no se monta el panel ni se consultan RPC comerciales. La bandera sigue apagada por defecto.

## Consistencia SQL y compatibilidad

La [migración inédita 20261205000003](../supabase/migrations/20261205000003_negociacion_condiciones.sql) añade `agro_operar_negociacion_v2`. Recibe `p_accion`, producto, chat, UUID y, según la operación, unidad/fase esperadas, negociación/propuesta/versión, cantidad, precio y observación. Para compra directa el precio sigue siendo una expectativa frente al publicado. El escritor toma el bloqueo de clave/actor y bloquea el producto y el chat antes de revisar el recibo. En un intento nuevo comprueba unidad y fase bajo bloqueo, y usa el escritor existente para verificar precio esperado, disponibilidad, permisos de participante y versión vigente. Rechazar o cancelar sigue permitido sin confirmar una condición comercial nueva. Las expectativas de las operaciones nuevas forman parte de sus argumentos idempotentes.

La RPC devuelve el mismo recibo comercial de ID de negociación, ID de propuesta, revisión y estado. Un reintento autorizado devuelve el recibo antes de comparar las condiciones actuales. También se admite el recibo de una compra directa previa cuando coinciden sus argumentos históricos. Un conflicto explícito de condiciones, precio o versión posterior a la búsqueda de recibo indica que la operación no se aplicó con esa clave. Se exige una revisión y confirmación nuevas. Un conflicto de clave o una denegación en una recuperación incierta conserva el registro. No se reintenta sobre otra versión automáticamente.

Las firmas históricas siguen disponibles. Los APK anteriores con la bandera apagada continúan con sus recorridos de chat. **Antes de habilitar la función en el proyecto compartido hay que controlar el acceso a los escritores legados**, porque esos endpoints no verifican todas las expectativas bajo bloqueo. Revisar tráfico y clientes, distribuir la versión con V2 y acordar la retirada o restricción de los escritores legados para la activación. Los permisos reales, concurrencia multiproceso, codificación PostgREST y esquema alojado siguen pendientes. La matriz PGlite comprueba cambios secuenciales de precio, fase y unidad, rechazo de versiones antiguas, recuperación de recibos legados y nuevos sin duplicar filas, y saldo/pedidos intactos.

## Diario y archivos

El diario comercial de 03.3.3 conserva el archivo y añade acción, negociación, propuesta, versión y condiciones de la operación. Se persiste antes de enviar y se bloquea un nuevo intento del mismo producto y cuenta hasta resolverlo. En el chat se muestra la recuperación únicamente en la conversación original. Los intentos externos de inventario usan su propio diario. Un fallo posterior de lectura no borra la confirmación; al reabrir se puede reenviar explícitamente la operación original para recuperar su recibo. Flutter web permite consultas autorizadas y mantiene bloqueadas las escrituras comerciales por falta de persistencia segura.

- `chat_room_view.dart` enlaza el panel de `commercial_chat_panel.dart`.
- `direct_purchase.dart`, `direct_purchase_service.dart`, `direct_purchase_viewmodel.dart` y `products_viewmodel.dart` extienden modelos, lecturas, estados y recuperación.
- `direct_purchase_view.dart` y `direct_purchase_entry.dart` reutilizan formulario y detalle para iniciar propuestas.
- `20261205000003_negociacion_condiciones.sql` y `pruebas_negociacion_condiciones_etapa_03_3_4.sql` verifican las condiciones de la nueva RPC. Se amplió `test/inventory_base_pglite.cjs` y `test/product_direct_purchase_test.dart`.

Para 03.3.5 queda verificar el panel con dos participantes reales, recuperación tras cerrar el proceso, transporte PostgREST, permisos efectivos, control de firmas legadas y convivencia con clientes anteriores. Confirmar que la carpeta del diario se mantiene fuera de respaldos y transferencias Android. La Etapa 04 sigue siendo el punto de confirmación definitiva y reserva.

## Resultados locales

- `flutter analyze --no-pub` terminó sin incidencias. `flutter test --no-pub --no-test-assets --reporter expanded` aprobó 343 pruebas, incluidas tres nuevas de paginación/deduplicación, tarjetas en pantalla estrecha y persistencia de una respuesta con la versión y el UUID originales.
- PGlite aprobó las [condiciones comerciales de V2](pruebas_negociacion_condiciones_etapa_03_3_4.sql) y las matrices de inventario, fases, historial, recibos, negociación, ventas externas y compra directa. Son comprobaciones secuenciales con identidades sintéticas.
- Esta etapa no preparó activos, no instaló migraciones y no habilitó las banderas.
