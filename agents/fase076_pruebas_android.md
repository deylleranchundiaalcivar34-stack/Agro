# FASE-07.6 — Flujo principal aprobado en Android y Supabase · secundarias pendientes

**Cierre principal:** 20 de diciembre de 2026
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`

---

## 1. Estado verificado previo a las pruebas Android

- **Backend remoto (`FASE-07.5.5.A` cerrada):** `00_RESUMEN_GLOBAL = OK_LISTO` (`5/5`), `FASE073 = true`, `ORG03 = false`, `67` migraciones intactas (`20261219000003`), `64` previas MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`, `private.fase021_evaluar` con nuevo motor, `1` reserva abierta protegida, `id_regla = 1` intacta, `3` controles comerciales en `true`, `0` anomalías, `2` Cron activos y `0` solicitudes no comerciales.
- **Excepción vigente:** no existe respaldo completo `pg_dump` recuperable (Supabase Free / sin contraseña de BD). Cualquier prueba que modifique datos debe recaer exclusivamente sobre registros de prueba expresamente autorizados.

---

## 2. Revisión de feature flags Flutter y origen de configuración pública

En [main.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/main.dart#L64-L68), la aplicación exige `SUPABASE_URL` y `SUPABASE_ANON_KEY` vía `String.fromEnvironment(...)`; de lo contrario lanza `MissingStartupConfiguration`. El archivo del repositorio [config/funcionalidades_comerciales.json](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/config/funcionalidades_comerciales.json) **no contiene credenciales/URLs públicas** y tiene `AGRO_INVENTORY_ENABLED=false`, `AGRO_EXTERNAL_SALES_ENABLED=false` y `AGRO_PED01_ENABLED=false`.

Para recuperar la configuración pública vigente sin acceder a `.env`, se reutiliza [Agro-INT05.1-android-public.json](file:///C:/Users/saqui/Desktop/Proyecto_agro+/Agro-INT05.1-android-public.json) (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `AGRO_UNIFIED_CHAT_ENABLED=true`, `AGRO_INVENTORY_ENABLED=true`, `AGRO_EXTERNAL_SALES_ENABLED=true`, `AGRO_NEG01_ENABLED=true`, `AGRO_COMP01_ENABLED=true`, `AGRO_PED01_ENABLED=true`), reforzando los `--dart-define` del piloto:

- `AGRO_AGRICULTURAL_TYPES_ENABLED=true` *(activado solo en el build piloto; valor por defecto en código sigue en `false`)*
- `AGRO_ORGANIC_OFFERS_ENABLED=false` *(obligatoriamente apagado)*
- `AGRO_ASSISTED_PHASES_ENABLED=true`
- `AGRO_INVENTORY_ENABLED=true`
- `AGRO_EXTERNAL_SALES_ENABLED=true`
- `AGRO_PED01_ENABLED=true`

---

## 3. Comandos PowerShell de compilación y ejecución en teléfono Android

Desde `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`:

### A. Ejecutar directamente en el teléfono conectado por USB (`flutter run`)

```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter run --no-pub `
  --dart-define-from-file=..\Agro-INT05.1-android-public.json `
  --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true `
  --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true `
  --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=false `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true `
  --dart-define=AGRO_PED01_ENABLED=true
```

*(Si hay más de un dispositivo conectado, añadir `-d <serie>`, por ejemplo `-d 28cfed8e`, tras comprobar `flutter devices` / `adb devices -l`.)*

### B. Compilar APK piloto (`build/app/outputs/flutter-apk/app-debug.apk`) e instalar con ADB

```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter build apk --debug --no-pub `
  --dart-define-from-file=..\Agro-INT05.1-android-public.json `
  --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true `
  --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true `
  --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=false `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true `
  --dart-define=AGRO_PED01_ENABLED=true
```

*(Compilado y verificado localmente tras `FASE-07.6` Grupos A/B/C — sincronización inmediata post-cosecha, recuperación previa y correcciones visuales: `assembleDebug` en `57,4s` -> [app-debug.apk](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/build/app/outputs/flutter-apk/app-debug.apk), SHA-256 `86C4385FCB62F3F8E92AC602FEF1C53309EFDF10AD20F8A4EC2A4716299C2EAD`.)*

### C. Instalar directamente el APK piloto compilado conservando datos (`ADB`)

```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$serie = '28cfed8e'
$paquete = 'com.agro.app.proyecto_agro'
$apk = (Resolve-Path -LiteralPath '.\build\app\outputs\flutter-apk\app-debug.apk').Path
$esperada = (Get-FileHash -Algorithm SHA256 -LiteralPath $apk).Hash
if ($esperada -ne '86C4385FCB62F3F8E92AC602FEF1C53309EFDF10AD20F8A4EC2A4716299C2EAD') { throw 'Verificar APK compilado' }
if ((& $adb -s $serie get-state) -ne 'device') { throw 'Conectar y autorizar el teléfono en ADB' }
& $adb -s $serie install -r $apk
if ($LASTEXITCODE -ne 0) { throw 'Falló la instalación por ADB' }
```

---

## 4. Matriz de pruebas reales Android (`12` comprobaciones)

### Grupo 1 — Lectura y seguridad sin modificar datos productivos (**CERRADO · 6/6 APROBADAS**)

| ID | Área | Qué verificar en teléfono | Datos afectados | Resultado confirmado en Android (`20 de diciembre de 2026`) |
|---|---|---|---|---|
| **P1** | Inicio de sesión Admin y aislamiento | Iniciar sesión como Administrador; navegar a **Administración → Catálogo → Tipos agrícolas** y **Reglas**; cambiar luego a **Modo Productor**. | Ninguno (`0` escrituras) | **APROBADA:** vistas administrativas accesibles solo como Admin; en **Modo Productor** ocultas/bloqueadas. |
| **P2** | Exploración de tipos agrícolas y reglas | Consultar categorías, buscar referencias/alias, distinguir canónico/variedad/sin agrupar y leer regla vigente (`id_regla = 1`, `120/60`) y prioridad. | Ninguno (`0` escrituras) | **APROBADA:** carga sin `PGRST202`, sin alterar las `87` referencias; prioridad visible `Publicación > Tipo > Categoría > Sin regla`. |
| **P3** | Contadores independientes en productos actuales | Abrir detalle de productos existentes en Preventa (`Maíz`), Venta directa (`Cebada`) y Orgánico (`Uvas Patateñas`) como productor/admin. | Ninguno (`0` escrituras) | **APROBADA (`INC-FASE076-01` cerrada):** `Estado comercial y cosecha` funciona en **Preventa**, **Venta directa** y **Aprovechamiento orgánico**. |
| **P4** | Protección de producto con reserva abierta | Inspeccionar en app el producto con la reserva abierta confirmada (`Cebada`). | Ninguno (`0` escrituras) | **APROBADA:** **Cebada** conserva **`3 kg` disponibles** y **`4 kg` reservados**; historial conciliado **`7 - 2 + 2 - 4 = 3 kg`**; pedidos asociados cargan bien; reserva abierta protegida e impide cambio de fase. |
| **P5** | Verificación de `ORG03` desactivado | Revisar `Uvas Patateñas` (`5 lb`, orgánico) y catálogo comercial en build con `AGRO_ORGANIC_OFFERS_ENABLED=false`. | Ninguno (`0` escrituras) | **APROBADA:** `ORG03` permanece desactivado; `Uvas Patateñas` fuera del catálogo comercial, sin controles de ofertas orgánicas y con tarjeta de estado cargando correctamente. |
| **P6** | Regresión de lectura en módulos vigentes | Navegar catálogo, **Mis pedidos**, conversaciones/chat comercial e historial de inventario sin ejecutar mutaciones productivas. | Ninguno (`0` escrituras) | **APROBADA:** regresión comercial aprobada; inventario, historial (`7 - 2 + 2 - 4 = 3 kg`), pedidos asociados, chat y detalle de productos operan sin incidencias. |

### Grupo 2 — P7–P8 cerradas y P9–P12 con flujo principal aprobado en Android y Supabase

> [!CAUTION]
> **Invariantes y controles obligatorios para Grupo 2 (`P7`–`P12`):**
> 1. **Excepción vigente:** no existe respaldo completo recuperable `pg_dump` (Supabase Free / sin contraseña de BD).
> 2. **Resultado comunicado por la responsable.** El verificador remoto devolvió `00_RESUMEN_GLOBAL = OK_VERIFICADO` y todas las condiciones globales verdaderas. Las secundarias P9–P12 siguen pendientes.
> 3. **Regla del contrato `agro_admin_agrupar_referencia`:** una vez asignado `tipo` en `private.fase073_mapa`, la UI corregida únicamente ofrece **`Desactivar` / `Reactivar`** sobre referencias ya agrupadas (`Papa` y `Papa Superchola`), sin mostrar **`Cambiar tipo padre`** ni **`Definir como tipo canónico`**.
> 4. **Prohibido tocar:** **Cebada** (`3 kg` disp. / `4 kg` res., reserva abierta), **Maíz**, **Uvas Patateñas**, `id_regla = 1`, `fecha_transicion`, `fecha_estimada_cosecha`, precios o reservas de lotes reales.

#### Resultados funcionales y verificación remota (`20 de diciembre de 2026`)

| ID | Estado | Evidencia confirmada en Android | Verificación Supabase / Secundarias pendientes (sin aprobar) |
|---|---|---|---|
| **P7** | **APROBADA y VERIFICADA en Supabase** | Categoría **Tubérculos**: **`Papa`** definida como tipo canónico; **`Papa Superchola`** agrupada como variedad de **`Papa`**; búsqueda por alias **`"papa super chola"`** correcta; desactivación y reactivación de **`Papa`** comprobadas; contadores observados: **`1` canónico, `1` variedad y `17` sin agrupar**. | **Verificada en Supabase.** |
| **P8** | **APROBADA y VERIFICADA en Supabase** *(correcciones `UI-01`..`UI-05` aplicadas y compiladas)* | Regla temporal creada para **`Papa`** con vigencia futura **`27/12/2026`**, Venta directa **`30` días** y Canales alternativos **`15` días**; edición de Venta directa a **`35` días** conservando `27/12/2026` y `15` días; visualización de una única versión programada; retirada confirmada con **`"Versión retirada."`**; calendario final vacío. | **Verificada en Supabase.** |
| **P9** | **PARCIALMENTE APROBADA** *(flujo principal OK; secundarias pendientes)* | Publicación de ensayo **`Papa`** en categoría **Tubérculos**; clasificación inicial **`Papa Superchola`** y cambio posterior a **`Papa`**; conserva **Preventa** y estimada **`21/12/2026`**; búsqueda por alias **`"patata"`** OK; clasificación agrícola conservada tras transición a **Venta directa**. | **Pendientes sin aprobar:** (1) cambio temporal de categoría en `ProductCreateView` limpiando tipo incompatible; (2) búsqueda por `"papa super chola"` desde el selector del productor; (3) opción `Continuar sin clasificar` y comprobar en **Venta directa** que reclasificar no reinicia `Días transcurridos en fase`. |
| **P10** | **PARCIALMENTE APROBADA** *(flujo principal OK; secundaria pendiente)* | Cosecha real final confirmada el `20/12/2026`; fechas futuras deshabilitadas en `es_EC`; conservación de la fecha real de cosecha tras aceptar transición a **Venta directa**. | **Pendiente sin aprobar:** ejecutar **`Corregir cosecha real`** con motivo válido (incremento de `revision` en `private.fase021_cosechas`, rechazo de fecha igual o motivo vacío, sincronización inmediata posterior y ausencia de transición o movimiento automático). |
| **P11** | **FLUJO PRINCIPAL APROBADO EN ANDROID Y SUPABASE** | En el lote **`Papa`** (`871968d4-ce9b-4249-aef6-1e882f5b7acd`): recuperación inmediata de la propuesta **Preventa → Venta directa** al abrir el lote; aceptación explícita con cantidad real **`4 kg`** y precio **`$1/kg`**; apertura única de inventario **`+4 kg`**; clasificación agrícola y cosecha real conservadas; inicio correcto del contador de **Venta directa**. | **Secundarias pendientes:** (1) probar **`Posponer`** propuesta (fecha futura `es_EC`) y **`Rechazar`** propuesta (conservando fase sin repetir sugerencia mientras no cambien condiciones); (2) validar `ProfileNotificationsView` (solo marca lectura cuando `PhaseProposalPanel` es visible) y refresco de contador en **Mis publicaciones**. |
| **P12** | **FLUJO PRINCIPAL APROBADO EN ANDROID Y SUPABASE** | Sobre **`Papa`** en **Venta directa** (`4 kg`, `$1/kg`): venta externa de **`1 kg` por `$1`**; visualización de **`3 kg`** disponibles desde cuenta comprador; envío, recepción y aceptación de consulta comercial; negociación de **`1 kg` por `$1`**; confirmación del pedido y saldo disponible actualizado a **`2 kg`**. | **Secundarias pendientes:** (1) validar en app ajuste libre / corrección o pérdida de inventario y comprobar bloqueo visible de transición a **Canales alternativos** mientras el pedido/reserva siga abierto; (2) confirmar persistencia de lectura del chat tras reiniciar sesión/app. |

#### Diagnóstico remoto confirmado y solución implementada (`Grupo A + Grupo B + Grupo C`)

1. **Inspección remota `P11` confirmada:** lote `Papa` ([`871968d4-ce9b-4249-aef6-1e882f5b7acd`](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase076_inspeccion_p11_preventa.sql)), categoría Tubérculos, tipo agrícola `Papa` (`id_tipo = 1`), `5 kg`, estimada `21/12/2026`, cosecha real confirmada `20/12/2026` (`rev = 3`), **`es_candidato = true`**, **`bloqueos = []`**, `fase_sugerida = 'venta directa'`, `motivo = 'cosecha_real_confirmada'`, sin movimientos ni compromisos, regla histórica `id_regla = 1` intacta, `pg_cron` activo cada `6` horas (`0 5,11,17,23 * * *` UTC).
2. **Grupo A — Sincronización inmediata y recuperación segura (`0` cambios SQL):**
   - `PhaseRepository.syncMyProposals` pagina `public.agro_sincronizar_mis_propuestas_fase(p_despues, p_limite)` respetando `1..100` filas, orden determinista por UUID, bloqueos `FOR UPDATE`, idempotencia en servidor y respeto a `pospuesta`, `rechazada` y `bloqueos`.
   - `PhaseViewModel.syncMyProposals` unifica llamadas concurrentes, bloquea ejecuciones cuando el flag de fases asistidas/propuestas está desactivado, limpia errores recuperables y refresca propuestas, notificaciones y contadores (`refresh()`).
   - `_ConfirmRealHarvestDialog` ([product_commercial_indicators_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_commercial_indicators_card.dart)) sincroniza justo tras guardar/corregir `agro_confirmar_cosecha`. Si falla la red después de guardar la cosecha, informa que la cosecha real **ya quedó registrada** (conservando `Preventa`, sin abrir inventario) y permite **`Reintentar sincronización`** sin repetir la escritura de cosecha.
   - `ProductCommercialIndicatorsCard._load()` ejecuta `PhaseViewModel.recoverProposalIfNeeded` como máximo una vez por lote/sesión cuando `fechaRealCosecha != null`, `esCandidato == true` y no hay propuesta cargada aún, recuperando automáticamente lotes confirmados antes de instalar el nuevo APK.
   - `pg_cron` permanece intacto como respaldo periódico sin duplicar propuestas ni avisos.
3. **Grupo B — Mejoras visuales aplicadas y verificadas:**
   - [AgriculturalTypeItem.displayLabel](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/agricultural_type.dart) y `displayTypeLabel` evitan `"Papa Superchola (Superchola)"` y `"Papa · Papa"` normalizando tildes sin ocultar diferenciadores válidos (`"Papa Chola (Primera)"`, `"Papa · Superchola"`).
   - Helper `formatDaysEs` ([phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart)) corrige `"1 días"` → `"1 día"` en [product_commercial_indicators_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_commercial_indicators_card.dart), [agricultural_type_selector.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/agricultural_type_selector.dart) y [admin_commercial_rules_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_commercial_rules_view.dart).
   - Mensaje de **Preventa** actualizado en [product_commercial_indicators_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_commercial_indicators_card.dart) diferenciando cosecha sin confirmar, cosecha confirmada + propuesta disponible, cosecha confirmada + elegible para sincronizar, cosecha confirmada + restricciones activas y evaluación pendiente, con restricciones en español legible.
4. **Grupo C — Validación local completa antes de compilar (`0` incidencias):**
   - `flutter analyze --no-pub`: **`0` incidencias**.
   - Suite completa (`flutter test --no-pub --no-test-assets`): **`584` aprobadas, `2` omitidas preexistentes y `0` fallidas**.

#### Correcciones de interfaz y consistencia incorporadas tras `P7`–`P8` *(incluidas en el APK vigente)*

- **`UI-01` (Teclado en formulario):** eliminada la resta doble de `viewInsets` en `_RulePeriodFormDialog` ([admin_commercial_rules_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_commercial_rules_view.dart)); formulario envuelto en `Flexible(SingleChildScrollView)` con barra inferior fija (`Cancelar`, `Guardar regla`), conservando los valores ingresados y sin ocultar campos.
- **`UI-02` (Títulos y pestañas):** encabezado de 2 líneas (`scopeTitle` + `label`) en `_AdminScopeRulesDialog` evitando `"Regla de tipo agr..."`, y `TabBar(isScrollable: tabs.length > 2, tabAlignment: TabAlignment.start)` en [admin_catalog_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_catalog_view.dart) para evitar recortes en pantalla estrecha.
- **`UI-03` (Confirmaciones compactas):** creación, edición y retirada organizadas con `_RuleSummaryBox` compacto y viñetas breves no repetitivas que conservan vigencia, distinción de seguridad alimentaria, propuestas pendientes e impacto comercial.
- **`UI-04` (Fechas `dd/MM/yyyy`):** helper compartido `formatPhaseDateEs` / `formatPhaseDateTextEs` en [phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart) aplicado en tarjetas, formularios, confirmaciones, cosecha real ([product_commercial_indicators_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_commercial_indicators_card.dart)) y [phase_proposal_panel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/phase_proposal_panel.dart), conservando `phaseDate` (`yyyy-MM-dd`) únicamente para llamadas RPC.
- **`UI-05` (Tarjetas):** distribución responsiva con `Wrap` entre fecha de vigencia (`Vigente desde dd/MM/yyyy`) y badge `Programada (futura)`.
- **Acciones en referencias agrupadas ([admin_agricultural_types_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/views/admin_agricultural_types_view.dart)):** ocultados `Cambiar tipo padre` y `Definir como tipo canónico` cuando `item.tipo != null` (solo disponibles para `Sin agrupar`), manteniendo `Desactivar` / `Reactivar` según el contrato SQL sin ampliar permisos del backend.
- **Códigos de restricción ([phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart)):** mapeado `negociacion_pendiente` → `"Hay una negociación o acuerdo pendiente."` y cubiertos los códigos restantes del motor (`sin_fecha_estimada`, `fechas_inconsistentes`, `compromisos_inconsistentes`, `inventario_sin_apertura`, `inventario_no_conciliado`, `libro_discontinuo`, `preventa_con_libro`, `fase_no_elegible`, `cantidad_o_unidad_invalida`, `sin_stock`, `producto_oculto`, `titular_invalido`).

#### Cierre verificado y alcance pendiente

1. **Paso 1 completado — [verificador remoto](fase076_verificacion_cierre_principal.sql).**
   - La responsable confirmó `00_RESUMEN_GLOBAL = OK_VERIFICADO` con todas las condiciones en true. No se volvió a ejecutar la consulta.
   - Papa en Venta directa, propuesta aceptada sin duplicados, cosecha real 20/12/2026, apertura 4 kg menos venta externa 1 kg y reserva activa 1 kg = 2 kg disponibles. Pedido confirmado y restricciones correctas. Cebada y regla histórica intactas. Cron activo sin fallos consecutivos. FASE073=true, ORG03=false e inventario, ventas externas y confirmación de pedidos activos.
2. **Paso 2 — Mejora visual pendiente registrada (sin implementar todavía):**
   - **Mostrar la fecha real de cosecha al comprador cuando esté confirmada:** actualmente en [product_detail_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/views/product_detail_view.dart#L476-L486) y `_ProductFacts` (`lines 751+`), `ProductCommercialIndicatorsCard` solo se muestra cuando `canManage` es `true`, y la vista de comprador únicamente renderiza `product.estimatedHarvestDate`. Al autorizar esta mejora, definir un canal de lectura seguro (sin exponer datos privados ni controles del productor) para mostrar **`Cosecha real: dd/MM/yyyy`** al comprador cuando exista cosecha confirmada.
3. **Paso 3 — Cierre de comprobaciones secundarias pendientes (`P9`, `P10`, `P11`, `P12`) sobre lotes/salas de ensayo:**
   - **`P9`:** cambio temporal de categoría limpiando tipo incompatible, alias `"papa super chola"` desde el selector del productor, `Continuar sin clasificar` y confirmar que reclasificar en **Venta directa** no reinicia `Días transcurridos en fase`.
   - **`P10`:** ejecutar **`Corregir cosecha real`** con motivo válido (incremento de `revision`, rechazo de fecha igual o motivo vacío, sincronización inmediata posterior sin transición ni inventario automático).
   - **`P11`:** probar **`Posponer`** (fecha futura `es_EC`), **`Rechazar`** (conserva fase sin repetir mientras no cambien condiciones), y lectura en `ProfileNotificationsView` solo al visualizar `PhaseProposalPanel` + actualización en **Mis publicaciones**.
   - **`P12`:** ajuste libre / corrección o pérdida de inventario sobre lote de ensayo y verificar bloqueo visible de transición a **Canales alternativos** en app por `pedido_abierto` / `reserva_abierta`.

#### Estado de Aprovechamiento orgánico (`ORG-04` y `ORG-05`) y siguientes pasos tras cerrar `FASE-07.6`

- **Estado real verificado en disco y Supabase:**
  - **`ORG-03` y `ORG-04` ya están desplegadas pasivamente en Supabase** mediante las migraciones [20261219000002_org03_ofertas_aprovechamiento_organico.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql) y [20261219000003_org04_chat_consultas_organicas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql), registradas en las `67` migraciones remotas (`20261219000003`) y con **`private.org03_control.habilitada = false`** (protege las `5` RPC de `ORG-03` y las `2` consultas orgánicas de `ORG-04` con `SQLSTATE 55000 / ORG03_DESHABILITADA`, mantiene el histórico de `5 lb` pasivo y todas las `solicitudes_contacto` históricas en `'comercial'`).
  - **`ORG-05` (Grupos A–D) está implementada y validada en Flutter**, con **`AGRO_ORGANIC_OFFERS_ENABLED=false`** por defecto (`organicOffersEnabled` en [organic_offer.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/organic_offer.dart)).
- **Continuación en [ORG-06.1](organico06_01_preparacion.md).** Solo se prepara la inspección y el ensayo. Los pasos de activación requieren otra autorización.
  1. Preparar paquete de activación controlada y reversión exclusiva de `ORG-03` (`private.org03_control.habilitada = true` + postcheck `READ ONLY`), conservando `FASE073 = true` y controles comerciales activos.
  2. Ejecutar primero el **Bloque A** de [organico05_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_pruebas_android.md) antes o justo antes de activar `ORG03` (verificar degradación controlada / aislamiento con `ORG03 = false`).
  3. Tras autorizar y activar `private.org03_control`, compilar APK piloto combinando `..\Agro-INT05.1-android-public.json` con `AGRO_ORGANIC_OFFERS_ENABLED=true`, `AGRO_AGRICULTURAL_TYPES_ENABLED=true`, `AGRO_ASSISTED_PHASES_ENABLED=true`, `AGRO_INVENTORY_ENABLED=true`, `AGRO_EXTERNAL_SALES_ENABLED=true`, `AGRO_PED01_ENABLED=true` y ejecutar el **Bloque B** de [organico05_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_pruebas_android.md) sobre lotes orgánicos de ensayo autorizados sin alterar `Uvas Patateñas` salvo conciliación explícita autorizada.

---

## 5. Criterios globales de aprobación y contención

- **Alcance de la aprobación.** P1–P8 cerradas y flujo principal P9–P12 aprobado en Android y Supabase. Las comprobaciones secundarias indicadas arriba y la mejora visual permanecen pendientes.
- **Incidencias.** Detener las escrituras y documentar la evidencia. En ORG-06 no desactivar FASE073 ni controles comerciales.

---

## 6. Cierre de incidencia `INC-FASE076-01` (Estado comercial y cosecha)

- **Estado:** **INC-FASE076-01 CERRADA (`20 de diciembre de 2026`)** tras verificación satisfactoria en dispositivo Android físico (`P1`–`P6`: `6/6` aprobadas).
- **Productos revalidados en Android:** **Cebada** (Venta directa, `3 kg` disponibles / `4 kg` reservados, historial conciliado `7 - 2 + 2 - 4 = 3 kg`, pedidos asociados y bloqueo de reserva abierta), **Maíz** (Preventa, `4` unid., `06/11/2026`) y **Uvas Patateñas** (Aprovechamiento orgánico, `5 lb`, oculta, `ORG03` apagado). `Estado comercial y cosecha` cargó correctamente en las **tres fases**.
- **Causa raíz resuelta en código (`TypeError` en deserialización Dart):**
  - La RPC `public.agro_consultar_periodo_publicacion(p_producto uuid)` (`SECURITY DEFINER`, `SET search_path = ''`, `GRANT EXECUTE TO authenticated`) devuelve `id_historial` como **`uuid`** (`String` JSON no nulo cuando existe al menos un evento en `public.historial_fases_producto`, confirmado `13/13` productos en producción).
  - [ProductPeriodStatus](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/agricultural_type.dart#L173) declaraba `final int? idHistorial;` y [ProductPeriodStatus.fromJson](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/agricultural_type.dart#L251) ejecutaba `(json['id_historial'] as num?)?.toInt()`, generando `TypeError`.
  - `_ProductCommercialIndicatorsCardState._load()` ([product_commercial_indicators_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/widgets/product_commercial_indicators_card.dart#L97-L119)) y `AdminCommercialRulesViewModel.loadProductRules()` ([admin_commercial_rules_viewmodel.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/admin/presentation/viewmodels/admin_commercial_rules_viewmodel.dart)) no emitían diagnóstico `kDebugMode`, y [PhaseViewModel.message](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/presentation/viewmodels/phase_viewmodel.dart#L57-L80) devolvía el fallback `"No pudimos confirmar el resultado. Revisa tu conexión y vuelve a intentarlo."`.
- **Aclaración confirmada en Cebada (`origen = 'sin_regla'`, `id_regla = null`):**
  - Comportamiento **esperado** en servidor: según la línea base remota (`fase0754_c_definiciones_originales.csv`), la única regla configurada (`id_regla = 1`, `dias_alternativos = 120`, `dias_revision_organica = 180`, `vigente_desde = 2026-12-01`) aplica exclusivamente a `id_categoria = 3`. Como Cebada pertenece a **Granos** (`id_categoria != 3`) y no tiene regla de producto ni de tipo agrícola asignada, `private.fase073_reloj` devuelve correctamente `origen = 'sin_regla'`, `id_regla = null`, `duracion = null` y `bloqueos = ['sin_cosecha_confirmada', 'sin_regla_vigente', 'pedido_abierto', 'reserva_abierta']`.
- **Resumen de corrección y verificación (`0` cambios en SQL/Supabase):**
  1. `ProductPeriodStatus.idHistorial` cambiado de `int?` a `String?` con `_parseOptionalStringId` estricto (`null` -> `null`, cadenas vacías -> `null`, tipos no `String` -> `FormatException`) y `debugPrint` acotado bajo `kDebugMode` (`runtimeType`, sin datos sensibles).
  2. Diagnóstico seguro en `kDebugMode` (`runtimeType`, sin payload ni credenciales) en `ProductCommercialIndicatorsCard._load()` y `AdminCommercialRulesViewModel.loadProductRules()`.
  3. Mocks corregidos en [organico05_grupo_d_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/organico05_grupo_d_test.dart) (`id_historial` UUID) y pruebas ampliadas sobre payloads reales de las 4 fases, UUID válido, `null`/vacío, tipos incompatibles, publicaciones sin clasificación y reservas abiertas en [fase074_agricultural_types_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/fase074_agricultural_types_test.dart).
  4. **Validación local + Android cerrada:** `flutter analyze --no-pub` con `0` incidencias; suite completa **`582` aprobadas, `2` omitidas y `0` fallidas**; APK piloto (`SHA-256: E7C94D458DD45D8009E175CD9F64590F68A0F640F3068E52B3197A580D617781`) aprobado en dispositivo físico para **`P1`–`P6` (`6/6`)**.
- **Seguimiento histórico.** La inspección previa a P7 quedó superada por el cierre principal registrado arriba.
