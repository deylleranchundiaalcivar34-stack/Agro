# ORG-06.3 · Preparación operativa de la migración `20261220050000_ped01_compatibilidad_contraofertas_comp01`

20/12/2026 · `feature/products-crud` · `d6019a41919ffee36e8db7706a193f69ba5991c0`

**Estado:** **CERRADA Y VERIFICADA EN PRODUCCIÓN (`OK_POST_PED01`, `5/5`, `REGISTRADA_69`, `h69 = e6b6c344a8249eff07755ae64296166d`, `prosrc = 3e062a6e82c5c8f292bd6bdb505bf4db3523e37f044974322bbb471f5ed37f95`, `owner = postgres`, `secdef = false`, `fuga_acl = false`).**  
**Invariantes confirmadas tras el cierre:** `FASE073 = true`, `ORG03 = false`, controles comerciales (`inventario`, `ventas_externas`, `confirmar_pedidos`) activos, Cron correcto, `7` pedidos (`0` `v2`), `3` reservas abiertas (`0` anómalas), `0` consultas orgánicas; controles `01/02/03/06` ya actualizados a `69` migraciones en **ORG-06.4**.

---

## 1. Artefactos y huellas verificadas

| Rol | Archivo | Huella / Identificador |
|---|---|---|
| **Migración 69 (formal)** | [20261220050000_ped01_compatibilidad_contraofertas_comp01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261220050000_ped01_compatibilidad_contraofertas_comp01.sql) | Versión `20261220050000` · Nombre `ped01_compatibilidad_contraofertas_comp01` · Archivo SHA-256 `A15EE4D0C35DB0AEB5B72DC7CA67FF93468666DCA36FF0D0B724A9721B0BE8DF` |
| **Inspección previa READ ONLY** | [organico06_03_pre_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_pre_ped01.sql) | Verifica `68` migraciones (`h68=8b262902c2ef9c8b22c898818c83bfdd`), `prosrc` previo `60711b75...`, `6` RPC, contraofertas `v>=2`, pedidos/reservas y controles |
| **Registro idempotente 69** | [organico06_03_registrar_migracion_69.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_registrar_migracion_69.sql) | Registra `('20261220050000','ped01_compatibilidad_contraofertas_comp01')` -> `69` filas, `h69=e6b6c344a8249eff07755ae64296166d` |
| **Verificación post READ ONLY** | [organico06_03_post_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_post_ped01.sql) | Verifica `prosrc` nuevo `3e062a6e82c5c8f292bd6bdb505bf4db3523e37f044974322bbb471f5ed37f95`, `REGISTRADA_69`, ACL, `FASE073=true`, `ORG03=false` |
| **Reversión controlada** | [organico06_03_revertir_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_revertir_ped01.sql) | Evalúa pedidos `v>=2` creados tras instalar y restaura exactamente `sha256_cuerpo = 60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5` |
| **Suite local PG 17** | [pruebas_organico06_03_despliegue_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_organico06_03_despliegue_local.cjs) | Prueba pre, rechazo `55000`, instalación, anti-reaplicación, registro, `v1`/`v2`/`v3`, APK antiguo, aislamiento orgánico, reversión y futura regla `69` |

### Huellas de función `private.agro_motivo_confirmacion(...)` y registro

- **Definición previa (`20261214000001`):** `sha256_cuerpo = 60711b75dcf847519b216b4777c9a9bccecc1438ffb96f6bb471c4834a775cd5` (`prosecdef = false`, `owner = postgres`, `search_path = ""`, sin `EXECUTE` para `PUBLIC`/`anon`/`authenticated`/`authenticator`/`service_role`/`agro_direct_sale_executor`).
- **Definición nueva (`20261220050000`):** `sha256_cuerpo = 3e062a6e82c5c8f292bd6bdb505bf4db3523e37f044974322bbb471f5ed37f95` (mismas garantías de seguridad e identidad).
- **Historial `schema_migrations`:** `h68 = 8b262902c2ef9c8b22c898818c83bfdd` → `h69 = e6b6c344a8249eff07755ae64296166d`.

---

## 2. Procedimiento ordenado de instalación y registro (solo bajo autorización expresa)

1. **Inspección previa (READ ONLY):** copiar y ejecutar [organico06_03_pre_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_pre_ped01.sql) en Supabase SQL Editor. Exigir `00_RESUMEN_GLOBAL` con `dictamen = 'OK_PREVIA_PED01'` y revisar `v2_aceptadas_sin_pedido` (si hubiese acuerdos `v >= 2` aceptados antes del parche, pasarán a ser confirmables).
2. **Instalación transaccional:**
   - **Vía CLI (si todo el historial local/remoto está alineado):** no usar `supabase db push` sin autorización ni revisión de las `10` migraciones exclusivamente remotas ya conocidas (`fase0752_d`).
   - **Vía SQL Editor (recomendada y equivalente a FASE-07.5.4):** ejecutar [20261220050000_ped01_compatibilidad_contraofertas_comp01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/supabase/migrations/20261220050000_ped01_compatibilidad_contraofertas_comp01.sql). Su preflight aborta con `55000` ante cualquier desviación.
3. **Registro idempotente de la migración 69:** si se instaló por SQL Editor, ejecutar inmediatamente [organico06_03_registrar_migracion_69.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_registrar_migracion_69.sql). Confirma la huella `3e062a6e...` antes de insertar `('20261220050000', 'ped01_compatibilidad_contraofertas_comp01')`.
4. **Verificación posterior (READ ONLY):** ejecutar [organico06_03_post_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_post_ped01.sql) y exigir `dictamen = 'OK_POST_PED01'`, `estado_registro = 'REGISTRADA_69'`, `h_actual = 'e6b6c344a8249eff07755ae64296166d'`, `fase073 = true` y `org03 = false`.

---

## 3. Riesgos, recuperación, coordinación de equipo y clientes antiguos

- **Ausencia de respaldo `pg_dump` recuperable:** continúa vigente la excepción aceptada en Supabase Free (sin contraseña de BD). Cualquier intervención remota depende de transacciones atómicas, verificaciones `preflight`/`postcheck` y la reversión controlada de esta etapa.
- **Riesgos del despliegue y mitigación:**
  - *Acuerdos `v >= 2` aceptados previos:* tras desplegar `20261220050000`, el productor podrá confirmarlos en `public.agro_confirmar_pedido`; el inventario, unidad, fase `'venta directa'` y bloqueos comerciales siguen aplicándose en servidor.
  - *Contención de bloqueo:* `CREATE OR REPLACE FUNCTION` solicita breve bloqueo en catálogo `pg_proc` (`lock_timeout = '5s'`), sin alterar tablas ni filas comerciales.
- **Procedimiento de recuperación / reversión controlada:**
  1. Si aparecen fallos tras el despliegue, preparar una copia temporal de [organico06_03_revertir_ped01.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/organico06_03_revertir_ped01.sql) sustituyendo únicamente `'PENDIENTE'` por `'REVERTIR_SOLO_PED01_COMP01'` y ejecutarla.
  2. El script evalúa `pedidos_v2_totales`, `pedidos_v2_abiertos` y `reservas_v2_abiertas`, conserva intactos los pedidos ya confirmados (`agro_operar_pedido` no invoca `agro_motivo_confirmacion`), y restaura exactamente la definición `60711b75...` (bloqueando nuevas confirmaciones `v >= 2`) sin tocar `FASE073` ni `ORG03`.
  3. Si se revirtió definitivamente en SQL y no se redeployará `20261220050000`, coordinar con el equipo la retirada explícita del registro `'20261220050000'` en `supabase_migrations.schema_migrations`.
- **Coordinación con integrantes del equipo:**
  - Ningún otro desarrollador debe empujar migraciones `>= 20261220050000` ni alterar `private.agro_motivo_confirmacion` o `comp01_*` durante la ventana.
  - Las `3` migraciones pasivas (`20261219000001..000003`) conservan sus SHA-256 intactos.
- **Actualización de APK antiguos:**
  - Los APK instalados antes de ORG-06.2 siguen operando compras `v = 1` sin errores; al intentar responder contraofertas `v >= 2` reciben el rechazo servidor `P0001: 'Actualiza AGRO+ para responder a contraofertas.'`.
  - Para contraofertar (`v >= 2`), listar historial versionado y confirmar pedidos `v >= 2` desde la app, distribuir un APK compilado después de esta integración tras autorizar la ventana.

---

## 4. Futura actualización de controles `ORG-06` a `69` migraciones (SOLO tras evidencia remota)

**No aplicar todavía** en `organico06_01_inspeccion.sql`, `organico06_02_activar.sql`, `organico06_03_verificar.sql` ni `organico06_06_verificar_pausa.sql` hasta confirmar `OK_POST_PED01` + `REGISTRADA_69` en Supabase. Una vez confirmada la migración `69`, su cláusula `'01_registro'` deberá pasar exactamente a:

```sql
 SELECT '01_registro',count(*)=69 AND count(DISTINCT version::text)=69
 AND max(version::text)='20261220050000'
 AND count(*) FILTER(WHERE version::text<='20261220045051')=68
 AND md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version)
 FILTER(WHERE version::text<='20261220045051'))='8b262902c2ef9c8b22c898818c83bfdd'
 AND count(*) FILTER(WHERE (version::text,coalesce(name::text,''))=('20261220050000','ped01_compatibilidad_contraofertas_comp01'))=1
 AND md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version))='e6b6c344a8249eff07755ae64296166d',
 jsonb_build_object(
  'total',count(*),'ultima',max(version),
  'h68',md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version) FILTER(WHERE version::text<='20261220045051')),
  'h69',md5(string_agg(version::text||':'||coalesce(name::text,''),'|' ORDER BY version))
 ) FROM supabase_migrations.schema_migrations
```
