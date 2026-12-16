# Agro+ · Operaciones de pedidos e inventario comprometido

La matriz recoge el [diseño 04.1](diseno_pedidos_reservas_etapa_04_1.md) y el contrato local de PED-01.2/01.3. El [libro híbrido](diseno_inventario_hibrido_etapa_03_2_1.md) sigue gobernando stock libre y ventas externas.

## Asientos e invariantes

Se propone conservar `productos.cantidad_disponible` como proyección del saldo libre y los saldos anterior/posterior actuales como saldo libre en el libro. Añadir a los nuevos tipos referencia a reserva/detalle, producto, unidad, evento original cuando corresponda y delta comprometido. Para asientos históricos, el delta comprometido es cero. La identidad de reserva vincula los asientos al detalle que los originó. El saldo comprometido por pedido se obtiene de sus asientos, con una posible proyección reconstruible. En el destino orgánico se conserva la excepción documentada de la columna histórica. La disponibilidad comercial se obtiene del libro y queda en cero.

Sea **L** libre comercial, **C** comprometido y **q** cantidad positiva expresada en la unidad canónica. Lo entregado es un acumulado, no un saldo disponible.

| Operación | Delta L | Delta C | Regla |
| --- | ---: | ---: | --- |
| Propuesta, acuerdo o desistimiento previo | 0 | 0 | Son eventos comerciales; carecen de efecto en el libro. |
| `reserva` | −q | +q | Una por detalle confirmado. Exige saldo libre suficiente, inventario incorporado y producto elegible. La venta externa sigue leyendo el saldo libre reducido. |
| `liberacion_reserva` | +q | −q | Conciliación de cancelación por mercancía físicamente recuperada y apta, con vínculo a la reserva y al evento. Puede ser parcial o total dentro del remanente. |
| `entrega_reserva` | 0 | −q | Recepción completa confirmada por el comprador. El índice único de entrega protege la reserva de un segundo asiento. |
| `perdida_reservada` | 0 | −q | Pérdida físicamente confirmada durante la conciliación de cancelación, con motivo y evento. |
| Entrada, ajuste, pérdida libre, venta externa y sus correcciones | Según el libro | 0 | Actúan sobre libre. Se conservan precisión, motivo, unidad y validación de límites. Una pérdida libre no toma del comprometido. |
| Cambio de fase y destino orgánico | 0 al avanzar sin salida; −L al destinar | 0 | Requiere resolver compromisos antes de avanzar. Destino orgánico requiere C=0. Un retorno tras cierre comercial exige una política posterior; queda bloqueada la restitución automática al libre. |

Definir **I** como apertura, entradas y regularización física netas, **A** como ajustes netos, **E** como entregas menos restituciones comerciales, **X** como ventas externas menos correcciones, **P** como pérdidas libres y comprometidas, y **O** como destino orgánico. Entonces **L + C = I + A − E − X − P − O**. La suma de los deltas comprometidos por reserva es su saldo vigente. La suma de reservas del producto concilia con C. El último `saldo_posterior` concilia con L. Cada operación debe satisfacer L y C no negativos, continuidad de asientos, unidad uniforme y límite de cantidades del esquema. El acumulado de liberaciones, entregas y pérdidas de una línea nunca supera la reserva inicial. Las restituciones posteriores no superan lo entregado y no se computan por segunda vez como entrada.

Ejemplo con 10 kg incorporados: confirmar 6 deja L=4 y C=6. Una venta externa de 4 deja L=0 y C=6. Confirmar recepción de 6 deja L=0, C=0 y entregados 6. Si regresan 2 kg aptos, L=2, C=0 y entregados netos 4. El acumulado externo se mantiene en 4 kg. Los reportes se agregan sobre los asientos autorizados del intervalo con saldo de apertura del periodo. Una página de historial solo muestra los asientos que contiene.

## Orden de bloqueos

La base local de inventario y ventas externas usa `FOR UPDATE` en producto. La negociación V2 toma exclusión de clave por actor y después producto/chat de forma compartida antes de bloquear negociación/propuesta. La confirmación futura debe tomar **desde el inicio** `FOR UPDATE` del producto, evitando escalar un bloqueo compartido reteniendo otros.

1. Autorizar sesión y localizar identificadores sin confiar en el cliente. Serializar intentos repetidos con clave por actor/operación; usar la misma clave cuando se resuelva una respuesta incierta.
2. Bloquear producto, luego chat y fila de fase si se requiere, y bloquear acuerdo y versión. Releer fase, unidad, titular, visibilidad y stock libre bajo esos bloqueos. Para operaciones sobre pedido existente, continuar con pedido/resolución, detalle y reserva usando un orden común, e impedir que otra ruta tome primero una de esas filas y luego el producto.
3. Comprobar conversión previa, disponibilidad y sumas del libro con la fila del producto bloqueada. Insertar y actualizar en la misma transacción. Las claves únicas SQL cubren el duplicado incluso si el cliente reintenta con otro UUID. Diseñar con la unicidad de `id_producto,clave_operacion` del libro, enlazando cada asiento futuro al recibo y evitando colisiones con operaciones de otros contratos.

## Matriz de verificación futura

| Caso | Operación o carrera | Resultado esperado |
| --- | --- | --- |
| OP-01 | Dos dispositivos del productor, mismo acuerdo y UUID | Una conversión y un asiento de reserva. El segundo obtiene el recibo original, incluso tras perder la primera respuesta. |
| OP-02 | Mismo acuerdo con UUID distintos | Una conversión. El autorizado recupera el pedido existente. Una revisión u otros argumentos incompatibles se rechazan. No se vuelve a convertir tras cancelar. |
| OP-03 | Dos acuerdos sobre un producto con stock para uno | Se confirma solo el que observa stock suficiente bajo bloqueo. El otro acuerdo queda sin pedido ni reserva parcial. |
| OP-04 | Confirmar frente a venta externa, ajuste o pérdida libre | Ejecutar ambos órdenes. El segundo ve el libre real. Venta, pérdida o ajuste fallan si consumirían comprometido. Probar también la corrección externa que devuelve stock libre. |
| OP-05 | Confirmar frente a cambio de fase, unidad, ocultación o titular | Revalidación bajo bloqueo. Si primero se confirma, el cambio incompatible encuentra el compromiso y se bloquea. Si el cambio se confirma primero, el pedido siguiente se rechaza cuando ya no cumple. La ocultación posterior conserva la reserva y las lecturas de participantes. |
| OP-06 | Confirmar frente a desistimiento/cancelación de negociación | Aceptación vigente y resolución única. Si el desistimiento gana, no se reserva. Si la conversión gana, la acción posterior pertenece al ciclo de cancelación de pedido. Rechazar propuestas pendientes, rechazadas, sustituidas o canceladas. |
| OP-07 | Carrera entre entrega, liberación, pérdida y cancelación | Una resolución por cantidad. Comprueba acumulados por línea y comprometido cero al cerrar. Incidencia sin comprobación física conserva el compromiso. |
| OP-08 | Restitución parcial/completa y reintento | Liberación o devolución se distingue por origen. Probar suma parcial y total, exceso acumulado, unidad ajena, otro producto y cierre orgánico. No se reabre un pedido ni se crea otro. |
| OP-09 | Precisión, permisos y datos faltantes | Probar precio exacto con cuatro decimales, rango, unidad entera, autorización del productor, recuperación del comprador y privacidad del destino. Pago o destino exigidos ausentes impiden el commit. |
| OP-10 | Fallo tardío y recibo | Forzar fallo en cabecera, detalle, resolución, libro, proyección o recibo. Desde otra conexión confirmar coherencia después del rollback. Simular pérdida de respuesta después del commit y recuperar sin mutaciones adicionales. |
| OP-11 | Clientes de historial anterior | Verificar catálogo, stock libre, chat y lectura de pedidos antiguos. Con movimientos nuevos, versión compatible o error explícito de actualización antes de habilitar reservas. |

OP-01 a OP-07 y OP-10 requieren conexiones PostgreSQL independientes para acreditar carreras. Probar ambos órdenes de commit, una lectura posterior desde una tercera sesión y, cuando corresponda, reintento en transacción nueva tras serialización. PGlite puede probar restricciones y escenarios secuenciales. Ningún caso de esta matriz ha sido ejecutado en 04.1.

## Resolución en PED-01.3

`agro_operar_pedido` comparte la clave idempotente con la confirmación y bloquea producto, negociación, pedido y reserva. Cada asiento de resolución referencia `eventos_pedido` y `reservas_pedido`. El índice por evento y tipo permite una liberación y una pérdida separadas en una conciliación mixta. El remanente se deriva del libro. El trigger de capacidad de PED-01.2 conserva `libre + comprometido ≤ 99999999.99` incluso frente a entradas, ajustes y correcciones externas. Una liberación futura puede ocupar el espacio que ya le corresponde.

Los [resultados de PED-01.3](preparacion_pedidos_reservas_etapa_04.md#validación-local-de-ped-013) cubren OP-07, OP-08 para cancelaciones, OP-10 con fallo de señal y OP-11 para V2 y Flutter. La devolución posterior a una entrega es trabajo futuro.
