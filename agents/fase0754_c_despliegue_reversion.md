# FASE-07.5.4.C — Preparación final de reversión y despliegue controlado

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Estado:** Preparación local completa y validada. Instalación remota detenida hasta autorización explícita del usuario.

---

## 1. Registro de resultados confirmados en FASE-07.5.4.B

La inspección remota `READ ONLY` ([fase0754_a_previa.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_a_previa.sql)) confirmó en Supabase:

- **Historial de migraciones:** `64` migraciones remotas, última `20261218000005`, huella MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`, sin cambios respecto a la línea base. Versiones `20261219000001`, `20261219000002` y `20261219000003` disponibles.
- **Integridad de objetos previos:** `8/8` funciones coinciden con sus huellas SHA-256 esperadas, `14` triggers sin diferencias y vista `public.chat03_tarjetas_solicitud` sin cambios.
- **Estado de catálogo, inventario y pedidos:** `13` productos (`9` venta directa, `3` preventa, `1` aprovechamiento orgánico), `1` producto orgánico histórico de `5 lb` sin libro de inventario, `0` cantidades negativas, `0` saldos que requieren revisión, `5` pedidos (`3` cancelados, `1` entregado, `1` confirmado), `5` reservas (`1` abierta), `31` movimientos de inventario y `0` anomalías comerciales.
- **Controles y Cron:** `inventario = true`, `ventas_externas = true`, `confirmar_pedidos = true`; ambos trabajos `pg_cron` (`agro_fase024_evaluacion_periodica` y `agro_fase025_despacho_push`) activos y con últimas ejecuciones exitosas.

### Decisión del usuario respecto al respaldo de base de datos

El usuario decidió continuar sin generar un respaldo lógico `pg_dump` de PostgreSQL remoto porque actualmente no dispone de la contraseña de base de datos.

> [!IMPORTANT]
> El respaldo local verificado ([Agro.zip](file:///C:/Users/saqui/Desktop/Proyecto_agro+/Agro-respaldo-FASE0754A-20261219-d6019a4/Agro.zip) en `Agro-respaldo-FASE0754A-20261219-d6019a4`) protege únicamente el código fuente, migraciones e informes locales. **No sustituye una copia de los datos remotos.** No existe recuperación completa local de datos sin un respaldo verificable en Supabase (o PITR nativo del proyecto).

---

## 2. Exportación obligatoria previa de definiciones originales (`READ ONLY`)

Antes de ejecutar la primera migración en SQL Editor, capturar y guardar las definiciones originales exactas de los objetos remotos modificables o dependientes (DDL de `8` funciones, vista `public.chat03_tarjetas_solicitud`, triggers, índices, restricciones, políticas RLS y línea base) mediante:

- Script: [fase0754_c_exportar_originales.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_c_exportar_originales.sql)

```powershell
# Desde C:\Users\saqui\Desktop\Proyecto_agro+\Agro
Get-Content -LiteralPath '.\agents\fase0754_c_exportar_originales.sql' -Raw -Encoding UTF8 | Set-Clipboard
```

Ejecutar en **Supabase SQL Editor** y descargar el resultado como CSV fuera del repositorio antes de instalar la migración 1. La consulta corre en `REPEATABLE READ READ ONLY`, termina en `ROLLBACK;` y no expone mensajes privados, PII, credenciales ni comandos Cron crudos.

---

## 3. Tres niveles diferenciados de contención, reversión y recuperación

| Nivel | Mecanismo | Script / Control | Efecto sobre datos nuevos y conversaciones | Cuándo usarlo |
|---|---|---|---|---|
| **Nivel 1 · Desactivación funcional (preferido en producción)** | Apaga controles de servidor (`private.fase073_control.habilitada = false` y `private.org03_control.habilitada = false`) y mantiene flags Flutter en `false` | [fase0754_c_desactivar_funcionalidad.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_c_desactivar_funcionalidad.sql) | **Cero pérdidas.** Conserva reglas por tipo, clasificaciones, lotes orgánicos, solicitudes, conversaciones aceptadas y mensajes. El evaluador vuelve al motor legado FASE-02.1; nuevas RPCs/consultas orgánicas quedan bloqueadas (`55000`); conversaciones aceptadas siguen legibles/escribibles en chat pero bloqueadas comercialmente. | Ante cualquier incidente funcional después de instalar o durante pruebas piloto. |
| **Nivel 2 · Reversión estructural en orden inverso (`3 → 2 → 1`)** | Restaura funciones, vista (`13` columnas), triggers, índices y columnas previas, retirando tablas/RPCs nuevas | 1. [fase0754_c_revertir_3_org04.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_c_revertir_3_org04.sql)<br>2. [fase0754_c_revertir_2_org03.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_c_revertir_2_org03.sql)<br>3. [fase0754_c_revertir_1_fase073.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_c_revertir_1_fase073.sql) | **Protegido contra borrado:** si ya existen consultas no comerciales, ofertas/conciliaciones u objetos de tipos/reglas creados por operadores, cada script **aborta (`55000`)** sin eliminar filas ni conversaciones históricas. Solo procede si no hubo creación de datos nuevos en el bloque revertido. | Desmontaje inmediato tras desplegar si falla verificación post-despliegue o antes de crear datos de usuario. |
| **Nivel 3 · Recuperación de datos** | Restauración de volumen / PITR en panel Supabase | No disponible vía script local (`pg_dump` omitido por falta de contraseña de BD) | Depende exclusivamente de los respaldos automáticos/PITR configurados en el proyecto Supabase. | Solo ante corrupción física o eliminación accidental ajena a estas migraciones. |

### Controles cliente en Flutter (sin cambios; desactivados por defecto)

- `AGRO_AGRICULTURAL_TYPES_ENABLED = false` (`agriculturalTypesEnabled` en [phase_proposal.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/phase_proposal.dart))
- `AGRO_ORGANIC_OFFERS_ENABLED = false` (`organicOffersEnabled` en [organic_offer.dart](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/lib/features/products/data/models/organic_offer.dart))

### Protecciones verificadas de reversión

- Reserva abierta (`1`), `pedidos`, `movimientos_inventario`, `private.agro_operaciones_comerciales` (`inventario`, `ventas_externas`, `confirmar_pedidos`), `id_regla = 1` (`120/60`), `public.agro_impedir_venta_organica()` y trabajos `cron.job` permanecen **intactos** tanto en Nivel 1 como en Nivel 2.

---

## 4. Procedimiento exacto de instalación manual en Supabase SQL Editor

> **Ventana recomendada:** Evitar los ±5 minutos alrededor de las `05:00`, `11:00`, `17:00` y `23:00` UTC (`agro_fase024_evaluacion_periodica`) y ejecutar cada paso de forma individual. Cada migración es una transacción atómica `BEGIN; ... COMMIT;` con `lock_timeout = '8s'` y `statement_timeout = '30s'`, e inicia con `habilitada = false`.

### Paso 0 · Exportar definiciones originales
Ejecutar [fase0754_c_exportar_originales.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_c_exportar_originales.sql) y guardar CSV.

### Paso 1 · Migración 1 (`20261219000001_fase073_tipos_agricolas_relojes.sql`)
1. Copiar al portapapeles e instalar en SQL Editor:
   ```powershell
   Get-Content -LiteralPath '.\supabase\migrations\20261219000001_fase073_tipos_agricolas_relojes.sql' -Raw -Encoding UTF8 | Set-Clipboard
   ```
2. Verificar inmediatamente en modo `READ ONLY`:
   ```powershell
   Get-Content -LiteralPath '.\agents\fase0754_c_postcheck_1_fase073.sql' -Raw -Encoding UTF8 | Set-Clipboard
   ```
3. Confirmar `00_RESUMEN_GLOBAL = OK_LISTO` (`fase073_control.habilitada = false`, `5` tablas privadas con RLS, `6` RPCs solo `authenticated`, `id_regla = 1` intacta, reserva abierta y Cron intactos). Si falla, no avanzar al Paso 2.

### Paso 2 · Migración 2 (`20261219000002_org03_ofertas_aprovechamiento_organico.sql`)
1. Copiar al portapapeles e instalar en SQL Editor:
   ```powershell
   Get-Content -LiteralPath '.\supabase\migrations\20261219000002_org03_ofertas_aprovechamiento_organico.sql' -Raw -Encoding UTF8 | Set-Clipboard
   ```
2. Verificar inmediatamente en modo `READ ONLY`:
   ```powershell
   Get-Content -LiteralPath '.\agents\fase0754_c_postcheck_2_org03.sql' -Raw -Encoding UTF8 | Set-Clipboard
   ```
3. Confirmar `00_RESUMEN_GLOBAL = OK_LISTO` (`org03_control.habilitada = false`, `1` lote histórico de `5 lb` pasivo/privado, `0` movimientos sobre producto histórico, `agro_impedir_venta_organica` y `org03_proteger` activos). Si aparece `ALERTA`, detenerse y evaluar Nivel 2 Paso 2 ([fase0754_c_revertir_2_org03.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_c_revertir_2_org03.sql)).

### Paso 3 · Migración 3 (`20261219000003_org04_chat_consultas_organicas.sql`)
1. Copiar al portapapeles e instalar en SQL Editor:
   ```powershell
   Get-Content -LiteralPath '.\supabase\migrations\20261219000003_org04_chat_consultas_organicas.sql' -Raw -Encoding UTF8 | Set-Clipboard
   ```
2. Verificar inmediatamente en modo `READ ONLY`:
   ```powershell
   Get-Content -LiteralPath '.\agents\fase0754_c_postcheck_3_org04.sql' -Raw -Encoding UTF8 | Set-Clipboard
   ```
3. Confirmar `00_RESUMEN_GLOBAL = OK_LISTO` (todas las solicitudes previas en `'comercial'`, vista `chat03_tarjetas_solicitud` `security_invoker=true` con `14` columnas terminando en `contexto`, trigger `agro_inventario_validar_solicitud` condicionado a `comercial`, controles en `false`, reserva abierta y Cron intactos).

---

## 5. Registro limpio en `supabase_migrations.schema_migrations` sin afectar al equipo

Las `10` migraciones exclusivamente remotas del equipo (y todo historial `<= 20261218000005`) **no deben modificarse ni repararse**. Tampoco debe ejecutarse `supabase db push`.

1. Consultar primero la estructura actual e historial reciente en SQL Editor (`READ ONLY`):
   ```sql
   SELECT column_name, is_nullable, data_type
   FROM information_schema.columns
   WHERE table_schema = 'supabase_migrations' AND table_name = 'schema_migrations'
   ORDER BY ordinal_position;
   ```
2. Registrar **únicamente** las versiones ejecutadas y aprobadas tras completar su `postcheck`:
- **Alternativa automatizada y recomendada (FASE-07.5.4.D):** utilizar [fase0754_d_registrar_migraciones.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_d_registrar_migraciones.sql) en SQL Editor (verifica estructura real esperada de `supabase_migrations.schema_migrations`, protege `64` migraciones previas con MD5 `91ed275c37adf1b6e1d72e0c5d36daf1`, verifica instalación pasiva de los objetos nuevos, inserta con `ON CONFLICT (version) DO NOTHING` y valida `total = 67` y `ultima = 20261219000003` en la misma transacción), y luego confirmar con [fase0754_d_verificar_registro.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase0754_d_verificar_registro.sql).
- **Alternativa manual mínima (solo si se requiere inserción directa):** consultar primero `information_schema.columns` (`READ ONLY`) y ejecutar:

```sql
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES
  ('20261219000001', 'fase073_tipos_agricolas_relojes'),
  ('20261219000002', 'org03_ofertas_aprovechamiento_organico'),
  ('20261219000003', 'org04_chat_consultas_organicas')
ON CONFLICT (version) DO NOTHING;
```

*(Nota: si `information_schema` mostrara una columna adicional `NOT NULL` sin default, el script transaccional de FASE-07.5.4.D aborta automáticamente con `55000` para evitar registros incompatibles. No usar `supabase db push` ni reparar historial `<= 20261218000005`.)*
3. Si se ejecutara una reversión estructural de Nivel 2 antes de crear uso operativo, eliminar únicamente los registros `20261219*` revertidos (`DELETE FROM supabase_migrations.schema_migrations WHERE version IN (...);`) sin tocar nunca registros `<= 20261218000005`.

---

## 6. Validación local en PostgreSQL 17 y riesgos residuales

- **Suite ejecutada:** [pruebas_fase0754_c_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0754_c_local.cjs) mediante [ejecutar_validacion_pg17_local.ps1](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/ejecutar_validacion_pg17_local.ps1) en clúster PostgreSQL 17 temporal aislado (puerto `57492`, duración `36s`, código de salida `0`):
  1. `1. Exportación READ ONLY de definiciones originales OK.`
  2. `2. Instalación secuencial 1->2->3 y postchecks 1..3 OK_LISTO.`
  3. `3. Reversión estructural limpia en orden inverso (3->2->1) y restauración exacta OK.` (incluida huella `prosrc` idéntica `c53660ab18b38e88479a644600297f1857ddd9f4ce304c2d098080b9c3317115` de `private.fase021_evaluar` y reinstalación limpia `1->2->3`).
  4. `4. Guardia de protección frente a borrado de datos nuevos y conversaciones OK.` (los 3 scripts de Nivel 2 rechazan `55000` si existen datos nuevos de usuarios).
  5. `5. Nivel 1 (desactivación no destructiva) y preservación integral OK.` (ambos controles en `false`, motor legado restaurado sobre `id_regla = 1`, conversaciones orgánicas aceptadas legibles/escribibles en chat y bloqueadas comercialmente, reserva abierta, controles comerciales y Cron intactos).
- **Riesgos residuales:**
  1. Sin `pg_dump` previo por ausencia de contraseña de BD, no hay archivo local de restauración de datos remotos.
  2. La ejecución manual en SQL Editor puede sufrir bloqueo breve si coincide exactamente con el disparo de `agro_fase024_evaluacion_periodica` o escritura concurrente del equipo (mitigado con `lock_timeout = '8s'`).
  3. Una vez que existan reglas por tipo, ofertas orgánicas conciliadas/activas o consultas orgánicas creadas, el Nivel 2 abortará intencionalmente para proteger datos; cualquier contingencia posterior debe resolverse mediante **Nivel 1** y corrección hacia adelante.

---

## 7. Cierre parcial FASE-07.5.4.D — Instalación pasiva verificada en remoto

### Resultados remotos confirmados tras instalación manual en Supabase SQL Editor

- `20261219000001` (`FASE-07.3`): `OK_LISTO`, `5/5` comprobaciones aprobadas.
- `20261219000002` (`ORG-03`): `OK_LISTO`, `5/5` comprobaciones aprobadas.
- `20261219000003` (`ORG-04`): `OK_LISTO`, `6/6` comprobaciones aprobadas.
- **Total:** `16/16` comprobaciones aprobadas.
- **Integridad de negocio:** `16` solicitudes históricas conservadas como `'comercial'`, `0` solicitudes no comerciales, reserva abierta conservada, `3` controles comerciales activos, `2` trabajos Cron activos y controles `private.fase073_control.habilitada = false` / `private.org03_control.habilitada = false`.
- **Respaldo de datos:** continúa sin existir respaldo completo (`pg_dump`) de los datos remotos.

### Validación local de scripts de registro y verificación final (PG17 temporal)

Ejecución de [pruebas_fase0754_d_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0754_d_local.cjs) mediante [ejecutar_validacion_pg17_local.ps1](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/ejecutar_validacion_pg17_local.ps1) (puerto `57492`, `30s`, código `0`):

1. `1. Guardia contra registro sin migraciones instaladas OK.`
2. `2. Guardias de historial previo, equipo, estructura y controles pasivos OK.`
3. `3. Registro transaccional e idempotencia (2 ejecuciones, 67 filas, MD5 64 previas intacto) OK.`
4. `4. Verificación READ ONLY posterior (00_RESUMEN_GLOBAL = OK_LISTO, 6/6) OK.`

### Comandos manuales para completar el registro remoto

```powershell
# Desde C:\Users\saqui\Desktop\Proyecto_agro+\Agro
# 1. Registrar exclusivamente 20261219000001..000003 en SQL Editor (transaccional e idempotente)
Get-Content -LiteralPath '.\agents\fase0754_d_registrar_migraciones.sql' -Raw -Encoding UTF8 | Set-Clipboard

# 2. Verificar en modo READ ONLY (debe devolver 00_RESUMEN_GLOBAL = OK_LISTO, total=67, ultima=20261219000003)
Get-Content -LiteralPath '.\agents\fase0754_d_verificar_registro.sql' -Raw -Encoding UTF8 | Set-Clipboard
```
