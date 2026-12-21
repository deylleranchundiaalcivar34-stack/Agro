# ORG-04 · Integración de ofertas orgánicas con el sistema de chat

Implementación local validada en PostgreSQL 17 sobre la rama `feature/products-crud` (`HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`), posterior a `ORG-03`, `CHAT-03/04/05`, `NEG-01`, `COMP-01`, `PED-01` y `HAB-02`.

Archivos de trabajo (fuera de `supabase/migrations`):
- [organico04_chat_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico04_chat_local.sql)
- [pruebas_organico04_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico04_local.cjs)
- [organico04_chat.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico04_chat.md)

---

## 1. Arquitectura e identificación del contexto orgánico

En lugar de duplicar tablas de conversaciones o relajar `estado_publicacion = true` en `public.productos`, el contexto se fija en el servidor sobre `public.solicitudes_contacto`:

- **Columnas e invariantes en `public.solicitudes_contacto`:**
  - `contexto text NOT NULL DEFAULT 'comercial'`
  - `ciclo_organico bigint`
  - `CONSTRAINT org04_contexto CHECK ((contexto='comercial' AND ciclo_organico IS NULL) OR (contexto='organico' AND ciclo_organico IS NOT NULL AND ciclo_organico>=0 AND id_chat IS NULL))`
  - Todas las solicitudes existentes conservan automáticamente `contexto = 'comercial'`.
- **Unicidad separada por contexto y ciclo:**
  - `org04_pendiente_comercial`: único pendiente en `contexto = 'comercial'` por `(id_producto, id_comprador)`.
  - `org04_consulta_vigente`: única consulta vigente (`pendiente` o `aceptada`) en `contexto = 'organico'` por `(id_producto, id_comprador, ciclo_organico)`.
  - `private.org04_ciclo(public.productos)` calcula el ciclo actual a partir del último retiro en `private.org03_recibos` (`accion = 'retirar'`), exigiendo además `private.org03_lotes.activa = true` y `(private.org03_saldo(p)->>'visible')::boolean = true`. Al retirar y volver a ofrecer más adelante, se abre un nuevo ciclo sin colisionar ni reescribir consultas previas.
- **Vista `public.chat03_tarjetas_solicitud`:**
  - Recreada con `security_invoker = true` añadiendo `contexto` al final de la proyección para distinguir tarjetas comerciales y orgánicas en la conversación compartida de la pareja `(usuario_menor, usuario_mayor)`.
- **Conservación de `public.productos.estado_publicacion = false`:**
  - Las consultas orgánicas mantienen la publicación oculta para ventas y no amplían políticas globales de `SELECT` sobre `productos`.

---

## 2. Contratos RPC definitivos (ORG-04 y entrada para ORG-05)

### A. `public.agro_consultar_oferta_organica`
- **Firma:** `(p_solicitud uuid, p_producto uuid, p_cantidad numeric, p_mensaje text) RETURNS uuid`
- **Seguridad:** `SECURITY DEFINER`, `SET search_path = ''`, `EXECUTE` exclusivo para `authenticated` (revocado para `PUBLIC` y `anon`).
- **Comportamiento:**
  1. Exige `auth.uid()` con rol `buyer` o `producer` y excluye al productor titular (`p.id_productor <> actor`).
  2. Serializa por `p_solicitud` (reintento idempotente con los mismos argumentos y contexto; error `22023` si cambia cualquier dato o `contexto`).
  3. Bloquea `public.productos FOR SHARE`, coordinando la serialización con `agro_ofrecer_organico` / `agro_retirar_oferta_organica` (`FOR UPDATE`).
  4. Valida mediante `private.org04_ciclo` y el trigger `private.org04_validar` que la oferta esté en Aprovechamiento orgánico, activa, libre de compromisos comerciales y con disponibilidad positiva compatible con `unidad_medida`.
  5. Reutiliza `public.conversaciones_privadas` de la pareja e inserta la fila en `public.solicitudes_contacto` con `contexto = 'organico'`. Devuelve `id_conversacion`.

### B. `public.agro_contexto_consulta`
- **Firma:** `(p_solicitud uuid) RETURNS jsonb`
- **Seguridad:** `SECURITY DEFINER`, `SET search_path = ''`, `EXECUTE` exclusivo para `authenticated`, acceso restringido a `(id_comprador, id_destinatario)` mediante `private.chat03_acceso(..., false)`.
- **JSON devuelto:**
  - `id_solicitud`, `id_conversacion`, `id_producto`, `contexto`, `ciclo_organico`, `estado_solicitud`
  - `producto_nombre`, `unidad`, `cantidad_solicitada`
  - `oferta_disponible` (`boolean`: `true` solo si sigue activa en el mismo ciclo orgánico; `false` si fue retirada o quedó no visible)
  - `disponible_organico` (`numeric | null`: saldo disponible actual cuando `oferta_disponible = true`; nunca expone `precio_unitario`, dirección ni coordenadas)
  - `puede_escribir` (`boolean`: `private.chat03_acceso(id_conversacion, true)`)
  - `permite_operaciones_comerciales` (`boolean`: `false` en `'organico'`, `true` en `'comercial'`)
  - `permite_entrega_organica` (`boolean`: `contexto = 'organico' AND estado_solicitud = 'aceptada' AND oferta_disponible` — gancho para ORG-07)

### C. Contratos reutilizados sin duplicación
- **Responder solicitud:** `public.chat03_responder_solicitud(p_solicitud uuid, p_aceptar boolean) RETURNS uuid`.
  - Si se intenta **aceptar** (`true`) una consulta orgánica después de retirar, agotar o bloquear la oferta, el trigger `private.org04_validar` lo rechaza con `42501` (`Oferta no disponible`) o `23514`.
  - **Rechazar** (`false`) sigue permitido para limpiar solicitudes pendientes tras un retiro.
- **Mensajes y lectura persistente:** `public.mensajes`, `public.chat04_lecturas`, `public.chat04_marcar_lectura(p_hilo, p_leido_hasta)`. Las conversaciones ya aceptadas conservan `habilitada_en IS NOT NULL` tras el retiro de la oferta para que los participantes continúen coordinando, mostrando `oferta_disponible: false`.

---

## 3. Bloqueo comercial en servidor y privacidad

- **Negociaciones de precio (`NEG-01`):** `private.neg01_contexto(p_solicitud)` exige `s.contexto = 'comercial'`. Tanto `neg01_operar` como `neg01_consultar` y `agro_confirmar_pedido` rechazan cualquier `p_solicitud` orgánica con SQLSTATE `42501`.
- **Compras directas (`COMP-01`), reservas (`PED-01`), ventas externas y ajustes comerciales:** siguen bloqueados por `agro_negociacion_elegible`, `fase = 'venta directa'`, `agro_motivo_inventario` (`ultimo.tipo <> 'destino_organico'`) y controles comerciales.
- **Productos que transicionan comercial → orgánico:**
  - Las solicitudes previas mantienen `contexto = 'comercial'` de forma inmutable (`private.org04_validar` impide mutar `contexto`).
  - Se conserva el historial completo de chats, mensajes, negociaciones y pedidos anteriores.
  - Al encontrarse en Aprovechamiento orgánico, el servidor impide aceptar negociaciones comerciales pendientes (`P0001`/`23514`) o iniciar compras directas sobre ese producto.
- **Inmutabilidad del inventario comercial:** ninguna operación de ORG-04 escribe en `productos`, `movimientos_inventario`, `pedidos`, `detalles_pedido`, `reservas_pedido` ni `ventas_externas`.

---

## 4. Notificaciones y compatibilidad con `send-push`

- `private.notify_contact_request()` conserva exactamente `referencia_tipo = 'solicitud_contacto'` y `referencia_id = new.id_solicitud`, adaptando únicamente título y cuerpo cuando `new.contexto = 'organico'` (`Nueva consulta orgánica` / `El productor aceptó tu consulta orgánica`), sin alterar el texto de consultas comerciales.
- `public.chat05_reclamar_push`, `private.chat05_push_emitidos` y `private.notify_new_chat_message()` siguen deduplicando exactamente por `(evento, referencia)` sin requerir cambios ni despliegue de la Edge Function `send-push`.

---

## 5. Resultados de pruebas locales en PostgreSQL 17

Ejecución realizada el 18 de diciembre de 2026 contra clúster temporal PostgreSQL 17.12 (`127.0.0.1:57489`, `wal_level = logical`, detenido y limpiado al finalizar):

1. **Regresión `pruebas_organico03_local.cjs`:** **5/5 grupos aprobados** (código salida `0`).
2. **Suite `pruebas_organico04_local.cjs`:** **4/4 grupos aprobados** (código salida `0`), verificando:
   - Alta por comprador (`buyer`) y segundo productor (`producer`).
   - Rechazo a `anon`, sesión vacía, `admin` sin rol comprador/productor, titular consultándose a sí mismo, ofertas retiradas/privadas/comerciales y disponibilidad cero o excedida.
   - Reintento idempotente con mismo `p_solicitud`, rechazo por reutilización de clave (`22023`) y unicidad en el mismo ciclo (`23505`).
   - Retiro concurrente real entre dos sesiones (`pg_blocking_pids > 0`) serializado sin crear solicitudes huérfanas.
   - Conservación de conversaciones aceptadas tras el retiro (`oferta_disponible: false`, `puede_escribir: true`), rechazo de pendientes previas (`42501`) y apertura de nuevo ciclo al volver a ofrecer.
   - Aislamiento frente a terceros, `0` filas visibles en `public.productos` y ocultamiento de `precio_unitario` y coordenadas.
   - Bloqueo en servidor de `neg01_operar`, `neg01_consultar`, `comp01_operar`, `agro_registrar_venta_externa`, `agro_ajustar_inventario_libre` y `agro_confirmar_pedido` desde contexto orgánico.
   - Transición comercial → orgánico conservando historial comercial sin convertir silenciosamente su `contexto` ni permitir operaciones comerciales nuevas incompatibles.
   - Integridad exacta de instantáneas comerciales (`snapshotInicial`) y compatibilidad de alertas/lecturas (`alertas_notificaciones`, `chat04_marcar_lectura`, `chat05_reclamar_push`).

---

## 6. Integración requerida en Flutter (ORG-05) y compatibilidad con ORG-07

1. **Inicio de consulta orgánica:** en el catálogo/detalle de Aprovechamiento orgánico reutilizar `ContactRequestsRepository` generando un UUID `p_solicitud` por intención e invocar `agro_consultar_oferta_organica(p_solicitud, p_producto, p_cantidad, p_mensaje)` en lugar de `chat03_enviar_solicitud`.
2. **Renderizado en la conversación:** leer `contexto` en `chat03_tarjetas_solicitud` e invocar `agro_contexto_consulta(id_solicitud)`.
   - Cuando `contexto == 'organico'`: ocultar formularios/botones de negociación de precios (`NEG-01`), compra directa (`COMP-01`), confirmación comercial (`PED-01`) y venta externa.
   - Mostrar badge «Aprovechamiento orgánico» y, si `oferta_disponible == false`, mostrar el aviso «Oferta ya no disponible» manteniendo habilitado el envío de mensajes si `puede_escribir == true`.
3. **Preparación para ORG-07 (entregas orgánicas):** ORG-07 podrá apoyarse en `permite_entrega_organica` y en `(id_solicitud, id_producto, ciclo_organico, id_comprador, id_destinatario)` sin migrar ni reestructurar las conversaciones ya creadas por ORG-04.

---

## 7. Riesgos y estrategia de migración

- **Dependencias previas:** requiere que `ORG-03` (`private.org03_lotes`, `private.org03_saldo`, `private.org03_recibos`) y `CHAT-03/04/05` (`conversaciones_privadas`, `solicitudes_contacto.id_conversacion`, `chat05_reclamar_push`) estén instalados antes de aplicar la migración formal de ORG-04.
- **Compatibilidad de clientes antiguos:** los clientes Flutter previos a ORG-05 siguen llamando a `chat03_enviar_solicitud` (`contexto = 'comercial'`), funcionando sin cambios para productos publicados y recibiendo rechazo seguro ante productos orgánicos privados.
- **Estrategia de despliegue:** instalar en una sola migración transaccional con `lock_timeout` acotado, validar JWT reales (`buyer`, `producer`, `admin` en modo productor, tercero, `anon`) tras el corte, mantener la exposición en Flutter detrás de feature flag en ORG-05 hasta finalizar la verificación en dispositivo.
