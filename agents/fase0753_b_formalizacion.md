# FASE-07.5.3.B — Formalización de `ORG-03` (ofertas de aprovechamiento orgánico)

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Migración definitiva creada:** [20261219000002_org03_ofertas_aprovechamiento_organico.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql)  
**Suite local adaptada:** [pruebas_fase0753_b_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_b_local.cjs) *(verificada con `node --check`; no ejecutada contra PostgreSQL todavía)*.

---

## 1. Decisiones y ajustes aplicados al prototipo `ORG-03`

1. **Control privado independiente en servidor (`private.org03_control`):**
   - Fila única (`id boolean PRIMARY KEY DEFAULT true CHECK (id IS TRUE)`), **`habilitada boolean NOT NULL DEFAULT false`**, completamente separada de `private.fase073_control` y `private.agro_operaciones_comerciales`.
   - `ENABLE ROW LEVEL SECURITY` sin políticas de cliente + `REVOKE ALL` de `PUBLIC, anon, authenticated, service_role, authenticator, agro_direct_sale_executor`, más auditoría automática en `private.org03_historia`.
   - Expone dos auxiliares privados (`REVOKE ALL`) preparados para reutilización directa por **ORG-04**:
     - `private.org03_habilitada() RETURNS boolean`
     - `private.org03_requerir_activa() RETURNS void` (`SQLSTATE 55000`, `DETAIL = 'ORG03_DESHABILITADA'`).
2. **Protección de las `5` RPC orgánicas preservando firmas y contratos:**
   - `agro_consultar_mi_disponibilidad_organica(uuid)`, `agro_conciliar_organico_historico(uuid,uuid,bigint,numeric)`, `agro_ofrecer_organico(uuid,uuid,bigint)`, `agro_retirar_oferta_organica(uuid,uuid,bigint)` y `agro_listar_ofertas_organicas(uuid,integer)` validan primero autenticación, rol y titularidad (`42501`) y luego `private.org03_requerir_activa()` (`55000`) antes de leer o escribir recibos en `private.org03_recibos`.
3. **Protección del lote histórico (`5 lb`), inventario, fotos y ubicaciones:**
   - Captura pasiva en `private.org03_lotes` con `historico = true`, **`confirmada = NULL` y `activa = false`** (`BASE_HISTORICO` auditado en `private.org03_historia`). No acredita saldo en `movimientos_inventario`, no altera `public.productos.estado_publicacion = false` y exige conciliación explícita tras activar el control.
   - Convive con `public.agro_impedir_venta_organica()`, manteniendo los lotes orgánicos fuera del catálogo comercial, protegiendo pedidos/reservas (`private.org03_libre`), ventas externas y sin modificar `fotografias_producto` ni `ubicaciones_productores_publicas`.
4. **Seguridad y cabecera transaccional (`FASE-07.5.2`):**
   - `BEGIN; SET LOCAL search_path = pg_catalog, pg_temp; SET LOCAL lock_timeout = '8s'; SET LOCAL statement_timeout = '30s'; ... COMMIT;`.
   - `LOCK TABLE public.productos IN SHARE ROW EXCLUSIVE MODE` breve para el backfill inicial.
   - `REVOKE ALL` estandarizado incluyendo `authenticator` y `agro_direct_sale_executor` sobre `4` tablas privadas, secuencia `private.org03_historia_evento_seq`, `7` funciones privadas y `5` RPC públicas, otorgando `GRANT EXECUTE ... TO authenticated` exclusivamente en las `5` RPC públicas.
   - Bloques `DO $preflight$` y `DO $postcheck$` que verifican dependencias previas, ausencia de colisiones, `habilitada = false`, RLS activa en las `4` tablas y ausencia de ofertas activadas o acreditadas al instalar.

---

## 2. Comportamiento ante desactivación posterior (`habilitada: true → false`) y recuperación segura

Apagar `private.org03_control.habilitada` (`false`) **conserva íntegramente los datos sin revertirlos ni borrarlos**:
- Se preservan las conciliaciones históricas confirmadas (`confirmada`), el estado consentido (`activa`, `revision`), los recibos idempotentes (`private.org03_recibos`), la bitácora (`private.org03_historia`) y los registros de `public.productos` (`estado_publicacion = false`).
- De forma inmediata, `agro_listar_ofertas_organicas` deja de exponer lotes y las `5` RPC de `ORG-03` devuelven `55000` (`ORG03_DESHABILITADA`).
- El trigger `private.org03_proteger` continúa activo incluso con `habilitada = false`, invalidando (`activa = false`, `revision + 1`) si algún producto cambiara de fase, titular, cantidad o unidad mientras el módulo está apagado.
- **Recuperación:** el operador corrige o retira cualquier lote puntual si fuese necesario y reactiva con `UPDATE private.org03_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;`, recuperando la visibilidad únicamente de las ofertas que sigan teniendo `activa = true`, disponibilidad positiva y cero compromisos comerciales.

---

## 3. Verificación estática

- **`20261219000002_org03_ofertas_aprovechamiento_organico.sql` (`520` líneas):**
  - `wrap=True`, `tables=4`, `rls=4`, `functions=12` (`REVOKE ALL` completo + `GRANT authenticated` solo a las `5` RPC), `crossModuleOrCronRefs=0`, `invalidPgCatalogSpecials=0` (`COALESCE`/`NULLIF` sin prefijo `pg_catalog.`), secciones comentadas en español.
- **`pruebas_fase0753_b_local.cjs`:**
  - `node --check`: `JS_SYNTAX_OK`. Cubre instalación pasiva, independencia frente a `fase073_control`, bloqueo `55000`/`42501` de las `5` RPC, protección de tablas/auxiliares privados, activación autorizada, conciliación del histórico `5 lb`, transiciones manual/asistida con `agro_impedir_venta_organica()`, carreras reales, proyección sin coordenadas y ciclo de desactivación/reactivación segura.
- **No modificadas:** migración `20261219000001_fase073_tipos_agricolas_relojes.sql`, migraciones previas ni código Flutter; no se creó aún `ORG-04`.
