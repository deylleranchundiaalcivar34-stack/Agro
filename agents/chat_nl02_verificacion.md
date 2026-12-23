# CHAT-NL02 · Verificación técnica de mensajes no leídos y novedades comerciales

**Fecha de verificación:** 16 de diciembre de 2026  
**Repositorio y rama:** `Agro` en `feature/products-crud`, HEAD `d6019a41919ffee36e8db7706a193f69ba5991c0` (con cambios locales previos preservados en `agents/`).  
**Alcance y restricciones cumplidas:** Inspección estática de código Flutter, Edge Functions, migraciones SQL locales y antecedentes de HAB-06.2; validación local de `agents/inspeccion_chat_nl02.sql` con PGlite (sin Docker, sin leer `.env`, sin ejecutar SQL remoto y sin modificar código funcional, migraciones, inventario, pedidos ni controles comerciales). Nota: `AGENTS.md` no existe en la raíz ni en subcarpetas del repositorio `Agro`.

En este documento se distinguen explícitamente los **hechos comprobados** en el código y SQL locales (y en la validación PGlite) de las **propuestas técnicas** para CHAT-NL03 y etapas posteriores, así como de las **comprobaciones pendientes en Supabase remoto**.

---

## 1. Diagnóstico actualizado

### 1.1 Hechos comprobados en la base de datos local (migraciones SQL)

1. **Conversaciones y mensajes (`20261208000002_chat_conversaciones_unificadas.sql`):**
   - `public.conversaciones_privadas` unifica una única conversación por pareja (`usuario_menor < usuario_mayor`) con `creada_en` y `habilitada_en`.
   - `public.conversaciones_chats_historicos` mapea los hilos legados (`public.chats_negociacion`) hacia `id_conversacion`, excluyendo los hilos aislados en `private.chat03_hilos_aislados`.
   - `public.mensajes` admite un mensaje en un hilo histórico (`id_chat`) o en la conversación canónica (`id_conversacion`), nunca ambos (`num_nonnulls(id_chat, id_conversacion) = 1`).
   - Las políticas RLS (`chat03_mensaje_select`, `chat03_mensaje_aislamiento`, `chat03_mensaje_insert`, `chat03_mensaje_autorizado`) restringen lectura e inserción mediante `private.chat03_acceso(..., false/true)` y `id_remitente = auth.uid()`. Se revocó `INSERT/UPDATE/DELETE/TRUNCATE` directo en `chats_negociacion` y `solicitudes_contacto`, y `UPDATE/DELETE/TRUNCATE` en `mensajes`.

2. **Lectura persistente actual (`20261208000003_chat_lecturas_y_escritura.sql`):**
   - Existen dos tablas de lectura: `public.chat04_lecturas (id_conversacion, id_usuario, leido_hasta)` y la legada `public.chats_lecturas (id_chat, id_usuario, leido_hasta, updated_at)`.
   - La RPC `public.chat04_marcar_lectura(p_hilo uuid, p_leido_hasta timestamptz)` valida acceso con `private.chat03_acceso(p_hilo, false)`, busca `max(m.fecha_hora_envio)` de mensajes ajenos (`m.id_remitente <> auth.uid()`) hasta `p_leido_hasta` y avanza el marcador de forma monótona (`WHERE excluded.leido_hasta > l.leido_hasta`).
   - **Limitaciones comprobadas:** Solo cubre mensajes (no solicitudes, negociaciones, compras, pedidos ni cambios de producto); además, un marcador por instante (`timestamptz`) no desambigua empates exactos de timestamp ni huecos entre mensajes/eventos.

3. **Solicitudes de contacto (`20261118032308`, `20261208000002`):**
   - `public.solicitudes_contacto` registra `id_conversacion`, `id_producto`, `id_comprador`, `id_destinatario`, `estado_solicitud` (`pendiente`, `aceptada`, `rechazada`), `created_at` y `responded_at`.
   - `public.chat03_tarjetas_solicitud` (`security_invoker = true`) proyecta la tarjeta bajo las políticas RLS de `solicitudes_contacto`.
   - Las RPCs `public.chat03_enviar_solicitud` y `public.chat03_responder_solicitud` son idempotentes por `id_solicitud` y decisión; la aceptación habilita `habilitada_en` en `conversaciones_privadas`.
   - Los triggers `solicitudes_contacto_notify_insert` y `solicitudes_contacto_notify_response` (`private.notify_contact_request()`) insertan en `public.alertas_notificaciones` con `referencia_tipo = 'solicitud_contacto'` y `referencia_id = new.id_solicitud`.

4. **Negociaciones y compras directas (`20261208000005`, `20261209000000`, `20261210001320`):**
   - `private.negociaciones_comerciales` y `private.propuestas_comerciales` almacenan operaciones con `origen IN ('negociada', 'precio_publicado')` y versiones secuenciales; `private.eventos_negociacion` registra cada operación idempotente por `(id_actor, clave_operacion)`.
   - Al confirmar una operación en `neg01_operar` o `comp01_operar`, se incrementa `public.neg01_actualizaciones(id_conversacion, revision)`. Esta tabla solo guarda la revisión por conversación (sin autor, acción, destinatario ni lectura).
   - El trigger `chat06_aviso_comercial` (`AFTER INSERT` en `private.eventos_negociacion` -> `private.chat06_notificar_evento_comercial()`) inserta en `public.alertas_notificaciones` para la contraparte con `referencia_tipo IN ('negotiation', 'purchase')` y `referencia_id = negocio.id_negociacion` (no el `clave_operacion` ni la versión de propuesta).
   - `public.chat06_resolver_aviso(p_tipo, p_referencia)` resuelve la ruta (`chat_id`, `request_id`, `negotiation_id`, `purchase_id`) validando `auth.uid() IN (id_comprador, id_productor)`.

5. **Pedidos y reservas PED-01 (`20261209000001`, `20261209000002`, `20261209000003`, `20261209000004`, `20261214000001`):**
   - `public.agro_confirmar_pedido` crea el pedido canónico (`public.pedidos`), su detalle (`public.detalles_pedido`), reserva (`private.reservas_pedido`), movimiento de reserva (`public.movimientos_inventario`), actualiza `productos.cantidad_disponible`, registra `private.recibos_pedido` e incrementa `public.neg01_actualizaciones`. **Brecha comprobada:** No inserta la confirmación inicial en `private.eventos_pedido` ni genera aviso en `alertas_notificaciones` ni evento Push.
   - `public.agro_operar_pedido` registra cada transición (`preparar`, `despachar`, `confirmar_recepcion`, `reportar_incidencia`, `reanudar`, `solicitar_cancelacion`, `autorizar_cancelacion`, `conciliar_cancelacion`) en `private.eventos_pedido` (único por `(id_pedido, revision)` y `(id_actor, clave_operacion)`) e incrementa `public.neg01_actualizaciones`. **Brecha comprobada:** No existe trigger sobre `private.eventos_pedido` hacia `alertas_notificaciones`, Push ni bandeja de Chat.

6. **Cambios de productos e inventario (`20261214000000`, `20261214000001`, `20261215000000`):**
   - La apertura y movimientos de stock están gobernados por `agro_inventario_integrar_fase`, `agro_inventario_proteger_saldo`, `agro_inventario_mover`, `agro_venta_externa_escribir` y `ped01_proteger_producto`.
   - **Brecha comprobada:** No existe proyección ni notificación hacia Chat cuando un producto cambia de fase, se oculta (`estado_publicacion = false`), cambia de unidad o reduce/agota su saldo libre afectando consultas pendientes o acuerdos vigentes.

7. **Alertas y Push (`20261122040126`, `20261204182954`, `20261208000004`, `20261210001317`, `send-push/index.ts`):**
   - El trigger `mensajes_notify_chat_participant` (`private.notify_new_chat_message()`) inserta en `alertas_notificaciones` con `referencia_tipo = 'chat'` y `referencia_id = coalesce(new.id_conversacion, new.id_chat)` (identifica sala/hilo, no el `id_mensaje` individual).
   - `public.alertas_notificaciones` fue creada en una migración base previa sin SQL local (`20261030210826_security_foundation.sql` es un marcador histórico), por lo que sus políticas RLS, privilegios por columna (`UPDATE` de `leida` vs toda la fila) y retención/limpieza no constan en las migraciones locales y requieren verificación remota.
   - `supabase/functions/send-push/index.ts` autoriza envío Push mediante `chat05_autorizar_push_v2` (`contact_request`, `contact_response`, `message`) y `chat06_autorizar_push` (`negotiation`, `purchase`), y deduplica por dispositivo mediante `chat05_reservar_dispositivo_v2` y `chat05_finalizar_dispositivo_v2` (`private.chat05_entregas_v2` y `private.chat05_push_emitidos`). **Brecha comprobada:** No admite eventos de pedidos ni cambios relevantes de productos.

8. **Realtime (`20261107161259`, `20261118041109`, `20261122040126`, `20261208000004`, `20261208000005`):**
   - En las migraciones locales están publicadas en `supabase_realtime`: `public.mensajes`, `public.chats_lecturas`, `public.alertas_notificaciones`, `public.solicitudes_contacto`, `public.conversaciones_privadas`, `public.chat04_lecturas` y `public.neg01_actualizaciones`.
   - `public.productos`, `public.pedidos` y todas las tablas `private.*` no están publicadas en `supabase_realtime` según las migraciones locales.

### 1.2 Hechos comprobados en el cliente Flutter

1. **Cálculo actual de bandeja y contadores (`UnifiedChatQueries` en `lib/features/chat/data/repositories/unified_chat_queries.dart`):**
   - `_listUnified()` pagina `conversaciones_privadas` (250 por página) y ejecuta consultas por conversación (`N+1`): `unifiedRequests`, `_unifiedMessages` (canónicos + cada hilo histórico) y `_unifiedReads`.
   - `_unifiedConversation()` calcula `UnifiedChat.unread` contando únicamente `messages` donde `senderId != currentUserId` y `(read == null || message.sentAt.isAfter(read))`, usando `reads[message.chatId]`.
   - `UnifiedChat.pending` cuenta `requests.where((request) => request.canRespond(currentUserId)).length` (solo solicitudes entrantes pendientes de respuesta del productor).
   - La vista previa (`lastMessagePreview`) y el orden (`lastMessageAt`) solo consideran `messages` y `requests` (`respondedAt ?? createdAt`), incluso cuando la última acción es propia. **Ignoran** por completo negociaciones (`NEG-01`), compras directas (`COMP-01`), pedidos (`PED-01`) y cambios de producto.
   - `unifyMessages()` en `lib/features/chat/data/models/unified_chat.dart` deduplica por UUID y oculta la copia histórica del mensaje inicial cuando coincide inequívocamente con una única fila de `(id_chat_historico, id_comprador, 'texto', mensaje_inicial, responded_at)`.

2. **Lista de conversaciones (`ChatListView` en `lib/features/chat/presentation/views/chat_list_view.dart`):**
   - Muestra insignia por conversación solo cuando `unified.unread > 0` y texto separado para `unified.pending`.
   - Tiene búsqueda por nombre o vista previa y selector `Conversaciones / Solicitudes`, pero **no** tiene filtro `Todos / No leídos` ni orden prioritario por novedades no leídas.
   - Al navegar a `/chat/requests` (`AppRouter`), monta un segundo `ChatListView(key: ValueKey('contact-requests-route'), showRequestsInitially: true)`.

3. **Sala de chat y acuse de lectura (`ChatRoomView` en `lib/features/chat/presentation/views/chat_room_view.dart`):**
   - `_markLatestIncomingRead()` se dispara al recibir datos del stream si `!widget.readOnly && _isAppResumed && _isNearLatest`, donde `_isNearLatest` es `!_scroll.hasClients || _scroll.position.pixels <= 72`.
   - **Defectos comprobados:**
     - Si el árbol de la sala existe antes de medir scroll (`!_scroll.hasClients`) o mientras el usuario está en otra pestaña del shell (`ModuleBranchContainer` mantiene las ramas montadas en `IndexedStack`), puede invocar `chat04_marcar_lectura` para **todos** los hilos de `latestIncomingByThread(_messages, currentUserId)` sin confirmar qué tarjetas o mensajes quedaron realmente visibles en el viewport activo.
     - Las tarjetas de solicitud (`ConversationRequestCard`), negociación (`UnifiedNegotiationDetails`), compra directa (`CanonicalPurchaseCard`) y pedido (`ChatOrderSection`) se ordenan en `_buildUnifiedTimeline()` por fecha de **creación** (`request.createdAt`, `purchase.createdAt`); novedades posteriores (contraofertas, aceptaciones, cambios de pedido) ocurren dentro de tarjetas antiguas fuera del extremo reciente y nunca se acusan como leídas ni se muestran como novedades pendientes.

4. **Navegación inferior y rutas (`MainNavigationView` y `AppRouter`):**
   - `MainNavigationView` construye el destino `'Chat'` (índice de rama `3`) por dos vías separadas: `_buyerDestinations` (dentro de `NavigationBar` para comprador/invitado) y `_buildProducerNavigation` / `_producerDestination` (barra personalizada con botón central de publicar para productor y admin en modo productor).
   - **Brecha comprobada:** Ninguna de las dos barras muestra contador global de Chat ni existe un `ViewModel` de bandeja por encima de las ramas; el estado vive dentro de `_ChatListViewState` (se pierde o no existe hasta visitar la pestaña Chat).
   - Las notificaciones de pedidos desde Mis pedidos abren `ChatRoomView(standalone: true)` vía `AppRoutes.profileOrderChat` fuera del shell.
   - El administrador en modo productor entra con `readOnly: authViewModel.isAdminProducerMode`.

5. **Notificaciones de perfil y FCM (`ProfileNotificationsViewModel`, `ProfileNotificationsView`, `PushNotificationsService`, `chatNotificationRoute`):**
   - `ProfileNotificationsViewModel` se instancia en `lib/main.dart` ligado a `AuthViewModel` y escucha `alertas_notificaciones` en Realtime (`watchMine`). Su contador (`ProfileNotificationsAction`) mezcla todas las categorías.
   - `ProfileNotificationsView._open()` marca `leida = true` en `alertas_notificaciones` al tocar la fila, **antes** de resolver y abrir el destino (`chat06_resolver_aviso`). Abrir Chat o leer un mensaje no marca `alertas_notificaciones.leida = true`, ni tocar en perfil debe acreditar lectura en Chat.
   - `chatNotificationRoute` (`lib/features/chat/utils/chat_notification_route.dart`) solo enruta `contact_request`, `contact_response`, `negotiation`, `purchase` y `message`; no contempla rutas de pedido o cambio de producto.

---

## 2. Matriz de eventos y destinatarios

| Evento | Origen en servidor | Actor excluido | Destinatario autorizado | Regla de elegibilidad / visibilidad | Identidad única propuesta |
| --- | --- | --- | --- | --- | --- |
| Mensaje de texto o imagen | `public.mensajes` (`INSERT`) | `id_remitente` | Contraparte en `conversaciones_privadas` | Participante de la sala (excluyendo `chat03_hilos_aislados` y copia histórica inequívoca) | `('message', id_mensaje)` |
| Nueva consulta de contacto | `public.solicitudes_contacto` (`INSERT`) | `id_comprador` | `id_destinatario` (productor) | Solicitud válida en sala canónica | `('contact_request', id_solicitud)` |
| Respuesta a consulta | `public.solicitudes_contacto` (`UPDATE estado_solicitud`) | `id_destinatario` | `id_comprador` | Transición efectiva `pendiente -> aceptada/rechazada` | `('contact_response', id_solicitud)` |
| Propuesta / contraoferta NEG-01 | `private.eventos_negociacion` (`crear`, `contraofertar`) | `id_actor` | Contraparte de `negociaciones_comerciales` | `origen = 'negociada'` | `('negotiation', id_negociacion, version_propuesta)` o `('negotiation', id_actor, clave_operacion)` |
| Cierre NEG-01 (`aceptar`, `rechazar`, `cancelar`) | `private.eventos_negociacion` | `id_actor` | Contraparte de `negociaciones_comerciales` | `origen = 'negociada'` | `('negotiation', id_actor, clave_operacion)` |
| Nueva compra directa COMP-01 | `private.eventos_negociacion` (`crear`) | `id_actor` (`id_comprador`) | `id_productor` | `origen = 'precio_publicado'` | `('purchase', id_actor, clave_operacion)` |
| Cierre COMP-01 (`aceptar`, `rechazar`, `cancelar`) | `private.eventos_negociacion` | `id_actor` | Contraparte de `negociaciones_comerciales` | `origen = 'precio_publicado'` | `('purchase', id_actor, clave_operacion)` |
| Pedido confirmado PED-01 | `public.pedidos` (`INSERT` canónico en `agro_confirmar_pedido`) | `id_productor` (confirmador) | `id_comprador` | Primera creación canónica (`resultado = 'confirmado'`); reintentos o `resultado = 'existente'` no emiten | `('order_confirmed', id_pedido)` |
| Evolución de pedido PED-01 | `private.eventos_pedido` (`INSERT` en `agro_operar_pedido`) | `id_actor` | Contraparte (`id_comprador` o `id_productor`) | Toda transición persistida (`preparar`, `despachar`, `confirmar_recepcion`, `reportar_incidencia`, `reanudar`, `solicitar_cancelacion`, `autorizar_cancelacion`, `conciliar_cancelacion`) | `('order_event', id_evento)` |
| Cambio relevante de producto | Evaluación sobre `public.productos` / `movimientos_inventario` | `id_productor` (o actor que modifica el lote) | Compradores con vínculo vigente afectado | **Solo** si hay solicitud `pendiente`, negociación `pendiente` o acuerdo `aceptada` **sin pedido**, y la transición final hace que ocultación, cambio de fase/unidad o caída de saldo libre cruce por debajo de la cantidad vinculada o pierda elegibilidad. Excluir pedidos confirmados, consultas cerradas y terceros. | `('product_impact', id_producto, id_conversacion, version_cambio_elegibilidad)` |

---

## 3. Componentes reutilizables (sin duplicar sistemas)

### En base de datos / Supabase (hechos y propuesta)
- **Identidad de conversaciones y acceso:** Reutilizar `public.conversaciones_privadas`, `public.conversaciones_chats_historicos`, `private.chat03_hilos_aislados` y `private.chat03_acceso` / `private.can_access_chat`.
- **Lecturas de mensajes y vistos:** Conservar `public.chat04_lecturas` y `public.chats_lecturas` para la semántica de visto del interlocutor y compatibilidad con mensajes previos al corte.
- **Eventos de origen:** Reutilizar `private.eventos_negociacion` (NEG-01 y COMP-01), `private.eventos_pedido` (evolución PED-01), `public.solicitudes_contacto` y `public.mensajes`.
- **Enrutamiento y Push:** Reutilizar `public.chat06_resolver_aviso`, `public.chat05_autorizar_push_v2`, `public.chat06_autorizar_push`, `public.chat05_reservar_dispositivo_v2` y `public.chat05_finalizar_dispositivo_v2`.
- **Invalidador Realtime:** Reutilizar `public.neg01_actualizaciones` como señal de cambio comercial/pedido por conversación (no como contador).
- **Decisión pendiente sobre `public.alertas_notificaciones`:** Reutilizarla únicamente como proyección del perfil o soporte si la inspección remota (`13_alertas`) demuestra que `authenticated` solo tiene `UPDATE (leida)`, no puede insertar/borrar ni alterar columnas de enlace, y la retención es permanente/controlada. Si no cumple esas garantías (o para aislar semánticamente la lectura de Chat frente al toque en Perfil), crear **una relación privada/mínima de novedades de Chat por destinatario** (solo referencias, estado de lectura y marcas temporales, sin duplicar textos ni crear otro chat).

### En Flutter (hechos y propuesta)
- **Transporte y sincronización:** Reutilizar `ChatRepository`, `UnifiedChatQueries`, `ChatRealtime` y `liveChatSnapshots`.
- **Dedup de mensajes históricos:** Mantener `unifyMessages()` en `unified_chat.dart`.
- **UI de insignias y listas:** Reutilizar el patrón visual y de accesibilidad (`Semantics` + `Badge` con `99+`, oculto en `0`) de `ProfileNotificationsAction`, las tarjetas `AgroPanel` de `ChatListView`, y las tarjetas existentes en `ChatRoomView`.

---

## 4. Fuente de verdad propuesta para los contadores

**Propuesta (a implementar en CHAT-NL03+):**

1. **Cálculo autorizado en servidor:** Crear dos RPCs `SECURITY DEFINER` (`SET search_path = ''`, ejecutables solo por `authenticated`):
   - `chat_nl_resumen_bandeja(p_filtro text DEFAULT 'todos', p_busqueda text DEFAULT '', p_limite integer DEFAULT 30, p_cursor jsonb DEFAULT NULL)`: devuelve en una sola respuesta:
     - `total_no_leidos` global de la cuenta (calculado sobre **todas** las conversaciones autorizadas no aisladas, **antes** de aplicar búsqueda, filtro «Todos / No leídos» o paginación).
     - Lista paginada de conversaciones con: `id_conversacion`, `no_leidos` (mensajes + novedades comerciales/producto pendientes de lectura), `consultas_pendientes` (dimensión separada de solicitudes por responder), `ultima_novedad_entrante_at`, `ultima_novedad_entrante_id`, `ultima_actividad_at`, `ultima_actividad_resumen` (etiqueta segura sin secretos), `ultima_actividad_propia`, `referencia_destino` (para salto directo a la primera/última novedad) y `cursor_siguiente`.
   - `chat_nl_detalle_novedades(p_conversacion uuid)`: devuelve la lista de novedades pendientes de lectura dentro de la sala para resaltarlas, ofrecer acceso rápido («Ir a la novedad») y conocer sus IDs para el acuse.
2. **Corte transaccional compatible:**
   - **Previos al corte:** Los mensajes anteriores a la fecha/migración de corte que carezcan de fila en la proyección de novedades conservan el conteo por `mensajes.fecha_hora_envio > leido_hasta` (`chat04_lecturas` / `chats_lecturas`), excluyendo la copia histórica de `solicitudes_contacto` y mensajes propios.
   - **Desde el corte:** Toda novedad nueva (mensaje, solicitud, respuesta, evento NEG/COMP, confirmación/evento PED, impacto relevante de producto) inserta un registro de novedad por destinatario en la misma transacción de origen.
3. **Ordenación y filtrado:**
   - Orden: `no_leidos > 0` primero ordenadas por `ultima_novedad_entrante_at DESC, id_conversacion DESC`; luego las conversaciones sin novedades por `ultima_actividad_at DESC, id_conversacion DESC`.
   - Un mensaje o acción **propia** actualiza `ultima_actividad_at` y la vista previa, pero **nunca** suma a `no_leidos`, `total_no_leidos` ni `ultima_novedad_entrante_at`.
   - Filtro «Todos» vs «No leídos» (`no_leidos > 0`) aplicado en servidor y combinado con la búsqueda, mostrando un estado vacío específico cuando no haya conversaciones sin leer.
4. **Estado único en Flutter:** Un `ChangeNotifier` / ViewModel de bandeja de Chat al nivel de sesión (en `lib/main.dart`, hermano de `ProfileNotificationsViewModel`) alimenta simultáneamente a ambas barras de navegación en `MainNavigationView` y a `ChatListView`, limpiándose al cerrar o cambiar de sesión.

---

## 5. Contrato de lectura persistente

**Propuesta:**

1. **RPC de acuse (`public.chat_nl_marcar_lectura`):**
   - Parámetros: `(p_conversacion uuid, p_novedades uuid[] DEFAULT NULL, p_mensajes_hasta timestamptz DEFAULT NULL, p_hilos_historicos jsonb DEFAULT NULL)`.
   - Validaciones obligatorias en servidor:
     - `actor := auth.uid()` no nulo; verificar `private.chat03_acceso(p_conversacion, false)`.
     - Para `p_novedades` (acotado, p.ej. máx. 100 UUIDs por llamada): actualizar únicamente filas donde `id_conversacion = p_conversacion AND id_usuario_receptor = actor AND leida_en IS NULL`. Nunca permite marcar novedades ajenas ni de otra conversación.
     - Para compatibilidad con vistos del interlocutor: si hay mensajes visualizados hasta `p_mensajes_hasta` / `p_hilos_historicos`, invocar internamente la lógica monótona de `private.chat04_marcar_lectura` solo hasta el máximo mensaje ajeno visualizado.
   - Idempotencia y persistencia: `leida_en` se persiste en base de datos, sobrevive a cierre de sesión, cambio de teléfono y reinicio de la app, y nunca retrocede.
2. **Reglas estrictas de disparo en `ChatRoomView` (cuándo SÍ y cuándo NO acusar lectura):**
   - **Condiciones simultáneas obligatorias:** `!widget.readOnly`, `_isAppResumed == true`, rama Chat activa en `MainNavigationView` (o ruta standalone visible), sala en la ruta superior actual (no cubierta por otra página/diálogo), datos cargados de la cuenta actual y elemento efectivamente renderizado tras `addPostFrameCallback`.
   - **Mensajes en línea de tiempo:** Marcar solo los mensajes/novedades de línea de tiempo cuyo bloque esté dentro del rango visible o alcanzado por el scroll al extremo reciente (no usar `!_scroll.hasClients` como «al final»).
   - **Tarjetas antiguas y novedades comerciales/pedido/producto:** Una tarjeta de solicitud, compra o pedido anclada arriba por su fecha de creación **no** se da por leída al abrir la sala en el fondo; su novedad solo se acusa cuando el usuario desplaza hasta hacer visible la tarjeta desplegada, o abre su modal/hoja de detalle (`_focusRequestNotice` / `_focusPurchaseNotice` / acceso directo «Ir a la novedad»). Si una negociación tiene 3 revisiones pendientes y la tarjeta solo muestra el resumen colapsado, marcar únicamente al visualizar el historial/detalle correspondiente.
   - **Eventos excluidos de acuse:** Recibir FCM, tocar un aviso en `ProfileNotificationsView`, listar conversaciones, cargar caché local o entrar en modo administrativo de solo lectura **nunca** acreditan lectura en Chat.
   - **Reintentos ante fallo de red:** Conservar localmente (en memoria con ámbito de cuenta) los IDs pendientes de acuse para reintentarlos al reconectar o volver al primer plano, sin perder novedades llegadas *después* del corte consultado.

---

## 6. Estrategia de deduplicación

Para impedir que un mismo hecho comercial, su mensaje asociado y su notificación multipliquen los contadores:

1. **Unicidad en base de datos por hecho de origen:** Toda proyección de novedad tendrá índice único `(id_usuario_receptor, clase_hecho, clave_hecho)` creada **en la misma transacción** que el hecho origen (`INSERT ... ON CONFLICT DO NOTHING`).
2. **Aislamiento de fuentes secundarias:**
   - `public.neg01_actualizaciones` es exclusivamente señal de invalidación Realtime; nunca genera ni suma novedades.
   - `public.alertas_notificaciones` sigue siendo la bandeja del perfil (`ProfileNotificationsView`); no se suma en paralelo con la bandeja de Chat.
   - Los eventos FCM y callbacks de Realtime (`ChatRealtime`) jamás incrementan contadores en Flutter; solo disparan recarga desde la RPC del servidor.
3. **Deduplicación por tipo de hecho:**
   - **Consulta inicial y su copia histórica:** Las nuevas solicitudes canónicas (`chat03_enviar_solicitud`) no insertan copia en `mensajes`; para datos históricos se mantiene la regla exacta de `unifyMessages()` al calcular el corte previo, evitando contar la solicitud y su copia textual como dos pendientes.
   - **Negociación y compra directa:** La identidad es `(id_actor, clave_operacion)` de `private.eventos_negociacion` (una contraoferta nueva tiene nueva `clave_operacion` y cuenta una vez; un reintento de red con la misma `clave_operacion` retorna el recibo previo sin insertar segunda fila en `eventos_negociacion` ni segunda novedad).
   - **Confirmación de pedido:** Se emite una única novedad `('order_confirmed', id_pedido)` únicamente en la rama de inserción real de `agro_confirmar_pedido` (`resultado = 'confirmado'`). Los reintentos (`resultado = 'existente'` o recibo recuperado) y las consultas de recibo (`agro_consultar_recibo_pedido`) no generan novedad.
   - **Evolución de pedido:** Se emite una única novedad `('order_event', id_evento)` por cada fila nueva de `private.eventos_pedido`. No se suma aparte el `UPDATE` de `public.pedidos`, los asientos de `movimientos_inventario` ni el cambio de `neg01_actualizaciones`.
   - **Cambios relevantes de producto:** Se evalúa el estado final al cierre de la operación del producto/stock y se usa una clave de transición por `(id_producto, id_conversacion, id_usuario_receptor, version_estado_elegibilidad)` de modo que:
     - Múltiples tarjetas de un mismo comprador sobre el mismo producto en una conversación producen **a lo sumo una** novedad por transición efectiva.
     - Reducir stock sin cruzar el umbral comprometido (p. ej. 12 -> 10 para propuesta de 2) o pasar de insuficiente a 0 no emite una novedad repetida.
     - La propia reserva al confirmar un pedido (`agro_confirmar_pedido`) excluye ese pedido de los avisos generales de disponibilidad.

---

## 7. Riesgos de seguridad y concurrencia

| Riesgo | Tipo | Evidencia / Origen | Mitigación requerida |
| --- | --- | --- | --- |
| Edición indebida en `alertas_notificaciones` | Seguridad / RLS | `ProfileNotificationsRepository.markAsRead` hace `UPDATE` directo desde el cliente; el DDL base no está en migraciones locales. | Verificar en remoto (`13_alertas`) que `authenticated` solo tenga `UPDATE (leida)` y política `id_usuario_receptor = auth.uid()`. Si no, usar tabla privada/dedicada de novedades Chat y RPC `SECURITY DEFINER`. |
| Lectura prematura en `IndexedStack` / `readOnly` | Integridad de lectura | `ChatRoomView._markLatestIncomingRead` marca con `!_scroll.hasClients` y `ModuleBranchContainer` mantiene ramas montadas. | Exigir rama activa, ruta superior visible, viewport medido, `!readOnly` y visibilidad real de tarjeta/mensaje antes de llamar la RPC. |
| Exposición de datos de productos ocultos o stock de terceros | Privacidad / RLS | Avisos futuros de cambios en `productos` o `movimientos_inventario`. | No publicar `productos` en Realtime; proyectar mensajes genéricos («Revisa las condiciones de tu propuesta») sin saldo libre, ventas externas ni motivos internos. |
| Acceso a hilos aislados o conversaciones ajenas | Seguridad / Autorización | `private.chat03_hilos_aislados` y URLs/deep-links con UUID manipulados. | Todas las RPCs deben derivar `auth.uid()`, usar `private.chat03_acceso` y filtrar `NOT EXISTS (SELECT 1 FROM private.chat03_hilos_aislados ...)`. |
| Empates de `timestamptz` y carreras entre lectura y llegada de evento | Concurrencia | `chat04_marcar_lectura` usa `max(fecha_hora_envio) <= p_leido_hasta`; `clock_timestamp()` puede empatar o llegar un mensaje durante el acuse. | Acusar novedades por lista explícita de UUIDs visualizados o cursor compuesto `(fecha, id)`; nunca marcar «todo hasta `now()`». |
| Reintentos de RPC o doble disparo FCM/Realtime | Concurrencia / Duplicados | `sendCommercialPush` reintenta 429/5xx; `ChatRealtime` tiene debounce 120 ms y polling de respaldo 30 s. | Unicidad transaccional en BD por evento origen; el cliente nunca suma contadores por señales Realtime/FCM. |
| Cambio de cuenta o cierre de sesión con consultas en vuelo | Estado / Privacidad | `ChatRepository` usa caché estática por `userId:chatId`; el nuevo ViewModel global vivirá sobre todo el árbol. | Etiquetar con versión de cuenta/sesión, limpiar memoria en `signedOut` y descartar respuestas obsoletas. |
| Costo de fan-out al evaluar cambios de producto | Rendimiento / Bloqueos | Un producto popular puede tener múltiples solicitudes/acuerdos históricos. | Indexar por `(id_producto, estado)` en vínculos activos, evaluar solo vínculos elegibles vigentes y posponer la fase de productos (NL06) si la medición remota lo aconseja. |

---

## 8. Archivos que deberán modificarse en CHAT-NL03 (y etapas NL03–NL06)

> **Nota:** Esta lista es una **propuesta de alcance**; en CHAT-NL02 no se modificó ninguno de estos archivos.

### Base de datos y Edge Functions
- **Nuevas migraciones aditivas en `supabase/migrations/`** (sin modificar las existentes):
  - Modelo de proyección/lectura de novedades por conversación y destinatario, migración de corte compatible e índices.
  - RPCs de resumen paginado, contador global y acuse idempotente de lectura.
  - En etapas posteriores (NL05/NL06): ampliación de `private.notify_new_chat_message`, `private.notify_contact_request`, `private.chat06_notificar_evento_comercial`, proyección en `agro_confirmar_pedido` / `private.eventos_pedido`, y evaluación transaccional acotada en `productos` / `movimientos_inventario`.
- `supabase/functions/send-push/index.ts` (en etapa de pedidos/productos, para admitir nuevos `EventType` y contratos push sin alterar los actuales).

### Cliente Flutter
- `lib/main.dart`: registrar el ViewModel global de novedades de Chat por sesión (hermano de `ProfileNotificationsViewModel`).
- `lib/features/main/presentation/views/main_navigation_view.dart`: mostrar el contador global en el destino `'Chat'` tanto en `_buyerDestinations` como en `_producerDestination`.
- `lib/features/chat/data/models/unified_chat.dart` y `lib/features/chat/data/models/chat_conversation.dart`: extender modelos con resumen de novedades, última novedad entrante y referencia de navegación.
- `lib/features/chat/data/repositories/chat_repository.dart` y `lib/features/chat/data/repositories/unified_chat_queries.dart`: reemplazar el `N+1` de `_listUnified()` por la RPC agregada del servidor e integrar la RPC de acuse.
- `lib/features/chat/data/repositories/chat_realtime.dart`: incorporar escucha de señal de lectura/novedad de la cuenta para sincronización entre dispositivos manteniendo el debounce y respaldo.
- `lib/features/chat/presentation/views/chat_list_view.dart`: añadir filtro «Todos / No leídos», orden prioritario por novedades y estado vacío específico.
- `lib/features/chat/presentation/views/chat_room_view.dart`: corregir `_markLatestIncomingRead()` para acusar únicamente mensajes/tarjetas realmente visibles con pestaña y ruta activas, añadir salto/resumen a novedades en tarjetas antiguas y respetar `readOnly`.
- `lib/features/chat/presentation/widgets/conversation_request_card.dart`, `unified_negotiation_details.dart`, `canonical_purchase_card.dart`, `chat_order_section.dart`: mostrar indicador de novedad pendiente en tarjeta/revisión y disparar acuse al visualizar o abrir detalle.
- `lib/features/chat/utils/chat_notification_route.dart` y `lib/core/router/app_router.dart`: admitir navegación a novedades de pedido/producto en NL05/NL06.
- `lib/features/profile/presentation/views/profile_notifications_view.dart`: mantener semántica independiente entre el toque de perfil y el visto de Chat (o sincronización explícita solo si se aprueba).
- `test/`: ampliar `unified_chat_test.dart`, `chat05_realtime_test.dart`, `commercial_notifications_sql_test.mjs`, `ped01_chat_order_test.dart`, `profile_notifications_test.dart`, `main_navigation_view_test.dart` y añadir pruebas específicas de conteo, deduplicación, visibilidad y RLS.

---

## 9. Validación local realizada con PGlite y comprobaciones pendientes en Supabase

### 9.1 Validación local de `agents/inspeccion_chat_nl02.sql`

Se validó [`agents/inspeccion_chat_nl02.sql`](inspeccion_chat_nl02.sql) localmente en **PGlite (PostgreSQL 17.5 WASM)** sin Docker y sin conexión remota:
1. **Base PGlite vacía (sin objetos de Agro+):** ejecutó sin errores, devolvió **93 filas** consolidadas (`seccion, objeto, estado, detalle`), confirmó `transaction_isolation = repeatable read`, `transaction_read_only = on` y revirtió la transacción al terminar con `ROLLBACK` (`transaction_read_only = off`, `read committed`).
2. **Base PGlite con esquema sintético de Agro+ (17 migraciones de chat, notificaciones, negociación, compra directa, pedidos, reservas, índices y avisos aplicadas sobre esquema base):** ejecutó sin errores, devolvió **356 filas** consolidadas (exportables a **357 líneas CSV** con cabecera), verificó las 31 relaciones esperadas, 30 firmas esperadas, 4 triggers esperados (`VINCULADO`), 40 funciones, 71 entradas ACL, 21 relaciones en publicación `supabase_realtime` y la auditoría `13_alertas` sin exponer mensajes privados, datos personales ni secretos.

### 9.2 Comprobaciones pendientes en Supabase remoto

Antes de diseñar las columnas definitivas de CHAT-NL03, debe ejecutarse con autorización [`agents/inspeccion_chat_nl02.sql`](inspeccion_chat_nl02.sql) en el SQL Editor del proyecto Supabase y exportar su resultado único a CSV para verificar:
1. **`13_alertas` (`public.alertas_notificaciones`):** comprobar privilegios efectivos de `authenticated` y `anon` (si `UPDATE` está acotado únicamente a `leida` o abarca más columnas, ausencia de `INSERT/DELETE/TRUNCATE`), políticas RLS reales, índices y política de retención/limpieza.
2. **`02_relacion`, `06_disparador_esperado`, `08_firma`, `09_funcion` y `11_permisos`:** confirmar que el catálogo remoto (incluidas las migraciones de mapas, visitas y Gemini documentadas en `hab062_ventas_pedidos.md`) no tiene discrepancias, triggers deshabilitados o sobrecargas imprevistas.
3. **`12_realtime`:** confirmar las tablas y columnas exactamente publicadas en `supabase_realtime` y que ninguna tabla `private.*` esté expuesta.
4. **Volumen y clientes en uso (consulta complementaria separada si el equipo la autoriza):** estimar número de conversaciones, alertas y solicitudes vigentes por producto para dimensionar índices y confirmar compatibilidad con los APK ya desplegados.
