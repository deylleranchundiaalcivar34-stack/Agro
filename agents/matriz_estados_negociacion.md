# Agro+ · Etapa 03.1 · Matriz de estados de negociación

El [diseño técnico](diseno_negociacion_comercial_etapa_03_1.md) define contratos, participantes y validación. La cabecera expresa el estado de la negociación y cada propuesta expresa el resultado de su versión. Los estados de contacto, negociación y pedido tienen ciclos independientes.

## Diagrama

```mermaid
stateDiagram-v2
    [*] --> Pendiente: Comprador presenta v1
    Pendiente --> Pendiente: Destinatario contraoferta · anterior sustituida
    Pendiente --> Acuerdo: Destinatario acepta vigente
    Pendiente --> Rechazada: Destinatario rechaza vigente
    Pendiente --> Cancelada: Autor retira vigente
    Pendiente --> Expirada: Servidor · vencimiento opcional
    Acuerdo --> Convertida: Etapa 04 · pedido y reserva confirmados
    Rechazada --> [*]
    Cancelada --> [*]
    Expirada --> [*]
    Convertida --> [*]
```

## Transiciones autorizadas

En v1 el autor es el comprador. En cada contraoferta el destinatario pasa a ser autor y su contraparte queda como destinataria. Se exige un contexto válido y versión esperada en cada acción humana sobre una negociación existente.

| Origen | Acción y actor | Condición | Estado final de negociación | Efecto en las propuestas |
| --- | --- | --- | --- | --- |
| Sin negociación | Presentar · comprador del chat | Chat autorizado, producto de la contraparte y condiciones válidas | Pendiente | Crear v1 pendiente. |
| Pendiente | Contraofertar · destinatario | Vigente, versión esperada y nuevas condiciones válidas | Pendiente | Marcar la propuesta anterior como `sustituida`, registrar respuesta y crear sucesora pendiente. |
| Pendiente | Aceptar · destinatario | Vigente, versión esperada y elegibilidad actual | Acuerdo alcanzado | Fijar la versión aceptada, fecha y actor. |
| Pendiente | Rechazar · destinatario | Vigente y versión esperada | Rechazada | Registrar propuesta rechazada. |
| Pendiente | Cancelar · autor | Vigente y versión esperada | Cancelada | Registrar propuesta cancelada. |
| Pendiente | Expirar · servidor | Si se habilita vencimiento, hora de servidor igual o posterior al límite | Expirada | Cerrar vigente bajo bloqueo. |
| Acuerdo alcanzado | Confirmar · comprador autorizado, vía Etapa 04 | Versión acordada vigente para convertir, reglas de pago/entrega, fase elegible y saldo libre validado con bloqueo | Convertida en pedido | Preservar propuesta aceptada y vincular el pedido confirmado. |

El vencimiento queda fuera de la primera versión. Si se incorpora, guardar el límite por propuesta y comprobarlo al mutar aun si el proceso de expiración no ha corrido. No se reabren estados terminales. Para cambiar condiciones tras un estado terminal o un acuerdo se inicia otra negociación. La Etapa 04 deberá decidir la vigencia del acuerdo y cómo cerrar o invalidar acuerdos que ya no puedan convertirse. Una conversión rechazada mantiene el acuerdo y no libera ni descuenta stock. Las propuestas sustituidas son solo de lectura.

## Criterios de aceptación

| Caso | Comprobación esperada |
| --- | --- |
| EST-01 · Contacto | El comprador puede consultar y el productor responder con el flujo actual. Ambos recuperan el mismo chat habilitado. Una consulta aceptada carece de versión comercial y no crea un pedido. |
| EST-02 · Contexto | Dos negociaciones en el mismo chat, cada una del producto de la conversación, avanzan independientemente. Inyectar IDs cruzados de versión, producto o chat se rechaza sin efectos. |
| EST-03 · Permisos | Terceros, anónimo y admin sin calidad de participante no leen ni mutan. El autor no puede aceptar su propia propuesta. El destinatario no puede cancelarla como autor. Cambiar de titular no transfiere el historial al nuevo dueño. |
| EST-04 · Historial | Productor contraoferta a v1, comprador puede responder a v2. v1 conserva sus importes, queda sustituida y rechaza acciones atrasadas. Las tarjetas actualizan sus estados sin duplicarse. |
| EST-05 · Carreras | Aceptar y contraofertar simultáneamente la misma versión produce una sola transición. Si gana la contraoferta, se rechaza la aceptación obsoleta. Si gana la aceptación, no se crea sucesora. Repetir frente a rechazo, cancelación y, cuando aplique, expiración. |
| EST-06 · Reanudación | Simular pérdida de respuesta antes y después de commit. El mismo UUID y argumentos recuperan el resultado original o aplican una sola vez. La clave reutilizada con otros argumentos se rechaza. Probar cambio de cuenta y dos conexiones con el mismo UUID. |
| EST-07 · Datos | Rechazar cantidades no positivas, fracciones en `unidad`, moneda/unidad incoherentes, escala excesiva y precios inválidos. Asegurar total decimal de servidor, observación opcional y fechas de servidor. El precio público permanece igual. |
| EST-08 · Elegibilidad | Venta visible y stock suficiente observados al actuar permiten acordar. Agotamiento, ocultación, fase orgánica o cambio incompatible de unidad impiden nuevas propuestas o aceptación. Preventa rotula proyección y se distingue de saldo físico. |
| EST-09 · Sin efecto físico | Aceptar en distintas negociaciones sobre un mismo producto puede superar en conjunto el saldo observado; no aparecen pedidos, reservas, descuentos o asientos. Solo una futura confirmación transaccional podrá consumir saldo libre disponible en ese instante. |
| EST-10 · Compatibilidad | Probar texto, imágenes, lecturas y contacto con clientes antiguo y actualizado. El antiguo conserva sus mensajes y decodificación. El actualizado muestra foto o marcador, cantidad, precio, total, estado y acciones solo cuando la sesión y la versión lo permiten. |
| EST-11 · Avisos | Una escritura exitosa genera como máximo un aviso lógico por evento/destinatario. Un fallo de push no repite ni revierte la negociación. Una referencia privada no abre datos a terceros ni filtra importes. |
| EST-12 · Etapa 04 | Diseñar pruebas de confirmación simultánea, falta de stock, errores de pago/entrega y rollback. Exigir una sola conversión de un acuerdo y consistencia atómica de pedido/línea, reserva y libro. Pendiente de la Etapa 04. |

Estos criterios son especificaciones para pruebas futuras. En la Etapa 03.1 se revisó el diseño y se reutilizó la evidencia local de inventario de la Etapa 02.4.
