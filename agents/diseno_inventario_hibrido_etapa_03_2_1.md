# Agro+ · Etapa 03.2.1 · Diseño de inventario y comercialización híbridos

## Base revisada

Rama `feature/products-crud`, HEAD `e3330f3`. Se conservan los cambios previos y RF-ADM06.3.1. La evidencia previa comprende 312 pruebas Flutter y matrices locales PGlite de inventario y negociación. No se encontró el PDF de formalización en el espacio revisado. El esquema desplegado no se verificó en esta revisión.

| Componente | Comportamiento del código actual y cambio propuesto |
| --- | --- |
| Negociación 03.2 | Las RPC usan un chat existente, aceptan propuestas en preventa y venta directa, toman bloqueo compartido de producto y validan la versión. El precio inicial es un argumento. Se propone añadir únicamente el origen y la entrada que copia el precio público bajo el mismo bloqueo. Contraofertas, permisos, estados y recibo siguen compartidos. |
| Libro 02.4 | Tiene una apertura única, entradas, ajustes, pérdidas, regularización de cosecha y destino orgánico. El escritor usa bloqueo exclusivo de producto y comprueba la continuidad del saldo. Añadir tipos auditados de venta externa y reversión, más metadatos vinculados al asiento. |
| Fases | La preventa queda fuera del libro físico. Venta directa → Canales alternativos conserva el saldo del producto incorporado. Canales alternativos → Orgánico consume el saldo libre y deja la publicación fuera de ventas. El libro actual no modela reservas. |
| Lecturas y recuperación | El historial valida siete tipos. El recibo actual compara actor, tipo, magnitud y motivo de entradas, ajustes y pérdidas. La extensión de venta externa necesita tipos adicionales para consultas nuevas y un recibo que compare también sus metadatos. El diario local conserva un intento por cuenta/producto y puede reutilizar su patrón. |

[Diseño de inventario](diseno_inventario_etapa_02_1.md) · [Implementación 02.4](implementacion_inventario_etapa_02_4.md) · [Diseño 03.1](diseno_negociacion_comercial_etapa_03_1.md) · [Implementación 03.2](implementacion_negociacion_etapa_03_2.md) · [SQL de negociación](../supabase/migrations/20261205000000_negociacion_comercial.sql)

## Compras iniciadas en Agro+

Reutilizar `negociaciones_comerciales`, `propuestas_comerciales` y `eventos_negociacion` en ambos recorridos. Añadir `origen` inmutable con valores `precio_publicado` y `negociada`. Las negociaciones previas conservan la semántica `negociada`. La primera propuesta contiene la copia de condiciones. Guardar la fecha de captura y la fase mediante la versión inicial, además de cantidad, unidad, precio, moneda y total. Una contraoferta crea una versión nueva y conserva el origen de la negociación.

| Flujo | Inicio y confirmación |
| --- | --- |
| Compra directa | El comprador elige cantidad y ve el precio publicado. La RPC recibe el precio mostrado como expectativa y compara con el precio vigente bajo el bloqueo de producto. Si cambió antes del envío, devuelve conflicto para que el comprador revise. Si coincide, el servidor copia su propio precio a la propuesta inicial. |
| Compra negociada | El comprador envía una propuesta explícita utilizando `agro_crear_negociacion`. Conservar la implementación, incluida la validación de precio y versionado. |
| Resolución común | El productor acepta, rechaza o contraoferta en el contexto autorizado del chat. Aplican los mismos estados, control de versión y recibos. La entrada «Comprar al precio publicado» puede iniciarse desde el detalle y continuar cuando el contacto vigente haya habilitado el chat. Se conserva el recorrido de autorización existente. |
| Etapa 04 | Un único confirmador recibe la negociación y la propuesta aceptada. Valida participante, versión, titularidad, fase, unidad, saldo libre y requisitos de entrega/pago. Crea un pedido con una línea y reserva en la misma transacción. Guarda origen y referencia única al acuerdo. Si falla la reserva, el acuerdo se conserva y la transacción no crea el pedido. |

Después de crear la solicitud, un cambio de precio público no modifica la versión guardada ni obliga a leer el precio público al confirmar el pedido. La versión aceptada fija el precio. Si el productor desea condiciones distintas mientras haya una propuesta pendiente, usa una contraoferta. Después del acuerdo, cualquier cambio requiere una nueva negociación. No crear reservas para solicitudes pendientes, acuerdos ni contraofertas. En preventa se admite una solicitud al precio público si la publicación tiene un precio válido y la cantidad cabe en el pronóstico. Se presenta como estimación. Al pasar a venta directa, exigir una versión vigente en la fase física y nueva aceptación antes de confirmar el pedido. La regla actual de revalidación de fase impide aceptar la versión antigua tras ese cambio.

## Venta externa y corrección

Proponer un asiento `venta_externa` con el mismo saldo anterior/posterior, unidad, cantidad, responsable y UUID que el libro ya conserva. Adjuntar una fila privada de metadatos, con FK única al asiento. Guardar fecha efectiva opcional, fecha de registro del servidor en el propio asiento, canal (`mercado`, `feria`, `terreno`, `intermediario`, `otro`), precio unitario opcional, importe USD y observación opcional. La fecha efectiva identifica cuándo se realizó la venta. El libro se contabiliza al registrarla, sin reescribir saldos intermedios. Si se informa una fecha efectiva, validar que no sea futura en la zona de negocio. Los informes deben indicar qué fecha utilizan. Reusar el actor del asiento. Mantener separados motivo de auditoría y observación comercial, sin exigir comprador externo.

En venta directa o canales alternativos, el productor titular puede registrar su venta, incluso si ocultó la publicación, siempre que el producto esté incorporado y tenga stock libre suficiente. Bajo el bloqueo exclusivo del producto, verificar fase y unidad, y aplicar asiento, proyección y metadatos en la misma transacción. Las futuras reservas quedan fuera del saldo que puede consumir esta acción. Para productos legados sin apertura, devolver incorporación pendiente y conservar el corte apagado. Las ventas externas quedan fuera de pedidos, chats y seguimiento.

La corrección propuesta es una reversión compensatoria completa, vinculada al asiento original y única por venta. Exige motivo, actor autorizado, misma unidad y UUID propio. Devuelve la cantidad al saldo libre y descuenta los importes de la venta externa neta; preserva el asiento y sus datos originales. Si se vuelve a registrar una venta con condiciones corregidas, enlazar la versión nueva con la original y permitir reemplazo en una sola transacción cuando corresponda. Para una venta externa registrada antes del destino orgánico, una corrección con efecto físico no debe reabrir stock comercial. Bloquear esa corrección en esta versión y tratarla después mediante una conciliación auditada que conserve el cierre orgánico.

## Inventario y conciliación

El libro es la fuente de verdad de movimientos. `productos.cantidad_disponible` se conserva como proyección compatible, con la excepción histórica de la columna usada para cantidad orgánica. En ese caso el saldo comercial se obtiene del libro, que queda en cero. Para una publicación legada sin apertura, mostrar la cantidad vigente como legada y marcar acumulados históricos como no disponibles. La preventa informa un pronóstico separado de cualquier saldo físico.

| Indicador | Definición |
| --- | --- |
| Disponible y reservado | Saldos actuales de cantidad libre y comprometida. Reservado se incorpora en Etapa 04. Una reserva mueve libre a reservado; la liberación devuelve lo reservado a libre. |
| Entregadas por Agro+ | Acumulado neto de entregas confirmadas desde el reservado, con sus reversiones auditadas. Una confirmación de pedido por sí sola constituye una reserva y no una entrega. |
| Externas | Acumulado neto de ventas declaradas menos sus reversiones. |
| Pérdidas y destino orgánico | Acumulados netos separados. Las futuras pérdidas sobre stock reservado requieren resolver el compromiso vinculado antes de contabilizarse. |
| Total incorporado | Apertura registrada una sola vez, entradas físicas y regularizaciones de cosecha con efecto físico, netas de correcciones de esas fuentes. Si la apertura ya representa la cosecha, no contarla otra vez. |
| Ajustes y regularizaciones | Exponer ajustes positivos y negativos por separado y su diferencia. Informar la regularización como desglose del incorporado, sin sumarla de nuevo. Una corrección hereda la familia del asiento que revierte. |

Por producto y unidad canónica, sea `I` total incorporado neto, `A` ajustes positivos menos negativos netos, `E` entregas Agro+ netas, `X` ventas externas netas, `P` pérdidas netas y `O` destino orgánico neto. Entonces **libre + reservado = I + A − E − X − P − O**. Para reconstruir ambos saldos de forma independiente, repartir las pérdidas y correcciones según el saldo afectado y registrar cada reserva/liberación como transferencia; una entrega resta del reservado. Ejemplo con 20 kg de apertura, 5 kg de entrada, ajuste de −1 kg, venta externa de 4 kg y reserva de 6 kg: quedan 14 kg libres y 6 reservados. Tras entregar 2 kg quedan 14 libres y 4 reservados. Si se revierte la venta externa, quedan 18 libres y 4 reservados.

Los saldos se obtienen de la proyección vigente reconciliada. Los acumulados se agregan en servidor desde todo el intervalo autorizado del libro, con unidad, periodo y tipo explícitos. Para un intervalo parcial, partir del saldo inicial del periodo y aplicar sus movimientos. Mantener reversión y original en el historial y sumar sus signos una sola vez. La paginación sirve para listar asientos; una página no determina los acumulados.

## Contratos y concurrencia propuestos

| RPC | Entrada y resultado |
| --- | --- |
| `agro_crear_solicitud_precio_publicado` | Chat, cantidad, unidad, precio esperado, observación opcional y UUID. Devuelve el mismo recibo que 03.2, incluyendo origen en la consulta del detalle. El precio válido se toma del producto. |
| RPC comerciales de 03.2 | Conservar firmas para contraofertas, respuesta, cancelación y consultas. Exponer el origen como dato aditivo. |
| `agro_registrar_venta_externa` | Producto, cantidad/unidad, fecha efectiva opcional, precio/importe opcionales, canal, observación y UUID. Devuelve ID del asiento y recibo sin identidad de terceros. |
| `agro_revertir_venta_externa` | Producto, asiento original, motivo y UUID. Devuelve asiento compensatorio y vínculo original. |
| `agro_verificar_venta_externa` | Producto, UUID, tipo de operación y argumentos canónicos. Devuelve `ausente`, `confirmado` o `conflicto` al titular autorizado. Incluir todos los metadatos relevantes en el cotejo. |
| `agro_confirmar_pedido_desde_acuerdo` · 04 | Negociación, versión acordada y UUID, más condiciones requeridas de entrega/pago. Devuelve pedido y resultado de reserva desde el mismo escritor transaccional. |

Para compra al precio público, autorizar primero y recuperar el recibo de una clave existente antes de volver a comprobar el precio vigente. Ante una clave nueva, comparar el precio esperado y copiar el precio bloqueado. En ventas externas, almacenar el intento canónico con UUID antes del envío y comprobar el recibo o reenviar el mismo intento. La misma clave con distintos argumentos produce conflicto. No cambiar UUID para resolver una respuesta incierta.

Preservar el orden de 03.2 cuando interviene negociación: clave/actor → producto → chat → negociación → propuesta. Para ventas externas, tomar clave de operación si se usa un bloqueo explícito → producto exclusivo → asiento original y metadatos, cuando aplique. Una confirmación futura debe adquirir el bloqueo exclusivo del producto desde el inicio, evitando elevar un bloqueo compartido con otros bloqueos ya tomados. Serializar con pérdidas, transición de fase, reversión y reservas. Resolver las carreras por el saldo disponible después de adquirir el bloqueo. Mantener el último asiento y la proyección en la misma transacción. La matriz de aceptación distingue simulación secuencial de pruebas reales con conexiones independientes.

## Dinero y compatibilidad

Conservar USD, `numeric` para el cálculo, hasta cuatro decimales en precios negociados o externos y dos en totales. El [contrato 03.2](implementacion_negociacion_etapa_03_2.md) limita los importes a 99 999 999,99 y exige total positivo para compras dentro de Agro+. Los metadatos externos admiten importes no negativos, incluyendo cero explícito. Sin importe ni precio informado, ambos quedan nulos. Con precio, el servidor calcula el total redondeado a dos decimales y valida que un importe declarado coincida. Sin precio, se permite un importe declarado independiente. Registrar si el total fue calculado, declarado o no informado. Un importe cero calculado por redondeo también permanece distinguible de un nulo.

La captura histórica registra dos decimales para `productos.precio_unitario` y `detalles_pedido.precio_unitario_congelado`. El precio público copiado entra en el contrato de cuatro decimales. El precio negociado puede perder precisión al pasar al detalle legado. Etapa 04 debe definir dónde congelarlo de forma exacta antes de convertir el acuerdo. La cabecera del pedido y el subtotal histórico tienen dos decimales; confirmar límites y DDL efectivos antes de reutilizarlos. Las ventas externas conservan sus importes privados sin escribir en pedidos ni productos.

Las firmas de chat, contacto, negociación y las lecturas legadas se conservan. El [parser Flutter actual](../lib/features/products/data/models/product_inventory_history.dart) lanza `FormatException` al recibir tipos desconocidos. Exponer el historial ampliado mediante un contrato versionado y filtrar los tipos nuevos en el historial legado. La vista legada puede mostrar saltos entre asientos visibles, pues el saldo vigente debe seguir reflejando todos los movimientos. Mantener apagadas las banderas mientras se revisa la compatibilidad real descrita en el [plan 02.5](plan_validacion_inventario_etapa_02_5.md).

La [matriz híbrida](matriz_operaciones_inventario_hibrido.md) define aceptación y [el plan vigente](plan_validacion_inventario_etapa_02_5.md) secuencia 03.2.2, 03.2.3, 03.3 y 04. La revisión de este diseño precede a cualquier implementación.
