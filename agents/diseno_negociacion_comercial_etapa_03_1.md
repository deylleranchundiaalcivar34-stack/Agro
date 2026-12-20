# Agro+ · Etapa 03.1 · Diseño de negociación comercial en el chat

## Base revisada

Rama `feature/products-crud`, HEAD `e3330f3`, con cambios preexistentes. Se reutilizan la [inspección de inventario y pedidos](analisis_inventario_pedidos_etapa_01.md), la [conciliación del esquema](conciliacion_inventario_etapa_02_2_1.md), el [diseño de inventario](diseno_inventario_etapa_02_1.md), el [plan de validación](plan_validacion_inventario_etapa_02_5.md) y los [contratos de integración](contratos_integracion_inventario.md). Las 312 pruebas Flutter y las matrices PGlite son evidencia previa de la Etapa 02.4. La revisión actual es documental y local. Las capturas de Supabase son históricas y no se encontró el PDF de formalización en el espacio revisado.

| Pieza | Reutilización y ampliación propuesta |
| --- | --- |
| Contacto | `ContactProducerButton` abre el formulario de consulta. `ContactRequestsRepository` crea `solicitudes_contacto` con cantidad y mensaje inicial. `respond_to_contact_request` permite al titular responder y, al aceptar, crea o vincula un chat. Conservar ese permiso de entrada. La cantidad consultada puede sugerirse en el formulario comercial y requiere confirmación explícita. |
| Conversación | Reusar `chats_negociacion`, con unicidad producto/comprador según las referencias revisadas, y sus reglas de participante. `ChatRepository.openForProduct` es un camino existente que solo podrá reutilizarse cuando lo autorice el flujo vigente. La nueva RPC comercial recibe un chat accesible ya existente. Una conversación admite varias negociaciones independientes para ese mismo producto. |
| Mensajes | `ChatRepository` carga y observa `mensajes` mediante Realtime. `ChatMessage` y `ChatRoomView` mantienen texto, imágenes, URLs temporales y lecturas. Añadir una proyección comercial separada para la línea temporal de la sala. |
| Avisos | Reusar el patrón de `alertas_notificaciones` y referencias por ID. `send-push` actualmente admite `contact_request`, `contact_response` y `message`. Una futura entrega comercial requiere referencia y validación propias. Deduplicar por evento y destinatario y resolver navegación con autorización de sesión. |
| Pedidos | `ProfileOrdersRepository` lee `pedidos` y `detalles_pedido`. La inspección registra participantes, FK de entrega/pago y políticas de lectura con `private.can_access_order`. Confirmar DDL, permisos efectivos, nulabilidad y estados en Etapa 04 antes de reutilizarlos. Las ACL históricas amplias merecen revisión específica. La Etapa 03 no escribe en estas tablas. |

La **solicitud de contacto** pide conversar. La **propuesta comercial** contiene condiciones versionadas de compra. Un **acuerdo** conserva la versión aceptada. El **pedido** se confirmará mediante una operación posterior de Etapa 04. Esta separación sustituye la idea inicial de usar pedidos como contenedor de propuestas y evita introducir acuerdos en «Mis pedidos» antes de confirmarlos.

## Flujo comprador–productor

1. El comprador ve un producto elegible y abre su conversación existente o sigue el contacto vigente hasta que se habilite. «Comprador» designa a quien consulta y debe ser distinto del dueño. Si el contacto admite a otro productor en ese papel, la negociación conserva esa posibilidad bajo las mismas reglas de acceso.
2. En la sala, el comprador crea una negociación y presenta la versión 1. El productor recibe una tarjeta y puede aceptar, rechazar o contraofertar. El remitente puede cancelar su oferta vigente.
3. Una contraoferta sustituye la versión pendiente y crea en la misma transacción una versión nueva. El comprador puede aceptar, rechazar o presentar otra contraoferta bajo la misma regla alternada. La sala conserva las tarjetas anteriores con estado actualizado.
4. La aceptación fija cantidad, unidad, precio y total de la versión vigente. Pueden existir acuerdos de negociaciones distintas para el mismo producto. La tarjeta muestra «Acuerdo alcanzado · pedido pendiente de confirmación». El catálogo y el inventario conservan sus valores.
5. En Etapa 04, la confirmación revalida condiciones comerciales y disponibilidad, crea un pedido de un producto con una línea y constituye la reserva en la misma transacción. Si el stock ya no alcanza, conserva el acuerdo y devuelve el motivo sin pedido parcial.

## Modelo de datos propuesto

Nombres de trabajo para la futura implementación. Los IDs comerciales son UUID, las fechas las fija el servidor y los importes usan decimal exacto.

| Registro | Datos e invariantes |
| --- | --- |
| `negociaciones_comerciales` | ID, chat, producto, comprador, productor, solicitud de contacto opcional, fase inicial, estado, creación y última modificación, referencia a propuesta vigente y propuesta acordada. Participantes y producto se derivan del chat y titularidad al crear, quedan fijados y se validan al actuar. La referencia de contacto, si se guarda, debe corresponder al mismo contexto. Varias negociaciones por chat. |
| `propuestas_comerciales` | ID, negociación, número de versión único, propuesta anterior de la misma negociación, autor, cantidad, unidad, precio unitario, moneda, total calculado, observación opcional, creación, fecha y actor de respuesta, estado. Una sola pendiente por negociación. Las condiciones de cada versión son inmutables. Producto, chat y participantes se obtienen desde la negociación. |
| `eventos_negociacion` | ID, negociación, propuesta afectada, actor, tipo, fecha, clave de operación y huella de argumentos canónicos. Registro append-only para auditoría, proyección y reconciliación. Unicidad de clave por actor para deduplicar incluso la primera creación. Registrar resultado mínimo para devolver la misma identidad de operación ante reintentos autorizados. |

Las referencias a propuesta vigente y acordada deben pertenecer a la misma negociación. El estado de la cabecera y las versiones se actualizan juntos bajo bloqueo. Definir FK y política de retención antes de instalar: el `CASCADE` histórico de chat/producto no debe borrar acuerdos silenciosamente. Preferir retiro lógico y comprobar el impacto de proteger borrados en flujos legados antes de elegir `RESTRICT`. La unión futura con `pedidos` requiere unicidad por negociación convertida y una sola línea por pedido en esta versión.

Propuesta inicial de validación: unidad canónica `kg`, `lb` o `unidad`, coincidente con la publicación, sin conversión implícita. Cantidad positiva, máximo 99 999 999,99, hasta dos decimales, entera para `unidad`. Para la primera versión se propone USD, precio unitario positivo con hasta dos decimales y tope explícito acorde al esquema de pedidos. El servidor calcula total redondeado a dos decimales desde cantidad × precio, con precisión suficiente para el producto de ambos importes. Rechazar números no finitos, exceso de escala/rango y observaciones que excedan 500 caracteres tras normalización. Resolver el tope de precio y confirmar moneda y redondeo con el equipo antes de 03.2. El precio negociado queda en su versión y no modifica `productos.precio_unitario`.

## Contratos RPC propuestos

| Operación | Entrada | Resultado y regla |
| --- | --- | --- |
| `agro_iniciar_negociacion` | Chat, cantidad, unidad, precio unitario, observación, UUID de operación | Resuelve producto y participantes en servidor. Crea cabecera y propuesta v1 y devuelve sus IDs, versión y estado. Solo comprador del chat. |
| `agro_contraofertar_negociacion` | Negociación, ID y número de versión esperada, nuevas condiciones y UUID | Solo destinatario de la vigente. Devuelve propuesta nueva y estado de la anterior. |
| `agro_responder_propuesta` | Negociación, ID y versión esperada, aceptar/rechazar y UUID | Solo destinatario de la vigente. Devuelve estado y, si acepta, ID de versión acordada. |
| `agro_cancelar_negociacion` | Negociación, ID y versión esperada, UUID | Solo autor de la vigente. Devuelve estado cancelado. |
| `agro_listar_tarjetas_negociacion` | Chat, cursor estable de creación/ID, límite | Proyección paginada de versiones autorizadas con condiciones, estado y acciones disponibles para la sesión. |
| `agro_verificar_operacion_negociacion` | Chat y UUID de operación | Consulta opcional para recuperación. Devuelve recibo mínimo propio o ausencia tras autorizar el contexto. El escritor compara argumentos para detectar reutilización conflictiva. |

Cada mutación deriva actor desde `auth.uid()` y valida sesión, chat, titularidad efectiva, roles de participante y relación entre IDs. Las tablas no tendrán escritura cliente directa. Lectura por RPC o proyección acotada con control de acceso efectivo y desde la sesión del usuario. Si se usa `SECURITY DEFINER`, aplicar dueño dedicado, `search_path` vacío, nombres calificados y EXECUTE mínimo. Auditar grants efectivos e indirectos, incluyendo `PUBLIC`, anónimo y ACL default. El modo productor visual del administrador no concede permisos comerciales.

Validar primero acceso y coincidencia de una operación previa. Un reenvío con la misma clave y argumentos recupera el recibo aun si la versión avanzó después, mientras el actor siga autorizado para leerlo. La clave reutilizada con otros argumentos devuelve conflicto. En una operación nueva, bloquear negociación y comprobar la versión esperada; usar un orden estable de bloqueos con producto cuando se requiera revalidar elegibilidad. Transacción única para cambios de estado y evento. Dos respuestas simultáneas a la misma revisión producen un resultado válido y un conflicto de versión/estado, o el mismo recibo si son el mismo intento. Acordar códigos de dominio para acceso denegado, versión obsoleta, producto no elegible, validación e idempotencia conflictiva. Al recibir versión obsoleta, refrescar la tarjeta antes de que el usuario decida de nuevo.

Para recuperaciones inciertas, el cliente futuro conserva UUID, operación y argumentos canónicos por cuenta y chat/negociación antes del envío y verifica el recibo al reabrir. Reusar el patrón de alcance y confirmación del diario de inventario, con almacenamiento separado y sin incluir credenciales. Los conflictos mantienen el intento para revisión. La réplica de notificaciones ocurre después de confirmar la mutación y admite reintentos sin reenviar la acción comercial.

## Elegibilidad y tarjetas

- **Venta directa visible:** permitir inicio, contraoferta y aceptación si la unidad coincide y la cantidad cabe en la disponibilidad observada por el servidor en esa acción. Para productos incorporados, usar saldo comercial conciliado; para legados, la cantidad comercial vigente. Es una comprobación puntual y no agrega cupos ni resta disponibilidad entre negociaciones.
- **Preventa visible:** admitir condiciones indicativas contrastadas con el pronóstico. Mostrar «Preventa · cantidad estimada». Una fecha o cantidad prevista no acredita cosecha física. Etapa 04 debe exigir la transición a venta elegible y revalidar la unidad y los términos vigentes.
- **Canales alternativos:** excluir del primer alcance por decisión de diseño pendiente de confirmación del equipo. **Orgánico:** no admite este flujo de compra, aun si existe una oferta orgánica activa. **Oculto, agotado, unidad cambiada o titular cambiado:** bloquear nuevas condiciones y aceptación cuando ya no sean válidas. Mantener el historial para participantes autorizados según las reglas de acceso. Si cambia el titular, cerrar el acceso comercial a nuevos terceros y evitar que el nuevo dueño herede negociaciones ajenas. Rechazar o cancelar sigue disponible donde subsista el acceso al chat y al contexto.

La sala fusiona el historial habitual con tarjetas obtenidas por ID de propuesta en una proyección separada. Ordenar por fecha de servidor y desempatar por tipo e ID. Una tarjeta muestra foto y nombre autorizados del producto, cantidad/unidad, precio, total, estado y, según participante y vigencia, aceptar, rechazar o contraofertar. Permitir marcador visual si la foto dejó de estar disponible. Cuando la vista está abierta, refrescar tras mutación, al recibir aviso y al retomar conexión. El cliente deshabilita acciones durante envío, pero la autoridad es server-side. Los APK anteriores continúan viendo texto e imágenes sin recibir un nuevo `tipo_contenido` en `mensajes`. Las notificaciones comerciales deben usar una navegación compatible o quedar restringidas al cliente actualizado hasta probar versiones anteriores.

## Integración y plan

| Responsable | Datos y eventos para etapas posteriores |
| --- | --- |
| David | Consumir `pedido_confirmado` y cambios de entrega desde Etapa 04 o posterior. Proyección autorizada de pedido, producto, compradores/productores participantes, cantidad/unidad acordadas, estado y datos de entrega. Una tarjeta de acuerdo no dispara ruta ni seguimiento. |
| Deyller | Diseñar una lectura autorizada y agregada de negociaciones iniciadas, contraofertas, acuerdos, rechazos y conversiones, con periodo y unidad. Acuerdos y ventas confirmadas son métricas diferentes. Sin acceso nuevo a chat, observaciones privadas ni inventario. |
| Jhonatan | Consumir catálogo visible y disponibilidad pública según fase, unidad y permisos. Ofertas y acuerdos privados no se indexan ni se restan del stock. Una vez existan reservas, leer únicamente la proyección pública autorizada. |

Los eventos comerciales previstos son propuesta creada, sustituida, aceptada, rechazada, cancelada y eventualmente expirada o convertida. El acceso depende del consumidor y propósito. Ningún consumidor modifica directamente el inventario.

| Etapa | Alcance y criterio de cierre |
| --- | --- |
| 03.2 | Implementación local futura del modelo y RPC con fixtures. Validar autorización, estados, atomicidad, idempotencia, escala y ausencia de cambios en inventario/pedidos. Resolver política de retención y contrato monetario antes del DDL definitivo. |
| 03.3 | Flutter local con repositorio/modelo comercial y estado de presentación integrado a la sala existente. Probar tarjetas, mensajes normales, clientes antiguos, versiones obsoletas y recuperación con UUID original. Usar datos sintéticos y mantener el recorrido de contacto. |
| 03.4 | Validación integral de negociación y avisos bajo autorización independiente. Cubrir dos sesiones, carrera de respuestas, reanudación y compatibilidad de APK. Activación acotada independiente de inventario. La instalación concreta depende del plan 02.5, el esquema efectivo y el consentimiento de despliegue. |
| 04 | Confirmar forma física de pedidos/detalles, permisos, pago y entrega requeridos. Definir reserva y liberación, reconciliación y escritor único del inventario, orden de bloqueos y clave idempotente de confirmación. Revalidar acuerdo, comprador, titular, fase, unidad y saldo libre al confirmar. Escribir pedido/línea, reserva y conversión juntos, con rollback al fallar y una conversión por negociación. |

La [matriz de estados](matriz_estados_negociacion.md) define orígenes, actores, resultados y cobertura de aceptación. La Etapa 03.1 concluye con diseño documental. La Etapa 04 depende de validar inventario real, compatibilidad y recuperación según el plan 02.5.
