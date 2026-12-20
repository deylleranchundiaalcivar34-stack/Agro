# Agro+ · Estados de pedidos y reservas

Contrato local de [PED-01.3](../supabase/migrations/20261209000002_resolucion_reservas.sql) sobre el diseño de la [Etapa 04.1](diseno_pedidos_reservas_etapa_04_1.md). Los pedidos históricos conservan su estado y lectura. Las transiciones se aplican a pedidos canónicos.

## Acuerdo y pedido

El origen compra directa o negociada llega al mismo flujo. Propuesta pendiente, rechazada o cancelada carece de pedido. El acuerdo aceptado queda listo para evaluación del productor. Si se desiste antes de convertir, se registra un cierre terminal en la resolución. Si se convierte, el acuerdo queda vinculado a un único pedido. Una cancelación del pedido conserva el vínculo y el recibo.

```mermaid
stateDiagram-v2
    [*] --> Confirmado: Productor confirma versión aceptada
    Confirmado --> Preparacion: Productor inicia preparación
    Preparacion --> EnEntrega: Productor registra salida o entrega en mano
    EnEntrega --> Entregado: Comprador confirma recepción completa
    Confirmado --> Incidencia
    Preparacion --> Incidencia
    EnEntrega --> Incidencia
    Incidencia --> Confirmado: Resolver y recuperar etapa anterior
    Incidencia --> Preparacion: Resolver y recuperar etapa anterior
    Incidencia --> EnEntrega: Resolver y recuperar etapa anterior
    Confirmado --> CancelacionSolicitada
    Preparacion --> CancelacionSolicitada
    EnEntrega --> CancelacionSolicitada
    Incidencia --> CancelacionSolicitada
    CancelacionSolicitada --> CancelacionSolicitada: Autorización o conciliación parcial
    CancelacionSolicitada --> Cancelado: Conciliación completa
    Entregado --> [*]
    Cancelado --> [*]
```

| Origen → destino | Actor y condición | Efecto en inventario |
| --- | --- | --- |
| Acuerdo aceptado → `confirmado` | Productor titular, sesión válida, versión aceptada, datos autorizados y saldo libre suficiente bajo bloqueo. | Reserva exacta de la cantidad de la línea. |
| `confirmado` → `en_preparacion` | Productor del pedido, con reserva vigente. | Sin movimiento. |
| `en_preparacion` → `en_entrega` | Productor registra el inicio del traslado mediante `despachar`. La fecha persiste durante las incidencias y la cancelación. | La reserva continúa comprometida. |
| `en_entrega` → `entregado` | El comprador confirma explícitamente la recepción completa con `confirmar_recepcion`. La cantidad se obtiene del pedido y exige compromiso íntegro. | Consume la reserva en un asiento único. El libre se mantiene. |
| `confirmado`, `en_preparacion` o `en_entrega` → `con_incidencia` | Cualquiera de los dos participantes reporta una incidencia con motivo. Registrar etapa de origen. | El reporte no libera ni consume stock. |
| `con_incidencia` → etapa anterior | El productor ejecuta `reanudar` con compromiso íntegro y las mismas condiciones. | Sin movimiento. |
| Estado activo → `cancelacion_solicitada` | Cualquiera de los participantes ejecuta `solicitar_cancelacion` con motivo. Estados activos admitidos son confirmado, preparación, entrega e incidencia. | La solicitud conserva el compromiso completo. |
| `cancelacion_solicitada` → misma etapa | Si el productor inició la cancelación después del despacho, el comprador ejecuta `autorizar_cancelacion`. Una solicitud del comprador ya expresa su autorización. Antes del despacho el productor puede conciliar bajo su custodia. | La autorización conserva el compromiso. |
| `cancelacion_solicitada` → misma etapa o `cancelado` | El productor ejecuta `conciliar_cancelacion` con cantidades recuperadas aptas y pérdidas físicamente confirmadas. Cierra cuando queda cero pendiente. | Liberación y pérdida se asientan por separado. El remanente sin destino confirmado sigue comprometido. |

Los tipos de incidencia son transporte, vía cerrada, clima, daño de producto, comprador no disponible y otros. Cada evento conserva actor, momento, estado anterior, estado nuevo y, cuando corresponde, categoría y motivo. `entregado` y `cancelado` son terminales. Entregas parciales, devoluciones posteriores a la recepción y cambios en lo pactado quedan fuera de este contrato.

## Permisos y activación

- **Comprador:** consulta sus pedidos y datos autorizados, elige destino/pago cuando corresponda, puede desistir antes de convertir, pedir cancelación, reportar incidencia y confirmar recepción. No confirma la compra por el productor, ni ejecuta movimientos de stock directamente.
- **Productor:** confirma acuerdos sobre su propio producto, prepara y despacha su pedido y ejecuta las transiciones de cancelación o pérdida autorizadas. No cambia unilateralmente condiciones comerciales.
- **Terceros, anónimos y administración:** quedan fuera de las escrituras comerciales. Los permisos de supervisión se acuerdan por separado. Los roles de mapas, reportes y asistente consumen proyecciones autorizadas.

La resolución usa la identidad del participante persistido y conserva acceso tras vencer el permiso de confirmación. El piloto de confirmaciones reales continúa cerrado. El desistimiento previo a la conversión queda fuera de PED-01.3.
