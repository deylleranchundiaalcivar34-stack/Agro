# ORG-07.1 · Análisis técnico y propuesta funcional de entregas orgánicas

20/12/2026 · `feature/products-crud` · `d6019a41919ffee36e8db7706a193f69ba5991c0`

*(Documento exclusivamente analítico; no modifica código funcional ni SQL.)*

---

## 1. Inspección del modelo actual (`ORG-03` + `ORG-04` + `ORG-05`)

- **Lotes orgánicos ([20261219000002_org03_ofertas_aprovechamiento_organico.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql#L70-L95)):**
  - `private.org03_lotes`: PK `id_producto`, `titular`, `unidad` (`kg`, `lb`, `unidad`), `registrada`, `historico`, `confirmada` (`numeric(10,2)`), `activa`, `revision`.
  - `private.org03_recibos`: idempotencia por `(actor, clave)` con comprobación estricta de `(producto, accion, argumentos)`.
  - `private.org03_historia`: bitácora append-only con trigger sobre `org03_control` y eventos iniciales `BASE_HISTORICO`.
  - `private.org03_proteger` (trigger en `public.productos`): mantiene `estado_publicacion = false` y si cambia `(id_fase_actual, id_productor, cantidad_disponible, unidad_medida)` resetea `activa = false`, `confirmada = NULL` e incrementa `revision`.
- **Disponibilidad orgánica (`private.org03_saldo`, `#L226-L300`):**
  - Calcula el saldo acreditado a partir de `confirmada` (para lote histórico conciliado) o del último movimiento `destino_organico` (verificando cadena continua en `movimientos_inventario` y cero compromisos en `org03_libre`).
  - Incluye explícitamente el punto de extensión futuro:
    `-- Punto único para aplicar en el futuro entregas netas vinculadas al origen (ORG-07).`
    `IF cantidad = 0 THEN motivo := 'agotado'; END IF;`
- **Integración previa en chat ([20261219000003_org04_chat_consultas_organicas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql#L379-L396)):**
  - `public.solicitudes_contacto` incorpora `contexto IN ('comercial','organico')` y `ciclo_organico` (`private.org04_ciclo`, igual a `org03_lotes.revision` cuando `activa = true`).
  - `public.agro_contexto_consulta(p_solicitud uuid)` devuelve `'ciclo_organico'`, `'oferta_disponible'`, `'disponible_organico'`, `'permite_operaciones_comerciales' = (contexto = 'comercial')` y el gancho listo **`'permite_entrega_organica' = (contexto = 'organico' AND estado_solicitud = 'aceptada' AND vigente)`**, ya mapeado en Flutter en `ConsultationContext.allowsOrganicDelivery` ([consultation_context.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/models/consultation_context.dart#L48-L72)).

---

## 2. Componentes reutilizables vs componentes nuevos

| Área | Reutilizable directamente | Nuevo necesario en `ORG-07` |
|---|---|---|
| **Control y activación** | `private.org03_control` (`org03_requerir_activa`) o control hijo independiente en `private.org07_control`. | Tabla/control opcional `private.org07_control` si se desea despliegue progresivo separado de `ORG03` (recomendado). |
| **Disponibilidad del lote** | `private.org03_lotes`, `private.org03_libre`, bloqueo `FOR UPDATE` sobre `productos` y `org03_lotes`, punto único en `private.org03_saldo`. | Descuento en `private.org03_saldo` ligado al origen vigente (`id_movimiento` o conciliación) sin tocar `productos.cantidad_disponible` ni `movimientos_inventario`. |
| **Chat y autorización** | `solicitudes_contacto` (`contexto='organico'`), `conversaciones_privadas`, `private.chat03_acceso`, `agro_contexto_consulta`, vista `chat03_tarjetas_solicitud`. | RPCs públicas `agro_organico_entrega_operar(...)` / `agro_listar_entregas_organicas(...)` separadas de `neg01_*` / `comp01_*` / `agro_*_pedido*`. |
| **Persistencia y auditoría** | Patrón `recibos` (`actor`, `clave`, `pg_advisory_xact_lock`) y alertas `public.alertas_notificaciones` + `send-push`. | `private.org07_entregas`, `private.org07_eventos` (idempotencia/auditoría) y trigger/aviso diferenciado sin precio ni monto. |
| **Flutter** | `ConsultationContext.allowsOrganicDelivery`, `ChatRoomView`, `OrganicOfferManagementPanel`, `ProductQuantity`, patrón de recibos UUID v5. | `OrganicDelivery` / `OrganicDeliveriesRepository` / `OrganicDeliverySection` (independientes de `ChatOrderSection` y `ChatOrdersRepository`). |

---

## 3. Análisis de flujo, descuento de saldo, responsabilidades e invariantes

### A. Flujo de entregas parciales y totales dentro del chat
1. **Habilitación:** solo dentro de una `solicitud_contacto` con `contexto = 'organico'`, `estado_solicitud = 'aceptada'` y ciclo vigente (`permite_entrega_organica = true`). Una consulta rechazada, pendiente o comercial jamás admite entregas orgánicas.
2. **Registro de entrega (parcial o total, sin precio ni dinero):** el **productor titular** inicia el registro indicando `cantidad` (`> 0`, máx. saldo neto disponible del origen vigente; entera si `unidad = 'unidad'`) y observación opcional sin datos bancarios/precios.
3. **Confirmación o cancelación:**
   - **Opción A recomendada (dos pasos con apartado inmediato):** al registrar la entrega (`estado = 'pendiente'`), esa cantidad queda **apartada orgánicamente (`comprometida`)** para ese receptor, reduciendo inmediatamente la disponibilidad visible en `agro_listar_ofertas_organicas` y `agro_consultar_mi_disponibilidad_organica` para evitar doble asignación entre varios interesados. El **receptor** confirma recepción (`estado = 'entregada'`), o bien productor/receptor cancelan antes de completar (`estado = 'cancelada'`), liberando la cantidad si el lote sigue activo y sin cambio de fase/libro.
   - **Opción B (un paso directo por productor + acuse opcional):** el productor registra entrega efectiva inmediata sin esperar confirmación del receptor; más simple operativamente, pero con menor validación bilateral de entrega real.

### B. Dónde y cómo descontar sin tocar inventario comercial ni duplicar descuentos
- **Regla fundamental:** **NO insertar movimientos en `public.movimientos_inventario` ni modificar `public.productos.cantidad_disponible`**. Cambiar `productos.cantidad_disponible` dispararía `private.org03_proteger()`, invalidando `org03_lotes.activa/confirmada` e interfiriendo con la conciliación comercial cerrada al pasar a orgánico.
- **Origen ligado (trazabilidad por origen vigente):** cada fila de `private.org07_entregas` registra `(origen_tipo, id_movimiento_origen)` (`'conciliacion'` con `id_movimiento_origen IS NULL`, o `'destino_organico'` con el `id_movimiento` exacto que acreditó el lote). En `private.org03_saldo(p)`, el neto disponible es:
  $$\text{disponible} = \max\Big(0,\; \text{cantidad\_origen} - \sum_{\substack{e \in \text{org07\_entregas} \\ e.\text{id\_producto}=p.\text{id\_producto} \\ e.\text{mismo\_origen} \\ e.\text{estado} \in \{\text{'pendiente'}, \text{'entregada'}\}}} e.\text{cantidad}\Big)$$
  Así nunca se descuentan entregas de un ciclo comercial anterior, nunca se descuenta dos veces un reintento idempotente, y cualquier entrega parcial resta exactamente del saldo vigente.

### C. Responsabilidades por rol
- **Productor titular (`producer` dueño del lote):** conciliar/activar oferta, registrar propuesta de entrega parcial/total dentro del chat aceptado, coordinar entrega física y poder cancelar antes de que el receptor confirme entrega.
- **Receptor (`buyer` o segundo `producer` de la consulta aceptada):** confirmar recepción real cuando reciba el lote orgánico o rechazar/cancelar si no se concretó (con observación opcional), sin poder crear entregas por sí solo ni alterar el saldo del lote.
- **Administrador (`admin` en modo productor o normal):** **sin acceso de escritura** en entregas ni consultas orgánicas (`has_role('producer')` / participante directo y bloqueo read-only).

### D. Concurrencia, idempotencia, RLS y auditoría
- **Serialización por lote:** toda operación de entrega ejecuta `pg_advisory_xact_lock` por `(actor, clave)` + bloqueo en orden determinista `SELECT ... FROM public.productos WHERE id_producto = ... FOR UPDATE` y `private.org03_lotes ... FOR UPDATE` (impide que dos chats simultáneos entreguen más del saldo neto).
- **Idempotencia:** `clave uuid` obligatoria vinculada a `private.org07_eventos(actor, clave)` comparando argumentos exactos (`23505` ante reutilización con otros parámetros, retorno del recibo original ante reintento de red).
- **Seguridad RLS:** tablas `private.org07_entregas` y `private.org07_eventos` con RLS habilitado y `REVOKE ALL` para `PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor`. Solo RPCs `SECURITY DEFINER SET search_path = ''` otorgadas a `authenticated`. Prohibido exponer datos de un receptor en el listado público ni en chats de otros usuarios.

### E. Comportamiento cuando el saldo neto llega a `0`
- Si `disponible = 0`: `private.org03_saldo` asigna `motivo = 'agotado'` y `visible = false`, ocultando de inmediato la oferta en `agro_listar_ofertas_organicas` y bloqueando nuevas `agro_consultar_oferta_organica`.
- Cuando una entrega deja `disponible = 0` (al apartar en `pendiente` o confirmar `'entregada'`): marcar automáticamente `private.org03_lotes.activa = false` e incrementar `revision` **no** borra las entregas pendientes/aceptadas del ciclo en curso (conservando confirmación/cancelación pendiente de las ya creadas vinculadas al mismo `id_movimiento_origen`/conciliación, y devolviendo disponibilidad reofrecible solo si una entrega pendiente se cancela y el titular vuelve a pulsar `Ofrecer producto`). *(Decisión a confirmar con la propietaria: si al cancelarse una `pendiente` tras haberse agotado el saldo se queda privada hasta que el titular reactive `Ofrecer producto` —recomendado— o se reactiva sola.)*

### F. Aislamiento absoluto respecto a comercio
- Ninguna entrega orgánica crea filas en `negociaciones_comerciales`, `pedidos`, `detalles_pedido`, `reservas_pedido` ni `movimientos_inventario`.
- `private.org03_libre(id_producto)` sigue exigiendo cero compromisos comerciales previos antes de acreditar cualquier saldo.
- `agro_contexto_consulta` mantiene `permite_operaciones_comerciales = false` y la UI de chat orgánico nunca renderiza `ChatOrderSection` ni `UnifiedNegotiationDetails`.

---

## 4. Propuesta de requisitos funcionales (`RF-ORG-07`)

1. **`RF-ORG07-01` (Inicio por chat aceptado):** solo participante autorizado de una consulta orgánica aceptada y vigente (`permite_entrega_organica = true`) puede iniciar una entrega orgánica parcial o total.
2. **`RF-ORG07-02` (Control de saldo e imposibilidad de sobreentrega):** la suma de entregas `'pendiente'` + `'entregada'` sobre el origen vigente nunca puede superar la disponibilidad acreditada (`conciliacion` o `destino_organico`).
3. **`RF-ORG07-03` (Sin montos ni inventario comercial):** prohibido registrar precios, montos, cobros, pedidos o movimientos en `public.movimientos_inventario`.
4. **`RF-ORG07-04` (Confirmación bilateral / cancelación segura):** confirmación por receptor (Opción A) y cancelación previa con liberación automática del saldo apartado, manteniendo auditoría inmutable del evento.
5. **`RF-ORG07-05` (Agotamiento automático):** al alcanzar saldo neto `0`, la oferta desaparece automáticamente de listados y nuevas consultas, conservando visible el seguimiento de entregas ya emitidas en sus chats.
6. **`RF-ORG07-06` (Idempotencia y concurrencia):** bloqueo transaccional por lote y clave UUID idempotente por intento de usuario.
7. **`RF-ORG07-07` (Degradación y control de activación):** feature flag independiente en Flutter (`AGRO_ORGANIC_DELIVERIES_ENABLED=false`) y control privado en servidor (`private.org07_control.habilitada = false`) al instalar.

---

## 5. Plan de implementación por etapas

1. **Etapa `ORG-07.2` — Prototipo y migración SQL local (`private.org07_*` + actualización de `private.org03_saldo` + RPCs públicas + RLS/notificaciones):** desarrollo y suite exhaustiva en PostgreSQL 17 aislado (concurrencia entre dos receptores, agotamiento a `0`, cancelación con reintegro al saldo orgánico, incompatibilidad de ciclo/fase, aislamiento comercial y compatibilidad regresiva con `ORG-03`/`ORG-04`/`FASE-07.3`/`PED-01`).
2. **Etapa `ORG-07.3` — Integración Flutter (`OrganicDelivery` + `OrganicDeliveriesRepository` + `OrganicDeliverySection` en `ChatRoomView` + panel del productor + pruebas unitarias/widget bajo flag `AGRO_ORGANIC_DELIVERIES_ENABLED=false`):** pruebas de las 4+ combinaciones de flags y `flutter analyze` + suite completa en verde.
3. **Etapa `ORG-07.4` — Inspección remota y despliegue pasivo:** auditoría previa READ ONLY, migración formal transaccional en `supabase/migrations/`, registro e inspección postcheck con `org07_control.habilitada = false` sin afectar `ORG-03`, `FASE-07.3` ni módulos comerciales.
4. **Etapa `ORG-07.5` — Activación controlada y pruebas reales en Android:** activación exclusiva de `ORG-07` tras cierre previo + pruebas físicas conjuntas de `ORG-06.6` y `ORG-07`.

---

## 6. Decisiones que requieren aprobación previa

1. **Terminología FASE-07:** confirmar si aplicamos ahora el reemplazo en UI + tests de `Tipo canónico` → `Tipo agrícola principal` y `Definir como tipo canónico` → `Definir como tipo principal`, y si el vínculo de variedades agrupadas permanece fijo (`Desactivar`/`Reactivar` sin migración nueva) o requiere `Cambiar tipo principal` en servidor.
2. **Fecha real de cosecha al comprador (`FASE-07`):** confirmar si incluimos su exposición segura en el detalle público del producto para fases comerciales cuando exista cosecha real confirmada.
3. **Modelo de confirmación en `ORG-07`:** elegir entre **Opción A recomendada (2 pasos: productor registra entrega apartando saldo → receptor confirma recepción, con cancelación previa posible)** o **Opción B (1 paso directo del productor sin requerir acción del receptor)**.
4. **Comportamiento al cancelar tras llegar a saldo `0`:** confirmar si, al cancelarse una entrega pendiente cuando el lote ya había quedado privado por agotamiento (`activa = false`), el saldo vuelve al lote permaneciendo privado hasta que el productor pulse `Ofrecer producto` nuevamente (**recomendado**).
