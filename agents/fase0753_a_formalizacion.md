# FASE-07.5.3.A — Formalización de `FASE-07.3` con control de activación en servidor (Opción A)

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Migración definitiva creada:** [20261219000001_fase073_tipos_agricolas_relojes.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql)  
**Suite local adaptada:** [pruebas_fase0753_a_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_a_local.cjs) *(no ejecutada todavía; lista para `FASE-07.5.3.B`)*.

---

## 1. Resolución del bloqueo de activación (Opción A)

1. **Control privado en servidor (`private.fase073_control`):**
   - Fila única (`id boolean PRIMARY KEY DEFAULT true CHECK (id IS TRUE)`), **`habilitada boolean NOT NULL DEFAULT false`**.
   - `ENABLE ROW LEVEL SECURITY` sin políticas de cliente + `REVOKE ALL` para `PUBLIC`, `anon`, `authenticated`, `service_role`, `authenticator` y `agro_direct_sale_executor`.
   - Trigger `fase073_control_auditoria` que registra cualquier activación o desactivación futura en `private.fase073_historia`.
   - La instalación (y cualquier verificación posterior) inserta `(true, false)` sin modificar `habilitada` automáticamente.
2. **Separación segura del evaluador sin rediseñar el motor:**
   - `private.fase073_evaluar_legado(...)`: conserva literalmente la lógica de evaluación `FASE-02.1` (`20261218000001`, cálculo acumulado desde `fecha_real_cosecha`, ámbitos `producto` y `categoria`).
   - `private.fase073_evaluar_nuevo(...)`: conserva literalmente el motor validado de `FASE-07.3` (`private.fase073_reloj`, prioridad `publicación > tipo > categoría` y contadores independientes por ingreso a fase).
   - `private.fase021_evaluar(date,uuid,uuid,integer)`: mantiene firma, retorno `TABLE(18 cols)`, `STABLE SECURITY INVOKER SET search_path = ''`, propietario `postgres` y permisos (`execute_* = false`), seleccionando `evaluar_nuevo` únicamente cuando `private.fase073_control.habilitada IS TRUE` y `evaluar_legado` en caso contrario.
   - `private.fase073_espera()` también exige `habilitada IS TRUE` antes de aplicar el bloqueo de espera de `FASE-07.3`.
3. **Protección de las `6` RPC nuevas en servidor (`private.fase073_requerir_activa()`):**
   - `agro_admin_agrupar_referencia`, `agro_clasificar_publicacion`, `agro_listar_tipos_agricolas`, `agro_admin_configurar_periodos_tipo`, `agro_admin_listar_periodos_tipo` y `agro_consultar_periodo_publicacion` validan primero sesión/rol/propiedad (`42501`) y luego `private.fase073_requerir_activa()`, rechazando con `SQLSTATE 55000` (`DETAIL = 'FASE073_DESHABILITADA'`) sin escribir recibos en `private.fase073_recibos`.
   - Las RPC existentes (`agro_admin_listar_periodos`, `agro_admin_configurar_periodos`, `agro_confirmar_cosecha`, `agro_consultar_cosecha`, `agro_evaluar_mis_fases`, `agro_sincronizar_mis_propuestas_fase`, etc.) permanecen intactas.

---

## 2. Comportamiento ante desactivación posterior (`habilitada: true → false`)

Apagar `private.fase073_control.habilitada` **no revierte ni destruye datos**:
- Las agrupaciones (`private.fase073_mapa`), clasificaciones (`private.fase073_clasificacion`), reglas `id_tipo` en `private.fase021_reglas`, auditoría (`private.fase073_historia`) y recibos (`private.fase073_recibos`) se conservan íntegros.
- `private.fase021_evaluar` regresa de inmediato a `fase073_evaluar_legado` (ignorando `id_tipo` y volviendo al cálculo acumulado desde `fecha_real_cosecha`) y las `6` RPC nuevas vuelven a rechazar con `55000`.
- **Propuestas ya generadas mientras estuvo encendido:** permanecen en `private.fase023_propuestas` sin borrarse; si una propuesta activa (`pendiente`/`pospuesta`) estaba ligada a una regla `id_tipo` o a un umbral que no se cumple en el evaluador legado, la siguiente sincronización (`fase023_sincronizar_propuestas` / `Cron`) o validación en aceptación la marcará limpiamente como `obsoleta` sin alterar fases, inventario, pedidos ni reservas.

---

## 3. Invariantes, compatibilidad y revisión estática

- **Versionado y cabecera:** `20261219000001_fase073_tipos_agricolas_relojes.sql` (disponibilidad local verificada; disponibilidad remota provisional tras `20261218000005`), envuelta en `BEGIN; ... COMMIT;` con `SET LOCAL search_path = pg_catalog, pg_temp;`, `lock_timeout = '8s'` y `statement_timeout = '30s'`.
- **Precondiciones (`$preflight$`) y comprobación posterior (`$postcheck$`):** verifican dependencias base (`FASE-02.1..02.3`, `PED-01`, catálogo), unicidad del `CHECK` anterior en `private.fase021_reglas`, `habilitada = false` tras instalar, RLS en las `5` tablas privadas, conservación de `id_regla = 1` (`120/60`) y respaldo `BASE`.
- **Cron y controles comerciales:** `0` referencias a `cron.*`, `agro_operaciones_comerciales`, `fase024_configuracion` ni `fase025_push_config`.
- **Permisos verificados estáticamente:** `5` tablas con `ENABLE ROW LEVEL SECURITY` y `REVOKE ALL`, secuencia `fase073_historia_evento_seq` revocada de `PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor`, y `15/15` funciones revocadas con `GRANT EXECUTE TO authenticated` únicamente en las `6` RPC públicas nuevas.
- **Compatibilidad con APKs anteriores:** mientras `habilitada = false`, el servidor responde con idéntica evaluación FASE-02.1, bloquea `6` RPC nuevas y protege reservas abiertas (`reserva_abierta`).
- **Suite local preparada ([pruebas_fase0753_a_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_a_local.cjs)):** verificada sintácticamente con `node --check` (`JS_SYNTAX_OK`), cubriendo los `9` escenarios obligatorios sin haberse ejecutado aún contra PostgreSQL.

Detenido en el cierre de **FASE-07.5.3.A**, antes de **FASE-07.5.3.B**.
