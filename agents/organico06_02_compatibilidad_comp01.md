# ORG-06.2 · Resolución local de incompatibilidad `COMP-01 / PED-01`

20/12/2026 · `feature/products-crud` · `d6019a41919ffee36e8db7706a193f69ba5991c0`

**Dictamen de cierre local:** **APROBADA LOCALMENTE / LISTA PARA REVISIÓN Y DESPLIEGUE PROGRESIVO BAJO AUTORIZACIÓN** (pendiente únicamente la ejecución manual remota de la propuesta `PED-01` y del Bloque A `ORG-06` antes de activar `ORG03`).

---

## 1. Causa raíz y justificación de la corrección en `private.agro_motivo_confirmacion`

1. **Causa raíz confirmada:** La migración remota adicional `20261220045051_comp01_contraofertas_versionadas` ([organico06_02_comp01_recuperada.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_comp01_recuperada.sql)) añadió `public.comp01_responder_versionado(...)` y `public.comp01_listar_versionado(...)` sobre `origen = 'precio_publicado'`. Sin embargo, `private.agro_motivo_confirmacion(...)` (vigente con `sha256_cuerpo = 60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5`) seguía asumiendo un flujo monoversión en `precio_publicado` (`version = 1`, `id_autor = id_comprador`, `id_responde = actor`), devolviendo `'acuerdo_no_vigente'` (`SQLSTATE 23514` en `public.agro_confirmar_pedido`) ante contraofertas `v >= 2` aceptadas.
2. **Justificación de los invariantes en [organico06_02_propuesta_correccion_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_propuesta_correccion_ped01.sql):** En lugar de eliminar solamente la condición `version <> 1`, la propuesta corregida valida simultáneamente:
   - **Preflight anti-reaplicación:** comprueba existencia de `comp01_responder_versionado`, `comp01_listar_versionado` y huella `60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5` de `private.agro_motivo_confirmacion` antes de reemplazarla (`SQLSTATE 55000`).
   - **Actor e identidad comercial:** `actor = auth.uid()` con rol `producer`, coincidente con `p_acuerdo.id_productor` y `p_producto.id_productor`, más `private.agro_contexto_pedido_valido(p_acuerdo)`.
   - **Aislamiento de contexto orgánico:** en `origen = 'negociada'` exige explícitamente `s.contexto = 'comercial'` (defensa en profundidad frente a solicitudes orgánicas); `precio_publicado` exige `id_solicitud IS NULL`.
   - **Cadena de propuesta y autores:** `p_propuesta.id_propuesta = p_acuerdo.id_propuesta_actual`, `estado = 'aceptada'` en acuerdo y propuesta, `COALESCE(p_propuesta.version, 0) >= 1`, consistencia `(version = 1) = (id_anterior IS NULL)`, `id_autor IS NOT NULL`, `id_responde IS NOT NULL`, ambos pertenecientes al par `{id_comprador, actor}` con `id_autor <> id_responde`.
   - **Protección de versión inicial (`v = 1`):** si `origen = 'precio_publicado'` y `version = 1`, conserva la regla estricta `id_autor = id_comprador AND id_responde = actor`. Si `version >= 2`, permite que cualquiera de los dos participantes haya sido el autor de la contraoferta mientras la contraparte legítima la haya aceptado.
   - **Fase, stock, unidad y permisos:** conserva `p_fase = 'venta directa'`, `p_propuesta.fase = p_fase`, `estado_publicacion = true`, `private.agro_motivo_inventario(...)`, `unidad`, `private.agro_negociacion_elegible(...)` y `REVOKE ALL` estricto sobre `private.agro_motivo_confirmacion`.

---

## 2. Archivos creados o modificados

- **Grupo A (propuesta SQL y evidencia de incompatibilidad):**
  - [organico06_02_propuesta_correccion_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_propuesta_correccion_ped01.sql)
  - [organico06_02_comp01_recuperada.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_comp01_recuperada.sql) (sin modificar; extraída en lectura previa)
  - [organico06_02_recuperar_comp01_resultado.csv](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_recuperar_comp01_resultado.csv) (sin modificar)
- **Grupo B (integración Flutter de contraofertas versionadas):**
  - [direct_purchase.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/direct_purchase.dart)
  - [canonical_purchases_repository.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/data/repositories/canonical_purchases_repository.dart)
  - [canonical_purchase_card.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/presentation/widgets/canonical_purchase_card.dart)
  - [chat_room_view.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/chat/presentation/views/chat_room_view.dart)
  - [comp01_purchase_card_test.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/test/comp01_purchase_card_test.dart)
- **Grupo C (suites de validación local):**
  - [pruebas_organico06_02_comp01_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_02_comp01_local.cjs)
  - [pruebas_organico06_02_ped01_corregido_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_02_ped01_corregido_local.cjs)
- **Grupo D (controles `ORG-06` actualizados exactamente a `68` migraciones):**
  - [organico06_01_inspeccion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_01_inspeccion.sql)
  - [organico06_02_activar.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_activar.sql)
  - [organico06_03_verificar.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_verificar.sql)
  - [organico06_06_verificar_pausa.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_06_verificar_pausa.sql)
  - [pruebas_organico06_02_controles_68_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_02_controles_68_local.cjs)

---

## 3. Resultados de pruebas verificadas tras la última edición de cada componente

- **PostgreSQL 17 · Pre-fix `COMP-01` ([pruebas_organico06_02_comp01_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_02_comp01_local.cjs), puerto `57493`):** **`5/5` bloques aprobados**, **`15/15` rutinas `02_RUTINA` idénticas**, reproducción controlada de `23514 / acuerdo_no_vigente` en `v2`/`v3` antes del parche.
- **PostgreSQL 17 · Post-fix `PED-01` ([pruebas_organico06_02_ped01_corregido_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_02_ped01_corregido_local.cjs), puerto `57493`):** **`4/4` bloques aprobados** (`exit code 0`):
  1. Instalación de `organico06_02_propuesta_correccion_ped01.sql`, preflight anti-reaplicación (`55000`) y `ACL` (`REVOKE ALL` en `private.agro_motivo_confirmacion`).
  2. Contraoferta `v2` (`productor` contraoferta, `comprador` acepta), rechazo de actor no autorizado/autor (`42501`), rechazo de confirmación por comprador (`no_autorizado`) o versión obsoleta `v1` (`acuerdo_no_vigente`), confirmación concurrente con reserva única, cancelación/liberación (`conciliar_cancelacion`) y desbloqueo de `org03_libre`.
  3. Contraoferta `v3`, inventario insuficiente controlado (`saldo_insuficiente`), reposición (`agro_ajustar_inventario_libre`), confirmación idempotente con reintento de misma clave, monto total `8.85` (`3 × 2.95`), alertas `chat06 >= 4` y bloqueos `FASE-07.3` (`pedido_abierto`, `reserva_abierta`).
  4. Regresión `v1`, aislamiento completo `ORG-03`/`ORG-04` en sala mixta (incluyendo `ORG03=true` y retorno a `ORG03=false`), imposibilidad de llevar ofertas orgánicas a `neg01`/`comp01`/`pedidos`, y conservación de `FASE073=t | ORG03=f`.
- **PostgreSQL 17 · Controles `68` migraciones ([pruebas_organico06_02_controles_68_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_02_controles_68_local.cjs), puerto `57494`):** **`3/3` bloques aprobados** (`exit code 0`):
  1. Validación positiva exacta en `01_inspeccion`, `02_activar`, `03_verificar` y `06_verificar_pausa` con las `68` migraciones reales (`h64=91ed275c37adf1b6e1d72e0c5d36daf1`, `h67=b42fc1eade6c74756dd1d010b783b73d`, `h68=8b262902c2ef9c8b22c898818c83bfdd`, `trio=3`, `('20261220045051','comp01_contraofertas_versionadas')=1`).
  2. Rechazo negativo (`ok=false`) en los 4 scripts ante ausencia de `68`, renombre de `comp01_contraofertas_versionadas`, sustitución de versión y presencia de una `69.ª` migración futura.
  3. Independencia verificada de [organico06_04_revertir.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_04_revertir.sql) frente a `schema_migrations`, pausando exclusivamente `ORG03` sin alterar `FASE073=true`.
- **Flutter (tras el último cambio en Dart):**
  - `flutter analyze --no-pub`: `No issues found!` (`11.8s`).
  - Suite dirigida (`comp01_purchase_card_test.dart`, `comp01_purchase_dialog_test.dart`, `unified_chat_test.dart`, `organico05_grupo_c_test.dart`, `organico05_grupo_d_test.dart`): **`25/25` aprobadas**.
  - Suite completa (`flutter test --no-pub --no-test-assets`): **`586` aprobadas, `2` omitidas preexistentes, `0` fallidas**.

---

## 4. Compatibilidad con clientes anteriores, riesgos residuales y huellas verificadas

- **Compatibilidad con clientes anteriores (APK ya instalado):**
  - `comp01_listar` y `comp01_operar` permanecen operativos para acuerdos `v = 1`.
  - Si otro dispositivo crea una contraoferta `v >= 2`, el APK anterior recibe el rechazo controlado de servidor `P0001: 'Actualiza AGRO+ para responder a contraofertas.'`.
  - En el cliente nuevo, `CanonicalPurchasesRepository.read` intenta `comp01_listar_versionado` y degrada de forma segura a `comp01_listar` ante `PGRST202`/`42883`; `CanonicalPurchasesRepository.respond` mantiene `comp01_operar` para `aceptar`/`rechazar`/`cancelar` en `v = 1`.
- **Riesgos residuales:**
  - En Supabase remoto, `private.agro_motivo_confirmacion` continúa con su definición previa mientras no se despliegue la propuesta `PED-01`, por lo que contraofertas `v >= 2` aceptadas seguirán bloqueadas en producción para confirmarse como pedido hasta aplicar el parche SQL.
  - Sigue vigente la excepción documentada sin respaldo `pg_dump` recuperable en Supabase Free (sin contraseña de BD).
  - La sincronización con el historial remoto (`68` migraciones) en [pruebas_organico06_02_controles_68_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_02_controles_68_local.cjs) rechazará deliberadamente cualquier migración `69.ª` hasta ajustar de nuevo los controles si se formaliza una migración adicional (por ejemplo la de `PED-01`).

### Huellas SHA-256 intactas verificadas

| Archivo | SHA-256 verificado |
|---|---|
| `supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql` | `48531F4BADD678C03ABA4992860E5A899F8B51FED3E38EE4AD444CCA394B4D8F` |
| `supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql` | `B31CAE7DC7F642BD2BDD35F42C63C0BB0A00870924B911CC8576158953F289B7` |
| `supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql` | `93522F6ABAFE0B3351ACF55B0688654895F1C7194AB5432C2D09C164BE4CD799` |
| `agents/organico06_02_comp01_recuperada.sql` (`20261220045051`) | `812F9034AA55E418067A313590DF735040F07F755AB59F8F3EB5EB056749AB77` |

---

## 5. Orden recomendado posterior y preparación de Bloque A (READ ONLY)

1. **Bloque A (inspección previa en solo lectura, ya actualizado a `68` migraciones):** ejecutar manualmente [organico06_01_inspeccion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_01_inspeccion.sql) en Supabase SQL Editor. Comando PowerShell para copiarlo al portapapeles sin modificar nada:
   ```powershell
   Get-Content -Raw -Encoding UTF8 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\organico06_01_inspeccion.sql' | Set-Clipboard
   ```
2. **Despliegue de la corrección `PED-01` (bajo autorización aparte):** revisar y promover [organico06_02_propuesta_correccion_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_propuesta_correccion_ped01.sql) como migración formal (por ejemplo `20261220050000`), actualizar nuevamente la huella exacta en `01/02/03/06` si dicha migración entra antes de `ORG-06`, o desplegarla tras `ORG-06` si así lo acuerda el equipo.
3. **Activación controlada `ORG-06`:** ejecutar [organico06_02_activar.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_02_activar.sql) y de inmediato [organico06_03_verificar.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_verificar.sql) únicamente tras revisar Bloque A y obtener autorización expresa (emergencia independiente: [organico06_04_revertir.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_04_revertir.sql) + [organico06_06_verificar_pausa.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_06_verificar_pausa.sql)).
4. **Compilación Android actualizada:** generar nuevo APK piloto cuando el equipo apruebe validar contraofertas versionadas (`v >= 2`) y matrices orgánicas.
