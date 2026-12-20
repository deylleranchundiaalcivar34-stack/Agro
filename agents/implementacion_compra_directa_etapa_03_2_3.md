# Agro+ · Etapa 03.2.3 · Solicitud de compra al precio publicado

Implementación local en `feature/products-crud`, HEAD `e3330f3`, con RF-ADM06.3.1 y cambios preexistentes conservados. Referencias: [diseño híbrido](diseno_inventario_hibrido_etapa_03_2_1.md), [matriz híbrida](matriz_operaciones_inventario_hibrido.md), [negociación 03.2](implementacion_negociacion_etapa_03_2.md) y [ventas externas 03.2.2](implementacion_ventas_externas_etapa_03_2_2.md). No se encontró el PDF de formalización en el espacio revisado.

## Modelo y reglas

La [migración inédita 20261205000002](../supabase/migrations/20261205000002_compra_directa.sql) requiere negociación 03.2, su propietario de mantenimiento y el catálogo de productos con `precio_unitario`. El orden sigue a la migración de ventas externas. No existe dependencia funcional de sus tablas. Ambas modalidades usan el mismo escritor interno, negociaciones, propuestas inmutables por versión y recibos. La cabecera añade `origen`, con valores `negociada` para registros existentes y el flujo de propuesta libre, y `precio_publicado` para la nueva RPC. La contraoferta modifica la versión vigente y conserva el origen. No se alteran firmas de las RPC existentes ni la forma de sus recibos. La migración actualiza las funciones mediante SQL nuevo y conserva los archivos previos.

La RPC solo opera en un chat existente, accesible según `private.can_access_chat`, cuyo producto coincide con el elegido y cuyo comprador es el actor. El servidor deriva titular, fase, unidad y precio. Rechaza compras propias. Si desde el detalle todavía no hay conversación autorizada, se usa primero el formulario de contacto y la aceptación del productor mediante `respond_to_contact_request`. Una vez habilitado el chat, el comprador confirma el envío. La nueva RPC no crea contacto ni conversación.

La primera versión conserva cantidad, unidad canónica, fase, precio y total en USD. El precio esperado del cliente permite detectar un catálogo desactualizado. Se compara con el precio de la fila bloqueada y el servidor copia su propio precio. Si cambia antes de crear, responde con SQLSTATE `P0001` y detalle `precio_publicado_cambio`. El cliente debe refrescar el producto y pedir confirmación explícita, sin sustituir el precio de una solicitud en tránsito. Si el precio de catálogo cambia después de registrar la propuesta, su copia permanece vigente. Una contraoferta hace explícitas las nuevas condiciones.

Preventa visible usa la cantidad proyectada. Venta directa visible usa disponibilidad comercial. Canales alternativos, orgánico, publicaciones ocultas y agotadas quedan excluidos. Se validan cantidad positiva con dos decimales para kg/lb, entero para unidad, límites y total redondeado a dos decimales con aritmética `numeric`. La unidad y fase se obtienen del servidor para la propuesta inicial y se vuelven a validar al aceptar. En caso de cambio de fase, unidad o disponibilidad insuficiente, se requiere actualizar condiciones. El acto de solicitar, contraofertar o aceptar no toca el inventario ni reserva stock. Si ocurre una venta externa, el saldo actualizado puede impedir una aceptación pendiente; un acuerdo anterior conserva sus condiciones. La Etapa 04 revalidará el stock y la fase al crear el pedido y su reserva.

La captura histórica registra dos decimales en el precio unitario de producto y de detalle de pedido. La compra al precio publicado toma la precisión real de producto y las contraofertas conservan hasta cuatro decimales. Los totales quedan en dos. Antes de convertir acuerdos a pedidos, Etapa 04 debe asegurar que la persistencia de un precio pactado de cuatro decimales no pierda precisión. El precio público y el detalle histórico quedan intactos.

## RPC y contratos para Flutter 03.3

`agro_solicitar_compra_directa(p_producto uuid, p_chat uuid, p_cantidad numeric, p_precio_esperado numeric, p_clave uuid, p_observacion text DEFAULT NULL)` devuelve `id_negociacion`, `id_propuesta`, `version` y `estado`. `agro_consultar_negociacion` y `agro_listar_negociaciones_chat` exponen el campo aditivo `origen`. La consulta de detalle entrega precio, cantidad y total como texto decimal exacto.

| Interfaz | Contrato |
| --- | --- |
| Solicitar compra | Leer el producto visible, mostrar precio, unidad y fase, resolver el chat permitido y llamar a la nueva RPC con precio esperado y UUID. Para `precio_publicado_cambio`, volver a mostrar las condiciones y obtener una nueva confirmación. |
| Negociar precio | Reusar `agro_crear_negociacion` y `agro_crear_contraoferta`. Mostrar el origen por separado de la versión. |
| Contactar productor | Mantener `solicitudes_contacto`, su respuesta y la navegación al chat habilitado. La aceptación de contacto no envía por sí sola la propuesta comercial. |
| Registrar o corregir venta externa | Reusar `agro_registrar_venta_externa`, `agro_corregir_venta_externa` y `agro_verificar_venta_externa`. Mantener recuperación y datos privados en el ámbito del productor. [Contrato 03.2.2](implementacion_ventas_externas_etapa_03_2_2.md) |
| Consultar historial v2 | Adoptar `agro_listar_movimientos_inventario_v2` con el cursor actual antes de activar escrituras externas. La lectura anterior continúa devolviendo un error explícito en productos con asientos externos. |

Responder con las RPC 03.2 de aceptar, rechazar, contraofertar o cancelar. El estado `aceptada` representa acuerdo. Para recuperar una respuesta incierta, guardar cuenta, chat/producto, UUID y argumentos antes del envío. Reenviar la misma RPC con las condiciones originales. El servidor reautoriza y compara el recibo antes de consultar la vigencia del precio o saldo; una clave incompatible responde `23505`. Al obtener el recibo, refrescar el detalle. Un precio rechazado sin commit permite formular una nueva operación una vez que el comprador vea y confirme las condiciones actuales.

## Seguridad y concurrencia

Se conserva el orden clave/actor → producto compartido → chat → negociación → propuesta. Las ventas externas y otras escrituras toman el producto en modo exclusivo. En creación directa, precio y elegibilidad se leen bajo el mismo bloqueo y las dos modalidades comparten la unicidad por actor/UUID. Ante carreras de versión aplican los controles de 03.2. Una transacción con instantánea previa puede necesitar reintento en una transacción nueva. No se agregan escrituras a secuencias, tablas de inventario, pedidos, chat o ventas externas.

El propietario de mantenimiento coincide con el de la negociación. La RPC pública tiene `SECURITY DEFINER` y `search_path` vacío. Los auxiliares privados conservan ejecución restringida. Se verifica autorización por `auth.uid()`, actor, titular y acceso al chat. La instalación aborta si los roles cliente pueden asumir al propietario, ejecutar indebidamente auxiliares o acceder directamente a las tablas privadas mediante concesiones nominales o asumibles. El administrador no recibe permisos especiales. Ninguna respuesta incluye precio, canal, importe ni metadatos de ventas externas.

## Evidencia local y pendientes

Pasó la [matriz PGlite](pruebas_compra_directa_etapa_03_2_3.sql) con PGlite 0.3.15 mediante `test/inventory_base_pglite.cjs`. Verificó precio congelado, conflicto antes de confirmar, reintento tras cambio público, aceptación, rechazo, contraoferta, origen, permisos y reversión ante falla de recibo. Cubrió coexistencia con venta externa, agotamiento, ausencia de pedidos y continuidad de los recibos creados antes de añadir origen. Pasaron las matrices previas de inventario, fases, historial, recibos, negociación y ventas externas. Las 312 pruebas Flutter son evidencia previa; no se modificó ni ejecutó Flutter en esta etapa.

Quedan pendientes conexiones PostgreSQL independientes para edición de precio contra creación, solicitudes duplicadas, venta externa contra aceptación y respuestas simultáneas. La matriz ejecutada es secuencial. También quedan pendientes JWT reales, PostgREST, ACL y esquema efectivos, y Android. La migración sigue inédita.
