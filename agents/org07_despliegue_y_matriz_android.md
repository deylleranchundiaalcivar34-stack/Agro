# Despliegue FASE-07.6 + ORG-07 y Matriz Conjunta Android

## 1. Línea base y nuevas migraciones

- Línea base remota confirmada: **69 migraciones** (`20261220050000`, `h69 = e6b6c344a8249eff07755ae64296166d`).
- Migración 70: `supabase/migrations/20261221000001_fase076_fecha_cosecha_publica.sql`
  - RPC `public.agro_consultar_fecha_cosecha_publica(p_producto uuid)` (`SECURITY DEFINER`, `SET search_path = ''`, solo `authenticated`).
  - SHA-256 archivo: `59A4D7D9085469D2863DDCDDE3C4FA6DEEFEFA89B9451692C22262534CD9519A`.
- Migración 71: `supabase/migrations/20261221000002_org07_entregas_organicas.sql`
  - Control independiente `private.org07_control` (`habilitada = false` por defecto).
  - Tablas `private.org07_entregas`, `private.org07_eventos` (RLS estricto, cero privilegios a `anon`/`authenticated`/`service_role`), `public.org07_actualizaciones` en `supabase_realtime`.
  - RPC `public.agro_organico_entrega_operar(...)` y `public.agro_listar_entregas_organicas(...)`.
  - SHA-256 archivo: `EDB5F1785D0057D449B038CCF7884955F50CBD4B40937A3B32FAF94F69E7F668`.
- Huella esperada tras registrar 70 y 71: `h71 = 333cf66f3a1a35fae4f53e1505163e41`.

## 2. Secuencia exacta de despliegue manual en Supabase SQL Editor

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

## 4. Comandos de compilación Android

### Piloto actual (pre-despliegue SQL, `ORG07` apagado en app):
```powershell
flutter build apk --debug --no-pub --dart-define-from-file=..\Agro-INT05.1-android-public.json --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=true --dart-define=AGRO_INVENTORY_ENABLED=true --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true --dart-define=AGRO_PED01_ENABLED=true --dart-define=AGRO_ORGANIC_DELIVERIES_ENABLED=false
```

### Piloto tras activar `ORG07` en Supabase (mañana):
```powershell
flutter build apk --debug --no-pub --dart-define-from-file=..\Agro-INT05.1-android-public.json --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=true --dart-define=AGRO_INVENTORY_ENABLED=true --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true --dart-define=AGRO_PED01_ENABLED=true --dart-define=AGRO_ORGANIC_DELIVERIES_ENABLED=true
```

## 5. Matriz conjunta de pruebas reales Android (`FASE-07` + `ORG-06.6` + `ORG-07`)

| ID | Módulo | Caso de prueba | Resultado esperado |
| --- | --- | --- | --- |
| M1 | Sesión / Flags | Compilación con 7 flags tras activar `ORG07` en Supabase | App inicia normal; no degrada chat ni catálogo |
| M2 | FASE-07 Admin | Terminología `Tipo agrícola principal` / `Definir como tipo principal` en pantalla angosta | Sin desbordamiento visual; variedades conservan solo Desactivar/Reactivar |
| M3 | FASE-07 Comprador | Detalle producto comercial con cosecha confirmada vs sin confirmar | Comprador ve `Fecha estimada de cosecha` y `Cosecha real confirmada` diferenciadas (nunca en orgánico ni borrador) |
| M4 | ORG-06.6 Histórico | Productor concilia lote histórico y ofrece; comprador lista y consulta en chat | Lote visible en Aprovechamiento orgánico, oculto en catálogo comercial |
| M5 | ORG-07 Registro | Productor registra entrega parcial desde consulta orgánica aceptada | Saldo orgánico se aparta de inmediato; entrega aparece `Pendiente de confirmación` para ambos |
| M6 | ORG-07 Confirmación | Receptor pulsa `Confirmar recepción` desde chat | Cambia a `Recepción confirmada` en tiempo real sin doble descuento ni cancelación posterior |
| M7 | ORG-07 Agotamiento y cancelación | Entrega agota lote -> oferta pasa a privada/oculta -> productor o receptor cancela pendiente | Oferta permanece oculta hasta nueva acción manual; saldo interno se libera y conversación sigue limpia |
| M8 | Aislamiento comercio | Mismo productor con lote orgánico + venta/negociación/pedido comercial en sala mixta o paralela | Inventario comercial, reservas, `COMP-01`, `NEG-01` y `PED-01` intactos; entregas orgánicas ausentes de tarjetas comerciales |
