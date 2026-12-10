# Agro+ · Preparación de la Etapa 04 · Pedidos y reservas

Diseño previo a implementación. Se usan los [metadatos históricos de pedidos](conciliacion_inventario_etapa_02_2_1.md), el [diseño del libro](diseno_inventario_hibrido_etapa_03_2_1.md), la [matriz de estados](matriz_estados_negociacion.md) y los [contratos](contratos_integracion_inventario.md). Las columnas de pedidos proceden de una captura histórica parcial. El DDL, propietarios, rutinas y permisos efectivos del proyecto compartido siguen por confirmar con autorización.

## Esquema y contratos que deben verificarse

| Objeto | Evidencia disponible | Requisito antes del cambio |
| --- | --- | --- |
| `pedidos` | PK `id_pedido uuid` con default. `id_comprador`, `id_productor` e `id_ubicacion_entrega` son UUID anulables. `id_metodo_pago` es entero anulable. `monto_total numeric(10,2)` es obligatorio. `estado_pedido varchar(50)` admite nulo y tiene default. La captura no registra CHECK de estados, vínculo al chat ni fechas de creación o confirmación. | Confirmar PK, defaults, FK y reglas de nuevos pedidos. Los participantes de una confirmación deben venir del acuerdo y ser obligatorios en el nuevo flujo. Acordar fecha, estado explícito y referencia única al acuerdo. Verificar las FK hacia usuarios, ubicaciones y métodos de pago. Conservar la lectura de filas históricas. |
| `detalles_pedido` | PK UUID con default. `id_pedido` e `id_producto` anulables. `cantidad_solicitada`, `precio_unitario_congelado` y `subtotal` son `numeric(10,2)` obligatorios. La captura registra cascada desde pedido y carece de unidad acordada. | Primera versión con una línea por pedido. Guardar producto, cantidad y unidad del acuerdo. Asegurar precisión de cuatro decimales en precio y revisar rango, consistencia de cabecera/detalle y FK. Proteger cancelaciones mediante estados y asientos. |
| `negociaciones_comerciales` y `propuestas_comerciales` | El esquema local vincula chat, producto, comprador, productor y versión. Mantiene una propuesta aceptada por negociación, origen y condiciones versionadas. | Usar la versión aceptada como fuente de cantidad, unidad, USD, precio e importe. Verificar que siga siendo la versión acordada y que coincidan participantes y producto. Añadir relación duradera y única hacia el pedido. |
| `movimientos_inventario` y `productos` | El código local bloquea producto, vigila el saldo comercial incorporado y registra movimientos con clave única. El CHECK de unidad/escala y el guardia de proyección carecen de cantidad reservada. El destino orgánico conserva una excepción histórica en la columna de cantidad. | Diseñar libre y comprometido derivados del mismo libro. Adaptar guardias, historial V2 y recibos a reserva, liberación y entrega. Venta externa, ajustes y transiciones deben compartir el mismo bloqueo y verificación. |
| `chats_negociacion` y permisos | El chat vincula producto y comprador y controla participantes. El cliente actual lee pedidos. En la captura, ambas tablas tenían política SELECT con `private.can_access_order` y concesiones de tabla más amplias que la lectura. | Confirmar RLS/ACL, titulares, permisos por tabla y columna y operaciones indirectas. Revisar `TRUNCATE`, que carece de protección por fila. Restringir escrituras a una RPC autorizada y revisar triggers, cascadas y dependencias de consumidores. |

El precio acordado puede ser 2.1234 USD y el detalle histórico lo redondearía a dos decimales. Elegir una representación que conserve los cuatro decimales y el rango admisible antes de confirmar. Congelar los totales a dos decimales siguiendo el cálculo del acuerdo. Probar exactitud y límites, incluidas cantidades enteras en `unidad`, y mantener la moneda explícita.

Ubicación y pago deben provenir de datos y acciones autorizados del comprador. Acordar con David qué destino mínimo requiere la entrega y cuándo se solicita. Si pago o destino son obligatorios y faltan, bloquear la confirmación con una razón explícita. Si el flujo acordado permite diferirlos, preservar nulo según contrato. La captura histórica no acredita la obligatoriedad de esos campos ni la semántica de sus defaults.

## Confirmación propuesta

1. Un participante autorizado solicita confirmar mediante ID de acuerdo, ID de versión aceptada, UUID de operación y datos reales exigidos por el flujo. Definir con el equipo quién confirma y en qué orden. Para preventa aceptada, acordar si se exige una propuesta nueva en venta directa o una reconfirmación explícita después de cosecha. La cantidad proyectada queda fuera de la reserva física.
2. Autorizar, asociar el UUID al actor y sus argumentos, y bloquear el producto según el orden que usa el libro antes de bloquear acuerdo y versión. Congelar un orden común para confirmaciones, ventas, cancelaciones, entregas y cambios de fase. Si existe un recibo autorizado para la clave, devolverlo. Si otra clave ya convirtió el acuerdo, recuperar el pedido vinculado. Reutilizar una clave con argumentos incompatibles debe rechazarse.
3. Verificar fase comercial efectiva, unidad, titular, visibilidad aplicable, incorporación, cantidad libre y estado del acuerdo. Si cambió el catálogo, conservar el precio pactado. Si el producto deja de admitir la operación, conservar el acuerdo con una causa explícita. Confirmar pedido, detalle, relación única, asiento de reserva, proyección y recibo en un solo commit. Un fallo revierte todo el conjunto.
4. La reserva transfiere cantidad de libre a comprometido. Liberar devuelve cantidad elegible a libre, y la entrega consume la existencia comprometida. Cancelación y devolución generan transiciones auditadas e idempotentes. Antes de un cambio de fase, resolver compromisos pendientes. El destino orgánico sigue separado de la oferta pública orgánica.
5. Entregar al módulo de David una proyección de pedidos confirmados y eventos autorizados por participante. Incluir `id_pedido`, producto, cantidad/unidad, estado, destino autorizado e ID de evento. Los acuerdos sin confirmar y los asientos de venta externa quedan fuera del seguimiento.

### Subetapas propuestas

| Etapa | Alcance y criterio de salida |
| --- | --- |
| 04.1 · Inspección y contrato | Verificar DDL, ACL, políticas, triggers y consumidores. Acordar estados, obligatoriedad de pago y destino y semántica de preventa. Resolver precisión y vínculo único antes de preparar SQL. |
| 04.2 · Base transaccional local | Implementar posteriormente confirmador, libro y recibo. Probar falla parcial, reintento, doble confirmación, saldo insuficiente y competencia con venta externa. |
| 04.3 · Ciclo de pedido y entrega | Acordar y probar liberación, cancelación, despacho y entrega. Coordinar la proyección autorizada con David y proteger compromisos en transiciones de fase. |
| 04.4 · Cliente y QA | Integrar confirmación explícita y recuperación persistente. Validar PostgREST, Android físico, alcance de roles, APK anteriores y reversión. Autorizar despliegue aparte. |

### Criterios de aceptación

- Dos claves o sesiones para una versión aceptada producen un solo pedido y una sola reserva. El UUID original recupera el ID y las condiciones confirmadas.
- Acuerdos que compiten por stock, ventas externas, correcciones y cambios de fase se serializan bajo el bloqueo del producto. El saldo libre queda no negativo y se conserva el compromiso restante.
- Se preservan precio de cuatro decimales, total, moneda, cantidad y unidad. Una confirmación sin destino o pago exigidos se rechaza sin escrituras parciales.
- Fallas, conflictos y cortes de red dejan acuerdo e inventario coherentes. Después de un commit incierto, el cliente puede recuperar el recibo por UUID con autorización.
- Cancelar o liberar dos veces no duplica la restitución. La fase orgánica no oculta una reserva pendiente. Terceros, anónimos y administradores sin permiso carecen de escritura y de lectura de destinos privados.
- Catálogo y chat conservan sus recorridos. Cada paso distingue acuerdo, pedido confirmado y entrega.

La Etapa 03.4 termina antes de implementar cualquiera de estas operaciones.

## Validación local de PED-01.2

Implementación en `feature/products-crud`, HEAD `2be2a6a`. El [ensayo reproducible](pruebas_ped01_local.cjs) usa una base sintética nueva por ejecución, el arnés de CHAT-03 y PostgreSQL nativo 17.12 en loopback. Ejecuta los SQL existentes de NEG-01 y COMP-01 antes de la migración y crea acuerdos de ambos orígenes mediante las RPC públicas para probar la conversión. El clúster es desechable y se inicializó sin credenciales remotas ni Docker.

| Validación | Resultado local |
| --- | --- |
| NEG-01 y COMP-01 | Aprobados los SQL de regresión y la conversión de ambos orígenes. Precio NEG-01 de 3.1234 y subtotal de 6.25. Compra COMP-01 de 12.50, con pago y ubicación nulos. |
| Históricos y reintentos | Aprobados. Se preservó un pedido antiguo de dos líneas sin datos inventados. La misma clave devolvió el recibo original incluso después de vencer el permiso. Otra clave reutilizó el pedido. Una clave reutilizada con otra versión dio conflicto. |
| Inventario y protección | Aprobados. Descuento exacto, saldo comprometido, reserva vinculada, sobrecapacidad de una entrada, rechazo de saldo insuficiente, de producto oculto u orgánico y de producto sin apertura. Bloqueados los cambios incompatibles y el borrado. La ocultación conservó la lectura del pedido para los participantes. |
| Autorización | Aprobadas la denegación a comprador y tercero, las escrituras directas prohibidas y la reversión del DDL ante un privilegio de columna alcanzable por `SET ROLE`. La confirmación empezó cerrada. |
| Fallo tardío | Aprobado. Un trigger sintético falló al insertar el recibo, tras las escrituras del pedido, detalle, reserva, movimiento, saldo y señal. Una nueva conexión observó la misma foto de datos que antes del intento. La secuencia de identidad puede consumir valores en intentos revertidos. |
| Concurrencia | Aprobada en sesiones PostgreSQL distintas. Una confirmación bloqueó otra confirmación. Una venta externa bloqueó una confirmación. En ambos casos se observó el bloqueo con `pg_blocking_pids`, la primera operación confirmó y la segunda recibió el rechazo por saldo tras continuar. |
| Historial y Flutter | Aprobados la consulta de saldo, el filtro V2 de reserva, la exclusión del identificador privado y el error de actualización V1. El análisis Dart del modelo de historial terminó sin incidencias. Las 24 pruebas Flutter de historial y ventas externas pasaron con `--no-pub --no-test-assets`. |

Repetir en un clúster local desechable y con los permisos de instalación del fixture. Sustituir `PUERTO_LOCAL` por el puerto de ese clúster.

```powershell
node agents/pruebas_ped01_local.cjs 'C:/Program Files/PostgreSQL/17/bin/psql.exe' PUERTO_LOCAL postgres
```

### Contraste de permisos y de la inspección

El consumidor Flutter identificado en este checkout, `ProfileOrdersRepository.listMine`, usa SELECT y el embebido de detalles. Las RPC comerciales revisadas antes de PED-01.2 escriben acuerdos, recibos y señales, y la venta externa escribe inventario. La migración conserva las políticas históricas y añade reglas de participante para los pedidos canónicos. Revoca escrituras de tabla y columna, además de `TRIGGER`, `REFERENCES`, `MAINTAIN` y `TRUNCATE`. La instalación aborta ante concesiones efectivas incompatibles por herencia o `SET ROLE`.

La captura histórica de [metadatos de pedidos](inspeccion_inventario_pedidos_etapa_01_resultados.csv) registra ACL amplias, RLS y la cascada histórica del detalle. Las referencias restrictivas de las reservas y recibos protegen los pedidos canónicos frente a borrado. La [captura complementaria del 04/12](inspeccion_inventario_complementaria_resultados.csv) registra para `private.can_access_order(uuid)` la huella de definición `c0cd31f385c66becb7c075041caa576e` y la huella de cuerpo normalizado `42909a310744843c499208422da232cd`. La definición facilitada posteriormente ya está incorporada literalmente al [ensayo local](pruebas_ped01_local.cjs). Véase el contraste de huellas en el cierre de PED-01.3.

### Pendientes registrados al cerrar PED-01.2

- Definir las transiciones autorizadas de cancelación, liberación, entrega y pérdida reservada con el mismo orden de bloqueos y una clave por actor. Probar la resolución de reservas tras el vencimiento del permiso de confirmación.
- Contrastar catálogo, consumidores externos y ACL con la exportación de Supabase del 09/12. Verificar la consulta embebida de PostgREST y la señal con sesiones reales de ambos participantes antes del piloto.
- Validar APK instalados y Android físico. La base local usa una proyección sintética de Auth y una tabla de productos que admite precio publicado de cuatro decimales para ejecutar la regresión existente de COMP-01. La precisión de ese precio en el catálogo real queda sujeta al esquema desplegado. PED-01.2 amplía la precisión del detalle congelado.
- Mantener vacío el permiso de confirmación hasta cerrar PED-01.3. Supabase continúa en el estado anterior a esta implementación local.

## Validación local de PED-01.3

La [migración incremental](../supabase/migrations/20261209000002_resolucion_reservas.sql) implementa la [matriz de estados](matriz_estados_pedidos_reservas.md) y enlaza cada resolución del inventario a su evento de pedido. La RPC `agro_operar_pedido(p_pedido, p_accion, p_revision, p_clave, p_motivo, p_categoria, p_recuperada, p_perdida)` recibe los últimos cuatro argumentos según la acción. Un confirmado inicial se opera con revisión cero. Cada evento incrementa la revisión. El recibo incluye pedido, evento, estado, revisión y comprometido restante.

Se reutiliza la clave original y los mismos argumentos para recuperar el recibo tras una respuesta incierta. Un nuevo intento contra una revisión anterior devuelve `40001`. El cliente debe releer el estado antes de decidir una operación distinta. Cada cambio incrementa la señal canónica de la conversación dentro de la transacción.

| Ensayo | Resultado |
| --- | --- |
| PostgreSQL nativo 17.12 y datos sintéticos | Pasaron las regresiones NEG-01 y COMP-01, conservación de históricos, permisos por participante y denegación de escrituras directas. |
| Entrega e incidencias | Recepción completa sin doble descuento, incidencia sin cambios de stock, reanudación a la etapa guardada, duplicados e intentos inválidos rechazados. La resolución funcionó con el piloto vencido. |
| Cancelaciones | Recuperación completa antes del despacho, autorización del comprador tras despacho, liberación y pérdida parciales, pérdida total y bloqueo de resoluciones superiores o fraccionarias para unidad entera. El remanente pendiente mantuvo las protecciones del producto. |
| Concurrencia y capacidad | Dos sesiones se bloquearon al conciliar la misma revisión. Se observaron también bloqueos frente a entrada, ajuste positivo y venta externa. La corrección externa que habría ocupado la capacidad de restitución fue rechazada y la reserva pudo liberarse después. |
| Atomicidad | El fallo inducido al emitir la señal revirtió evento, estado, movimiento, saldo y recibo. El reintento posterior cerró el pedido. Se comprobó la igualdad entre reserva original y suma de entregado, perdido, liberado y comprometido. |
| Historial | V2 conserva los tipos y oculta los identificadores privados. Pasaron 25 pruebas Flutter de historial y ventas externas con `--no-pub --no-test-assets`, incluida la distinción entre liberación, entrega y pérdida sobre reserva. El análisis Dart del archivo de pruebas terminó sin incidencias. |

Repetir en un clúster PostgreSQL local desechable. Sustituir `PUERTO_LOCAL` por su puerto.

```powershell
node agents/pruebas_ped013_local.cjs 'C:/Program Files/PostgreSQL/17/bin/psql.exe' PUERTO_LOCAL postgres
```

### Pendientes de integración

- Integrar en Chat y Mis pedidos la lectura de estado y revisión bajo RLS, el contrato de acciones por participante y la recuperación persistente del recibo. La auditoría de eventos queda privada hasta definir su proyección autorizada. Probar PostgREST, Realtime, los APK existentes y Android físico con ambos participantes.
- Coordinar con David la integración de mapas, fotografías, rutas y notificaciones específicas. La confirmación real requiere autorización de despliegue y permanece cerrada.

### Conciliación de la función de lectura

Se recibió la definición de `private.can_access_order(uuid)` identificada como auténtica y la huella de definición reportada en Supabase para el 09/12/2026, `c0cd31f385c66becb7c075041caa576e`. El SQL recibido se instaló literalmente en el entorno de pruebas. PostgreSQL 17.12 produjo `fde94bb1155a0d5622fdee55db446318` para `md5(pg_get_functiondef(oid))` y `4376fc3a09e5961b7529954c49511485` para el MD5 del cuerpo normalizado. El ensayo verifica esas huellas locales antes y después de las migraciones. La diferencia textual con la captura queda registrada para el próximo contraste de despliegue.

El comprador y el productor leyeron la cabecera y el detalle canónico incluso con producto oculto. Se verificó también la lectura del histórico de dos líneas y el aislamiento frente a terceros y administrador. La función se conserva en las migraciones y se usa para lectura. `agro_confirmar_pedido` y `agro_operar_pedido` aplican por separado los permisos del responsable, la revisión y el estado. Un comprador con lectura del pedido no puede prepararlo y un productor con lectura no puede confirmar su recepción.

## Integración con Chat en PED-01.4

Las tarjetas canónicas de NEG-01 y COMP-01 muestran el pedido dentro del acuerdo aceptado. Las propuestas anteriores conservan sus condiciones. `AGRO_PED01_ENABLED` controla la integración Flutter y queda apagado por defecto. La autorización de una confirmación nueva sigue en el servidor. Una reserva existente puede resolverse con la publicación oculta o con el permiso de confirmación vencido.

| RPC | Contrato |
| --- | --- |
| `agro_consultar_pedido_acuerdo(p_negociacion)` | Para ambos participantes devuelve el estado del acuerdo o el pedido con revisión, etapa alcanzada, condiciones históricas, cantidades de la reserva, eventos y acciones calculadas para el actor. El stock de confirmación y la estimación se devuelven solo al productor elegible. |
| `agro_consultar_recibo_pedido(p_negociacion, p_clave)` | Devuelve el recibo del actor y acuerdo, o `estado_recibo=ausente`. El mismo resultado de ausencia protege claves ajenas. |
| `agro_confirmar_pedido(p_negociacion, p_propuesta, p_version, p_clave)` | Escritor existente de PED-01.2. Revalida inventario, acuerdo y permiso al guardar. |
| `agro_operar_pedido(p_pedido, p_accion, p_revision, p_clave, …)` | Escritor existente de PED-01.3. El diálogo usa la revisión que el usuario examinó. Recuperación apta y pérdida confirmada invocan `conciliar_cancelacion` con su cantidad y motivo. |

El repositorio guarda la clave, el nombre de la RPC y sus argumentos por cuenta y acuerdo antes del envío. Al abrir la tarjeta consulta el recibo. La escritura se reenvía solo por una acción explícita y conserva la misma clave. Se relee el acuerdo al recibir `neg01_actualizaciones`, al reconectar o mediante «Actualizar pedido». Los eventos se presentan con el formateador de Ecuador continental. La consulta manual funciona como recuperación si la señal se pierde.

La [migración incremental de lectura](../supabase/migrations/20261209000003_pedidos_lectura_chat.sql) conserva `private.can_access_order(uuid)` y mantiene las tablas privadas fuera del cliente. El [ensayo PostgreSQL](pruebas_ped014_local.cjs) pasó en PostgreSQL nativo 17.12 para ambos orígenes, privacidad, ocultación, piloto vencido y cancelación parcial. En Flutter pasaron 13 pruebas focalizadas con `--no-pub --no-test-assets`, incluida la recuperación de la misma clave al recrear el repositorio. Con `AGRO_UNIFIED_CHAT_ENABLED=true` pasaron las cuatro pruebas de chat unificado, incluidas las dos omitidas en la primera ejecución. `flutter analyze` terminó sin incidencias en el módulo de chat y la prueba nueva.

La entrada desde Mis pedidos se desarrolla en PED-01.5. Antes de habilitar pedidos reales queda validar PostgREST, Realtime con dos dispositivos y Android físico contra el entorno autorizado. La consulta del chat carga el historial del pedido completo.

## Integración con Mis pedidos en PED-01.5

Con `AGRO_PED01_ENABLED` apagado se conserva el lector histórico. Con el indicador activo, productores ven Mis ventas y Mis compras. Compradores ven Mis compras. La pertenencia al conjunto se verifica en PostgreSQL por el identificador persistido de comprador o productor y la RLS de las tablas existentes.

La RPC [`agro_listar_mis_pedidos`](../supabase/migrations/20261209000004_mis_pedidos.sql) recibe participación, estado, búsqueda y un cursor de fecha de confirmación e identificador. Devuelve hasta 20 filas por defecto, el indicador de página siguiente y los cinco contadores sobre el conjunto autorizado de la sección antes de filtrar o paginar. Los grupos de estado se cuentan por separado. Los pedidos con fecha se ordenan de más reciente a más antiguo y los históricos sin fecha siguen después, con orden estable por identificador. Los datos históricos ausentes se mantienen nulos. Las fotos se consultan con los permisos del catálogo y son opcionales.

El detalle canónico usa el mismo componente que Chat, las dos lecturas de PED-01.4 y `agro_operar_pedido`. La clave pendiente sigue vinculada a cuenta y acuerdo en ambos recorridos. El listado y el detalle reconsultan mediante la señal del chat, actualización manual y al volver de la conversación o reanudar la aplicación. Los eventos del detalle se muestran en orden cronológico. La navegación usa el identificador de conversación persistido.

El [ensayo nativo](pruebas_ped015_local.cjs) valida en PostgreSQL 17.12 el aislamiento por participante, la continuidad entre páginas, los contadores completos, los históricos y la resolución de un pedido con producto oculto y permiso de confirmación vencido. Se verificó que `private.can_access_order(uuid)` conserva su definición local al aplicar la cadena completa de migraciones de esta etapa.

Pasaron 36 pruebas Flutter focalizadas de Mis pedidos, Chat, COMP-01, historial y ventas externas con `--no-pub --no-test-assets`. Al recompilar con `AGRO_PED01_ENABLED=true` pasaron las cuatro pruebas de Mis pedidos. La primera ejecución detectó que el ensayo intentaba pulsar controles fuera de la vista tras desplazar la pantalla. La prueba corregida verifica ambos desplazamientos horizontales, cambia de sección y carga la página siguiente. El análisis focalizado de los siete archivos Dart terminó sin incidencias.

Para PED-01.6 queda validar PostgREST y Realtime en un entorno autorizado, comprobar Chat y Mis pedidos en dos dispositivos físicos, ensayar cierre de la aplicación durante una escritura y revisar la experiencia con datos e historiales reales. La confirmación de pedidos reales continúa cerrada.

## Validación integral y preparación en PED-01.6

### Orden y revisión del lote

| Orden | Migración | Requisito principal |
| --- | --- | --- |
| 1 | `20261209000001_pedidos_reservas.sql` | Pedidos y detalles históricos con RLS, inventario y ventas externas con historial V2, chat canónico, señal NEG-01 y COMP-01 canónico. Requiere PostgreSQL 17 para las comprobaciones de `MAINTAIN`. Conserva los pedidos previos y amplía el precio del detalle. |
| 2 | `20261209000002_resolucion_reservas.sql` | Reservas y recibos de la primera migración. Agrega eventos por revisión, garantiza una sola recepción y mantiene la capacidad del libre para futuras recuperaciones. |
| 3 | `20261209000003_pedidos_lectura_chat.sql` | Proyecta los pedidos, acciones y recibos generados por las dos primeras. Usa participantes persistidos y limita el recibo al actor que lo creó. |
| 4 | `20261209000004_mis_pedidos.sql` | Lista con los permisos del invocador. Conserva RLS de pedidos, detalles y catálogo, con los contadores antes de aplicar filtros y paginar. |

La base previa debe corresponder al inventario y las ventas externas con sus controles de servidor, y a Chat unificado, NEG-01 canónico y COMP-01 canónico. La negociación histórica C1 y la compra histórica C3 pertenecen a otro contrato. Comparar las firmas y restricciones, no solo el número de versiones registradas. La ausencia de fotos autorizadas es compatible con la lectura del pedido.

Confirmar y resolver comparten el bloqueo de la clave por actor y luego el del producto y la negociación. Resolver continúa con pedido y reserva. Los escritores del inventario y ventas externas bloquean primero el producto. La reserva, el pedido, el evento, el recibo y la señal se guardan en la misma transacción que sus cambios de stock. Los tipos de resolución conservan la continuidad del saldo libre. El piloto nace vacío y `agro_operar_pedido` determina acceso y transiciones sin consultar el vencimiento de confirmación.

### Inspección, preparación y comprobación

1. Cuando se autorice la inspección, ejecutar el complemento de [solo lectura](inspeccion_pre_despliegue_ped01.sql) junto con la [inspección de inventario y pedidos](inspeccion_inventario_pedidos_etapa_01.sql). Revisar propietarios, firmas, tipos, RLS, privilegios heredados, Realtime y ausencia de versiones parciales. Conservar la salida y cotejar la huella desplegada de `private.can_access_order(uuid)` con la evidencia disponible. La diferencia de huellas del SQL pegado y la inspección quedó registrada en esta misma guía.
2. Generar el lote fuera de la conexión SQL con `node agents/lotes_despliegue_qa_03.cjs ped01` para el ensayo. Para preparar el artefacto de una instalación futura y autorizada, `node agents/lotes_despliegue_qa_03.cjs ped01 --emitir-commit` emite el SQL revisable. El generador extrae únicamente el `BEGIN` y el `COMMIT` exteriores de cada fuente y conserva los cuerpos. Incluye las huellas SHA-256 y ejecuta las verificaciones antes del único cierre. Evitar pegar las cuatro migraciones originales dentro de otro `BEGIN`, pues sus `COMMIT` independientes romperían la atomicidad.
3. Efectuar cualquier instalación futura en una ventana aprobada, con respaldo verificado y sin operaciones comerciales simultáneas. La ampliación de escala y las restricciones requieren bloqueos de DDL. Si el cliente devuelve un error, conservarlo y verificar el estado desde otra conexión. El lote aplicado manualmente no registra versiones en Supabase. Conciliar las cuatro versiones con el equipo y evitar volver a ejecutar una migración ya aplicada.
4. En una conexión nueva y de solo lectura, ejecutar [verificación posterior](verificacion_despliegue_ped01.sql). Comparar su huella de lectura con la salida previa y constatar piloto vacío, garantías de inventario y conversión, permisos efectivos y publicación de la señal. El resultado emitido dentro del lote solo prueba el estado anterior al cierre.

### Piloto preparado y ejecución Android

La [plantilla de autorización](piloto_confirmacion_ped01.sql) viene con ambos UUID vacíos y termina en `ROLLBACK`. Para un piloto posterior aprobado, el propietario fija un productor y un producto en Venta directa, con apertura, saldo libre positivo y unidad conciliada. La plantilla limita la ventana a entre 1 y 120 minutos y rechaza una autorización vigente adicional. Tratar su activación como un cambio separado del despliegue. Las reservas abiertas se conservan y siguen resolviéndose tras el vencimiento.

Desde la carpeta `Agro`, iniciar cada dispositivo en su terminal cuando exista un entorno Android autorizado y configurado. Estos comandos solo preparan la compilación de prueba.

```powershell
$indicadoresPed01 = @(
  '--dart-define=AGRO_UNIFIED_CHAT_ENABLED=true'
  '--dart-define=AGRO_INVENTORY_ENABLED=true'
  '--dart-define=AGRO_EXTERNAL_SALES_ENABLED=true'
  '--dart-define=AGRO_NEG01_ENABLED=true'
  '--dart-define=AGRO_COMP01_ENABLED=true'
  '--dart-define=AGRO_PED01_ENABLED=true'
  '--dart-define=AGRO_COMMERCIAL_NEGOTIATION_ENABLED=false'
)
flutter run -d 28cfed8e @indicadoresPed01
flutter run -d 105d60eb0506 @indicadoresPed01
```

| Prueba en Android | Evidencia esperada |
| --- | --- |
| Compra directa y negociación aceptada | Desde la cuenta productora, confirmar un pedido por origen. Comparar saldo anterior, cantidad reservada y saldo posterior. En ambos teléfonos debe aparecer un solo pedido por acuerdo, en Chat y en Mis pedidos. |
| Preparación, despacho y recepción | El productor prepara y despacha. El comprador confirma recepción. Ambas pantallas muestran la misma revisión y el saldo libre permanece después de consumir la reserva. |
| Incidencia y cancelación | Reportar y reanudar. Solicitar cancelación tras despacho, autorizarla con el comprador y registrar recuperación parcial y pérdida confirmada. Confirmar que la parte sin destino permanece comprometida y que solo la recuperación apta vuelve al libre. |
| Saldo insuficiente y permiso vencido | Preparar acuerdos que compitan por el mismo saldo. Confirmar solo el que se pueda reservar y verificar la actualización del otro. Con el permiso vencido, probar el rechazo de confirmación nueva y resolver un pedido previo. |
| Corte durante una escritura | Cerrar la aplicación durante el envío y reabrir desde Chat o Mis pedidos. Consultar el recibo y usar el mismo intento si se requiere reintento. Comprobar una sola reserva o transición. |
| Aislamiento y regresión | Con una tercera cuenta, verificar que pedido, eventos y recibo queden inaccesibles. Revisar chat, catálogo, Mis publicaciones, inventario, venta externa y lectura de históricos. |

### Resultados locales

- PostgreSQL 17.12 nativo en loopback. Pasaron los cuatro ensayos de PED-01.2 a PED-01.5 en bases sintéticas nuevas, incluyendo los escritores de NEG-01, COMP-01, inventario y ventas externas, los conflictos concurrentes, los históricos y la resolución después del vencimiento.
- Pasó el [ensayo reversible](ensayo_reversible_ped01_local.cjs). El lote completo pasó la verificación con el piloto vacío antes de revertirse. Se comprobó desde sesiones nuevas que un rollback normal y un fallo inducido después del último DDL dejan iguales filas, ACL, precisión y definiciones previas. La plantilla rechazó parámetros vacíos y la autorización sintética de una pareja se revirtió. El primer ensayo de fallo tardío produjo `42601` porque el reemplazo JavaScript redujo el delimitador SQL `$$`. Se corrigió el reemplazo del arnés y se repitió hasta comprobar el error controlado `P9016`.
- `flutter analyze --no-pub` terminó sin incidencias y la suite completa pasó 370 pruebas con la configuración por defecto. Dos pruebas se omitieron por el indicador del chat unificado. Al compilar ese archivo con `AGRO_UNIFIED_CHAT_ENABLED=true`, pasaron sus cuatro pruebas, incluidas las dos omitidas. Se usó una copia temporal del código y de los recursos gráficos con la entrada del archivo de configuración retirada solo del manifiesto de prueba.
- La inspección detectó dependencias ausentes en una base local vacía y aprobó el esquema sintético completo. El estado del catálogo de Supabase, la entrega Realtime entre teléfonos y la recuperación con cierre de proceso Android quedan pendientes de un entorno autorizado. No se modificaron las cuatro migraciones ni el código de aplicación para esta etapa.

## Compatibilidad final en PED-01.7

Revisión del 10/12/2026. `feature/products-crud` quedó en `2be2a6a`. El fetch actualizó `origin/main` y `origin/feature/jhonatan-auth` a `6af2677`. Las cinco migraciones se leyeron con `git show` y son idénticas entre ambas referencias. El resultado es una revisión estática de compatibilidad con PED-01, apoyada en la inspección informada y en la evidencia archivada por el equipo.

| Migración | Resultado | Motivo |
| --- | --- | --- |
| `20261210035127_indices_consultas_frecuentes` | Compatible | Añade dos índices sobre `solicitudes_contacto(id_destinatario, created_at)` y `productos_favoritos(id_producto)`. Los nombres, columnas y tablas indexadas no coinciden con los objetos que crea PED-01. La conciliación archivada registra ambos índices válidos y listos. |
| `20261210002458_limitar_consultas_openrouteservice` | Compatible | `calculate-route` valida la sesión y usa `service_role` para llamar a `ors01_reservar_consulta`. La RPC escribe en `private.ors01_consumo_usuario`. La evidencia archivada identifica la versión 9 de la Edge y JWT activo. |
| `20261210001320_avisos_comerciales_y_navegacion` | Compatible | El trigger `chat06_aviso_comercial` escucha inserciones en `private.eventos_negociacion` e inserta avisos en `public.alertas_notificaciones`. La navegación resuelve el acuerdo para sus participantes. PED-01 escribe eventos y recibos de pedido separados y actualiza la señal de Realtime. |
| `20261210001317_reintentos_push_por_dispositivo` | Compatible | `send-push` usa lecturas REST y RPC autorizadas, sin escrituras directas sobre tablas protegidas por PED-01. Los reintentos se reservan y finalizan en `private.chat05_entregas_v2` por evento, referencia y dispositivo. La evidencia archivada identifica la versión 14 de la Edge y JWT activo. |
| `20261210000100_revocar_truncate_roles_aplicacion` | Compatible | Retira solo `TRUNCATE` de `anon` y `authenticated` en alternativas, lecturas, fotos, perfiles de contacto y favoritos. Complementa el alcance de PED-01 y conserva `SELECT` y las políticas de las fotos del pedido. Su cabecera de propuesta quedó del estado previo al despliegue. La conciliación y la verificación archivadas registran la aplicación. |

Los avisos de contactos y mensajes tienen sus propios triggers. El cambio de `neg01_actualizaciones` alimenta la invalidación del cliente por Realtime y, en el código revisado, carece de trigger de aviso o llamada a `send-push`. Las RPC de PED-01 tampoco insertan en `private.eventos_negociacion` ni llaman a la Edge. Por eso confirmar o resolver un pedido no genera un aviso comercial incorrecto ni duplica los avisos del acuerdo. Esta revisión no acredita la configuración de webhooks externos que no consta en Git.

La lista de nombres y versiones de `origin/main:supabase/migrations` coincide con las 42 filas de `origin/main:supabase/conciliacion/historial_migraciones.json`. Las cinco versiones figuran aplicadas y ninguna es PED-01. Seis versiones antiguas de inventario y ventas están representadas por marcadores en `origin/main`, porque el historial archivado indica `statements=NULL`. El checkout de trabajo conserva SQL diferente para sus ensayos locales. Esa diferencia de fuentes no prueba una diferencia en el esquema desplegado. Los dos CHECK del libro y los contratos de saldo e historial observados en la captura no muestran un bloqueo atribuible a las cinco migraciones.

`origin/main` incorpora `commercial_push.dart` e invoca push después de escrituras confirmadas de NEG-01 y COMP-01. `feature/products-crud` todavía no incluye esa integración. Un APK de esta rama sigue pudiendo producir el aviso persistente por el trigger de Supabase, pero no solicita ese push comercial desde Flutter. Comprobar la entrega física y las suscripciones del despliegue antes de dar por terminada la validación Android. No fue necesario repetir los ensayos SQL o Flutter ni cambiar código de aplicación.
