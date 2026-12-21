# HANDOFF ENTRE AGENTES · Agro+

Guía operativa para retomar el proyecto sin pérdida de contexto ni duplicación de trabajo entre sesiones de Codex y Antigravity.

---

## 1. Estado vigente · Cierre formal de ORG-07.4 y ORG-07.5.1–2 (`21 de diciembre de 2026`)

- **Producción Supabase verificada y activa (`71` migraciones):**
  - Inspección previa: **`OK_PREVIA_ORG07`** (`4/4`).
  - Migraciones `70` ([20261221000001_fase076_fecha_cosecha_publica.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261221000001_fase076_fecha_cosecha_publica.sql)) y `71` ([20261221000002_org07_entregas_organicas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261221000002_org07_entregas_organicas.sql)) instaladas y registradas (`71` migraciones totales, última `20261221000002`, huella MD5 **`333cf66f3a1a35fae4f53e1505163e41`**).
  - Verificación pasiva (`ORG-07.4`): **`OK_PASIVA_71`** (`4/4`).
  - Activación exclusiva de `ORG07` (`ORG-07.5.1`): **`21/12/2026 03:20:01.546769 UTC`** (`20/12/2026 22:20:01 Ecuador`).
  - Verificación posterior (`ORG-07.5.2`): **`OK_ACTIVA_ORG07`** (`4/4`, `0` alertas), **`FASE073=true`**, **`ORG03=true`**, **`ORG07=true`**, `1` evento de auditoría de activación (`org07_control`), `0` entregas orgánicas iniciales, controles comerciales activos (`inventario`, `ventas_externas`, `confirmar_pedidos`) y trabajos Cron intactos.
  - Se mantiene documentada la excepción operativa sin respaldo `pg_dump` en Supabase Free (controles reversibles en servidor activos; pausa inmediata mediante `org07_06_pausar.sql`).
- **Repositorio respaldado (`feature/products-crud`):**
  - `HEAD` respaldado en `origin/feature/products-crud`: `12df3034df13399b9346329c56c4dac1709579b5` (commits `4a4f285`, `2d6f7e3`, `b7e6138`, `12df303`).
  - Validaciones locales vigentes sobre el código actual: `flutter analyze --no-pub` = `0` incidencias; `flutter test --no-pub --no-test-assets` = **`592` aprobadas, `2` omitidas preexistentes, `0` fallidas**; PG17 local aprobado (`pruebas_fase076_org07_local.cjs` `5/5`, `pruebas_org07_despliegue_local.cjs` `5/5`, `pruebas_organico06_04_controles_69_local.cjs` `6/6`, `pruebas_organico06_03_despliegue_local.cjs` `7/7`).
- **Siguientes pasos preparados (`ORG-07.5.3` y `ORG-07.5.4`):**
  - **Dispositivo Android al corte:** verificación con `flutter devices` y `adb devices -l` confirmó **`0` dispositivos Android conectados** (solo `windows`, `chrome` y `edge`). El APK previo (`EE14D931...`) tiene `AGRO_ORGANIC_DELIVERIES_ENABLED=false` y no habilita `ORG07` en UI.
  - **`ORG-07.5.3`:** conectar y autorizar el teléfono Android por USB, verificar `flutter devices` / `adb devices -l`, y ejecutar `flutter run` (o recompilar APK) con las **7 banderas habilitadas** según [org07_despliegue_y_matriz_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/org07_despliegue_y_matriz_android.md).
  - **`ORG-07.5.4`:** ejecutar sobre lotes de ensayo la matriz conjunta `M1–M8` y las comprobaciones secundarias pendientes de `FASE-07` (`P9`–`P12`), todas actualmente en estado **`Pendiente`**.

---

## Antecedente histórico · Cierre local previo al despliegue (`20 de diciembre de 2026`)

- **FASE-07 cerrada en cliente y servidor local:** terminología `"Tipo agrícola principal"` / `"Definir como tipo principal"`, ajuste responsivo sin desbordamiento, vínculo fijo en variedades, RPC `agro_consultar_fecha_cosecha_publica(uuid)` y tarjeta `Cosecha real confirmada`.
- **ORG-07.2 y ORG-07.3 implementados (Opción A):** `private.org07_entregas`, `private.org07_eventos`, `public.org07_actualizaciones`, `OrganicDelivery*` y `OrganicDeliverySection`.
- **APK piloto pre-despliegue (`AGRO_ORGANIC_DELIVERIES_ENABLED=false`):** `build/app/outputs/flutter-apk/app-debug.apk` (`202,568,367` bytes, `SHA-256: EE14D93116635EC02E2E0467AA3A141AC019DE147426BADE71BE354D3A955575`).

---

## Antecedente histórico · Registro FASE-07.6 previo (`20 de diciembre de 2026`)

*(Nota histórica anterior al despliegue `70–71` y al cierre funcional local: reflejaba `ORG03 = false` y la mejora de fecha real al comprador como pendiente de aprobar; ambos puntos ya fueron completados e implementados en la etapa posterior).*
- **`P1`–`P8` cerradas y verificadas** (`P7`–`P8` confirmadas también en Supabase).
- **Flujo principal de `P9`–`P12` aprobado en Android sobre lote `Papa` (`871968d4-ce9b-4249-aef6-1e882f5b7acd`):** recuperación inmediata `Preventa → Venta directa`, aceptación (`4 kg`, `$1/kg`), apertura única `+4 kg`, clasificación y cosecha real conservadas, inicio de contador `Venta directa`, venta externa `1 kg × $1`, comprador ve `3 kg`, consulta comercial aceptada, negociación `1 kg × $1`, pedido confirmado y saldo `2 kg`.
- **Resultado remoto confirmado por la responsable.** [Verificador](fase076_verificacion_cierre_principal.sql) con `00_RESUMEN_GLOBAL = OK_VERIFICADO` y todas las condiciones verdaderas. Papa en Venta directa, propuesta única aceptada, cosecha real 20/12/2026, apertura 4 kg, venta externa 1 kg, reserva activa 1 kg y saldo 2 kg. Pedido confirmado y restricciones correctas. Cebada y regla histórica intactas. Cron activo con cero fallos consecutivos.
- **Comprobaciones secundarias pendientes (explícitas, no aprobadas aún):**
  - **`P9`:** cambio de categoría en `ProductCreateView` limpiando tipo incompatible, búsqueda `"papa super chola"` desde productor, `Continuar sin clasificar` y confirmar que reclasificar en `Venta directa` no reinicia días en fase.
  - **`P10`:** **`Corregir cosecha real`** con motivo válido (incremento de `revision`, rechazo de fecha igual o motivo vacío, sin transición/movimiento automático).
  - **`P11`:** **`Posponer`** (`es_EC`), **`Rechazar`** propuesta, y validar `ProfileNotificationsView` (lectura solo cuando `PhaseProposalPanel` es visible) + contador en **Mis publicaciones**.
  - **`P12`:** ajuste libre / pérdida en inventario de ensayo, bloqueo visible en app de transición a `Canales alternativos` por pedido/reserva abierta y persistencia de lectura de chat tras reiniciar app.
- **Mejora visual pendiente registrada:** mostrar la **fecha real de cosecha al comprador cuando esté confirmada** (`product_detail_view.dart` hoy solo renderiza `estimatedHarvestDate` al comprador y restringe `ProductCommercialIndicatorsCard` a `canManage`).
- **Estado de `ORG-04` y `ORG-05` + siguientes pasos orgánicos:**
  - `ORG-03` y `ORG-04` **ya están instaladas pasivamente** en remoto (`20261219000002`, `20261219000003`, `67` migraciones, `private.org03_control.habilitada = false`); `ORG-05` (Grupos A–D) está completa en Flutter con `AGRO_ORGANIC_OFFERS_ENABLED = false` por defecto.
  - **Punto de parada / siguiente paso.** Esperar aprobación de la propietaria sobre las decisiones planteadas en [fase07_pendientes_finales.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase07_pendientes_finales.md) (terminología y fecha real al comprador) y [organico07_1_analisis_entregas.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico07_1_analisis_entregas.md) (confirmación en 2 pasos con apartado inmediato vs 1 paso, agotamiento/reoferta) antes de iniciar cambios de código e implementar `ORG-07.2`. Retomar `ORG-06.6` Android después de completar las funcionalidades pendientes. Mantener `FASE073=true`, `ORG03=true` y controles comerciales intactos.
- **APK piloto vigente:** [app-debug.apk](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/build/app/outputs/flutter-apk/app-debug.apk) (`SHA-256: 86C4385FCB62F3F8E92AC602FEF1C53309EFDF10AD20F8A4EC2A4716299C2EAD`, `flutter analyze` `0` incidencias, `584` OK / `2` omitidas / `0` fallidas).

**19 de diciembre de 2026.** [Dictamen y lista previa al despliegue](fase0753_d6_cierre_validacion_local.md). Entregables A–D presentes. PostgreSQL 13/13 individuales, 11/11 históricas, 5/5 conjuntos y 4/4 controles. Flutter 4/4 flags. Hashes verificados y controles iniciales apagados. Las tres migraciones siguen sin seguimiento en Git. El cierre consolida resultados existentes, sin nueva ejecución ni comprobación remota.

**19 de diciembre de 2026.** [Corrección y regresión Flutter](fase0753_d5b1_compatibilidad_controles.md). Análisis limpio, dirigidas 65/65 y completa 581/2/0 (aprobadas/omitidas/fallidas). Se reconocen los dos detalles de 55000. Un rechazo definitivo inicial libera la clave, pero un reintento rechazado no invalida una operación anterior incierta. Cuatro combinaciones y mensajería con ORG-03 apagado verificadas en simulación. Sin cambios en migraciones o flags.

**19 de diciembre de 2026.** Las 11 suites históricas terminaron con salida 0. La [integración conjunta](fase0753_d5a_regresion_postgresql.md) reutiliza el montaje de C en una misma base y aprobó 5/5 grupos y 4/4 combinaciones al primer reintento. La prueba inicial exigía una fila de gestión antes de ofrecer. Se corrigió usando la disponibilidad del libro mediante la RPC del titular. Sin cambios en migraciones. Tres clústeres detenidos y eliminados, puerto 57493 libre y hashes conservados. Cron y push se comprobaron localmente sin envíos.

El desarrollo funcional de cliente (`FASE-07.4` y `ORG-05` Grupos A–D), los prototipos SQL locales (`FASE-07.3`, `ORG-03`, `ORG-04`), la conciliación remota (**`FASE-07.5.2.A`–`E`**), las formalizaciones locales de las `3` migraciones (**`FASE-07.5.3.A`–`C`**) y la preparación segura del entorno local (**`FASE-07.5.3.D.1`**) **ya están terminados en disco**.

El responsable confirmó que Antigravity corrigió el auxiliar de PG 17, que **D.2 fue aprobada manualmente con 5/5 grupos** y que el puerto temporal `57492` quedó libre tras D.2. No repetir D.2 ni modificar el auxiliar.

1. **Ya existe en disco:**
   - Migraciones formales locales (todas pasivas por defecto en servidor): [20261219000001_fase073_tipos_agricolas_relojes.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql), [20261219000002_org03_ofertas_aprovechamiento_organico.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql) y [20261219000003_org04_chat_consultas_organicas.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql).
   - Suites locales y script auxiliar PG 17 con timeouts/limpieza aislada (sin tocar puerto `5432`): [pruebas_fase0753_a_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_a_local.cjs), [pruebas_fase0753_b_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_b_local.cjs), [pruebas_fase0753_c_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_c_local.cjs) y [ejecutar_validacion_pg17_local.ps1](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/ejecutar_validacion_pg17_local.ps1).
   - Estrategia, rutas, matriz D.2–D.5 y comandos manuales: [fase0753_d1_entorno_validacion.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0753_d1_entorno_validacion.md).
2. **D.3 aprobada el 19 de diciembre de 2026.** El auxiliar ejecutó exclusivamente `pruebas_fase0753_b_local.cjs` en PG 17 temporal, con salida 0 y 3/3 grupos en el primer intento de esta ronda. Registros en `%TEMP%\agro_pg17_logs_20261219_012057_0a7a6c`. Se comprobó el apagado, la eliminación del clúster temporal y la liberación de `57492`.
   - Los fallos previos de `extensions` y de formato booleano quedaron superados. En la línea 168 original de B, `actor(2)` usa `SET ROLE authenticated` con la identidad del productor titular. La función `public.agro_impedir_venta_organica()` ejecuta la consulta de fases como invocador. Sin lectura devolvía `42501` antes de alcanzar la regla de negocio `23514`.
   - `resultados_fase0752_d.csv` y `fase0752_d_compatibilidad_seguridad.md` confirman el invocador. `resultados_fase0752.csv` identifica el trigger y las fases. La evidencia específica de ACL y RLS procede de `inspeccion_inventario_pedidos_etapa_01_resultados.csv`, una captura anterior, sin nueva verificación remota.
   - B y C reproducen RLS en `fases_comercializacion`, la política `fases_select_authenticated` y solo SELECT de `id_fase, nombre_fase` para authenticated. La política `agro_rpc_fase_select` conserva el acceso previo del ejecutor. No se cambió el trigger, la función ni la aserción. Ambas suites pasaron validación sintáctica. C no se ejecutó durante D.3.
3. **D.4 aprobada el 19 de diciembre de 2026.** El auxiliar ejecutó exclusivamente `pruebas_fase0753_c_local.cjs` en el puerto temporal 57492. Primer intento con salida 1 por `ReferenceError: convHistorica is not defined` en la línea 228 original. La preparación de C ahora devuelve el ID real de la conversación comercial anterior a la instalación para compararlo en `main()`. Sin cambios en las aserciones ni en los permisos.
   - Primer reintento con salida 0 y 5/5 grupos aprobados. Se verificaron la instalación pasiva, los contextos mixtos, la seguridad, las notificaciones SQL, el bloqueo comercial, los ciclos, el retiro concurrente, la mensajería y la transición comercial a orgánico. La compatibilidad con el cliente antiguo corresponde a contratos SQL. No hubo ejecución de APK ni entrega FCM.
   - Registros en `%TEMP%\agro_pg17_logs_20261219_012338_a4a4ff` y `%TEMP%\agro_pg17_logs_20261219_012452_e6163b`. Ambos archivos `pg_ctl_stop_stdout.log` confirman la parada. Se verificó la eliminación de ambos clústeres, el puerto libre y los SHA-256 sin cambios de las tres migraciones definitivas.

---

## 2. Reglas operativas vigentes (a partir de ORG-07.5.2 cerrado)

1. **No repetir implementaciones ni despliegues completados:** `71` migraciones instaladas y verificadas (`FASE073=true`, `ORG03=true`, `ORG07=true`, comercio y Cron activos).
2. **Excepción de respaldo:** se mantiene documentada la ausencia de `pg_dump` recuperable (Supabase Free); cualquier contención de emergencia sobre `ORG07` debe hacerse exclusivamente mediante [org07_06_pausar.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/org07_06_pausar.sql) sin alterar `FASE073`, `ORG03` ni comercio.
3. **Secuencia siguiente autorizada (`ORG-07.5.3` y `ORG-07.5.4`):** conectar dispositivo Android, verificar `flutter devices` / `adb devices -l`, ejecutar con las **7 banderas habilitadas** y completar la matriz `M1–M8` + secundarias `P9–P12` exclusivamente sobre lotes de ensayo autorizados (sin alterar Cebada, Maíz, Uvas Patateñas ni `id_regla = 1`).
4. **Reglas de oro para el agente:**
   - No instalar nuevas migraciones, no modificar controles de producción ni tocar productos reales.
   - No marcar pruebas físicas como aprobadas sin evidencia observada.
   - No leer `.env`, no cambiar de rama y no realizar `commit`/`push` sin autorización expresa.

---

### Antecedente histórico · Secuencia previa anterior a ORG-06.5 / ORG-07

*(Se conservan líneas abajo únicamente como referencia histórica; los hitos `ORG-06.2..06.5`, `FASE-07` cierre, `ORG-07.2..07.5.2` ya fueron ejecutados y cerrados).*

1. **ORG-06.2.** Pendientes los resultados de la lectura, revisión de la versión 68, pruebas de aislamiento y Bloque A. Mantener FASE073 y los tres controles comerciales activos.
2. Revisar el riesgo vigente sin pg_dump recuperable y coordinar con el equipo antes de autorizar cambios.
3. **Solo con autorización posterior.** Activación global de ORG03 y verificación inmediata con los scripts independientes de ORG-06.
   - Las migraciones ya están instaladas. No reinstalar ni utilizar la desactivación conjunta de FASE-07.5.4.C.
   - Verificar con JWT reales (`buyer`, `producer`, `admin` en modo productor, tercero, `anon`).
   - Compilar APK de prueba con `--dart-define` temporales y ejecutar matrices físicas de [fase074_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase074_pruebas_android.md) y [organico05_pruebas_android.md](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico05_pruebas_android.md).
4. **Habilitación progresiva (post-validación):**
   - Conservar los valores predeterminados del código. En el cliente piloto mantener tipos agrícolas y comercio activos. El flag orgánico del piloto no modifica el servidor.
5. **Etapa posterior (`ORG-07`):**
   - Entregas orgánicas parciales, apoyadas en `permite_entrega_organica` y ciclo orgánico de `ORG-04`.

---

## 3. Reglas de oro para el agente entrante

- **No repetir implementaciones:** `FASE-07.3`, `FASE-07.4`, `ORG-03`, `ORG-04` y `ORG-05` ya existen en código y pruebas locales.
- **No tocar archivos previos:** el working tree contiene cambios sin commit de etapas `HAB-06.2`, `FASE-02..07.4`, `ORG-03..05` y `send-push`; conservarlos íntegramente.
- **No asumir estado remoto:** existen diferencias históricas documentadas entre migraciones locales (`54` en `supabase/migrations/`) y remotas (`64` tras FASE-05.1), así como entre reportes de `send-push` (`v16` en pausa vs `v18` reportada posteriormente) y controles comerciales. Toda decisión de migración debe basarse en los CSV de inspección vigentes.
- **Respetar las prohibiciones vigentes:** no leer `.env`, no ejecutar SQL remoto, no correr `db push` / `migration repair`, no cambiar de rama, no hacer `commit`/`push` sin orden expresa.
