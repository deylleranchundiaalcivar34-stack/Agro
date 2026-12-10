# Agro+ · Etapa 03.2.1 · Matriz de operaciones híbridas

Reglas propuestas para implementación posterior. El [diseño híbrido](diseno_inventario_hibrido_etapa_03_2_1.md) describe contratos y conciliación. Todos los criterios quedan pendientes de ejecución.

## Fases y efectos

| Fase | Solicitud al precio publicado y negociación | Venta externa | Confirmación futura |
| --- | --- | --- | --- |
| Preventa | Solo publicación visible con cantidad proyectada suficiente. El origen «precio publicado» exige precio público válido. El acuerdo conserva condiciones proyectadas. | Bloqueada. | Requiere venta directa y una versión aceptada en esa fase. |
| Venta directa | Permitidas en publicación elegible. Contraoferta, aceptación y rechazo usan la versión vigente. | Productor titular, producto incorporado y stock libre suficiente. La visibilidad pública no condiciona el registro interno. | Pedido y reserva atómicos con saldo libre actual, en Etapa 04. |
| Canales alternativos | Se aplazan nuevas condiciones y aceptación por Agro+. Conservar historial y permitir cierre por rechazo/cancelación a los actores autorizados. | Productor titular, producto incorporado y stock libre suficiente. | Aplazada. |
| Aprovechamiento orgánico | Sin nuevas operaciones de compraventa. La oferta orgánica conserva su flujo independiente. | Bloqueada, incluida una reversión que reabriría saldo comercial. | Bloqueada. |

Cuando existan reservas, se propone bloquear Venta directa → Canales alternativos y Canales alternativos → Orgánico mientras haya cantidades comprometidas. Resolver entregas o liberar los compromisos mediante las RPC de pedido antes de avanzar. Comprobar bajo el bloqueo del producto que el reservado es cero y conservar la atomicidad con historial de fase. La implementación 02.4 valida saldo comercial y destino orgánico, pero aún no tiene ese componente de stock reservado.

## Estados, actores y efectos sobre el saldo

| Operación | Actor autorizado | Resultado | Libre / reservado |
| --- | --- | --- | --- |
| Solicitar al precio publicado | Comprador del chat | Propuesta v1 pendiente con copia del precio y origen `precio_publicado`. | Sin cambio. |
| Enviar propuesta negociada | Comprador del chat | Propuesta v1 pendiente con origen `negociada`. | Sin cambio. |
| Contraofertar | Destinatario de la vigente | Sustituye la versión y crea una sucesora pendiente. | Sin cambio. |
| Aceptar, rechazar o cancelar | Destinatario para aceptar/rechazar, autor para cancelar | Acuerdo, rechazo o cancelación de la versión actual. | Sin cambio. |
| Registrar venta externa | Productor titular | Asiento y metadatos privados. | −cantidad / sin cambio. |
| Revertir venta externa | Productor titular | Asiento compensatorio único y vinculado. | +cantidad / sin cambio. |
| Confirmar pedido · 04 | Comprador autorizado de un acuerdo vigente | Pedido confirmado y reserva transaccional. | −cantidad / +cantidad. |
| Liberar o entregar · 04 | Actor que autorice el contrato de pedido | Liberación o entrega con trazabilidad. | Liberación +cantidad / −cantidad. Entrega sin cambio / −cantidad. |

## Criterios de aceptación

| Caso | Evidencia esperada |
| --- | --- |
| HIB-01 · Copia de precio | La RPC toma el precio público del servidor. Si cambia antes de crear, rechaza la expectativa vieja sin crear v1. Si cambia después, el precio congelado y el recibo permanecen iguales. |
| HIB-02 · Negociación compartida | Un mismo chat tiene negociaciones de ambos orígenes. El productor contraoferta y el comprador responde a la nueva versión. La antigua conserva su precio y rechaza acciones sobre una versión sustituida. |
| HIB-03 · Precio y precisión | Comprobar USD, cálculo decimal con cuatro decimales de precio y dos en totales, límites y precisión histórica del detalle. Probar en externos precio opcional, monto declarado sin precio, cero explícito y nulo. Rechazar importes calculados y declarados incompatibles. |
| HIB-04 · Fases | Cubrir cada fila de la matriz, proyección en preventa y revalidación de versión cuando cambie a venta. Confirmar que orgánico no aparece como venta, incluso con oferta independiente activa. |
| HIB-05 · Venta externa y acceso | Productor registra mercado/feria/terreno/intermediario/otro sobre stock libre incorporado. Verificar actor, fechas, unidad, saldo y asiento. Denegar terceros, anónimos, cuentas de admin por su rol y productos legados sin apertura. Rechazar cantidad excesiva, fecha efectiva futura y unidad incompatible. |
| HIB-06 · Reversión y totales | Revertir una vez y conservar original. Rechazar segunda reversión con otra clave, producto cruzado y corrección posterior al cierre orgánico. Confirmar saldos y acumulados netos con múltiples páginas y unidades separadas. |
| HIB-07 · Recuperación | Cortar la respuesta antes y después del commit. Reutilizar UUID y argumentos, también para reversión. Asegurar un asiento y un recibo. Cambiar canal, importe o fecha con la misma clave y comprobar conflicto. |
| HIB-08 · Carreras | Dos conexiones reales enfrentan venta/venta, venta/reversión, venta/pérdida y venta/cambio de fase. En Etapa 04 añadir venta/reserva y transición/reserva. Verificar desde otra conexión que la proyección coincide con el último asiento y que el reservado queda protegido. |
| HIB-09 · Fallo parcial | Provocar fallo en metadatos o proyección con fixtures aislados. No debe quedar ajuste, saldo ni recibo parcial. La venta externa no genera pedido, conversación ni comprador ficticio. |
| HIB-10 · Compatibilidad | Mantener contacto, texto, imágenes y las RPC existentes. Probar el historial legado y ampliado con APK anteriores/actualizados. Revisar JWT reales, permisos efectivos y PostgREST conforme al plan de validación. |
| HIB-11 · Conversión común · 04 | En ambos orígenes, confirmación congela la versión pactada, crea un pedido con una línea y reserva una vez. Falta de stock o error de pedido deja el acuerdo intacto y revierte todos los cambios. Verificar que el saldo libre no baja por acuerdos pendientes o aceptados antes de confirmar. |
