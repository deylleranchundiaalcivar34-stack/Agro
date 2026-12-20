# AGRO+ · Etapa 02.1 · Diseño del modelo de inventario

## Estado inicial y alcance

3 de diciembre de 2026. Directorio `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`, rama `feature/products-crud`, HEAD `7dd87d349a19c6c143c8b36a5a5f1ee5b77a386c`, alineado con su referencia remota local. `git status --short --branch` registró cambios previos de administración, perfil, productos, chat y rutas, junto con migraciones, documentación, respaldos y pruebas locales. Los cambios preexistentes, incluida RF-ADM06.3.1, se conservan.

El diseño continúa el [análisis de la etapa 01](analisis_inventario_pedidos_etapa_01.md), su [inspección pendiente](inspeccion_inventario_pedidos_etapa_01.sql), el [análisis administrativo](analisis_admin_etapa_06_1.md) y el [alcance de RF-ADM06.3.1](implementacion_admin_etapa_06_3_1.md). El PDF oficial no apareció en la búsqueda local. El código y las migraciones se revisaron localmente. El CSV de RF-ADM06.1 es evidencia histórica de PostgreSQL 17.11. El entorno QA independiente sigue pendiente.

## Modelo y ecuaciones

El libro de movimientos es la fuente de verdad física. `productos.cantidad_disponible` se conserva como proyección del saldo libre para las publicaciones incorporadas al modelo. Cada RPC aplica movimiento y proyección en la misma transacción, con reconciliación por producto. La preventa requiere un campo separado de cantidad proyectada. Durante la transición, un adaptador de lectura puede exponer la estimación explícitamente para versiones compatibles. Antes de reinterpretar la columna histórica como saldo físico, adaptar catálogo, mapa, favoritos y solicitudes para distinguir preventa de venta física.

| Magnitud | Representación |
| --- | --- |
| Inicial publicada | Conservar valor y naturaleza al publicar. Si es física, obtenerla del movimiento de apertura nueva. Si es proyectada, conservar la primera estimación en el historial de estimaciones. El saldo de corte legado tiene origen propio. |
| Proyectada de preventa | Última estimación versionada con unidad y fecha. Sus revisiones se registran aparte; carecen de efecto físico. |
| Física recibida tras cosecha | Suma de ingresos reales de cosecha, con identificador de recepción para deduplicar. |
| Entradas y ajustes posteriores | Movimientos con motivo y trazabilidad. |
| Solicitada sin confirmar | Suma de propuestas vigentes pendientes por producto y unidad. Excluir versiones reemplazadas y solicitudes de contacto; puede superar lo disponible. |
| Libre | Proyección almacenada, reconstruible desde el libro. |
| Reservada | Saldo calculado por línea y agregado por producto. |
| Entregada, perdida, destinada a orgánico | Acumulados de movimientos respectivos. La salida a orgánico es volumen transferido; si se habilita stock orgánico, su saldo de disposición se concilia aparte. |

Por producto y en su unidad canónica, sean `I` la apertura física o saldo de corte, `E` entradas posteriores, incluidas cosechas, `A+` y `A−` ajustes, `R` reservas constituidas, `L` liberaciones, `D` entregas confirmadas, `P_l` pérdidas libres, `P_r` pérdidas reservadas y `O` salidas orgánicas.

- **Libre** = I + E + A+ − A− − R + L − P_l − O.
- **Reservado** = R − L − D − P_r. Aplicar por línea y sumar por producto.
- **Físico comercial remanente** = libre + reservado = I + E + A+ − A− − D − P_l − P_r − O. Incluye lo despachado pendiente de recepción mientras siga comprometido; no equivale a existencia en bodega.
- **Inicial histórica** y **apertura de corte** son conceptos distintos. Si hubo demanda, ventas o pérdidas antes del corte sin evidencia suficiente, siguen como desconocidas.

Libre y reservado deben ser finitos y no negativos. La línea no puede entregar, liberar o perder más de lo que mantiene reservado. Un ajuste de libre no toca compromisos. Una corrección contable exige un movimiento compensatorio y referencia al original; cualquier efecto sobre pedido se resuelve por su transición autorizada.

```mermaid
erDiagram
    USUARIOS ||--o{ PRODUCTOS : posee
    PRODUCTOS ||--o{ ESTIMACIONES_PREVENTA : proyecta
    PRODUCTOS ||--o{ MOVIMIENTOS_INVENTARIO : registra
    USUARIOS ||--o{ MOVIMIENTOS_INVENTARIO : autoriza
    PEDIDOS ||--|{ DETALLES_PEDIDO : acuerda
    PRODUCTOS ||--o{ DETALLES_PEDIDO : referencia
    PEDIDOS ||--o{ PROPUESTAS_PEDIDO : versiona
    PEDIDOS ||--o{ EVENTOS_PEDIDO : registra
    DETALLES_PEDIDO o|--o{ MOVIMIENTOS_INVENTARIO : asigna
    EVENTOS_PEDIDO o|--o{ MOVIMIENTOS_INVENTARIO : origina
```

## Libro de movimientos propuesto

Identificador del movimiento, FK a producto, FK opcional al detalle y evento comercial, tipo, cantidad positiva y finita, unidad canónica, actor autenticado o procedencia de migración, fecha de servidor, motivo, fase al registrar, identificador de operación e índice de línea/efecto para operaciones compuestas. El pedido se obtiene desde el detalle. Validar en servidor que detalle y producto coincidan; definir FK compuesta si la estructura histórica lo permite. Incluir referencia al movimiento corregido cuando corresponda. Evitar saldos anterior/posterior duplicados. Si se necesita reconstruir un saldo a una fecha con orden estable, asignar secuencia por producto bajo el mismo bloqueo, con unicidad por producto/secuencia.

| Tipo | Libre | Reservado | Condición |
| --- | ---: | ---: | --- |
| Apertura nueva / saldo de corte | +q | 0 | Una apertura positiva por producto según origen; base cero respaldada por marca de incorporación. |
| Entrada adicional / regularización de cosecha | +q | 0 | Evidencia de ingreso físico y referencia única. Una diferencia contra el pronóstico no genera movimiento por sí sola. |
| Ajuste positivo/negativo | ±q | 0 | Motivo obligatorio y suficiencia del saldo para rebaja. |
| Confirmación y reserva | −q | +q | Acuerdo vigente, reserva única por línea confirmada. |
| Liberación | +q | −q | Cancelación/devolución recuperable, con evento único. |
| Entrega parcial o final | 0 | −q | Recepción sobre saldo despachado y reservado. Un mismo tipo de movimiento cubre ambas; el estado resulta del saldo y la resolución de la línea. |
| Pérdida libre | −q | 0 | Existencia libre y motivo. |
| Pérdida reservada | 0 | −q | Resolución autorizada del pedido; conserva el precio y la cantidad acordados en el historial. |
| Retiro para orgánico | −q | 0 | Solo libre, positivo y con destino registrado. |

Privilegios para usuarios limitados a lectura autorizada. Inserciones mediante RPC acotadas, con autorización por vínculo y rol real, funciones especializadas y objetos calificados. Sin UPDATE, DELETE ni TRUNCATE para roles cliente o ejecutores ordinarios. Conservar referencias mediante FK restrictivas y bloquear borrado físico de publicaciones incorporadas; usar ocultación o retiro. Validar permisos heredados y proteger el registro de idempotencia. Una corrección por mantenimiento debe quedar auditada y preservar la conciliación.

## Escritores actuales y cambio requerido

C = cantidad, U = unidad, F = fase, V = visibilidad. Los números de línea corresponden al árbol revisado.

| Operación | Ruta observada | Campos y dependencia |
| --- | --- | --- |
| Alta normal | `products_repository.dart:388–475`, `createPreorderProduct`, usado para preventa o venta inicial | INSERT C/U/F/V, V=true. Guardias `agro_initial_product_insert_guard`, `agro_initial_product_insert_owner` y trigger `agro_validate_initial_product` en 20261112190000. La migración conserva el trigger histórico de auditoría de fase de alta. |
| Otra entrada de servicio | `product_service.dart:398–422`, `createProduct` | INSERT de `ProductModel.toJson()`, incluye C/U/F/V. La búsqueda no mostró llamador de producción actual; conservarlo en el inventario de compatibilidad. |
| Edición general | `product_edit_view.dart:167` → VM → `products_repository.dart:332` → `product_service.dart:537–545` | PATCH C/U/V además de metadatos y precio; elimina F y propietario del mapa. Un guardado de metadatos puede reenviar C/U/V desde un modelo desactualizado. |
| Aumento, reducción y cambio de unidad | `product_edit_view.dart:138` → VM → `products_repository.dart:323` → `product_service.dart:614–675` | PATCH de C/U mediante valor absoluto. Admite otra unidad válida; no escribe historial de inventario. |
| Venta directa | `product_service.dart:303` → `agro_pasar_a_venta_directa` | UPDATE F/C/precio bajo bloqueo de fila. Definición inicial en 20261106 y posterior en 20261107. Valida U contra la unidad existente y conserva V. |
| Canales alternativos | Servicio/repositorio de productos → `agro_pasar_a_canales_alternativos` (20261108) | UPDATE F/C/precio con C solicitada positiva y ≤ disponible en fila bloqueada; U se verifica y V se conserva. |
| Orgánico | `product_service.dart:120` → `agro_pasar_a_aprovechamiento_organico` (20261112) | UPDATE F/V=false; conserva C/U y precio en el contrato actual. `agro_impedir_venta_organica` guarda la invariancia de fase/visibilidad; revisar el GRANT de V de 20261112. |
| Ocultar, reactivar o retirada lógica | `products_repository.dart:128,318` → `product_service.dart:734–782` | PATCH directo V. El alias de borrado lógico oculta. Edición general también escribe V. |
| Eliminación definitiva | `product_service.dart:680–729` | DELETE directo con filtros y RETURNING. La migración 20261106 define políticas, triggers y RPC de diagnóstico/borrado; ese servicio usa DELETE. La captura remota histórica muestra nombres de triggers distintos, pendientes de contraste. |

`20261105_product_unit.sql` define las unidades y el entero para unidades individuales. El GRANT por columna de `20261106_product_direct_sale.sql` admite C/U/V a authenticated y C/F al ejecutor comercial; la migración complementaria de orgánico permite V al ejecutor. La captura histórica señala permisos efectivos sobre C/U para authenticated y C para el ejecutor, sujetos a RLS. Verificar el catálogo vigente, triggers, reglas, propietarios y membresías antes de modificar ACL. La búsqueda de recorridos de productos y funciones Edge no identificó otro escritor operativo para estas cuatro columnas. Los lectores y el SQL de administración no son autoridad sobre el saldo.

### Corte de compatibilidad

Diseñar RPC de alta, ingreso/cosecha, ajuste con motivo, cambio de visibilidad, transición, retiro y operaciones de pedido. El ajuste de UI puede recibir un delta o un saldo objetivo con versión esperada. Aplicar el delta únicamente sobre la fila bloqueada. Centralizar la escritura en una rutina de inventario interna y conservar las firmas de fases durante una transición si se pueden adaptar con seguridad; la validación de respuestas Flutter debe actualizarse cuando cambie la semántica de C, en particular al pasar a orgánico. Separar el PATCH de metadatos para que no envíe stock, unidad, fase ni visibilidad. Las fotos mantienen su recorrido y la operación de alta debe contemplar reintento y eventual conciliación de archivos externos.

Primero distribuir Flutter compatible con las RPC y con lectura de cero; desactivar operaciones de inventario para versiones anteriores con un requisito de versión respaldado por el servidor o una ventana de corte. Un control puramente visual no protege la base. Antes de activar reservas retirar permisos directos de C/U y proteger F/V según el contrato elegido. Auditar GRANT de tabla, columna, herencia y ejecución de RPC antiguas. Aceptar escrituras legadas sobre C una vez activadas las reservas permitiría sobrescribir el saldo. Las lecturas pueden conservar forma y tipos validados mientras el cliente se actualiza. Cuando el corte esté activo, una recuperación operacional debe pausar confirmaciones y conservar libro y compromisos; corregir hacia adelante.

## Agotamiento, visibilidad y unidades

El CHECK histórico `productos_cantidad_disponible_positiva` aparece en la captura. Confirmar su definición exacta, nulabilidad y escala de C en QA. Proponer permitir saldo físico cero con condición explícita de finitud y no negatividad, validando aparte cantidad positiva en los movimientos y las altas que realmente incorporan stock. La preventa puede tener cero físico y un pronóstico válido.

| Situación | Catálogo | Mis publicaciones |
| --- | --- | --- |
| Agotado y visible | Decisión de primera versión: excluir de listados comprables y mostrar «Agotado» en enlaces o conversaciones autorizadas. | Mostrar libre 0, compromisos y opción de reponer; conserva fotos, pedidos e historial. |
| Oculto por su propietario | Fuera del catálogo. | Estado reversible de visibilidad. |
| Retirado de ventas | Excluido aun con stock físico. | Mostrar decisión comercial y condición de reactivación autorizada. Si se necesita retiro duradero, modelarlo como motivo/estado separado de V. |
| Orgánico | Fuera de ventas con V=false. La oferta orgánica sigue su activación independiente. | Mostrar destino y cantidad; via oferta activa, exhibir nombre, foto, cantidad, unidad y zona aproximada sin precio ni datos exactos. |

Usar decimal en servidor. Propuesta inicial: como máximo dos decimales para kg/lb, coherente con los validadores locales de fase; enteros para unidad. Confirmar límite y escala contra el catálogo. Rechazar precisión excedida antes de un cast que redondee; redondear conversiones solo en presentación/estadísticas. Cada acuerdo conserva unidad y cantidad contractual; el límite inicial acepta reservas solo en la unidad canónica del producto. Bloquear cambios de unidad con movimientos físicos, reservas o pedidos vinculados. Antes de la apertura se permite corrección autorizada de un borrador sin compromisos. Para otra unidad, abrir publicación nueva o adoptar conversión auditada en una etapa posterior. Agregar kg y lb con factor decimal 0,45359237 kg/lb. Las unidades individuales se reportan aparte.

## Operaciones, bloqueos e idempotencia

1. La RPC de confirmación identifica al usuario por sesión, valida permisos y localiza el producto de la línea. En la primera versión el vínculo producto/línea queda fijo al solicitar.
2. Bloquea primero el producto con `FOR UPDATE`, luego pedido y línea, y relee sus vínculos. Para varios productos, bloquearlos por ID en orden estable antes de bloquear pedido y líneas. Ajustes, fases, cancelación y recepción respetan ese mismo orden.
3. Tras autorizar al actor sobre el pedido bloqueado, consulta la clave de operación. Si ya existe con el mismo actor, pedido y parámetros canónicos, devuelve el resultado previo aun si el pedido avanzó. Si los parámetros difieren, rechaza. Una misma línea admite una sola reserva de confirmación, aunque lleguen claves distintas.
4. Valida estado, propuesta vigente, destinatario, unidad acordada, cantidad positiva y disponibilidad. Una aceptación inicial es del propietario como destinatario. El comprador puede aceptar una contraoferta vigente emitida por el propietario, sin actuar en su nombre. Si el pedido ya está confirmado y no coincide con un reintento reconocido, se informa el estado vigente sin escribir.
5. Actualiza libre con condición `libre >= cantidad`, registra movimiento, condiciones definitivas, evento, estado confirmado y clave idempotente en la misma transacción. Inserta el aviso persistente en esa transacción y ejecuta push tras confirmación mediante un mecanismo deduplicado. Cualquier fallo revierte el conjunto.
6. Para preparar/despachar conservar reserva. Recepción confirma por línea y despacho, reduce solo la reserva y guarda acuse único. Cancelación clasifica el pendiente en recuperable y pérdida, con validación de contraparte o resolución autorizada. Ambos efectos se registran juntos. Incidencia abierta mantiene reserva. El ajuste manual y las fases afectan solo libre y respetan versión o estado esperado.

La fila del producto serializa pedidos que compiten por el último saldo. Acortar transacciones sin llamadas HTTP y aplicar el mismo orden a operaciones administrativas. Para conflictos transitorios de serialización o bloqueo, hacer reintentos acotados con la misma clave y demora aleatoria. Para saldo insuficiente o propuesta reemplazada, refrescar y pedir nueva decisión comercial. Nunca repetir el descuento después de un timeout sin la clave original. Registrar estado consultable para recuperación de red.

## Fases y cosecha

| Fase | Contrato de inventario propuesto |
| --- | --- |
| Preventa | Pronóstico aparte. Una intención o cupo proyectado futuro no reduce saldo físico. Primera versión mantiene propuestas condicionadas y reserva solo tras cosecha. Para cupos futuros usar registros separados por versión/lote con vencimiento y prioridad. |
| Venta directa | El ingreso de cosecha registra cantidad física real una vez. Si es inferior a la prevista, notificar y renegociar las propuestas excedentes. Aplicar prioridad acordada al convertir a reservas físicas; ninguna reserva puede superar libre. |
| Canales alternativos | Operar sobre libre. Una transición con reserva debe aplazarse en la primera versión. Para permitir destinos simultáneos después, separar lotes o saldos por destino y mantener el vínculo original de cada pedido. |
| Orgánico | Solo transferir libre positivo; no pasar una publicación agotada por defecto. Mantener las reservas y la trazabilidad comercial; aplazar el cambio global mientras haya entregas pendientes. |

## Incorporación de productos históricos

1. Inventariar por fase, unidad, visibilidad, saldo y presencia de pedidos o fases históricas. Detectar nulos, negativos, cantidades no finitas, fracciones de unidad, escalas excedidas, inconsistencias de fase, saldos con unidad desconocida y pedidos abiertos sin evidencia de qué cantidades ya se descontaron.
2. Clasificar preventa como estimación si el significado histórico está documentado. En venta física, usar el saldo disponible confirmado como apertura a fecha de corte. En orgánico, evitar reconstruirlo como saldo de venta: clasificarlo según significado validado, o dejarlo en revisión. Si se desconoce lo que representa C, no activar pedidos para esa fila.
3. Conciliar pedidos abiertos con evidencia comercial y con el propietario. Cuando el saldo histórico ya excluye un compromiso verificable, contabilizar apertura y compromiso de forma que el saldo libre final siga siendo el verificado; nunca descontar una segunda vez. Si la base del saldo es incierta, aplazar el producto hasta resolverla. Conservar pedidos cerrados e historial como legado, sin fabricar movimientos de venta, entrega o pérdida.
4. Durante el corte, bloquear escrituras por producto o por ventana, tomar instantánea y preservar procedencia/unidad/fecha. Registrar apertura mediante clave única por producto y versión de corte, conciliar conteos y sumas por unidad, y repetir la incorporación en QA para confirmar que es idempotente. Una apertura de cero usa un marcador de incorporación en lugar de un movimiento sin efecto.
5. Validar catálogo, Mis publicaciones y acceso al historial tras el corte. Conservar excepción y causa para cada fila no incorporada. Evitar activar mutaciones nuevas hasta cerrar discrepancias.

## Permisos

| Operación | Comprador | Productor | Administrador | Admin en modo productor |
| --- | --- | --- | --- | --- |
| Leer libre público / inventario detallado | Libre de publicación elegible; acuerdos propios | Público y propio; acuerdos como parte | Agregados según permiso; detalle solo autorizado | Igual que admin hasta habilitación comercial |
| Ajustar, cosechar, cambiar fase o visibilidad | Sin permiso sobre productos ajenos | Solo producto propio y con invariantes | Sin permiso comercial general | Solo propios con permiso real futuro de RF-ADM06.3 |
| Solicitar pedido | Producto ajeno elegible | Puede comprar producto ajeno | Sujeto a habilitación comercial | Mismas reglas cuando habilitado |
| Confirmar solicitud o contraoferta | Acepta como destinatario de contraoferta | Acepta su venta como propietario o contraoferta como comprador | Sin permiso por el solo cargo | Mismas reglas de participante cuando habilitado |
| Despacho / recepción | Recibe pedido propio | Despacha venta propia; recibe compra propia | Sin permiso por el solo cargo | Mismas reglas de participante cuando habilitado |
| Cancelación o pérdida comprometida | Participa en resolución autorizada | Participa como parte y registra pérdida libre propia | Mediación explícita, ajena a operaciones propias | Igual si ejerce mediación fuera de sus operaciones |

Las RPC y RLS deciden acceso mediante identidad de sesión, rol persistido, permisos explícitos y pertenencia al producto o pedido. La selección visual no altera identidad ni concede permisos. Prohibir la compra de productos propios mediante comparación de participantes y validar la relación también en operaciones sobre detalles y eventos. Mantener service_role fuera del cliente. La Etapa 02.2 no depende de habilitar admin comercial; si se incorpora después, probarlo en su alcance de RF-ADM06.3.

## Matriz de pruebas propuestas

**P** = PGlite para reglas SQL y transacciones simples en modelo local. **PG** = PostgreSQL real en QA Supabase para permisos instalados, comportamiento de PostgREST, bloqueos y sesiones independientes. **A** = Android para experiencia, red y compatibilidad de versiones. Todas pendientes. Las cantidades de las primeras cinco filas son secuenciales; las demás usan sus propios escenarios de prueba.

| Caso | Comprobación esperada | Entorno |
| --- | --- | --- |
| 1. Alta de 100 kg | Apertura única, libre 100, reservado 0. | P, PG, A |
| 2. Entrada de 20 kg | Libre 120, origen diferenciable de apertura. | P, PG, A |
| 3. Solicitud pendiente | Propuesta visible, libre 120 y reservado 0. | P, PG, A |
| 4. Confirmar 30 kg | Libre 90, reserva 30; propuesta y actualizaciones en una transacción. | P, PG, A |
| 5. Confirmar dos veces | Libre 90, reserva 30; reintento devuelve el resultado y claves distintas no duplican efecto. | P, PG, A |
| 6. Dos confirmaciones de 60 kg con 100 libres | Una confirma, otra recibe insuficiencia; saldo 40 y una reserva de 60. | PG con sesiones independientes |
| 7. Reserva de exactamente 100 kg | Libre 0, producto e historial presentes, nueva reserva denegada. | P, PG, A |
| 8. Negativo o valor inválido | Rechazar −1, exceso de saldo, fracciones en unidad y no finitos sin escrituras parciales. | P, PG, A |
| 9. Devolución completa | Con libre 70/reserva 30, recuperar 30 deja libre 100/reserva 0. | P, PG, A |
| 10. Devolución parcial | Recuperar 20 y perder 10 de esa reserva deja libre 90/reserva 0, con dos movimientos. | P, PG, A |
| 11. Pérdida reservada | Perder 5 de reserva de 30 deja 25 comprometidos y libre intacto; exige resolución trazable. | P, PG, A |
| 12. Entrega parcial | Recibir 12 de 30 deja 18 reservados, 12 entregados y libre intacto. | P, PG, A |
| 13. Entrega completa | Recibir los 18 restantes lleva reservado a 0 y entregado a 30, sin segundo descuento. | P, PG, A |
| 14. Cambio de unidad con reserva | Bloqueado incluso contra la RPC, acuerdo y stock conservados. | P, PG, A |
| 15. Transición con pedidos pendientes | Solicitud sin reserva se revalida por elegibilidad; con reserva, primera versión aplaza transición. Probar carrera contra confirmación. | P, PG, A |
| 16. Ajuste manual | Motivo obligatorio y delta solo sobre libre; versión desactualizada rechazada. | P, PG, A |
| 17. Inventario ajeno | Fallan RPC y escritura directa bajo sesión ajena, incluido admin sin permiso. | PG, A |
| 18. Incorporación | Saldo de corte idempotente, preventa separada, pedidos e historial previos conservados, inconsistencias aisladas. | P, PG con datos QA representativos |
| 19. Fallo intermedio y red | Un fallo forzado revierte movimiento, estado y saldo. Timeout y reintento devuelven la misma confirmación. | P, PG, A |
| 20. Clientes anteriores | PATCH legado queda bloqueado tras el corte, lectura compatible donde se mantenga y app nueva puede ajustar con motivo. | PG, A |

## Decisiones pendientes e implementación 02.2

Del catálogo de QA dependen el tipo físico, escala, nulabilidad y CHECK de C/U, PK/FK y estados de pedidos/detalles, si `cantidad_solicitada` representa además un acuerdo, restricciones de pago y entrega, índices aptos para idempotencia, predicados RLS y privilegios efectivos de tablas, columnas y rutinas. Inspeccionar triggers y reglas de alta, auditoría y eliminación, así como escritores que solo existan en el despliegue. La forma exacta de vincular evento, detalle y producto depende de esos resultados. Acordar además el criterio de prioridad ante déficit, alcance de retiro permanente, catálogo de motivos y política de unidad para legados.

1. Con autorización, obtener el inventario de metadatos en QA y reconciliarlo con la Etapa 01. Resolver diferencias y clasificar los casos de incorporación. No vincular el despliegue a RF-ADM06.3.1.
2. Diseñar y probar DDL reversible en el entorno QA, contrato de libro, apertura, saldos e idempotencia. Validar restricciones y permisos con datos sintéticos, incluido stock cero.
3. Adaptar repositorios Flutter, formularios, fases y lectores; probar ambos clientes y comprobar que los PATCH antiguos no pueden alterar saldo. Ensayar incorporación y corte sin activar reservas en paralelo a escritores legados.
4. Habilitar confirmación de una línea y reserva en QA al cerrar las rutas de escritura. Incorporar liberaciones, recepción y pérdidas de forma incremental. Validar concurrencia real y Android antes de proponer despliegue.

Esta etapa concluye en el diseño. La creación de tablas, migraciones, cambios de privilegios y modificaciones de Flutter quedan para una etapa autorizada.
