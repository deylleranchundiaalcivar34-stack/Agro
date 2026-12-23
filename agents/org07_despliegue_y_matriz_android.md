# Despliegue FASE-07.6 + ORG-07 y Plan ORG-07.5.3 / ORG-07.5.4 Android

## 1. Estado confirmado en producción (`ORG-07.4` y `ORG-07.5.1–2` CERRADAS)

- **Línea base previa verificada (`ORG-07.4`):** inspección `agents/org07_01_inspeccion_previa.sql` = **`OK_PREVIA_ORG07`** (`4/4`).
- **Migración 70 (`fase076_fecha_cosecha_publica`):** `supabase/migrations/20261221000001_fase076_fecha_cosecha_publica.sql` (SHA-256 `59A4D7D9085469D2863DDCDDE3C4FA6DEEFEFA89B9451692C22262534CD9519A`) — **instalada y registrada**.
- **Migración 71 (`org07_entregas_organicas`):** `supabase/migrations/20261221000002_org07_entregas_organicas.sql` (SHA-256 `EDB5F1785D0057D449B038CCF7884955F50CBD4B40937A3B32FAF94F69E7F668`) — **instalada y registrada**.
- **Registro y verificación pasiva (`ORG-07.4` cerrada):**
  - Total: **`71` migraciones** · Última versión: **`20261221000002`** · Huella MD5: **`333cf66f3a1a35fae4f53e1505163e41`**.
  - Postcheck pasivo (`agents/org07_03_postcheck_pasivo.sql`): **`OK_PASIVA_71`** (`4/4`).
- **Activación y verificación posterior (`ORG-07.5.1–2` cerradas):**
  - `ORG07` activada en producción el **`21/12/2026` a las `03:20:01.546769 UTC`** (`20/12/2026 22:20:01` Ecuador).
  - Verificación posterior (`agents/org07_05_verificar_activo.sql`): **`OK_ACTIVA_ORG07`** (`4/4`, `0` alertas).
  - Controles confirmados: **`FASE073=true`**, **`ORG03=true`**, **`ORG07=true`**, controles comerciales (`inventario`, `ventas_externas`, `confirmar_pedidos`) y Cron activos.
  - Auditoría y estado inicial: **`1` evento de auditoría de activación** (`org07_control`), **`0` entregas orgánicas iniciales**.

> Nota operativa vigente: se mantiene documentada la excepción de respaldo completo `pg_dump` (Supabase Free sin contraseña directa de base de datos).

## 2. Referencia histórica de despliegue ejecutado (NO volver a ejecutar)

> [!NOTE]
> Los scripts listados abajo corresponden a **`ORG-07.4`** y **`ORG-07.5.1–2`**, ya ejecutados y cerrados en producción (`71` migraciones, `OK_ACTIVA_ORG07`). No volver a correr instalaciones ni activación.

1. **Inspección previa READ ONLY:**
   ```powershell
   Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\org07_01_inspeccion_previa.sql' | Set-Clipboard
   ```
   Confirmar `00_RESUMEN_GLOBAL = OK_PREVIA_ORG07`.

2. **Instalación pasiva de Migración 70 (`fase076_fecha_cosecha_publica`):**
   ```powershell
   Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\supabase\migrations\20261221000001_fase076_fecha_cosecha_publica.sql' | Set-Clipboard
   ```

3. **Instalación pasiva de Migración 71 (`org07_entregas_organicas`, nace con `ORG07 = false`):**
   ```powershell
   Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\supabase\migrations\20261221000002_org07_entregas_organicas.sql' | Set-Clipboard
   ```

4. **Registro idempotente de 70 y 71:**
   ```powershell
   Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\org07_02_registrar_70_71.sql' | Set-Clipboard
   ```
   Confirmar `total_migraciones = 71`, `huella_71 = 333cf66f3a1a35fae4f53e1505163e41`, `org07_activa = false`.

5. **Verificación pasiva READ ONLY:**
   ```powershell
   Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\org07_03_postcheck_pasivo.sql' | Set-Clipboard
   ```
   Confirmar `00_RESUMEN_GLOBAL = OK_PASIVA_71`.

6. **Activación exclusiva de `ORG07` (cuando se autorice iniciar pruebas reales de entregas orgánicas):**
   Copiar `agents/org07_04_activar.sql` sustituyendo `'PENDIENTE'` por `'ACTIVAR_SOLO_ORG07'` únicamente en memoria/portapapeles:
   ```powershell
   ((Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\org07_04_activar.sql') -replace "'PENDIENTE'", "'ACTIVAR_SOLO_ORG07'") | Set-Clipboard
   ```
   Luego verificar con:
   ```powershell
   Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\org07_05_verificar_activo.sql' | Set-Clipboard
   ```
   Confirmar `00_RESUMEN_GLOBAL = OK_ACTIVA_ORG07`.

## 3. Procedimiento de reversión / pausa segura (`ORG07`)

No requiere eliminar migraciones ni modifica `FASE073`, `ORG03`, comercio, Cron ni entregas ya registradas:

```powershell
((Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\org07_06_pausar.sql') -replace "'PENDIENTE'", "'PAUSAR_SOLO_ORG07'") | Set-Clipboard
```
Verificar luego con:
```powershell
Get-Content -Raw 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro\agents\org07_07_verificar_pausa.sql' | Set-Clipboard
```
Confirmar `00_RESUMEN_GLOBAL = OK_PAUSA_ORG07`.

> Nota operativa: se mantiene documentada la excepción de respaldo completo `pg_dump` al utilizar Supabase Free sin contraseña directa de base de datos; las verificaciones previas/posteriores y controles reversibles en servidor (`org07_control`, `org03_control`, `fase073_control`) cubren la activación gradual.

## 4. ORG-07.5.3 — Preparación de ejecución Android con las siete banderas habilitadas

- **Verificación de dispositivo al corte (`21/12/2026`):** `flutter devices` y `adb devices -l` confirmaron **`0` dispositivos Android conectados** (solo `windows`, `chrome` y `edge`).
- **Importante sobre el APK previo:** el binario local compilado antes del despliegue (`SHA-256: EE14D93116635EC02E2E0467AA3A141AC019DE147426BADE71BE354D3A955575`) tiene `AGRO_ORGANIC_DELIVERIES_ENABLED=false`; para probar `ORG-07` en dispositivo físico se debe compilar/ejecutar con las **7 banderas habilitadas**.

### Paso previo: comprobar dispositivo USB conectado y autorizado
```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter devices
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
& $adb devices -l
```

### Ejecución directa en dispositivo Android (`flutter run` con las 7 banderas)
*(Si hay más de un dispositivo, añadir `-d <serie_android>` obtenido con `flutter devices`.)*

```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter run --no-pub `
  --dart-define-from-file=..\Agro-INT05.1-android-public.json `
  --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true `
  --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true `
  --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=true `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true `
  --dart-define=AGRO_PED01_ENABLED=true `
  --dart-define=AGRO_ORGANIC_DELIVERIES_ENABLED=true
```

### Compilación alternativa de APK debug con las 7 banderas (`assembleDebug`)
```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter build apk --debug --no-pub `
  --dart-define-from-file=..\Agro-INT05.1-android-public.json `
  --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true `
  --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true `
  --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=true `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true `
  --dart-define=AGRO_PED01_ENABLED=true `
  --dart-define=AGRO_ORGANIC_DELIVERIES_ENABLED=true
```

## 5. ORG-07.5.4 — Matriz conjunta Android (`M1–M8` + secundarias FASE-07 pendientes)

> [!CAUTION]
> **Guardias de seguridad en pruebas físicas:** usar exclusivamente lotes de ensayo autorizados. **Prohibido modificar productos reales existentes** (**Cebada**, **Maíz**, **Uvas Patateñas**, `id_regla = 1`, saldos o reservas productivas). Todas las pruebas abajo están **`Pendiente`** hasta contar con evidencia real en teléfono y verificación posterior READ ONLY.

### Bloque I — Matriz conjunta M1–M8 (`FASE-07` + `ORG-06.6` + `ORG-07`)

| ID | Módulo | Caso de prueba | Estado | Resultado esperado |
| --- | --- | --- | --- | --- |
| **M1** | Sesión / Flags | Ejecución con 7 flags con `ORG07=true` en Supabase | **Pendiente** | App inicia normal; sin errores en chat ni catálogo |
| **M2** | FASE-07 Admin | Terminología `Tipo agrícola principal` / `Definir como tipo principal` en pantalla angosta | **Pendiente** | Sin desbordamiento visual; variedades conservan solo `Desactivar`/`Reactivar` |
| **M3** | FASE-07 Comprador | Detalle producto comercial con cosecha confirmada vs sin confirmar (y producto orgánico) | **Pendiente** | Comprador ve `Fecha estimada de cosecha` y `Cosecha real confirmada` diferenciadas (nunca en orgánico ni borrador) |
| **M4** | ORG-06.6 Histórico | Productor concilia lote orgánico de ensayo y ofrece; comprador lista y consulta en chat | **Pendiente** | Lote visible en Aprovechamiento orgánico, oculto en catálogo comercial |
| **M5** | ORG-07 Registro | Productor registra entrega parcial desde consulta orgánica aceptada | **Pendiente** | Saldo orgánico se aparta de inmediato; entrega aparece `Pendiente de confirmación` para ambos |
| **M6** | ORG-07 Confirmación | Receptor pulsa `Confirmar recepción` desde chat | **Pendiente** | Cambia a `Recepción confirmada` en tiempo real sin doble descuento ni cancelación posterior |
| **M7** | ORG-07 Agotamiento y cancelación | Entrega agota lote -> oferta pasa a privada/oculta -> productor o receptor cancela pendiente | **Pendiente** | Oferta permanece oculta hasta nueva acción manual; saldo interno se libera y conversación sigue limpia |
| **M8** | Aislamiento comercio | Mismo productor con lote orgánico + venta/negociación/pedido comercial en sala mixta o paralela | **Pendiente** | Inventario comercial, reservas, `COMP-01`, `NEG-01` y `PED-01` intactos; entregas orgánicas ausentes de tarjetas comerciales |

### Bloque II — Comprobaciones secundarias pendientes de FASE-07 (`P9`–`P12` de ensayo)

| ID | Origen | Qué validar sobre lote/sala de ensayo | Estado |
| --- | --- | --- | --- |
| **S-P9** | [fase076_pruebas_android.md](fase076_pruebas_android.md) | Cambio de categoría en `ProductCreateView` limpiando tipo incompatible; búsqueda `"papa super chola"` desde productor; `Continuar sin clasificar` y reclasificación en **Venta directa** sin reiniciar `Días transcurridos en fase`. | **Pendiente** |
| **S-P10** | [fase076_pruebas_android.md](fase076_pruebas_android.md) | **`Corregir cosecha real`** con motivo válido (incremento de `revision`, rechazo de fecha igual o motivo vacío, sincronización inmediata posterior sin transición ni movimiento automático). | **Pendiente** |
| **S-P11** | [fase076_pruebas_android.md](fase076_pruebas_android.md) | **`Posponer`** (`es_EC`), **`Rechazar`** propuesta (sin repetir sugerencia si no cambian condiciones) y lectura en `ProfileNotificationsView` solo cuando `PhaseProposalPanel` es visible + refresco de contador en **Mis publicaciones**. | **Pendiente** |
| **S-P12** | [fase076_pruebas_android.md](fase076_pruebas_android.md) | Ajuste libre / pérdida de inventario en ensayo, bloqueo visible en app de transición a **Canales alternativos** por `pedido_abierto` / `reserva_abierta`, y persistencia de lectura de chat tras reiniciar app. | **Pendiente** |
