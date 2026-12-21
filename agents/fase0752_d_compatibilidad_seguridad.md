# FASE-07.5.2.D.3 — Cierre de compatibilidad comercial y seguridad

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Fuentes verificadas:**
- [resultados_fase0752_d.csv](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/resultados_fase0752_d.csv) (`31` registros, `PG 17.11`, `64` migraciones, MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`).
- [resultados_fase0752.csv](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/resultados_fase0752.csv) (`46` registros).
- [fase0752_c_firmas_dependencias.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0752_c_firmas_dependencias.md).

> **Dictamen general:** **0 bloqueantes** para preparar migraciones formales de `FASE-07.3`, `ORG-03` y `ORG-04` en la etapa siguiente (`FASE-07.5.2.E` / formalización bajo autorización). Se detiene antes de `FASE-07.5.2.E` sin modificar migraciones, prototipos ni código funcional.

---

## 1. Comparación de migraciones: 54 locales vs 64 remotas

- **Diferencia Local − Remoto (`0`):** todas las `54` migraciones de `Agro/supabase/migrations/` (`20261030210826_security_foundation` hasta `20261218000005_fase025_notificaciones_avisos`) están registradas en Supabase con versión y nombre idénticos.
- **Diferencia Remoto − Local (`10`):** existen `10` migraciones aplicadas en producción (probablemente de otra rama/equipo) sin archivo espejo en este árbol local:
  1. `20261210203228_ampliar_puntos_y_guardar_borradores_privados`
  2. `20261212150327_guardar_calculo_recorridos_privados`
  3. `20261212171109_programar_recorridos_semanales_privados`
  4. `20261212175710_ejecutar_recorridos_privados`
  5. `20261212194322_compartir_visitas_comerciales_privadas`
  6. `20261212221824_solicitudes_visita_comercial`
  7. `20261216170405_limitar_reconocimiento_producto`
  8. `20261216175927_validar_fotos_y_presupuesto_gemini`
  9. `20261216220439_preservar_precision_incorporacion_visitas`
  10. `20261216221007_conservar_coordenadas_visitas_al_guardar`
- **Conclusión operativa:** las `10` migraciones ausentes corresponden a recorridos/visitas comerciales y límites de reconocimiento/Gemini; **no colisionan** con `FASE-07.3`, `ORG-03` ni `ORG-04`. Para no sobrescribir ni desincronizar el historial remoto, **queda prohibido usar `supabase db push` o `migration repair` sobre el pasado**; las futuras migraciones deberán numerarse después de `20261218000005`.

---

## 2. Confirmación de parámetros RPC nominales, defaults y definiciones pendientes

- **`20/20` rutinas en `04_parametros_rpc`:** confirmados nombres exactos `p_*`, tipos y valores `DEFAULT` (`NULL`, `0`, `100`, `false`, `'evaluador'::text`) en `agro_admin_configurar_periodos`, `agro_admin_listar_periodos`, `agro_confirmar_cosecha`, `agro_consultar_cosecha`, `agro_ajustar_inventario_libre`, `agro_registrar_venta_externa`, `agro_confirmar_pedido`, `agro_resumir_mis_publicaciones`, `comp01_operar`, `neg01_operar`, `chat03_enviar_solicitud`, `chat03_responder_solicitud`, `chat03_acceso`, `agro_negociacion_elegible`, `ped01_comprometido`, `fase021_evaluar`, `fase023_evaluar_producto` y `fase023_sincronizar_propuestas`. Coinciden 100 % con los contratos Flutter y con los prototipos locales.
- **`public.agro_impedir_venta_organica()`:** confirmada como función trigger (`SET search_path TO ''`, `owner = postgres`, `security_definer = false`, `authenticated/anon/public EXECUTE = false`). Impide que una fila en `aprovechamiento orgánico` tenga `estado_publicacion <> false` o salga de dicha fase (`23514`). Es **100 % compatible** con `ORG-03` porque `agro_ofrecer_organico`, `agro_conciliar_organico_historico` y `agro_retirar_oferta_organica` operan sobre `private.org03_lotes` sin mutar `public.productos`.
- **`public.agro_consultar_cosecha(uuid)`, `public.chat03_enviar_solicitud(...)` y `private.ped01_comprometido(uuid,uuid)`:** confirmadas con definiciones idénticas a las migraciones locales `20261218000002`, `20261208000002` y `20261209000001`.
- **`private.chat03_acceso(p_id uuid, p_escritura boolean)`:** coincide con las llamadas `private.chat03_acceso(s.id_conversacion, false/true)` de `agro_contexto_consulta` en `ORG-04`.

---

## 3. Ajustes definitivos de seguridad, permisos, RLS, triggers y vistas

| Elemento | Hallazgo confirmado | Ajuste definitivo al formalizar migraciones |
|---|---|---|
| Vista `public.chat03_tarjetas_solicitud` | `reloptions = ["security_invoker=true"]`, `owner = postgres`, `authenticated SELECT = true`, `anon/public = false` | Recrear conservando **`WITH (security_invoker = true)`**, agregando `contexto` como columna 14 al final y manteniendo `REVOKE ALL ... FROM PUBLIC, anon, authenticated; GRANT SELECT ... TO authenticated;`. |
| Trigger `agro_inventario_validar_solicitud` (`solicitudes_contacto`) | Actualmente `BEFORE INSERT` sin `WHEN`; rechaza con `23514` si `estado_publicacion <> true` | Recrear con **`WHEN (NEW.contexto = 'comercial')`** sin alterar `private.agro_inventario_validar_solicitud()`. Añadir trigger `org04_validar` (`BEFORE INSERT OR UPDATE`). |
| Función `private.neg01_contexto(uuid)` | No filtra `s.contexto = 'comercial'` | Reemplazar agregando `WHERE s.contexto = 'comercial'`, conservando `STABLE`, `SECURITY INVOKER`, `search_path = ''` y `owner = postgres`. |
| Función `private.notify_contact_request()` | Texto comercial fijo; `SECURITY DEFINER`, `execute_* = false` | Reemplazar diferenciando título/cuerpo para `new.contexto = 'organico'`; preservar `referencia_tipo/id`, `SECURITY DEFINER`, `search_path = ''` y revocación total de `EXECUTE`. |
| Índice `solicitudes_contacto_unica_pendiente_idx` | Índice único sin distinción de `contexto` (`16` filas: `13` aceptadas, `2` pendientes, `1` rechazada) | Reemplazar bajo `LOCK TABLE` breve por `org04_pendiente_comercial` + `org04_consulta_vigente`. |
| ACL en `ORG-03` y `FASE-07.3` | Prototipos locales omitieron `authenticator, agro_direct_sale_executor` en `REVOKE` de `org03_*` y `fase073_historia_evento_seq` | Estandarizar `REVOKE ALL ... FROM PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor` y `GRANT EXECUTE ... TO authenticated` únicamente en las `13` RPC públicas nuevas; conservar `authenticated` en `private.chat03_enviar_solicitud` (mientras el wrapper público sea `SECURITY INVOKER`). |
| `public.productos_referencia`, `fotografias_producto`, `ubicaciones_productores_publicas` | RLS activa en las tres. `productos_referencia` solo concede `SELECT` a `authenticated` (`estado = 'aprobado'`). `fotografias_producto` y `ubicaciones_productores_publicas` tienen privilegios de tabla a `anon`, neutralizados por ausencia de políticas RLS para `anon`. | No modificar en `FASE-07.3`/`ORG-03`/`ORG-04` (mantener contratos vigentes). `agro_listar_ofertas_organicas` (`SECURITY DEFINER`) solo expone la primera foto Cloudinary validada y `canton, provincia` sin coordenadas. Cualquier `REVOKE` adicional a `anon` deberá evaluarse aparte como hardening independiente. |
| Entorno transaccional de migraciones | `fase073_modelo_motor_local.sql` y `organico04_chat_local.sql` usan `search_path = pg_catalog` | Homogeneizar a `SET LOCAL search_path = pg_catalog, pg_temp;`, `lock_timeout` acotado y bloques `DO $preflight$`. |

---

## 4. Protección de reservas abiertas, operaciones comerciales y compatibilidad con APKs anteriores

- **Reserva abierta y controles activos (`07_reservas_y_controles`):** `inventario = true`, `ventas_externas = true`, `confirmar_pedidos = true`; `5` pedidos (`3` cancelados, `1` entregado, `1` confirmado); `5` reservas (`1` abierta con `1` unidad comprometida, `4` cerradas, **`0` anómalas**).
  - *FASE-07.3:* `private.fase021_evaluar` mantiene `pedido_abierto`, `reserva_abierta`, `compromisos_inconsistentes` y `negociacion_pendiente`. El lote con la reserva abierta sigue bloqueado para transiciones asistidas; ninguna tabla ni rutina nueva muta `movimientos_inventario`, `reservas_pedido`, `pedidos`, `ventas_externas` ni `agro_operaciones_comerciales`.
  - *ORG-03 / ORG-04:* `private.org03_libre` bloquea la exposición de cualquier producto con pedidos o reservas abiertas (`saldo > 0` o falta de cierre); el único lote orgánico actual (`5 lb`) tiene `0` movimientos, `0` pedidos y `0` reservas. `agro_consultar_oferta_organica` y `agro_contexto_consulta` nunca reservan stock ni habilitan `neg01_operar` / `comp01_operar` / `agro_confirmar_pedido`.
- **Compatibilidad con APKs anteriores (`FASE-03.1`, `FASE-03.2`, `FASE-06.1` con flags `false`):**
  - Las `13` RPC nuevas son estrictamente aditivas y todas las firmas existentes permanecen intactas.
  - Añadir `contexto` como columna 14 al final de `chat03_tarjetas_solicitud` no rompe consultas de clientes previos; las nuevas solicitudes enviadas por APKs antiguos reciben `DEFAULT 'comercial'`.
  - Los clientes anteriores siguen sin ver productos con `estado_publicacion = false` y obtienen rechazo controlado en el servidor si intentan flujos comerciales sobre lotes orgánicos.
  - *Nota operativa FASE-07.3:* hoy hay `0` productos en `Canales alternativos`, `0` propuestas en `fase023_propuestas` y `1` regla (`120/60`). Se recomienda no crear reglas por tipo (`id_tipo`) hasta desplegar y habilitar la actualización Flutter `FASE-07.4` para evitar interpretaciones heredadas de `dias_umbral` en APKs antiguos cuando un lote ingrese a `Canales alternativos`.

---

## 5. Clasificación consolidada de hallazgos

| Clasificación | Elementos confirmados |
|---|---|
| **Bloqueantes (`0`)** | Ninguno. No se requiere ninguna inspección remota adicional antes de pasar al diseño del orden de migraciones. |
| **Ajustes necesarios al formalizar (`6`)** | 1. Recrear trigger `agro_inventario_validar_solicitud` con `WHEN (NEW.contexto = 'comercial')`.<br>2. Añadir `WHERE s.contexto = 'comercial'` en `private.neg01_contexto(uuid)`.<br>3. Actualizar `private.notify_contact_request()` conservando `referencia_tipo/id` y ACL.<br>4. Reemplazar `solicitudes_contacto_unica_pendiente_idx` por índices separados por contexto y ampliar `chat03_tarjetas_solicitud` preservando `WITH (security_invoker = true)`.<br>5. Estandarizar `REVOKE` de roles internos (`authenticator`, `agro_direct_sale_executor`) en `ORG-03`/`fase073_historia_evento_seq` y preservar `GRANT authenticated` en `private.chat03_enviar_solicitud`.<br>6. Asignar versiones posteriores a `20261218000005` y abstenerse de `db push` / `migration repair` histórico por las `10` migraciones remotas de visitas/Gemini. |
| **Compatibles (`7`)** | 1. `20/20` firmas, nombres nominales `p_*`, defaults y retornos con Flutter y prototipos.<br>2. Trigger remoto `agro_impedir_venta_organica()` compatible con `ORG-03` y `FASE-07.3`.<br>3. `13/13` fotos Cloudinary válidas según regex estricto de `ORG-03`.<br>4. Lote orgánico histórico (`5 lb`, `id_fase = 4` UTF-8 válido, sin libro/pedidos/reservas).<br>5. `private.fase021_reglas` (`CHECK num_nonnulls`, regla `120/60`) y `private.fase023_propuestas` (`0` activas).<br>6. Controles comerciales (`true`) y `1` reserva abierta (`0` anómalas) íntegros y protegidos.<br>7. Retrocompatibilidad aditiva con APKs anteriores mientras no existan reglas por tipo ni lotes vencidos en `Canales alternativos`. |
