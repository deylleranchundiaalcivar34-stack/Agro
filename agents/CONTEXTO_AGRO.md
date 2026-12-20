# CONTEXTO DEL PROYECTO · Agro+

Documento de contexto compartido para continuidad entre agentes (Codex / Antigravity). Toda la información aquí consignada está verificada directamente en el repositorio local `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`.

---

## 1. Identidad técnica y entorno

- **Proyecto:** Agro+ (aplicación móvil de comercialización agrícola, inventario, negociación/compra directa, pedidos, automatización de fases y aprovechamiento orgánico).
- **Stack:** Flutter / Dart (`lib/`, `test/`), Supabase PostgreSQL (`supabase/migrations/`), Supabase Edge Functions (`supabase/functions/send-push/`).
- **Sistema operativo:** Windows.
- **Ruta del repositorio:** `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`
- **Rama activa:** `feature/products-crud`
- **Último commit (`HEAD`):** `d6019a41919ffee36e8db7706a193f69ba5991c0` (`merge: integrar main y preparar inventario, ventas externas y pedidos de Agro+`).
- **Base remota:** Supabase compartido y operativo (no debe modificarse sin autorización explícita y validación previa mediante inspección `READ ONLY`).

---

## 2. Arquitectura de los módulos en curso

### A. Automatización de fases y tipos agrícolas (`FASE-02.*` a `FASE-07.*`)
- **Base instalada en migraciones locales (`supabase/migrations/20261218000001` a `20261218000005`):**
  - Motor de evaluación (`private.fase021_reglas`, `private.fase021_cosechas`, `private.fase021_evaluar`), periodos y cosecha (`FASE-02.2`), propuestas asistidas (`private.fase023_propuestas`, `FASE-02.3`), programación `pg_cron` (`private.fase024_configuracion`, `FASE-02.4`) y cola/avisos internos (`private.fase025_notificaciones`, `private.fase025_cola_push`, `FASE-02.5`).
- **Ampliación `FASE-07.3` (prototipo SQL local en [fase073_modelo_motor_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase073_modelo_motor_local.sql)):**
  - Agrupación comercial explícita de referencias y variedades (`private.fase073_mapa`), clasificación por producto (`private.fase073_clasificacion`), recibos idempotentes (`private.fase073_recibos`), auditoría (`private.fase073_historia`) y espera protegida tras posposición (`private.fase073_espera`, gestionada en la lógica del evaluador).
  - Prioridad de reglas: `publicación específica > tipo agrícola > categoría > sin regla`.
  - Reloj independiente por ingreso efectivo a cada fase (`Venta directa`, `Canales alternativos`), conservando `fecha_real_cosecha` como dato físico independiente y manteniendo `Aprovechamiento orgánico` sin reloj comercial.
  - 6 RPC nuevas: `agro_listar_tipos_agricolas`, `agro_admin_agrupar_referencia`, `agro_clasificar_publicacion`, `agro_admin_configurar_periodos_tipo`, `agro_admin_listar_periodos_tipo`, `agro_consultar_periodo_publicacion`.
- **Integración Flutter `FASE-07.4`:**
  - Controlada por `agriculturalTypesEnabled` (`AGRO_AGRICULTURAL_TYPES_ENABLED`, por defecto `false`) en [phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart).
  - Degradación controlada ante RPC ausentes (`PGRST202` / `42883`).

### B. Aprovechamiento orgánico (`ORG-01` a `ORG-07`)
- **Ofertas orgánicas `ORG-03` (prototipo SQL local en [organico03_ofertas_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico03_ofertas_local.sql)):**
  - Tablas privadas `private.org03_lotes` y `private.org03_recibos`, trigger `org03_proteger` sobre `public.productos` (exige `estado_publicacion = false` en fase orgánica), `private.org03_libre` y `private.org03_saldo`.
  - 5 RPC públicas: `agro_consultar_mi_disponibilidad_organica`, `agro_conciliar_organico_historico`, `agro_ofrecer_organico`, `agro_retirar_oferta_organica`, `agro_listar_ofertas_organicas` (6 campos públicos: `id_producto`, `nombre`, `fotografia`, `cantidad`, `unidad`, `zona`, sin precio ni coordenadas).
- **Chat orgánico `ORG-04` (prototipo SQL local en [organico04_chat_local.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico04_chat_local.sql)):**
  - Extiende `public.solicitudes_contacto` con `contexto` (`'comercial'` | `'organico'`) y `ciclo_organico`, reemplaza el índice único pendiente por `org04_pendiente_comercial` + `org04_consulta_vigente`, actualiza `public.chat03_tarjetas_solicitud`, condiciona el trigger `agro_inventario_validar_solicitud` (`WHEN (NEW.contexto = 'comercial')`), añade `private.org04_validar` y `private.org04_ciclo`, endurece `private.neg01_contexto` (`contexto = 'comercial'`) y adapta `private.notify_contact_request`.
  - 2 RPC nuevas: `agro_consultar_oferta_organica` y `agro_contexto_consulta` (incluye `permite_entrega_organica` como gancho para `ORG-07`).
- **Integración Flutter `ORG-05` (Grupos A, B, C y D):**
  - Controlada por `organicOffersEnabled` (`AGRO_ORGANIC_OFFERS_ENABLED`, por defecto `false`) en [organic_offer.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/organic_offer.dart).
  - Aislamiento estricto por tarjeta/solicitud (`ContactRequest`, `ConsultationContext`, `ConversationRequestCard`, `ChatRoomView`, `ContactRequestsView`): nunca habilita negociación (`NEG-01`), compra directa (`COMP-01`) ni pedidos (`PED-01`) en contexto orgánico o desconocido.

---

## 3. Feature flags y configuración verificada

1. **`config/funcionalidades_comerciales.json`:**
   - `AGRO_UNIFIED_CHAT_ENABLED`: `true`
   - `AGRO_COMP01_ENABLED`: `true`
   - `AGRO_NEG01_ENABLED`: `true`
   - `AGRO_COMMERCIAL_NEGOTIATION_ENABLED`: `false`
   - `AGRO_INVENTORY_ENABLED`: `false`
   - `AGRO_EXTERNAL_SALES_ENABLED`: `false`
   - `AGRO_PED01_ENABLED`: `false`
   - `AGRO_ADMIN_PROFILE_EDITING`: `false`
2. **Constantes Dart por defecto (`bool.fromEnvironment`, sin definir = `false`):**
   - `AGRO_ASSISTED_PHASES_ENABLED = false` ([phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart#L5-L7))
   - `AGRO_AGRICULTURAL_TYPES_ENABLED = false` ([phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart#L10-L12))
   - `AGRO_ORGANIC_OFFERS_ENABLED = false` ([organic_offer.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/organic_offer.dart#L6-L8))

---

## 4. Restricciones permanentes de trabajo

- Conservar todos los cambios preexistentes en el árbol de trabajo; no revertir ni eliminar archivos creados por agentes previos.
- No cambiar de rama ni modificar `main`; no realizar `commit` ni `push` salvo autorización explícita.
- **Nunca leer ni exponer `.env`**.
- **Nunca ejecutar SQL remoto**, `supabase db push`, `supabase migration repair`, ni modificar `supabase/migrations/` sin autorización explícita y conciliación remota previa (`READ ONLY`).
- No utilizar Docker salvo necesidad justificada (las suites SQL locales usan un clúster temporal PostgreSQL 17 desechable en `127.0.0.1`).
- Mantener `AGRO_AGRICULTURAL_TYPES_ENABLED=false` y `AGRO_ORGANIC_OFFERS_ENABLED=false` por defecto en el código fuente.
- No alterar los controles comerciales existentes (`private.agro_operaciones_comerciales`) ni activar funcionalidades en producción.
