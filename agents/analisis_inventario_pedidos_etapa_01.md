# AGRO+ · Etapa 01 · Inventario, pedidos y entregas

## Estado y fuentes

Revisión del 3 de diciembre de 2026 en `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`, rama `feature/products-crud`, HEAD `7dd87d349a19c6c143c8b36a5a5f1ee5b77a386c`, alineada con su referencia remota local. El estado inicial tenía cambios rastreados y archivos nuevos de administración, seguridad de perfiles, productos, chat, rutas, migraciones, pruebas y respaldos. Se preservaron, incluidos los archivos de RF-ADM06.3.1 pendientes de QA independiente.

Se revisaron los módulos Flutter, migraciones, documentación en `agents/` y la [guía técnica](../docs/GUIA_COMPLETA_PROYECTO_AGRO_PLUS.md). La búsqueda en el espacio del proyecto no encontró el PDF de formalización. Los marcadores históricos `20261030210826` y `20261030211840` documentan su registro, pero el SQL de origen no está en el repositorio. La [captura histórica](inspeccion_admin_etapa_06_1_resultados.csv) de PostgreSQL 17.11 aporta FK, huellas de CHECK, políticas, ACL, triggers y Realtime. Sus datos representan el momento de captura. Los tipos y predicados históricos completos se deben verificar mediante el [guion dirigido](inspeccion_inventario_pedidos_etapa_01.sql), preparado para una ejecución autorizada antes de implementar.

## Arquitectura, funcionalidades y archivos candidatos

| Área | Archivos y comportamiento local | Reutilización futura |
| --- | --- | --- |
| Productos | En `lib/features/products/`: `product_{create,edit,detail}_view.dart`, `products_catalog_view.dart`, `products_viewmodel.dart`, `products_repository.dart`, `product_service.dart`, modelos de producto, unidad y cantidad. Alta, fotografías, edición, fases, visibilidad, eliminación protegida. | Mantener MVVM y componentes visuales. Agregar saldo y acciones; migrar escritores de cantidad al contrato transaccional. |
| Chat | En `lib/features/chat/`: `chat_repository.dart`, `contact_requests_repository.dart`, `chat_typing_service.dart`, `chat_list_view.dart`, `chat_room_view.dart`, `contact_requests_view.dart`. | Reutilizar chat, contactos, participantes y timeline. Añadir proyección autorizada de eventos de pedidos. |
| Perfil | En `lib/features/profile/`: `profile_orders_repository.dart`, `profile_order.dart`, `profile_orders_view.dart`, repositorio y vista de notificaciones; accesos en `account_navigation_drawer.dart`. | Evolucionar Mis pedidos de consulta de cabeceras y líneas a lista y detalle por participante; reutilizar avisos y navegación. |
| Integración | `app_router.dart`, `app.dart`, `main_navigation_view.dart`, servicio push y función `send-push`. | Resolver enlaces profundos con sesión y permisos, e invalidar vistas al recibir cambios. |
| Mapa y administración | `public_location_repository.dart`, `map_view.dart`, `route_preview_repository.dart`, módulo `admin`. | Reutilizar zona pública para agregados, UI de mapa para una eventual vista privada y patrones de administración para RF-ADM05. |

El historial atribuye a Deyller integración de mapa/chat (`4493f3c`, `0ea1127`, `f6720d4`, `4441390`, `edf418a`), notificaciones/clima (`f51dc44`) y rutas/CI (`f8fd0a9`, `297384c`, presentes como cambios locales). La previsualización de ruta y la zona voluntaria no representan seguimiento de pedidos. Auth, splash, navegación, favoritos, clima y perfiles son dependencias o contexto, sin necesidad de un CRUD comercial propio.

## Inventario del esquema

Tipos «cliente» son representaciones Dart. Los ID operativos y FK se distinguen de PK físicas, cuya definición histórica debe verificarse cuando falte DDL. El anexo registra políticas, ACL de tabla, restricciones y triggers disponibles en la captura. Una ACL favorable requiere además que la operación satisfaga RLS.

| Tabla | Columnas, tipos y restricciones verificables | Operaciones, seguridad y decisión |
| --- | --- | --- |
| `productos` | `id_producto uuid` ID operativo; FK a usuarios, categorías y fases mediante `id_productor`, `id_categoria`, `id_fase_actual`. `nombre_producto`, `descripcion text` ≤500, `cantidad_disponible`, `precio_unitario` numéricos, `estado_publicacion` booleano, `fecha_estimada_cosecha`, `created_at`, `updated_at`. `unidad_medida text` nullable, kg/lb/unidad, con entero para unidad. Captura registra CHECK de cantidad positiva y precio no negativo. | Políticas de propietario/visibilidad, guardia de alta inicial, guardia orgánica y borrado protegido. RPC `agro_producto_delete_estado`, `agro_eliminar_producto_definitivo`, transiciones de fase y consulta admin. La captura registra triggers de fase inicial, actualización de fecha, protección de eliminación y guardia orgánica; contrastar con nombres locales. Ampliar inventario. |
| `solicitudes_contacto` | PK `id_solicitud uuid`; FK `id_producto` y `id_comprador uuid` CASCADE; `id_chat uuid` único, FK SET NULL; `cantidad_solicitada numeric >0`; `mensaje_inicial text` 1–2000 tras trim; `estado_solicitud text` pendiente/aceptada/rechazada; `created_at`, `responded_at timestamptz`. Única pendiente por producto/comprador. | SELECT participante, INSERT comprador o productor sobre producto ajeno visible y con saldo. GRANT local SELECT/INSERT a authenticated. `respond_to_contact_request(uuid,boolean)` valida titular, bloquea solicitud y crea/reutiliza chat. Triggers de aviso al insertar/responder. Conservar. |
| `intereses_preventa` | FK `id_producto→productos`, `id_comprador→usuarios` CASCADE; CHECK histórico sobre `cantidad_proyectada` positiva. PK, tipos, columnas y estados restantes por inspeccionar. | Política local `intereses_insert_marketplace_interested_user` vincula identidad y publicación elegible. La guía describe el interés; detalle actual usa contacto. Conservarlo como señal de demanda y comprobar consumidores legados. |
| `pedidos` | Cliente consulta `id_pedido`, `id_comprador`, `id_productor` String, `monto_total` num y `estado_pedido` String. FK de participantes a usuarios y de `id_metodo_pago`, `id_ubicacion_entrega` a `metodos_pago` y `ubicaciones_geograficas`. PK, tipos, defaults, nulabilidad y estados SQL pendientes. «Pendiente» es fallback Dart. | Mis pedidos filtra por comprador o productor. No se encontró escritura comercial ni cobro desde Flutter. Reutilizar cabecera si el esquema admite historial y negociación. |
| `detalles_pedido` | Cliente consulta `id_detalle`, `cantidad_solicitada` num y nombre relacionado. FK `id_pedido→pedidos` CASCADE e `id_producto→productos`. PK, tipos y CHECK restantes pendientes. | Consulta anidada; bloquea borrado de producto con historial comercial. Reutilizar las líneas y congelar condiciones acordadas. |
| `chats_negociacion` | `id_chat uuid` referenciado por contacto, FK `id_producto→productos` CASCADE, `id_comprador→usuarios`. Unicidad producto/comprador; vendedor derivado del propietario. Otros tipos y PK física pendientes. | Políticas de participante y altas de mercado en migraciones sucesivas. Conservar una conversación para varios pedidos. |
| `mensajes` | `id_mensaje` clave Realtime, FK `id_chat→chats_negociacion` CASCADE, `id_remitente→usuarios`, contenido y fecha; `tipo_contenido text` texto/imagen, `adjunto_chat_path text` con CHECK de coherencia. | Acceso por participante; imágenes de bucket privado con URLs temporales. `mensajes_notify_chat_participant` y Realtime. Mantener tipos existentes. |
| `historial_fases_producto` | FK `id_producto→productos` CASCADE, `id_fase_nueva→fases_comercializacion`. Resto de tipos, PK y restricciones históricas pendientes. | Políticas SELECT/INSERT del ejecutor de fases. Las RPC registran transiciones. Conservar su propósito, sin reutilizarlo como libro de stock. |
| `alertas_notificaciones` | `id_notificacion` clave operativa, FK `id_usuario_receptor→usuarios` CASCADE; `titulo`, `mensaje_cuerpo`, `leida` booleano, `referencia_tipo text` y `referencia_id uuid`. | Consulta, Realtime y marca de lectura por destinatario en Flutter. Triggers de contacto y mensajes generan avisos. Reutilizar con referencia a pedido y deduplicación. |
| `ubicaciones_productores_publicas` | PK/FK `id_productor uuid→usuarios` CASCADE; `alias_publico text` 1–80, `nombre_lugar text` 1–120, `latitud`, `longitud numeric(5,2)` dentro de ±90/±180, `updated_at timestamptz`, `provincia`, `canton text` opcionales. | CRUD a authenticated sujeto a RLS; lectura autenticada y mutaciones del productor titular. Conservar zona aproximada; gestionar aparte las direcciones de entrega. |

La búsqueda en los recorridos de Flutter encontró lectura de pedidos, acceso desde Perfil y referencias de pago/entrega en las FK históricas. No se identificó aquí una RPC de confirmación, descuento de inventario, pasarela ni seguimiento de entrega. Para las tablas históricas sin DDL completo, la ausencia de un objeto en la captura filtrada no certifica su inexistencia.

## Relaciones

```mermaid
erDiagram
    USUARIOS ||--o{ PRODUCTOS : posee
    USUARIOS ||--o{ PEDIDOS : participa
    USUARIOS ||--o{ ALERTAS_NOTIFICACIONES : recibe
    USUARIOS ||--o| UBICACIONES_PRODUCTORES_PUBLICAS : publica
    PRODUCTOS ||--o{ INTERESES_PREVENTA : recibe
    PRODUCTOS ||--o{ SOLICITUDES_CONTACTO : recibe
    PRODUCTOS ||--o{ CHATS_NEGOCIACION : contextualiza
    CHATS_NEGOCIACION o|--o| SOLICITUDES_CONTACTO : habilita
    CHATS_NEGOCIACION ||--o{ MENSAJES : contiene
    PRODUCTOS ||--o{ HISTORIAL_FASES_PRODUCTO : registra
    PRODUCTOS ||--o{ DETALLES_PEDIDO : referencia
    PEDIDOS ||--o{ DETALLES_PEDIDO : contiene
```

Modelo propuesto, con una línea por pedido al inicio y uno o más pedidos por conversación.

```mermaid
erDiagram
    CHATS_NEGOCIACION ||--o{ PEDIDOS : negocia
    PEDIDOS ||--|{ DETALLES_PEDIDO : fija
    PEDIDOS ||--o{ PROPUESTAS_PEDIDO : versiona
    PEDIDOS ||--o{ EVENTOS_PEDIDO : registra
    PROPUESTAS_PEDIDO o|--o{ EVENTOS_PEDIDO : identifica
    PRODUCTOS ||--o{ MOVIMIENTOS_INVENTARIO : registra
    PRODUCTOS ||--o{ DETALLES_PEDIDO : referencia
    DETALLES_PEDIDO o|--o{ MOVIMIENTOS_INVENTARIO : asigna
    EVENTOS_PEDIDO o|--o{ MOVIMIENTOS_INVENTARIO : justifica
```

## Inventario, disponibilidad y fases

El alta usa la cantidad disponible como cantidad original y, en preventa, como estimación. No hay saldo inicial separado. Dart exige cantidad positiva y entera para unidad, y precio finito no negativo. La edición y `updateQuantity` actualizan cantidad y unidad directamente en producto propio. Ocultar y reactivar cambia `estado_publicacion`. Catálogo, favoritos, mapa, solicitudes y alta de chat consultan saldo y/o visibilidad. El listado de administración y las respuestas de RPC de fase también exponen la cantidad. El borrado protegido comprueba actividad comercial e historial. Preservar esas protecciones al registrar movimientos y permitir stock cero.

**Modelo propuesto.** Abrir un libro de movimientos inmutable por producto y, para compromisos, por detalle de pedido. Persistir tipo, cantidad decimal positiva, unidad canónica, actor, fecha, motivo, referencia y clave de operación. Registrar una apertura de saldo para productos legados; si se desconoce su cantidad original, conservarla como desconocida. Persistir pronóstico de cosecha separado del stock físico y propuestas comerciales versionadas. Mantener `productos.cantidad_disponible` como proyección transaccional del stock libre por compatibilidad con catálogo. Conciliarla con el libro. Calcular cantidades reservadas, entregadas, perdidas y destinadas a orgánico desde movimientos. Calcular la cantidad solicitada pendiente desde las propuestas vigentes.

| Movimiento | Libre | Comprometido | Evidencia |
| --- | ---: | ---: | --- |
| Apertura, cosecha o entrada posterior | +q | 0 | Saldo inicial o entrada |
| Ajuste autorizado con motivo | ±q | 0 | Ajuste de saldo libre |
| Solicitud/contraoferta | 0 | 0 | Propuesta vigente |
| Confirmación | −q | +q | Reserva única por línea |
| Recepción total o parcial | 0 | −q | Entrega |
| Cancelación recuperable | +q | −q | Liberación |
| Pérdida de stock libre | −q | 0 | Merma libre |
| Pérdida comprometida adjudicada | 0 | −q | Merma del pedido |
| Destino orgánico | −q | 0 | Transferencia de libre positivo |

La reserva pendiente es la suma de reservas menos recepciones, liberaciones y pérdidas de la línea. Si el stock orgánico sigue físicamente disponible, derivar su saldo de transferencias menos retiros y pérdidas orgánicas. Para admitir cero, revisar las definiciones y sustituir el CHECK positivo por no negativo y finito en una etapa posterior; mantener validación de alta, precisión y reglas de unidad. Cero bloquea confirmaciones y conserva registro, historial y conversaciones. Decidir si se muestra como agotado o se excluye del catálogo, conservando la decisión explícita de visibilidad. Proteger la unidad tras el primer movimiento físico o compromiso; para comercializar en otra unidad usar otra publicación o conversión explícita auditada.

**Concurrencia.** Todas las mutaciones pasan por RPC. Bloquear producto y luego pedido/línea con `FOR UPDATE`, en el mismo orden en todas las operaciones; ordenar IDs al ampliar a múltiples líneas. Revalidar actor, propiedad, vigencia de propuesta, unidad, estado y saldo bajo el bloqueo. Aplicar actualización condicionada al saldo, evento, movimiento y aviso en la misma transacción. Unicidad de reserva por línea y clave idempotente por actor/operación, vinculada a sus parámetros. Un reintento idéntico devuelve el resultado previo; una clave reaprovechada con otros datos se rechaza. Proteger también recepción, ajustes y cancelación con movimientos únicos por evento. Verificar saldo libre no negativo y saldo pendiente no excedido, incluso con operaciones simultáneas.

La captura muestra UPDATE por columna de cantidad y unidad para authenticated, y de cantidad para el ejecutor comercial. Antes de habilitar reservas, migrar escritores antiguos al contrato transaccional y retirar las escrituras directas considerando ACL de tabla, columna e indirectas. Revisar versión mínima de cliente o ventana de corte para evitar dos contratos de edición en paralelo.

| Fase | Comportamiento local y adaptación |
| --- | --- |
| Preventa | Interés o solicitud describe demanda sobre una estimación. Registrar cosecha real antes de reservar en la primera versión. Con déficit, aplicar prioridad acordada y renegociar las cantidades. Si se admiten compromisos preventa, modelar cupos proyectados aparte y decidir quién asume faltantes. |
| Venta directa | `agro_pasar_a_venta_directa` actualiza fase, cantidad y precio. Más adelante, registrar cosecha física una vez y operar sobre libre; preservar las reservas y el precio de cada acuerdo. |
| Canales alternativos | `agro_pasar_a_canales_alternativos` exige cantidad hasta la disponible, conserva unidad y cambia cantidad/precio de fase. Operar sobre libre y registrar el destino del remanente. Una fase por publicación exige decidir cómo tratar ventas simultáneas en dos canales. |
| Aprovechamiento orgánico | `agro_pasar_a_aprovechamiento_organico` conserva cantidad y oculta en ventas, con recomendaciones. Transferir solo saldo libre positivo. En primera versión, posponer el cambio si hay reservas activas; posteriormente separar destinos coexistentes si se requiere. Un producto sin existencia permanece agotado. Separar `oferta_organica_activa` de `estado_publicacion=false`: oferta privada hasta activación y tras retiro, con contacto autenticado ajeno. Mostrar nombre, foto, cantidad, unidad y zona aproximada, omitiendo precio y localización precisa. |

## Solicitudes, negociación y chat

Desde la publicación, el comprador inicia o reutiliza chat por producto y comprador. En el flujo de contacto, el productor propietario acepta o rechaza mediante RPC. La aceptación crea la conversación o devuelve la existente, sin reserva. La app carga participantes y perfiles de contacto, texto y fotografías privadas, suscribe mensajes y lecturas, y usa Broadcast privado para escritura. Consulta zona pública aproximada; no se observó tipo de mensaje para ubicación privada o un rastreo GPS. Las alertas y la función push complementan los cambios en pantalla.

El comprador presenta una propuesta de pedido con cantidad, unidad, precio, moneda y modalidad/condiciones de entrega. El vendedor acepta, rechaza o contraoferta. Cada versión guarda autor, destinatario y condiciones; al sustituirla, la versión previa queda solo para consulta. La versión vigente solo la acepta el destinatario. Supabase valida disponibilidad real, congela condiciones y reserva atómicamente; el precio negociado queda en el pedido. Un faltante devuelve error de disponibilidad y permite renegociar. El vendedor prepara y despacha, y el comprador confirma la recepción.

Proyectar tarjetas desde eventos referenciados por ID de pedido y propuesta. Unirlas al timeline por fecha de servidor e ID de desempate. Cubrir solicitud, contraoferta, confirmación, rechazo, entrega, incidencia, cancelación y recepción. Mantener los tipos de mensajes y consultar el estado vigente autorizado desde base de datos; una tarjeta histórica puede referenciar una propuesta ya reemplazada. Reutilizar el mismo chat para varios pedidos, vinculados por su ID. Suscribir cambios comerciales autorizados o refrescar al volver y al terminar una RPC. Deduplicar alertas por evento/destinatario y conservar acceso de participantes aunque la publicación se oculte.

## Estados y transiciones

```mermaid
stateDiagram-v2
    [*] --> Solicitado
    Solicitado --> Negociacion
    Solicitado --> Confirmado
    Negociacion --> Negociacion
    Negociacion --> Confirmado
    Solicitado --> Rechazado
    Negociacion --> Rechazado
    Solicitado --> Cancelado
    Negociacion --> Cancelado
    Confirmado --> Preparacion
    Preparacion --> EnCamino
    EnCamino --> EnCamino: recepción parcial
    EnCamino --> Entregado: recepción total
    Confirmado --> Incidencia
    Preparacion --> Incidencia
    EnCamino --> Incidencia
    Incidencia --> Confirmado
    Incidencia --> Preparacion
    Incidencia --> EnCamino
    Confirmado --> Cancelado
    Preparacion --> Cancelado
    EnCamino --> Cancelado
    Incidencia --> Cancelado
    Entregado --> [*]
    Rechazado --> [*]
    Cancelado --> [*]
```

| Anterior → nuevo | Actor autorizado | Requisito | Inventario | Aviso | Reversión |
| --- | --- | --- | --- | --- | --- |
| Inicio → solicitado | Comprador ajeno | Chat y propuesta válidos | Ninguno | Vendedor | Retiro |
| Solicitado / negociación → negociación | Destinatario | Nueva versión dirigida a contraparte | Ninguno | Contraparte | Nueva versión |
| Solicitado / negociación → confirmado | Destinatario | Versión vigente y saldo suficiente | Reserva única | Ambas partes | Cancelación regulada |
| Solicitado / negociación → rechazado | Destinatario | Versión vigente | Ninguno | Contraparte | Nuevo pedido |
| Solicitado / negociación → cancelado | Comprador titular | Retiro previo a reserva | Ninguno | Vendedor | Nuevo pedido |
| Confirmado → preparación → en camino | Vendedor titular | Respetar secuencia y registrar cantidad despachada | Mantiene reserva | Comprador | Incidencia |
| En camino → en camino / entregado | Comprador titular | Recepción parcial o última según saldo despachado | Convierte reserva a entrega | Vendedor | Reclamo separado |
| Confirmado / preparación / en camino → incidencia | Cualquier participante | Motivo, saldo y estado anterior | Mantiene reserva | Contraparte | Resolución |
| Incidencia → estado anterior | Partes según regla o mediador habilitado | Resolución auditada | Mantiene reserva salvo pérdida adjudicada | Ambas partes | Nueva incidencia |
| Confirmado / preparación / en camino / incidencia → mismo estado | Cualquier participante | Solicitud de cancelación pendiente | Mantiene reserva | Contraparte | Retiro o rechazo |
| Confirmado / preparación / en camino / incidencia → cancelado | Contraparte confirma o mediador independiente | Resolver saldo pendiente entre recuperable y pérdida | Libera recuperable, registra pérdida y conserva lo entregado | Ambas partes | Nuevo pedido o ajuste auditado |

Entregado, rechazado y cancelado son definitivos. Mostrar recepción parcial por cantidad acumulada y solicitud de cancelación como evento pendiente. Conservar historial inmutable con actor, fecha, estado anterior y posterior, versión, motivo y referencia a movimientos. La resolución de una incidencia reanuda el estado previo o cancela según resultado, sin saltar hitos.

## Matriz de permisos y seguridad

| Acción | Comprador del pedido | Vendedor propietario | Tercero | Administrador |
| --- | --- | --- | --- | --- |
| Solicitar | Sí sobre producto ajeno | Sí cuando actúa como comprador sobre producto ajeno | Solo adquiriendo relación válida de comprador | Tras habilitación comercial y con las mismas reglas |
| Leer pedido/propuestas/entrega | Solo propios | Solo propios | Sin acceso | Propios cuando habilitado; expedientes ajenos solo por permiso de mediación y asignación |
| Aceptar, rechazar o contraofertar | Destinatario de versión vigente | Destinatario de versión vigente | Sin acceso | Misma regla del participante cuando habilitado |
| Ajustar inventario y despachar | Sin acceso a inventario ajeno | Realiza operaciones propias | Sin acceso | Propio cuando habilitado |
| Confirmar recepción | Sí | Sin acceso como vendedor | Sin acceso | Solo como comprador autorizado |
| Incidencia y cancelación | Según transición | Según transición | Sin acceso | Mediación permitida únicamente para operación ajena |
| Agregados globales | Sin acceso | Sin acceso | Sin acceso | Rol administrativo persistido y permiso explícito |

Derivar identidad de la sesión y validar propiedad y participantes en cada RPC y RLS de objetos hijos. El modo visual de admin no concede permisos. No usar `service_role` desde Flutter. Restringir escritura directa de estados, precios acordados, cantidades, movimientos y eventos. Si una RPC requiere privilegios delegados, emplear dueño dedicado y mínimo, objetos calificados, `search_path` fijo y EXECUTE limitado. Validar destinatario, inmutabilidad del acuerdo y exclusión de mediadores participantes. Mantener destino privado y adjuntos accesibles solo a participantes autorizados; el push usa referencias mínimas. Preservar auditoría al cambiar rol, ocultar producto o cerrar sesión.

## Pantallas, estadísticas y dependencias

- Comprador. Acción desde detalle, negociación en chat, aceptar contraoferta, Mis pedidos con historial y seguimiento, confirmación de recepción, incidencias y solicitud de cancelación.
- Productor. Resumen libre/reservado/entregado en Mis publicaciones, ajustes con motivo, cola de solicitudes, contraofertas, preparación, despacho, pérdida e incidencias.
- Administrador. Indicadores agregados y expedientes autorizados. Operación en modo productor sujeta al permiso real de RF-ADM06.3 y a su validación independiente.

Reutilizar lista y detalle, cargas, errores y navegación existentes. Agregar ViewModel/repo de pedidos y contratos de RPC en Supabase. Revisar nulabilidad y reglas históricas de pago y ubicación antes de reutilizar cabeceras. Mantener seguimiento por hitos en la primera versión, con destino privado separado de zonas públicas. No se incorpora pasarela de pagos.

Para RF-ADM05 mostrar cantidad publicada conforme a una definición histórica acordada, stock libre, reservado, entregado, perdido y destinado a orgánico. Diferenciar solicitudes únicas, pedidos confirmados, entregados y cancelados. Calcular demanda por producto/categoría, volumen y conversión por provincia, frecuencia de incidencias sobre pedidos confirmados y eficiencia por fase con cohortes comparables. Atribuir categoría/fase/provincia al momento del hecho, diferenciando provincia desconocida. Un cancelado tras recepción parcial conserva su volumen entregado. Convertir libras a kg con factor 0,45359237 y usar decimal, redondeando para mostrar. Mantener conteos en unidad separados y valores monetarios por moneda. FL Chart permite presentación local; QuickChart se evaluaría para exportar agregados sin información personal, suprimiendo celdas susceptibles de reidentificación. No se verificaron versiones, licencias o disponibilidad de estos servicios.

## Etapas, pruebas y decisiones

1. **Contrato de QA.** Completar metadatos históricos y contrastar despliegue, roles, RLS y permisos. Definir compatibilidad con estados y datos legados. Mantener independiente RF-ADM06.3.1.
2. **Inventario base.** Admitir cero, apertura auditable, centralizar escritores y reconciliar saldo. Separar estimación de preventa y existencia física.
3. **Negociación de una línea.** Versionar propuestas, preservar condiciones, confirmar/reservar atómicamente y mostrar tarjetas y Mis pedidos.
4. **Entrega.** Preparación, despacho, recepción parcial, cancelación recuperable, pérdidas, incidencias y avisos.
5. **Fases e indicadores.** Resolver canales/lotes simultáneos y eventuales compromisos de preventa. Implementar agregados y habilitar permisos comerciales de admin en su etapa.

En QA probar dos confirmaciones simultáneas por el último saldo, reintento idéntico y clave con otros parámetros, oferta sustituida, error a mitad de transacción con rollback, cero, NaN/infinito y fracciones en unidad. Probar ajustes y fases concurrentes, cosecha menor, entrega parcial, repetición de recepción y cancelación con parte recuperable y pérdida. Probar con sesiones independientes actor titular, tercero, anónimo, productor comprador y administrador no habilitado. Verificar restricciones de escritura directa, adjuntos, Realtime y privacidad de destino. En Flutter probar modelos, ViewModels, errores de concurrencia, texto/foto/tarjetas, varios pedidos por chat, avisos y visibilidad. Validar el flujo en dos teléfonos cuando se implemente. Esta etapa documental revisó código y metadatos locales, sin ejecutar SQL ni Flutter.

Quedan por decidir modalidad inicial y privacidad de entrega, caducidad de propuestas, prioridad en cosecha insuficiente, reglas de pérdidas y cancelación, tratamiento de reclamos posteriores, visibilidad de agotados, separación de lotes, definición de cantidad publicada y precisión monetaria. Hace falta confirmar la estructura histórica y la estrategia de coexistencia con clientes anteriores antes de diseñar el corte.

**Viabilidad.** La arquitectura actual admite la implementación progresiva reutilizando productos, contacto, chat, consulta de pedidos y alertas. Las condiciones para avanzar son verificar el esquema histórico, centralizar la escritura de inventario y confirmar las reglas comerciales. La primera versión puede operar con una línea por pedido, saldo físico y seguimiento por hitos.

## Anexo · Metadatos históricos de acceso

Las siglas S/I/U/D representan privilegios efectivos SELECT/INSERT/UPDATE/DELETE a nivel de tabla para cada rol registrado. La autorización por fila depende de RLS. Los objetos enumerados corresponden a la captura histórica y su alcance.

### productos

- ACL registrada — agro_direct_sale_executor S, anon SID, authenticated SID, service_role SIUD.
- Políticas registradas — agro_rpc_producto_select (SELECT), agro_rpc_producto_update (UPDATE), productos_delete_owner_producer (DELETE), productos_insert_owner_producer (INSERT), productos_select_published_or_owner (SELECT), productos_update_owner_producer (UPDATE).
- Triggers registrados — agro_impedir_venta_organica → agro_impedir_venta_organica, productos_proteger_eliminacion → proteger_eliminacion_producto, productos_record_initial_phase → record_initial_product_phase, productos_set_updated_at → set_updated_at.
- CHECK registrados — productos_cantidad_disponible_positiva, productos_descripcion_max_length, productos_precio_unitario_no_negativo.

### solicitudes_contacto

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SIUD, service_role SIUD.
- Políticas registradas — solicitudes_contacto_insert_buyer (INSERT), solicitudes_contacto_select_participants (SELECT).
- Triggers registrados — solicitudes_contacto_notify_insert → notify_contact_request, solicitudes_contacto_notify_response → notify_contact_request.
- CHECK registrados — solicitudes_contacto_cantidad_solicitada_check, solicitudes_contacto_estado_solicitud_check, solicitudes_contacto_mensaje_inicial_check.

### intereses_preventa

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SIUD, service_role SIUD.
- Políticas registradas — intereses_delete_own (DELETE), intereses_insert_marketplace_interested_user (INSERT), intereses_select_participants (SELECT), intereses_update_own (UPDATE).
- CHECK registrados — intereses_preventa_cantidad_proyectada_positiva.

### pedidos

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SIUD, service_role SIUD.
- Políticas registradas — pedidos_select_participants (SELECT).

### detalles_pedido

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SIUD, service_role SIUD.
- Políticas registradas — detalles_pedido_select_participants (SELECT).

### chats_negociacion

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SIUD, service_role SIUD.
- Políticas registradas — chats_insert_marketplace_interested_user (INSERT), chats_select_participants (SELECT).

### mensajes

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SIUD, service_role SIUD.
- Políticas registradas — mensajes_insert_sender_participant (INSERT), mensajes_select_participants (SELECT).
- Triggers registrados — mensajes_notify_chat_participant → notify_new_chat_message.

### historial_fases_producto

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SUD, authenticated SUD, service_role SIUD.
- Políticas registradas — agro_rpc_historial_insert (INSERT), agro_rpc_historial_select (SELECT), historial_insert_product_owner (INSERT), historial_select_product_owner (SELECT).

### alertas_notificaciones

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SID, service_role SIUD.
- Políticas registradas — alertas_select_self (SELECT), alertas_update_self (UPDATE).

### ubicaciones_productores_publicas

- ACL registrada — agro_direct_sale_executor sin ACL de tabla, anon SIUD, authenticated SIUD, service_role SIUD.
- Políticas registradas — public_locations_delete_producer (DELETE), public_locations_insert_producer (INSERT), public_locations_read_authenticated (SELECT), public_locations_update_producer (UPDATE).
- CHECK registrados — public_locations_admin_area_pair_check, ubicaciones_productores_publicas_alias_publico_check, ubicaciones_productores_publicas_latitud_check, ubicaciones_productores_publicas_longitud_check, ubicaciones_productores_publicas_nombre_lugar_check.
