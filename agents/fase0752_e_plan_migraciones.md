# FASE-07.5.2.E — Plan definitivo de migraciones (`FASE-07.3`, `ORG-03` y `ORG-04`)

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Base documental:**
- [fase0752_c_firmas_dependencias.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0752_c_firmas_dependencias.md)
- [fase0752_d_compatibilidad_seguridad.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0752_d_compatibilidad_seguridad.md)
- [ESTADO_ACTUAL.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/ESTADO_ACTUAL.md) y [HANDOFF.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/HANDOFF.md)

> **Estado:** Planificación cerrada (**FASE-07.5.2** finalizada). No se han creado archivos nuevos en `supabase/migrations/` ni se ha iniciado `FASE-07.5.3`.

---

## 1. Orden definitivo, nombres y versiones propuestas

Las implementaciones locales se formalizarán en **tres migraciones secuenciales e independientes de fases previas**, numeradas por encima de `20261218000005` (*sujetas a verificar disponibilidad en `supabase_migrations.schema_migrations` justo antes de formalizarlas en `FASE-07.5.3`*):

| Orden | Archivo propuesto en `supabase/migrations/` | Dependencias reales | Alcance funcional |
|---|---|---|---|
| **1** | `20261219000001_fase073_tipos_agricolas_relojes.sql` | `FASE-02.1`–`02.5` + `20261205223622_catalogo_agricola_referencia` | Tablas `private.fase073_{mapa,clasificacion,recibos,historia}`, ampliación `private.fase021_reglas.id_tipo`, triggers de auditoría/coherencia/espera, reemplazo de `private.fase021_evaluar` (relojes independientes) y `6` RPC públicas de tipos/periodos. |
| **2** | `20261219000002_org03_ofertas_aprovechamiento_organico.sql` | `INV-01`/`HAB-02` + `PED-01` (`ped01_comprometido`) + `public.agro_impedir_venta_organica()` | Tablas `private.org03_{lotes,recibos}`, backfill histórico pasivo (`historico=true`, `confirmada=NULL`, `activa=false`), trigger `org03_proteger`, `org03_libre/saldo/operar` y `5` RPC públicas de disponibilidad y catálogo orgánico. |
| **3** | `20261219000003_org04_chat_consultas_organicas.sql` | `ORG-03` (`org03_lotes`, `org03_recibos`, `org03_saldo`) + `CHAT-03/04/05` + `NEG-01` | Columnas `contexto` y `ciclo_organico` en `solicitudes_contacto`, índices por contexto, vista `chat03_tarjetas_solicitud`, trigger condicional `agro_inventario_validar_solicitud`, trigger `org04_validar`, filtro en `neg01_contexto`, textos en `notify_contact_request` y `2` RPC públicas (`agro_consultar_oferta_organica`, `agro_contexto_consulta`). |

*Justificación del orden:* `ORG-04` requiere objetos privados de `ORG-03` (`org03_lotes`, `org03_recibos`, `org03_saldo`). `FASE-07.3` y `ORG-03` no comparten tablas nuevas, pero colocar `FASE-07.3` primero permite verificar inmediatamente el evaluador horario sin esperar la capa de ofertas orgánicas y alinear desde el paso 1 las políticas `REVOKE` de la secuencia histórica.

---

## 2. Distribución de los seis ajustes necesarios de D.3

| Ajuste identificado en D.3 | Migración asignada | Especificación exacta al formalizar |
|---|---|---|
| **A1.** Trigger condicional `agro_inventario_validar_solicitud` | `20261219000003` (`ORG-04`) | Conservar intacta la función `private.agro_inventario_validar_solicitud()` y recrear el trigger `BEFORE INSERT ON public.solicitudes_contacto FOR EACH ROW WHEN (NEW.contexto = 'comercial')`; añadir `org04_validar` (`BEFORE INSERT OR UPDATE`). |
| **A2.** Filtro comercial en `private.neg01_contexto(uuid)` | `20261219000003` (`ORG-04`) | Reemplazar agregando `s.contexto = 'comercial'` en el `WHERE`, conservando `STABLE`, `SECURITY INVOKER`, `SET search_path = ''` y `owner = postgres`. |
| **A3.** Contexto en `private.notify_contact_request()` | `20261219000003` (`ORG-04`) | Reemplazar ramificando título y cuerpo cuando `new.contexto = 'organico'`, manteniendo `referencia_tipo = 'solicitud_contacto'`, `referencia_id = new.id_solicitud`, `SECURITY DEFINER` y revocación total de `EXECUTE`. |
| **A4.** Índice único y vista `chat03_tarjetas_solicitud` | `20261219000003` (`ORG-04`) | Reemplazar `solicitudes_contacto_unica_pendiente_idx` bajo `LOCK TABLE` breve por `org04_pendiente_comercial` + `org04_consulta_vigente`; recrear `public.chat03_tarjetas_solicitud WITH (security_invoker = true)` agregando `contexto` como columna 14 al final y `GRANT SELECT TO authenticated`. |
| **A5.** Estandarización de `REVOKE` y `GRANT` | `20261219000001`, `000002` y `000003` | • `000001` (`FASE-07.3`): añadir `authenticator, agro_direct_sale_executor` al `REVOKE ALL ON SEQUENCE private.fase073_historia_evento_seq`.<br>• `000002` (`ORG-03`): añadir `authenticator, agro_direct_sale_executor` a los `REVOKE ALL` de `org03_lotes`, `org03_recibos`, auxiliares `org03_*` y las `5` RPC antes de `GRANT EXECUTE ... TO authenticated`.<br>• `000003` (`ORG-04`): preservar explícitamente `GRANT EXECUTE ON FUNCTION private.chat03_enviar_solicitud(uuid,uuid,numeric,text) TO authenticated` mientras `public.chat03_enviar_solicitud` siga siendo `SECURITY INVOKER`. |
| **A6.** Versionado posterior a `20261218000005` y cabecera homogénea | Todas (`000001`–`000003`) | Usar `SET LOCAL search_path = pg_catalog, pg_temp;`, `SET LOCAL lock_timeout = '8s';`, `SET LOCAL statement_timeout = '30s';`, prohibir `supabase db push` / `migration repair` histórico y asignar versiones `20261219000001..000003` (previa comprobación de disponibilidad). |

---

## 3. Precondiciones, comprobaciones posteriores, atomicidad, recuperación e idempotencia

- **Atomicidad:** cada archivo ejecutará una única transacción `BEGIN; ... COMMIT;` con `lock_timeout` (`8s`) y `statement_timeout` (`30s`). Cualquier fallo en `preflight`, DDL o `postcheck` abortará sin dejar cambios parciales.
- **Precondiciones (`DO $preflight$` por migración):**
  - `20261219000001` (`FASE-07.3`): exigir `private.fase021_reglas`, una única restricción `num_nonnulls`, `private.fase023_propuestas`, `private.fase021_evaluar(date,uuid,uuid,integer)`, `private.fase023_evaluar_producto(date,uuid)`, `public.productos_referencia` y ausencia de `private.fase073_mapa`.
  - `20261219000002` (`ORG-03`): exigir `private.ped01_comprometido(uuid,uuid)`, `private.has_role(text)`, `public.agro_impedir_venta_organica()`, `public.fotografias_producto`, `public.ubicaciones_productores_publicas`, existencia de fase `'aprovechamiento orgánico'` y ausencia de `private.org03_lotes`.
  - `20261219000003` (`ORG-04`): exigir `private.org03_lotes`, `private.org03_saldo(public.productos)`, `public.solicitudes_contacto`, índice `solicitudes_contacto_unica_pendiente_idx`, trigger `agro_inventario_validar_solicitud`, `private.chat03_acceso(uuid,boolean)`, `private.neg01_contexto(uuid)` y `private.notify_contact_request()`.
- **Comprobaciones posteriores obligatorias (inmediatas tras cada archivo):**
  - *FASE-07.3:* RLS activa y cero permisos directos en `fase073_*`; `6` RPC con `GRANT authenticated`; `id_regla = 1` (`120/60`) y `0` propuestas alteradas; `1` reserva abierta intacta.
  - *ORG-03:* `1` fila en `private.org03_lotes` (`historico = true`, `confirmada IS NULL`, `activa = false`), `estado_publicacion = false` conservado, `0` movimientos creados y `5` RPC accesibles solo para `authenticated`.
  - *ORG-04:* vista `chat03_tarjetas_solicitud` con `security_invoker = true` y `14` columnas; trigger `agro_inventario_validar_solicitud` con `WHEN (NEW.contexto = 'comercial')`; `16` solicitudes históricas con `contexto = 'comercial'`; `private.neg01_contexto` filtrando por `comercial`.
- **Recuperación ante fallos (sin pérdida de datos):**
  - **Prohibido** hacer `DROP TABLE` destructivo sobre `fase073_*`, `org03_lotes`, `org03_recibos`, `solicitudes_contacto` o inventario tras comenzar uso en producción.
  - Ante incidente funcional: (1) mantener/apagar flags de cliente en `false`; (2) revocar `EXECUTE` a `authenticated` únicamente en las nuevas RPC afectadas o restaurar `private.fase021_evaluar` desde respaldo verificado de definiciones; (3) corregir mediante nueva migración hacia adelante.
- **Idempotencia:**
  - Las `3` migraciones son de instalación única por versión registrada en `supabase_migrations.schema_migrations` y validan ausencia previa en `$preflight$`.
  - En ejecución operativa se conservan `private.fase073_recibos`, `private.org03_recibos` y `id_solicitud` (`org04_enviar`) con bloqueos asesores transaccionales (`pg_advisory_xact_lock`).

---

## 4. Pruebas locales mínimas obligatorias (PostgreSQL 17, en `FASE-07.5.3`)

Antes de autorizar el despliegue remoto se deberán probar las `3` migraciones formales en secuencia sobre un clúster temporal PostgreSQL 17 replicando los controles y datos equivalentes a producción:

1. **Controles comerciales activos:** verificar que `inventario = true`, `ventas_externas = true` y `confirmar_pedidos = true` no cambian y que ajustes libres, ventas externas y confirmación de pedidos siguen funcionando sin regresión.
2. **Reserva abierta protegida:** verificar producto con reserva abierta (`saldo = 1`) bloqueado por `reserva_abierta` en `fase021_evaluar`, protegido por `ped01_proteger_producto_edicion` y excluido por `private.org03_libre`.
3. **Regla histórica `120/60`:** validar conservación de `id_regla = 1`, lectura `120` directa / `60` alternativos independientes desde fecha de ingreso y prioridad `publicacion > tipo > categoria`.
4. **Producto orgánico histórico sin disponibilidad acreditada:** comprobar incorporación automática de `1` lote de `5 lb` (`historico = true`, `confirmada IS NULL`, `activa = false`), rechazo de `agro_ofrecer_organico` antes de conciliar, conciliación explícita mediante `agro_conciliar_organico_historico` sin tocar `movimientos_inventario`, y respeto a `agro_impedir_venta_organica()`.
5. **Solicitudes comerciales existentes:** comprobar `16` filas (`13` aceptadas, `2` pendientes, `1` rechazada) conservadas con `contexto = 'comercial'`, validación comercial intacta en `chat03_enviar_solicitud`, nueva consulta orgánica vía `agro_consultar_oferta_organica` y bloqueo en `neg01_operar` / `comp01_operar` / `agro_confirmar_pedido`.
6. **Compatibilidad con APKs anteriores:** probar SELECT de `13` columnas en `chat03_tarjetas_solicitud` bajo `security_invoker = true`, llamadas con flags `false`, y continuidad de `agro_admin_listar_periodos`, `agro_confirmar_cosecha`, `agro_resumir_mis_publicaciones` y `chat03_responder_solicitud`.
7. **Seguridad y permisos por rol:** probar `anon`, `authenticated` sin rol, `buyer`, `producer` titular, `producer` tercero, `admin` en modo productor y `admin` real (RLS, ACL de secuencias/tablas privadas y rechazos `42501`/`23514`).

---

## 5. Orden de instalación, verificación, activación independiente y Cron

- **Secuencia de instalación y activación:**
  1. Verificar en Supabase que `supabase_migrations.schema_migrations` sigue en `64` migraciones (`91ed275c37adf1b6e1d72e0c5d36daf1`) o comprobar las versiones más recientes antes de asignar/aplicar `20261219000001`–`000003`.
  2. Instalar y registrar secuencialmente `000001` → `000002` → `000003` en ventana controlada, ejecutando la verificación posterior tras cada paso.
  3. Mantener **desactivados por defecto** en cliente `AGRO_AGRICULTURAL_TYPES_ENABLED=false` y `AGRO_ORGANIC_OFFERS_ENABLED=false`.
  4. **Activación independiente de frentes:**
     - **Frente Tipos (`FASE-07.4` / `07.6`):** compilar/probar build Android con `AGRO_AGRICULTURAL_TYPES_ENABLED=true` según `fase074_pruebas_android.md` antes de crear reglas por tipo agrícola.
     - **Frente Orgánico (`ORG-05` / `ORG-06`):** habilitar `AGRO_ORGANIC_OFFERS_ENABLED=true` de forma independiente para ejecutar `organico05_pruebas_android.md`. Ningún frente depende de que el otro esté activo en Flutter.
- **Preservación de trabajos de Cron existentes:**
  - En producción corren `agro_fase024_evaluacion_periodica` (`0 5,11,17,23 * * *` UTC) y `agro_fase025_despacho_push` (`*/2 * * * *` UTC).
  - Ninguna de las `3` migraciones invocará `cron.schedule`, `cron.unschedule` ni alterará `private.fase024_configuracion` o `private.fase025_push_config`, evitando duplicar trabajos.
  - Programar la ventana de instalación **fuera de las `05:00`, `11:00`, `17:00` y `23:00` UTC** (±5 min) y evitando el instante exacto de disparo de push (`*/2`) para minimizar contención de bloqueos. En la siguiente ejecución automática, `agro_fase024_evaluacion_periodica` usará la definición actualizada de `private.fase021_evaluar` sin intervención adicional.

---

## 6. Las 10 migraciones exclusivamente remotas y resguardo del trabajo del equipo

Existen `10` migraciones aplicadas en producción sin archivo local en `Agro/supabase/migrations/`:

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

**Reglas para no afectar los cambios del equipo:**
- **No** ejecutar `supabase db push` ni `supabase migration repair` sobre el historial `< 20261218000006`.
- **No** alterar tablas, triggers, RPC ni límites de recorridos privados, visitas comerciales, OpenRouteService, presupuesto Gemini ni `fotografias_producto`.
- **No** usar `DROP TABLE` ni modificar columnas existentes de `productos` o `productos_referencia` (toda extensión de `FASE-07.3` y `ORG-03` vive en esquema `private`; `ORG-04` únicamente agrega `contexto` y `ciclo_organico` en `solicitudes_contacto` e índice por contexto).
- Antes de aplicar las migraciones definitivas en remoto (`FASE-07.6` / `ORG-06`), comprobar nuevamente `supabase_migrations.schema_migrations` para detectar cualquier migración nueva subida por el equipo posterior a `20261218000005`.
