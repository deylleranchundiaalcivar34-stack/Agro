# FASE-07.5.3.C — Formalización de `ORG-04` (chat y consultas orgánicas)

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Migración definitiva creada:** [20261219000003_org04_chat_consultas_organicas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql)  
**Suite local adaptada:** [pruebas_fase0753_c_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_c_local.cjs) *(verificada con `node --check`; pendiente de ejecución en PG 17 en Grupo D)*.

---

## 1. Decisiones y ajustes implementados sobre `ORG-04`

1. **Integración con el control privado `ORG-03` (`private.org03_habilitada()` y `private.org03_requerir_activa()`):**
   - `private.org04_enviar(..., 'organico')` exige `private.org03_requerir_activa()` tras validar rol/propiedad (`42501`) e idempotencia (`p_solicitud`), bloqueando nuevas consultas orgánicas con `SQLSTATE 55000` (`DETAIL = 'ORG03_DESHABILITADA'`) mientras `ORG-03` esté apagado, sin afectar al contexto `'comercial'` ni a `chat03_enviar_solicitud`.
   - `private.org04_ciclo(public.productos)` añade `AND private.org03_habilitada()`, devolviendo `NULL` cuando el control esté desactivado.
   - `private.org04_validar()` exige `private.org03_requerir_activa()` en `INSERT` orgánicos y en `UPDATE` hacia `estado_solicitud = 'aceptada'` (impidiendo aceptar solicitudes pendientes mientras `ORG-03` esté apagado, y permitiendo rechazarlas para limpiar la bandeja).
   - `public.agro_contexto_consulta(uuid)` conserva la lectura del historial y la mensajería en conversaciones aceptadas (`puede_escribir`) aun cuando `ORG-03` esté desactivado o la oferta retirada, proyectando `oferta_disponible = false`, `disponible_organico = null`, `permite_operaciones_comerciales = false` y `permite_entrega_organica = false`.
2. **Separación estricta de ciclos (`private.org04_ciclo`):**
   - El ciclo vigente se toma del último retiro (`private.org03_recibos`, `accion = 'retirar'`, soportado por índice `org04_retiros`). Al retirar y reactivar una oferta, las consultas de ciclos anteriores conservan su `ciclo_organico` previo y nunca recuperan `oferta_disponible = true`.
3. **Ajustes de compatibilidad y seguridad de `FASE-07.5.2.D.3`:**
   - **Columnas e índices en `solicitudes_contacto`:** `contexto text NOT NULL DEFAULT 'comercial'` y `ciclo_organico bigint` + constraint `org04_contexto`; reemplazo bajo `LOCK TABLE` de `solicitudes_contacto_unica_pendiente_idx` por `org04_pendiente_comercial` + `org04_consulta_vigente`.
   - **Trigger condicional de inventario:** `CREATE OR REPLACE TRIGGER agro_inventario_validar_solicitud BEFORE INSERT ON public.solicitudes_contacto FOR EACH ROW WHEN (NEW.contexto = 'comercial') EXECUTE FUNCTION private.agro_inventario_validar_solicitud();` conservando intacta su función.
   - **Vista `public.chat03_tarjetas_solicitud`:** recreada con `WITH (security_invoker = true)`, `contexto` como columna 14 al final (retrocompatible con las `13` columnas de APKs anteriores) y `GRANT SELECT TO authenticated`.
   - **Bloqueo comercial y notificaciones:** `private.neg01_contexto(uuid)` restringido a `s.contexto = 'comercial'` independientemente de `org03_control`; `private.notify_contact_request()` conserva `referencia_tipo = 'solicitud_contacto'`, `referencia_id = new.id_solicitud` y compatibilidad con `chat05_reclamar_push`.
   - **ACL explícitas:** `REVOKE ALL ... FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor` en las `8` funciones, manteniendo `GRANT EXECUTE ... TO authenticated` en `private.chat03_enviar_solicitud` (porque `public.chat03_enviar_solicitud` es `SECURITY INVOKER`), `public.agro_consultar_oferta_organica` y `public.agro_contexto_consulta`.

---

## 2. Verificación estática

- **`20261219000003_org04_chat_consultas_organicas.sql` (`486` líneas):**
  - `wrap=True` (`BEGIN; SET LOCAL search_path = pg_catalog, pg_temp; lock_timeout = '8s'; statement_timeout = '30s'; ... COMMIT;`), bloques `$preflight$` y `$postcheck$`, comentarios en español por sección.
  - `functions=8`, `viewSecurityInvoker=True`, `trigWhen=True`, `invalidPgCatalogSpecials=0`, `0` referencias a `cron.*`, `fase073_*` u `org07`.
- **`pruebas_fase0753_c_local.cjs`:**
  - `node --check`: `jsCheck=OK`. Cubre los `12` escenarios obligatorios: instalación con `ORG-03` desactivado, solicitudes históricas comerciales, consultas con control encendido/apagado, aceptación/rechazo/retiro concurrente, reactivación y separación de ciclos, conservación de chats aceptados, conversaciones mixtas en la misma pareja, bloqueo comercial en servidor, idempotencia, permisos por rol, compatibilidad APK anterior (`13` columnas) e independencia respecto a `FASE-07.3`.
- **No modificadas:** `20261219000001`, `20261219000002`, migraciones previas ni código Flutter; sin `ORG-07`.
