# AGRO+ — FASE-02.5: Notificaciones de propuestas de transición comercial

## 1. Alcance y estado verificado del entorno

- **Rama y revisión Git:** `feature/products-crud`, `HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`, conservando los cambios preexistentes en `agents/`.
- **Contexto remoto recibido de Supabase:** PostgreSQL `17.11`, `pgcrypto 1.3` y `supabase_vault 0.3.1` instalados; `pg_cron 1.6.4` y `pg_net 0.20.4` disponibles pero **no** instalados; `TimeZone = UTC`, `cron.timezone = GMT`, esquema `cron` ausente y tablas/funciones `FASE-02.1..02.4` aún no desplegadas en remoto.
- **Restricciones cumplidas:** Toda la implementación reside localmente en `Agro/agents/`, sin modificar `main`, `supabase/migrations/`, código Flutter (`lib/`), `.env`, controles comerciales ni Supabase remoto (`pg_cron`, `pg_net` ni FCM externo activados). Las fechas comerciales continúan calculándose explícitamente en `America/Guayaquil` sin alterar la zona horaria global (`UTC`) del servidor.

---

## 2. Diagnóstico del sistema actual de notificaciones y compatibilidad

### 2.1 Infraestructura existente comprobada

1. **Bandeja general en Perfil (`public.alertas_notificaciones` + Realtime + `ProfileNotificationsViewModel`):**
   - Verificado en capturas remotas (`inspeccion_admin_etapa_06_1_resultados.csv` y `resultado_inspeccion_pre_despliegue_qa_01.csv`): posee `id_notificacion`, `id_usuario_receptor`, `titulo` (`varchar(150)`), `mensaje_cuerpo`, `leida` (`boolean DEFAULT false`), `referencia_tipo` (`text`), `referencia_id` (`uuid`) y `creada_en` (`timestamptz DEFAULT now()`).
   - Tiene RLS habilitado (`alertas_select_self`, `alertas_update_self` para `authenticated`) y está publicada en `supabase_realtime`. El rol `authenticated` carece de `UPDATE` global de tabla y conserva privilegio granular por columna (`actualiza_alguna_columna: true`, que el cliente usa únicamente sobre `leida`).
   - Se reutiliza como **proyección visible en la campana existente** (`referencia_tipo = 'propuesta_fase'`, `referencia_id = id_propuesta`), evitando crear una segunda campana o un buzón público redundante.
2. **Módulo de Chat, pedidos y novedades (`chat_nl02_verificacion.md`):**
   - Las conversaciones privadas (`conversaciones_privadas`, `neg01_actualizaciones`, `solicitudes_contacto`) gestionan mensajes y operaciones entre **comprador y productor**.
   - **Decisión de aislamiento:** Las propuestas de transición comercial son avisos operativos **exclusivos del propietario del producto** (sin contraparte compradora), por lo que **no** se inyectan como mensajes ni conversaciones en Chat.
3. **Outbox de FASE-02.3 (`private.fase023_eventos_aviso`):**
   - Ya inserta de forma transaccional e idempotente (`ON CONFLICT (id_propuesta) DO NOTHING`) cada propuesta generada (`id_evento`, `id_propuesta UNIQUE`, `id_productor`, `id_producto`, `fase_origen`, `fase_destino`, `motivo`, `creado_en`, `procesado_en`). Se reutiliza directamente como cola de entrada para FASE-02.5.
4. **Notificaciones Push del teléfono (`dispositivos_fcm` + `PushNotificationsService` + `send-push` v14):**
   - **Infraestructura disponible:** Firebase Cloud Messaging (Android) ya está integrado en Flutter (`firebase_core`, `firebase_messaging`, `public.dispositivos_fcm`) y en la Edge Function `send-push` (HTTP v1 con `FCM_SERVICE_ACCOUNT_JSON` y deduplicación por dispositivo mediante `chat05_reservar_dispositivo_v2` / `chat05_finalizar_dispositivo_v2`). **No se requiere contratar ni instalar otro proveedor push externo.**
   - **Incompatibilidades detectadas con `send-push` actual (Actividad 9):**
     - `send-push/index.ts` exige **JWT de usuario emisor** (`caller.id`) y rechaza entregas cuando `recipientId === caller.id`.
     - Solo admite eventos `contact_request | contact_response | message | negotiation | purchase` (misma restricción aplicada en `chat05_reservar_dispositivo_v2`).
     - En FASE-02.5, el origen es un proceso programado del servidor (`cron` / motor comercial, sin usuario emisor humano) y el destinatario es el propio productor. Además, `pg_net` está disponible pero aún no instalado en Supabase remoto.
     - En Flutter, `ProfileNotificationsView._open()` y `chatNotificationRoute()` todavía no enrutan `referencia_tipo = 'propuesta_fase'` ni `kind = 'phase_proposal'`.

> [!NOTE]
> Estas brechas no bloquean la implementación local en base de datos (`private.fase025_*`, triggers, lectura persistente, cola push desacoplada y contratos RPC), pero **sí** impiden activar el envío push real o la navegación automática en producción hasta habilitar la futura migración de transporte servidor→Edge Function (`pg_net` / Vault) y actualizar Flutter en su etapa correspondiente.

---

## 3. Arquitectura local implementada ([fase025_notificaciones_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase025_notificaciones_local.sql))

### 3.1 Bandeja autoritativa (`private.fase025_notificaciones`) y reutilización del outbox

- **Procesamiento del outbox:**
  - Trigger `fase025_eventos_aviso_despachar` (`AFTER INSERT ON private.fase023_eventos_aviso`) crea el aviso interno, encola el registro push, proyecta la alerta en `public.alertas_notificaciones` (si aplica) y marca `procesado_en` en la misma transacción.
  - Función `private.fase025_sincronizar_avisos(p_propuesta, p_limite)` permite reprocesar con `FOR UPDATE OF ev SKIP LOCKED` cualquier evento pendiente previo al corte o ante interrupciones (se ejecuta automáticamente en bucle durante la instalación como backfill).
- **Unicidad estricta sin duplicados:**
  - `clave_deduplicacion text NOT NULL UNIQUE` con formato `'fase_propuesta:' || id_propuesta || ':c' || ciclo_aviso`.
  - `UNIQUE (id_propuesta, ciclo_aviso)` + índice único parcial `fase025_notificacion_activa_unica_idx ON (id_propuesta) WHERE estado_aviso = 'activo'`.
  - Evaluaciones repetidas del cron el mismo día, concurrencia o reintentos **no** crean avisos ni alertas duplicadas.

### 3.2 Las tres transiciones soportadas y copy seguro

Generado por `private.fase025_construir_contenido(...)`:

| `tipo_transicion` | Transición | Título in-app / push | Cuerpo push (pantalla bloqueada) |
|---|---|---|---|
| `preventa_a_venta_directa` | Preventa → Venta directa | `Propuesta: pasar a Venta directa` *(o `Recordatorio: ...`)* | `Abre Agro+ para revisar la propuesta de cambio de fase.` |
| `venta_directa_a_canales_alternativos` | Venta directa → Canales alternativos | `Propuesta: pasar a Canales alternativos` | `Abre Agro+ para revisar la propuesta de cambio de fase.` |
| `canales_alternativos_a_aprovechamiento_organico` | Canales alternativos → Aprovechamiento orgánico | `Propuesta: Aprovechamiento orgánico` | `Abre Agro+ para revisar la propuesta de cambio de fase.` |

- El cuerpo interno in-app (protegido al titular) identifica únicamente el nombre del lote y la transición requerida; **ningún texto ni payload push incluye saldos disponibles, reservas, pedidos ni precios de referencia**.

### 3.3 Comportamiento por ciclo de vida de la propuesta (trigger `fase025_propuestas_sincronizar_avisos`)

| Cambio en `private.fase023_propuestas` | Efecto en `private.fase025_notificaciones` | Efecto en `private.fase025_cola_push` | Efecto en `public.alertas_notificaciones` |
|---|---|---|---|
| **Generada** (`pendiente`) | Crea ciclo `1`, `estado_aviso = 'activo'`, `leida_en = NULL` | Encola 1 ítem con `clave_entrega` determinística (`pendiente_configuracion_remota`) | Inserta proyección (`referencia_tipo = 'propuesta_fase'`, `referencia_id = id_propuesta`) |
| **Pospuesta** (`pendiente -> pospuesta`) | `estado_propuesta = 'pospuesta'`, `estado_aviso = 'archivado'` | Cancela envíos aún no despachados (`estado = 'cancelado'`) | Marca `leida = true` para evitar globo activo mientras está pospuesta |
| **Reactivada** (`pospuesta -> pendiente`) | Archiva ciclo previo (si existiera) y abre **nuevo ciclo (`ciclo_aviso + 1`)** no leído (`leida_en = NULL`, `estado_aviso = 'activo'`) | Encola 1 ítem nuevo con nueva `clave_entrega` para el ciclo reactivado | Marca `leida = true` la proyección previa y crea proyección nueva |
| **Aceptada** (`pendiente/pospuesta -> aceptada`) | Último ciclo pasa a `estado_propuesta = 'aceptada'`, `estado_aviso = 'resuelto'`, conserva/marca `leida_en` | Cancela envíos pendientes (`cancelado`) | Marca `leida = true` |
| **Rechazada** (`pendiente/pospuesta -> rechazada`) | Último ciclo pasa a `estado_propuesta = 'rechazada'`, `estado_aviso = 'resuelto'`, guarda `motivo_cierre`, marca `leida_en` | Cancela envíos pendientes (`cancelado`) | Marca `leida = true` |
| **Obsoleta** (`pendiente/pospuesta -> obsoleta`) | Último ciclo pasa a `estado_propuesta = 'obsoleta'`, `estado_aviso = 'archivado'`, guarda `motivo_invalidacion` en `motivo_cierre`, marca `leida_en` | Cancela envíos pendientes (`cancelado`) | Marca `leida = true` (elimina avisos obsoletos de la campana) |

### 3.4 Diferenciación: notificación interna vs push móvil (`private.fase025_cola_push`)

- **Interna (in-app):** Visible de inmediato tras la evaluación del servidor mediante `agro_listar_notificaciones_fase`, `agro_contar_notificaciones_fase` y `public.alertas_notificaciones` (`supabase_realtime`).
- **Externa (push FCM):** Desacoplada en `private.fase025_cola_push` (sin realizar llamadas HTTP dentro de transacciones comerciales). Mientras `pg_net` / transporte remoto sigan deshabilitados, las filas nacen en estado `'pendiente_configuracion_remota'`. Cuando se habilite en una etapa posterior, `private.fase025_reclamar_lote_push(p_limite)` reserva entregas con `FOR UPDATE SKIP LOCKED`, revalida que la propuesta siga `'pendiente'` y pertenezca al mismo propietario antes de enviar, y `private.fase025_confirmar_entrega_push(...)` registra `'enviado'`, `'omitido_sin_dispositivos'`, `'fallo_temporal'` o `'cancelado'` conservando la misma `clave_entrega` para deduplicación en `send-push` / Android `tag`.

---

## 4. Contratos autenticados y deep-link para Flutter

Todas las RPC públicas usan `SECURITY DEFINER`, `SET search_path = ''`, exigen `auth.uid() IS NOT NULL` y `private.has_role('producer') IS TRUE`, validan `id_productor = actor` y **solo** otorgan `EXECUTE` a `authenticated`:

1. **`public.agro_contar_notificaciones_fase()`** (`STABLE`): retorna `{ no_leidas, activas_pendientes, ultima_generada_en }` exclusivamente de avisos `'activo'` con propuesta `'pendiente'`.
2. **`public.agro_listar_notificaciones_fase(p_estado, p_solo_no_leidas, p_despues, p_despues_id, p_limite)`** (`STABLE`): paginación por keyset sobre `'activas' | 'todas' | 'resueltas' | 'archivadas'`; incluye `requiere_datos` y objeto `navegacion`:
   - `kind`: `'phase_proposal'`
   - `proposal_id`, `product_id`, `notification_id`
   - `route`: `'/products/<id_producto>?propuesta=<id_propuesta>'`
3. **`public.agro_marcar_notificaciones_fase_leidas(p_ids uuid[], p_todas_pendientes boolean)`** (`VOLATILE`): marca `leida_en` de forma persistente e idempotente **solo** sobre filas del productor autenticado y sincroniza `leida = true` en `public.alertas_notificaciones`. Además, el trigger `fase025_alertas_publicas_marcar_leida` sincroniza en sentido inverso cuando `ProfileNotificationsView` marca `leida = true` en `alertas_notificaciones`.
4. **`public.agro_resolver_notificacion_fase(p_referencia uuid)`** (`STABLE`): acepta `id_notificacion` o `id_propuesta` (desde campana o payload FCM), exige titularidad en aviso + propuesta + producto (falla con `42501` si es ajeno o cambió de dueño) y retorna `ruta_flutter`, `parametros_ruta`, `accion_disponible`, `motivo_no_disponible` y `requiere_datos` **sin** marcar lectura automáticamente ni mutar datos comerciales.

---

## 5. Pruebas ejecutadas y distinción de alcance

### 5.1 Verificado localmente en PostgreSQL 17 real (clúster temporal desechable en `127.0.0.1`)

- **[pruebas_fase025_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase025_local.cjs): 5/5 grupos aprobados**:
  1. **Seguridad, RLS, aislamiento y validaciones:** tablas y funciones `private.fase025_*` cerradas a `PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor`; rechazo `42501` a anónimo, comprador y admin no productor; aislamiento completo entre dos productores (`u(1)` vs `u(2)`).
  2. **Tres transiciones, backfill de outbox, cola push y deep-link:** backfill de `fase023_eventos_aviso` previos, disparo en tiempo real para las tres transiciones, mensajes seguros sin datos sensibles y contrato `agro_resolver_notificacion_fase` equivalente por `id_notificacion` e `id_propuesta`.
  3. **Deduplicación ante cron, concurrencia e invariancia comercial:** múltiples ejecuciones cron y dos sesiones concurrentes en `fase025_sincronizar_avisos` (`SKIP LOCKED`) sin avisos ni push duplicados; huella criptográfica idéntica en las 9 tablas comerciales/inventario/pedidos al consultar, contar, resolver y marcar lectura.
  4. **Ciclo completo:** lectura persistente e idempotente, sincronización bidireccional con `alertas_notificaciones.leida`, posposición (archivado + cancelación push), reactivación en fecha futura (nuevo ciclo `2` no leído sin duplicar), aceptación, rechazo desde estado pospuesto e invalidación `obsoleta` tras transición manual.
  5. **Cola push simulada y cierre masivo:** marcado masivo `p_todas_pendientes = true` idempotente y exclusión de resueltas en contadores.
- **Regresión completa ejecutada tras los cambios de FASE-02.5:**
  - `pruebas_fase021_local.cjs`: **8/8 grupos aprobados**.
  - `pruebas_fase022_local.cjs`: **7/7 grupos aprobados**.
  - `pruebas_fase023_local.cjs`: **10/10 grupos aprobados**.
  - `pruebas_fase024_local.cjs`: **6/6 grupos aprobados**.
  - **Total:** **36/36 grupos aprobados** localmente en PostgreSQL 17.
  - **Fallidas / omitidas:** `0` fallidas, `0` omitidas en el conjunto local ejecutado.

### 5.2 Pruebas simuladas localmente vs comprobaciones reales pendientes

- **Simulado localmente (NO real):**
  - El grupo 5 de `pruebas_fase025_local.cjs` simula el consumidor de cola cambiando manualmente una fila de `'pendiente_configuracion_remota'` a `'pendiente_envio'` y ejecutando `private.fase025_reclamar_lote_push` + `private.fase025_confirmar_entrega_push` (`fallo_temporal` → reintento → `enviado`). No se invocó `pg_net`, la Edge Function `send-push` ni la API de Firebase FCM.
  - Se añadió localmente en el fixture la columna `leida` y las políticas RLS de `public.alertas_notificaciones` para reproducir la estructura remota observada en las capturas QA.
- **No probado todavía (fuera de alcance local):**
  - Entrega real HTTP/FCM end-to-end hacia dispositivos Android reales ni navegación Flutter en UI.

---

## 6. Riesgos, bloqueos y necesidad de inspección remota

1. **Bloqueos para activar en producción:**
   - Requiere decidir y migrar formalmente `FASE-02.1..02.5` a `supabase/migrations/`.
   - Requiere extender `send-push` (o añadir endpoint interno autorizado con secreto/Vault) + instalar `pg_net` si se desea push cuando la app está cerrada.
   - Requiere implementar la lectura de `?propuesta=<id_propuesta>` en `AppRouter` / `ProductDetailView` y manejar `referencia_tipo = 'propuesta_fase'` en `ProfileNotificationsView` / `agroFcm`.
2. **Inspección adicional del esquema remoto:**
   - **No** se generó un nuevo script SQL porque los metadatos remotos de `alertas_notificaciones` y `dispositivos_fcm` ya constan en las capturas QA/etapa 06.1 y en la inspección FASE-02.4 recién recibida.
   - Únicamente queda pendiente (si el equipo aún no lo ejecutó antes de CHAT-NL03) correr el guion ya existente [inspeccion_chat_nl02.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/inspeccion_chat_nl02.sql) para confirmar los privilegios granulares por columna de `public.alertas_notificaciones` (`sección 13_alertas`), dado que en las capturas anteriores `anon` conservaba grants de tabla bloqueados solo por RLS.
