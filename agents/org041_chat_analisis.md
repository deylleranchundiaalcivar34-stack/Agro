# ORG-04.1 — Análisis y diseño: Integración del aprovechamiento orgánico con el sistema de chat

**Fecha:** 18 de diciembre de 2026  
**Repositorio y rama:** `Agro` en `feature/products-crud` (`HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`)  
**Estado de flags verificados:** `AGRO_AGRICULTURAL_TYPES_ENABLED=false` (FASE-07.4 completada localmente; no activada).  
**Alcance:** Análisis y diseño de arquitectura sin modificaciones funcionales ni escrituras remotas, conservando todos los cambios preexistentes del árbol de trabajo (incluidos artefactos locales previos de `ORG-03`, `ORG-04` preliminar, `CHAT-NL02` y `FASE-07.4`).

---

## 1. Diagnóstico del funcionamiento actual

### 1.1 Estado verificado de ORG-01, ORG-02 y ORG-03
- **ORG-01 ([organico01_analisis.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico01_analisis.md)):** El productor conserva lotes en fase `Aprovechamiento orgánico` con `estado_publicacion = false` y consulta recomendaciones de abono/compostaje, pero no contaba con oferta voluntaria ni contacto habilitado sin romper la privacidad ni el libro de inventario.
- **ORG-02 (documentado en [organico03_ofertas.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico03_ofertas.md)):** Según la inspección autorizada reportada por el responsable, existen la transición orgánica y los controles comerciales habilitados, no existía columna de oferta en `public.productos` y existe un lote oculto histórico de 5 lb sin libro de movimientos, sin pedidos abiertos, reservas ni anomalías.
- **ORG-03 ([organico03_ofertas_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico03_ofertas_local.sql), [organico03_ofertas.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico03_ofertas.md)):** Implementado y validado localmente (5/5 grupos en PostgreSQL 17; aún no desplegado en Supabase remoto). Introduce:
  - Estado privado en `private.org03_lotes` y recibos idempotentes en `private.org03_recibos`, con RLS y privilegios revocados.
  - Trigger `org03_proteger` sobre `public.productos` que impide `estado_publicacion <> false` en `Aprovechamiento orgánico` e invalida consentimiento si cambian fase, titular, cantidad o unidad.
  - Funciones `private.org03_libre(uuid)` y `private.org03_saldo(public.productos)` para acreditar disponibilidad libre sin compromisos (`pedidos` legados o `reservas_pedido`) y distinguir `origen` (`conciliacion` vs `destino_organico`).
  - RPCs `public.agro_consultar_mi_disponibilidad_organica`, `public.agro_conciliar_organico_historico`, `public.agro_ofrecer_organico`, `public.agro_retirar_oferta_organica` y el catálogo público paginado `public.agro_listar_ofertas_organicas(p_despues, p_limite)` que expone exactamente 6 columnas: `id_producto`, `nombre`, `fotografia`, `cantidad`, `unidad` y `zona`.

### 1.2 Arquitectura actual de chat, solicitudes, notificaciones y contadores
- **Conversación unificada por pareja (`supabase/migrations/20261208000002_chat_conversaciones_unificadas.sql`):**
  - `public.conversaciones_privadas` mantiene una sola sala por pareja `(usuario_menor, usuario_mayor)` (`usuario_menor < usuario_mayor`), habilitada para escribir cuando `habilitada_en IS NOT NULL`.
  - `public.mensajes` admite mensajes ligados a `id_conversacion` o a hilos históricos (`conversaciones_chats_historicos`), bajo políticas `chat03_mensaje_*` y `private.chat03_acceso(p_id, p_escritura)`.
  - Las escrituras directas del cliente sobre `public.solicitudes_contacto` y `public.chats_negociacion` están revocadas y bloqueadas con políticas `RESTRICTIVE` (`chat03_cierre_insert_solicitud`, `chat03_cierre_update_solicitud`); toda apertura o respuesta pasa por RPC `SECURITY DEFINER`.
- **Solicitudes de contacto (`solicitudes_contacto` y `chat03_tarjetas_solicitud`):**
  - `public.chat03_enviar_solicitud(p_solicitud, p_producto, p_cantidad, p_mensaje)` exige sesión activa, rol `buyer` o `producer`, idempotencia por `p_solicitud`, bloqueo `FOR SHARE` en `public.productos`, titular distinto (`id_productor <> actor`), `estado_publicacion IS TRUE` y `cantidad_disponible > 0`.
  - `public.chat03_responder_solicitud(p_solicitud, p_aceptar)` valida `id_destinatario = auth.uid()`, actualiza `estado_solicitud` y fija `conversaciones_privadas.habilitada_en = now()` al aceptar.
  - La vista `public.chat03_tarjetas_solicitud` (`WITH (security_invoker = true)`) expone actualmente las tarjetas dentro de la línea temporal del chat sin distinguir aún contexto comercial vs. orgánico.
- **Notificaciones internas, Push y Realtime (`20261208000002`, `20261208000004`, `20261210001317`, `send-push/handler.ts`, `ChatRealtime`):**
  - Los triggers `solicitudes_contacto_notify_insert`, `solicitudes_contacto_notify_response` y `mensajes_notify_chat_participant` insertan en `public.alertas_notificaciones` (`referencia_tipo` `'solicitud_contacto'` o `'chat'`).
  - `public.chat05_autorizar_push_v2` autoriza `contact_request`, `contact_response` y `message` validando pertenencia a `conversaciones_privadas` (sin exigir `estado_publicacion = true` en `productos`).
  - `ChatRealtime` escucha `mensajes`, `solicitudes_contacto`, `chats_lecturas`, `chat04_lecturas`, `conversaciones_privadas` y `neg01_actualizaciones`.
- **Contadores de lectura y novedades ([chat_nl02_verificacion.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/chat_nl02_verificacion.md), `UnifiedChatQueries`):**
  - `UnifiedChat.unread` cuenta mensajes ajenos posteriores a `chat04_lecturas` / `chats_lecturas` (vía `chat04_marcar_lectura`) y `UnifiedChat.pending` cuenta `requests.where((r) => r.canRespond(currentUserId))`.
  - Las brechas generales de novedades unificadas (contabilizar negociaciones, compras directas, pedidos, filtro Todos/No leídos y badge en barra inferior) pertenecen al frente `CHAT-NL`, no a un sistema paralelo orgánico.
- **Cliente Flutter actual ([ContactProducerButton](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/presentation/widgets/contact_producer_button.dart), [ContactRequestsRepository](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/repositories/contact_requests_repository.dart), [ChatRoomView](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/presentation/views/chat_room_view.dart)):**
  - `ContactProducerButton._canSend` exige `product.isPublished && availableQuantity > 0 && (isPresale || isDirectSale || isAlternativeChannels)`.
  - `ContactRequest.buildInitialMessage` redacta un texto comercial solicitando **precio**.
  - `ChatRoomView` adjunta automáticamente `UnifiedNegotiationDetails` a toda `ConversationRequestCard` aceptada cuando `neg01Enabled` está activo.

---

## 2. Componentes reutilizables

| Capa | Componente existente | Uso en ORG-04 |
| --- | --- | --- |
| Base de datos — Oferta | `private.org03_lotes`, `private.org03_recibos`, `private.org03_libre`, `private.org03_saldo` | Verificación en servidor de vigencia, disponibilidad libre y último retiro antes de abrir o aceptar una consulta orgánica. |
| Base de datos — Sala | `public.conversaciones_privadas`, `public.mensajes`, `private.chat03_acceso` | Canal único por pareja `(usuario_menor, usuario_mayor)` sin duplicar salas, almacenamiento ni políticas de adjuntos (`storage.objects`). |
| Base de datos — Tarjetas | `public.solicitudes_contacto`, `public.chat03_tarjetas_solicitud`, `public.chat03_responder_solicitud` | Registro, aceptación/rechazo e historial de consultas; requiere diferenciación de contexto e invariante orgánico. |
| Lecturas y Push | `public.chat04_lecturas`, `public.chat04_marcar_lectura`, `public.chat05_autorizar_push_v2`, `private.chat05_entregas_v2`, `send-push` | Acuse de mensajes no leídos, deduplicación por dispositivo y envío FCM sin modificar `send-push`. |
| Alertas y enrutamiento | `public.alertas_notificaciones`, `public.chat06_resolver_aviso`, `chatNotificationRoute` | Navegación directa desde perfil o push hacia `/chat/<id_conversacion>?solicitud=<id_solicitud>`. |
| Flutter | `ContactRequestsRepository` (diario + clave v4/v5), `ChatRepository`, `UnifiedChatQueries`, `ChatRealtime`, `ConversationRequestCard` | Transporte Realtime, idempotencia de envío, listado y renderizado en sala extendido por contexto. |

---

## 3. Bloqueos y dependencias

### 3.1 Bloqueos técnicos actuales en SQL y Flutter
1. **Bloqueo de visibilidad pública (`chat03_enviar_solicitud` y `productos` RLS):** `private.chat03_enviar_solicitud` rechaza con SQLSTATE `42501` («Producto no disponible para consulta») cualquier producto con `estado_publicacion IS DISTINCT FROM true`. Además, las políticas `SELECT` para terceros sobre `public.productos` (`private.can_view_product`) ocultan lotes no publicados, lo cual debe **mantenerse**.
2. **Trigger comercial en producción (`agro_inventario_validar_solicitud`):** Detectado como dependencia histórica en las verificaciones de despliegue de inventario (`lotes_despliegue_qa_03.cjs`), este trigger `BEFORE INSERT` en `public.solicitudes_contacto` valida condiciones comerciales para `chat03_enviar_solicitud`. Si permanece incondicional, bloquearía inserciones con `contexto = 'organico'` aunque provengan de una RPC orgánica dedicada.
3. **Acoplamiento comercial en `NEG-01` / `PED-01` / UI:**
   - `private.neg01_contexto(p_solicitud)` únicamente comprueba `estado_solicitud = 'aceptada'` y pertenencia de participantes en `solicitudes_contacto`; si no exige `contexto = 'comercial'`, una solicitud orgánica aceptada podría usarse para invocar `neg01_operar` (aunque hoy `agro_negociacion_elegible` también exige `estado_publicacion IS TRUE` y fase comercial, conviene cerrar el punto de entrada desde `neg01_contexto`).
   - En Flutter, `ChatRoomView` monta `UnifiedNegotiationDetails` sobre toda solicitud aceptada y `ContactRequest.buildInitialMessage` pregunta por precio.
4. **Índice único actual de solicitudes (`solicitudes_contacto_unica_pendiente_idx`):** Permite una sola solicitud pendiente por `(id_producto, id_comprador)`, sin distinguir ciclo de oferta orgánica ni consultas aceptadas dentro de un mismo ciclo tras un retiro/reactivación.

### 3.2 Dependencias de despliegue e independencia entre frentes
- **Dependencia directa:** ORG-04 requiere previamente las migraciones de **CHAT-03/04/05** (ya instaladas en producción) y las de **ORG-03** (`private.org03_lotes`, `private.org03_saldo`, `private.org03_recibos`, aún pendientes de despliegue formal).
- **Dependencia indirecta:** En la base real, ORG-04 debe verificar e integrar la condición `WHEN (NEW.contexto = 'comercial')` en `agro_inventario_validar_solicitud` (si existe en el esquema remoto tras QA-03).
- **Independencia estricta con automatización de fases:** Las migraciones de ORG-03 y ORG-04 no deben depender de `FASE-07.3` ni alterar `AGRO_AGRICULTURAL_TYPES_ENABLED=false`, ni modificar las migraciones ya aplicadas (`20261218000001..05`).

---

## 4. Propuesta de arquitectura

### 4.1 Identificación del propietario e identificadores de inicio
- En [agro_listar_ofertas_organicas](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico03_ofertas_local.sql#L189-L211), el catálogo público orgánico devuelve únicamente `(id_producto, nombre, fotografia, cantidad, unidad, zona)` y **omite deliberadamente `id_productor`**, precio, dirección exacta y coordenadas.
- Por seguridad y privacidad:
  1. Para iniciar una consulta orgánica, el cliente envía **exclusivamente `p_producto` (UUID de `public.productos`)**, junto con `p_solicitud` (UUID idempotente generado en cliente), `p_cantidad` y `p_mensaje`. Nunca recibe ni envía `id_productor`.
  2. La RPC `SECURITY DEFINER` bloquea `public.productos` (`FOR SHARE`), resuelve `p.id_productor` en el servidor, valida `p.id_productor IS NOT NULL` y `p.id_productor <> auth.uid()`, valida elegibilidad orgánica mediante ORG-03 y crea o reutiliza `conversaciones_privadas` con `(least(actor, p.id_productor), greatest(actor, p.id_productor))`.
  3. Persiste `id_destinatario = p.id_productor` en `public.solicitudes_contacto` y devuelve únicamente `id_conversacion`. Recién entonces, al existir vínculo legítimo en `conversaciones_privadas`, la bandeja de chat muestra el nombre público básico de la contraparte mediante `PublicContactProfile`, sin exponer `productos`, precio ni ubicación privada.

### 4.2 Diferenciación de contexto sin duplicar el chat
- Incorporar en `public.solicitudes_contacto`:
  - `contexto text NOT NULL DEFAULT 'comercial'`
  - `ciclo_organico bigint` (`NULL` para `'comercial'`; `>= 0` para `'organico'`, derivado del último recibo `'retirar'` de `private.org03_recibos` cuando la oferta está activa y visible).
  - `CHECK` garantizando invariante por contexto y que una solicitud orgánica no nace ligada a `id_chat` histórico (`id_chat IS NULL`).
- Mantener índices únicos separados:
  - Comercial: único `estado_solicitud = 'pendiente'` por `(id_producto, id_comprador)` cuando `contexto = 'comercial'`.
  - Orgánico: única consulta vigente (`estado_solicitud IN ('pendiente', 'aceptada')`) por `(id_producto, id_comprador, ciclo_organico)` cuando `contexto = 'organico'`. Así, un usuario no duplica consultas dentro de la misma oferta vigente, pero si el productor retira y reactiva la oferta después, se abre un ciclo nuevo sin colisionar ni mutar el historial previo.
- Extender `public.chat03_tarjetas_solicitud` (`security_invoker = true`) añadiendo `contexto` al final de la vista para mantener compatibilidad posicional y permitir a Flutter distinguir cada tarjeta dentro de la misma conversación por pareja.

### 4.3 Compatibilidad transversal con inventario, pedidos, entregas y fases
- **Inventario (`20261214000000`):** Al entrar a `Aprovechamiento orgánico`, el movimiento `destino_organico` consume el saldo comercial previo dejando `saldo_posterior = 0`. ORG-04 no escribe en `public.productos`, `public.movimientos_inventario`, `private.ventas_externas`, `public.pedidos`, `public.detalles_pedido` ni `private.reservas_pedido`. `estado_publicacion` permanece `false`.
- **Negociaciones (`NEG-01`), Compras directas (`COMP-01`), Pedidos y Reservas (`PED-01`):**
  - Se refuerza `private.neg01_contexto(uuid)` exigiendo `s.contexto = 'comercial'`, bloqueando en servidor `neg01_operar`, `neg01_consultar` y `agro_confirmar_pedido` (`42501`) sobre solicitudes orgánicas.
  - `COMP-01` y ventas externas permanecen bloqueados por exigencia de fase comercial, `estado_publicacion = true` y último movimiento distinto de `destino_organico`.
  - En Flutter, cuando `request.contexto == 'organico'`, no se renderizan `UnifiedNegotiationDetails`, `CanonicalPurchaseCard` ni `ChatOrderSection`.
- **Producto comercial que transiciona a Aprovechamiento orgánico:**
  - Sus `solicitudes_contacto` previas conservan `contexto = 'comercial'` de forma inmutable (el trigger prohíbe mutar `contexto`).
  - Se conservan intactos su historial de chat, negociaciones y pedidos previos.
  - Las operaciones comerciales nuevas quedan bloqueadas en servidor (`agro_negociacion_elegible` exige fase comercial y `estado_publicacion = true`), evitando conversiones silenciosas a consulta orgánica.
- **Compatibilidad con ORG-07 (entregas orgánicas futuras):**
  - El contrato de consulta en sala expone `permite_entrega_organica` (`contexto = 'organico' AND estado_solicitud = 'aceptada' AND oferta_disponible = true`), junto con `(id_solicitud, id_producto, ciclo_organico, id_comprador, id_destinatario)` como ancla estable para registrar entregas netas en ORG-07 descontando sobre el saldo calculado en `private.org03_saldo` sin migrar conversaciones existentes.
- **Compatibilidad con automatización de fases (`FASE-02.1` a `FASE-07.4`):**
  - El motor trata `Aprovechamiento orgánico` como fase terminal (`origen = no_aplica`, sin propuestas comerciales nuevas).
  - Ninguna consulta, aceptación, mensaje o retiro orgánico altera historial de fases, cosechas ni propuestas (`fase023_propuestas`), ni interfiere con `AGRO_AGRICULTURAL_TYPES_ENABLED=false`.

### 4.4 Reutilización de contadores no leídos y notificaciones
- **Mensajes y lectura persistente:** Se reutilizan sin cambios `public.chat04_lecturas`, `public.chat04_marcar_lectura` y la lógica de `UnifiedChat.unread` / `UnifiedChat.pending`.
- **Alertas internas (`alertas_notificaciones`) y Push (`send-push`):**
  - `private.notify_contact_request()` mantiene `referencia_tipo = 'solicitud_contacto'` y `referencia_id = new.id_solicitud`, diferenciando únicamente el título/cuerpo cuando `new.contexto = 'organico'` (`Nueva consulta orgánica` / `El productor aceptó tu consulta orgánica`), sin alterar alertas comerciales ni duplicar filas.
  - `chat05_autorizar_push_v2` y `chat05_reservar_dispositivo_v2` funcionan sin modificar `send-push/handler.ts`, manteniendo intactas las notificaciones de mensajes (`notify_new_chat_message`), negociaciones y pedidos.
  - En coordinación con `CHAT-NL02`: cuando se implemente `CHAT-NL03`, el origen `solicitudes_contacto` con `contexto = 'organico'` queda naturalmente cubierto como novedad de sala por participante sin abrir un subsistema aparte.

---

## 5. Contratos RPC y permisos necesarios

| Objeto | Firma y retorno | Seguridad y permisos | Validaciones y comportamiento |
| --- | --- | --- | --- |
| `public.agro_consultar_oferta_organica` | `(p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text) RETURNS uuid` | `SECURITY DEFINER`, `SET search_path = ''`, `EXECUTE` solo `authenticated` | Exige `auth.uid()` con rol `buyer` o `producer`; lock por `p_solicitud` (idempotente ante mismos argumentos; `22023` si cambian) y `FOR SHARE` sobre `productos`; exige `id_productor <> actor`, `estado_publicacion = false`, `private.org03_ciclo` activo/visible y `p_cantidad <= disponible` respetando `unidad_medida`; crea/reutiliza `conversaciones_privadas` e inserta en `solicitudes_contacto` con `contexto = 'organico'`. |
| `public.agro_contexto_consulta` | `(p_solicitud uuid) RETURNS jsonb` | `SECURITY DEFINER`, `SET search_path = ''`, `EXECUTE` solo `authenticated` | Verifica participante vía `private.chat03_acceso(..., false)`; devuelve `id_solicitud`, `id_conversacion`, `id_producto`, `contexto`, `ciclo_organico`, `estado_solicitud`, `producto_nombre`, `unidad`, `cantidad_solicitada`, `oferta_disponible`, `disponible_organico` (nulo si no vigente), `puede_escribir`, `permite_operaciones_comerciales` y `permite_entrega_organica`. Nunca devuelve `precio_unitario`, dirección ni coordenadas. |
| `public.chat03_responder_solicitud` (reutilizada) | `(p_solicitud uuid, p_aceptar boolean) RETURNS uuid` | Existente (`authenticated`, solo `id_destinatario`) | Al aceptar (`true`) en `contexto = 'organico'`, el trigger `private.org04_validar` exige que la oferta siga activa en el mismo ciclo y con disponibilidad positiva (`42501` si fue retirada/agotada). Rechazar (`false`) siempre se permite para cerrar pendientes obsoletas. |
| `public.chat03_tarjetas_solicitud` (vista actualizada) | Proyección actual + `contexto text` al final | `security_invoker = true`, `SELECT` para `authenticated` | Heredada de RLS de `solicitudes_contacto` (`auth.uid() IN (id_comprador, id_destinatario)`). |
| `private.neg01_contexto` (endurecida) | `(p_solicitud uuid) RETURNS public.solicitudes_contacto` | Privada (`REVOKE ALL`) | Añade condición `s.contexto = 'comercial'`, bloqueando negociaciones y confirmación de pedidos sobre consultas orgánicas (`42501`). |
| `agro_inventario_validar_solicitud` (ajuste condicional en migración formal) | Trigger `BEFORE INSERT` en `solicitudes_contacto` | Privado | Condicionar a `WHEN (NEW.contexto = 'comercial')` para no interferir con consultas orgánicas sin romper validaciones comerciales. |

---

## 6. Flujo de consulta orgánica

```
[Comprador / Otro Productor]
        │
        │ 1. Lista catálogo con agro_listar_ofertas_organicas (sin id_productor ni precio)
        ▼
[Detalle de oferta orgánica]
        │
        │ 2. Genera p_solicitud (UUID v4/v5 en diario local) + cantidad + mensaje sin precio
        │    Llama RPC agro_consultar_oferta_organica(p_solicitud, p_producto, p_cantidad, p_mensaje)
        ▼
[Servidor PostgreSQL]
        ├─ ¿Rol buyer|producer, actor <> titular, ciclo activo/visible, cantidad válida?
        │     ├─ NO ─► Rechaza (42501 / 23514 / 22023) sin crear sala ni fila
        │     └─ SÍ ─► Upsert conversaciones_privadas + INSERT solicitudes_contacto(contexto='organico')
        │               └─ Trigger emite alerta ('solicitud_contacto') + Cliente invoca send-push('contact_request')
        ▼
[Productor titular]
        │
        │ 3. Abre Chat / Solicitudes -> Ve tarjeta con badge orgánico y llama chat03_responder_solicitud
        ├─ ¿Oferta sigue vigente en el mismo ciclo?
        │     ├─ Acepta (vigente) ─► habilitada_en = now(), conversan libremente; push 'contact_response'
        │     ├─ Acepta (retirada) ─► Servidor rechaza (42501 "Oferta no disponible"); solo puede rechazar
        │     └─ Rechaza           ─► estado = 'rechazada'; historial conservado, sin habilitar escritura si no estaba habilitada
        ▼
[Sala compartida]
        └─ agro_contexto_consulta(id_solicitud) gobierna banner ("Oferta no disponible" tras retiro),
           ocultamiento de negociación/compra/pedido y futura acción orgánica ORG-07.
```

---

## 7. Casos especiales y riesgos

1. **Retiro concurrente vs. creación o aceptación de consulta:**
   - *Riesgo:* Un usuario consulta o el productor acepta justo cuando otra sesión ejecuta `agro_retirar_oferta_organica`.
   - *Mitigación:* `agro_ofrecer_organico` / `agro_retirar_oferta_organica` toman `FOR UPDATE` sobre `public.productos`, y `agro_consultar_oferta_organica` / `private.org04_validar` toman `FOR SHARE` sobre `public.productos` y leen `private.org03_lotes` / `org03_saldo` dentro de la misma transacción.
2. **Estado de conversaciones tras retirar, agotar o reactivar una oferta:**
   - *Pendiente al momento del retiro:* No puede aceptarse (`42501`); puede rechazarse (`false`) y conserva registro informativo.
   - *Aceptada antes del retiro:* No pierde mensajes ni `habilitada_en`. Los participantes continúan comunicándose (por ejemplo, para coordinar un retiro físico ya acordado), pero `agro_contexto_consulta` reporta `oferta_disponible: false` y `permite_entrega_organica: false`.
   - *Reactivación posterior:* Incrementa el número de retiro en `private.org03_recibos`, generando un nuevo `ciclo_organico` que habilita consultas nuevas sin sobrescribir las anteriores.
3. **Pareja con historial comercial y orgánico simultáneo:**
   - Debido a que `conversaciones_privadas` es única por pareja `(usuario_menor, usuario_mayor)`, ambos contextos conviven en la misma conversación pero diferenciados por cada `id_solicitud` y su columna `contexto`. No se habilitan mensajes globales sin `habilitada_en`, y cada tarjeta controla de forma independiente si muestra `UnifiedNegotiationDetails` (`comercial`) o detalles orgánicos (`organico`).
4. **Administrador en modo productor (`readOnly` en Flutter):**
   - Si el administrador tiene rol `producer` en servidor, queda restringido por `p.id_productor <> actor` para sus propios lotes y por `readOnly` en la UI cuando navega en modo productor; un administrador sin rol `buyer` ni `producer` es rechazado con `42501`.
5. **Privacidad en alertas, tarjetas y Storage:**
   - `mensajes` y `chat-attachments` validan pertenencia mediante `private.chat03_acceso(..., true)`. Ninguna vista ni RPC de chat consulta o devuelve `precio_unitario`, dirección exacta ni coordenadas de `ubicaciones_productores`.
   - Riesgo residual heredado de ORG-03: validar en producción la procedencia/permisos de `fotografias_producto` (URL Cloudinary) y que el trigger `agro_inventario_validar_solicitud` remoto coincida exactamente con la condición `WHEN (NEW.contexto = 'comercial')`.
6. **Compatibilidad con la base real y estado de trabajo previo:**
   - En el árbol actual de `Agro/agents/` preexisten artefactos locales previos ([organico04_chat_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico04_chat_local.sql), [pruebas_organico04_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico04_local.cjs) y [organico04_chat.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico04_chat.md)) alineados con este diseño, pero aún **no** constituyen migraciones formales ni han sido contrastados contra el esquema remoto mediante inspección de `agro_inventario_validar_solicitud` y `ORG-03`.

---

## 8. Plan de implementación por subetapas

1. **ORG-04.1 (Actual):** Análisis, verificación de bloqueos y aprobación de diseño y contratos en `agents/org041_chat_analisis.md` (sin cambios funcionales).
2. **ORG-04.2 — Implementación y validación SQL local:**
   - Verificar/conciliar los objetos SQL locales de ORG-04 sobre ORG-03 (`contexto`, `ciclo_organico`, `agro_consultar_oferta_organica`, `agro_contexto_consulta`, `chat03_tarjetas_solicitud`, `neg01_contexto`, `notify_contact_request`, trigger condicional `agro_inventario_validar_solicitud`).
   - Ejecutar batería local en PostgreSQL 17 y regresión completa de `ORG-03`, `CHAT-03/04/05`, `NEG-01`, `COMP-01`, `PED-01` e inventario.
3. **ORG-04.3 — Integración Flutter (`ORG-05`):**
   - Extender `ContactRequest` (`contexto`), `ContactRequestsRepository` (`createOrganicWithRetry` / `agro_consultar_oferta_organica`, `fetchOrganicContext`), `ContactRequestFormSheet` (texto inicial sin precio para orgánico) y `ChatRoomView` / `ConversationRequestCard` (badge orgánico, aviso de oferta no disponible tras retiro, supresión de paneles `NEG-01`/`COMP-01`/`PED-01` y botones comerciales), detrás de feature flag independiente desactivado por defecto.
4. **ORG-04.4 — Preparación de migración formal y verificación remota READ ONLY:**
   - Inspeccionar en Supabase remoto el estado de `ORG-03` y la firma/trigger exacto de `agro_inventario_validar_solicitud`.
   - Empaquetar migraciones independientes de `FASE-07.3` respetando `lock_timeout` y validación con JWT reales antes de habilitar el feature flag.

---

## 9. Matriz de pruebas locales y reales

| Caso a verificar | Entorno local (PG 17 / Flutter mock) | Entorno real controlado (Supabase + 2 teléfonos) | Resultado esperado |
| --- | --- | --- | --- |
| Comprador y segundo productor consultan oferta orgánica activa | PG 17 (`SET ROLE`) + Unit/Widget test | JWT `buyer` + JWT segundo `producer` | Crea/reutiliza conversación; devuelve `id_conversacion`; `estado_publicacion` sigue `false`. |
| Propietario intenta consultarse a sí mismo o `anon`/sin rol intenta consultar | PG 17 (`agro_consultar_oferta_organica`) | JWT titular + sesión `anon` | Rechazo `42501`; cero filas insertadas en `solicitudes_contacto`. |
| Oferta privada, retirada, agotada o de fase comercial vía RPC orgánica | PG 17 | Lote retirado / lote comercial | Rechazo `42501` / `23514`; no genera alertas ni conversaciones. |
| Idempotencia de reintento (`p_solicitud`) y bloqueo de duplicado en mismo ciclo | PG 17 (misma clave vs clave nueva mismo ciclo) | Reintento offline / doble pulsación | Misma clave devuelve `id_conversacion` original; cambio de argumentos da `22023`; segunda pendiente da `23505`. |
| Retiro concurrente con creación o aceptación tardía | PG 17 (2 conexiones bloqueando `productos`) | Productor retira y otro consulta/acepta | Creación/aceptación concurrente rechazada; sin solicitudes huérfanas. |
| Conservación de chat aceptado tras retiro y nuevo ciclo al reofrecer | PG 17 + Widget `ChatRoomView` | Retiro tras aceptar + mensaje + reoferta | `oferta_disponible: false`, `puede_escribir: true`, aviso visible; nuevo ciclo admite nueva consulta. |
| Bloqueo comercial en servidor y UI (`NEG-01`, `COMP-01`, `PED-01`, ventas externas) | PG 17 + Widget test `ConversationRequestCard` | Llamada directa RPC con solicitud orgánica + app | SQLSTATE `42501`/`23514`; paneles comerciales ocultos; inventario comercial idéntico. |
| Transición comercial → orgánico con historial previo | PG 17 | Producto comercial pasado a orgánico | Solicitud previa conserva `contexto='comercial'` e historial; nuevas operaciones comerciales bloqueadas. |
| Privacidad (`productos`, precio, dirección, coordenadas, terceros) | PG 17 (`SELECT public.productos`, RLS tercero) | JWT tercero + inspección payload JSON | 0 filas ajenas visibles; `precio_unitario`, dirección y coordenadas ausentes. |
| Notificaciones internas, FCM push y lectura persistente | PG 17 (`alertas_notificaciones`, `chat04_marcar_lectura`, `chat05_autorizar_push_v2`) | 2 dispositivos Android físicos | Alerta correcta al receptor, apertura hacia `/chat/:id?solicitud=...`, acuse persistente al leer; regresiones comerciales intactas. |
