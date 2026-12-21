# AGRO+ · FASE-06.1: Compilación Android y guía de pruebas funcionales asistidas

## 1. Estado del entorno y compilación verificada

- **Rama verificada:** `feature/products-crud` (`HEAD d6019a41919ffee36e8db7706a193f69ba5991c0`).
- **Estado remoto confirmado:** backend FASE-02.1..02.5 y `pg_cron 1.6.4` activos (`0 5,11,17,23 * * *` UTC); primera evaluación manual aprobada (`12` productos, `0` errores, huella comercial intacta); `inventario = true`, `ventas_externas = true`, `confirmar_pedidos = false`.
- **Bloqueo temporal registrado en FASE-05.2:** activación/despliegue de `send-push` en pausa temporal por falta de permisos para Edge Function Secrets (`private.fase025_push_config.habilitado = false`). Las pruebas Android operan con notificaciones internas persistentes y la bandeja del productor.
- **Análisis y pruebas Flutter ejecutadas tras cambios:**
  - `flutter analyze --no-pub`: **0 incidencias (`No issues found!`)**.
  - `flutter test --no-pub --no-test-assets test/phase_proposals_integration_test.dart test/admin_commercial_rules_test.dart`: **18/18 pruebas aprobadas**.
- **APK compilado (con `Agro-INT05.1-android-public.json` + `config/funcionalidades_comerciales.json` + 4 flags activas):**
  - Archivo: [app-debug.apk](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/build/app/outputs/flutter-apk/app-debug.apk)
  - SHA-256 exacto: `C8EBADA62E09F652DC4BEB8BC5E0D0CC3C9477AD34DC7E2FAF41E1AF5E4C9281`
- **Instalación por ADB:** durante la sesión `adb devices -l` no detectó ningún teléfono conectado (`List of devices attached` vacía), por lo que la instalación física queda lista para ejecutar apenas se conecte el equipo autorizado (`28cfed8e`).

---

## 2. Comandos exactos para instalar el APK conservando datos (`ADB`)

Conectar el teléfono por USB con depuración habilitada y ejecutar en PowerShell desde `C:\Users\saqui\Desktop\Proyecto_agro+\Agro` *(no desinstalar Agro+ para conservar datos y sesiones locales)*:

```powershell
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$serie = '28cfed8e'
$paquete = 'com.agro.app.proyecto_agro'
$apk = (Resolve-Path -LiteralPath '.\build\app\outputs\flutter-apk\app-debug.apk').Path
$esperada = (Get-FileHash -Algorithm SHA256 -LiteralPath $apk).Hash
if ($esperada -ne 'C8EBADA62E09F652DC4BEB8BC5E0D0CC3C9477AD34DC7E2FAF41E1AF5E4C9281') { throw 'Verificar APK compilado' }
if ((& $adb -s $serie get-state) -ne 'device') { throw 'Conectar y autorizar el teléfono en ADB' }

# Actualizar conservando datos (-r)
& $adb -s $serie install -r $apk
if ($LASTEXITCODE -ne 0) { throw 'Falló la instalación por ADB' }

# Verificar huella SHA-256 exacta instalada en el dispositivo
$rutas = @(& $adb -s $serie shell pm path $paquete)
if ($rutas.Count -ne 1 -or $rutas[0] -notmatch '^package:/[a-zA-Z0-9_=~./+-]+/base\.apk$') { throw 'Revisar paquete instalado' }
$base = $rutas[0] -replace '^package:', ''
$instalada = ((& $adb -s $serie shell sha256sum $base) -split '\s+')[0].ToUpperInvariant()
if ($instalada -ne $esperada) { throw "Huella distinta: $instalada vs $esperada" }
Write-Output "APK FASE-06.1 verificado en $serie ($instalada)"
```

*(Si se utiliza otro teléfono de pruebas autorizado del equipo, reemplazar únicamente `$serie` por el identificador reportado por `& $adb devices -l`.)*

---

## 3. Guía breve de verificación funcional en Android

### A. Reglas comerciales (cuenta Administrador)
1. **Acceso restringido por rol:** iniciar sesión como Administrador y abrir el módulo de administración → **Catálogo** → pestaña **Reglas**. Confirmar que se muestran las subsecciones **Categorías** y **Productos** y el estado real sin reglas previas (`Sin regla vigente`).
2. **Aislamiento en modo productor:** activar el modo Productor desde el menú de cuenta del administrador y comprobar que **no** permite acceder ni modificar **Reglas comerciales** (la vista y ruta administrativa quedan bloqueadas). Volver al modo Administrador.
3. **Regla por categoría (prueba acotada):** en **Categorías**, elegir una categoría de prueba → **Configurar periodo comercial** → verificar que exige ingresar plazos sin valores predeterminados → guardar con confirmación y observar el aviso de impacto sobre futuras evaluaciones.
4. **Excepción por producto y prioridad:** en **Productos**, seleccionar únicamente el **producto de prueba autorizado** → crear una regla específica distinta a la de la categoría → verificar que el detalle muestra explícitamente prioridad **Producto específico > Categoría**. Luego usar **Retirar** (si corresponde en la prueba de prioridad) para comprobar que vuelve a regir la regla de categoría (o sin configuración si no existe).

### B. Escenario controlado para probar las 3 transiciones el mismo día (sin esperar días ni tocar productos reales)

> [!IMPORTANT]
> Usar **únicamente productos de prueba nuevos o expresamente autorizados**. No modificar productos reales de productores ni configurar periodos masivos en categorías productivas. Al finalizar, retirar las reglas temporales de ensayo si no corresponden a producción.

1. **Crear `Lote Prueba Transiciones` (cuenta Productor titular autorizado):**
   - Publicarlo en **Preventa** con fecha estimada de cosecha igual a **hoy** (Ecuador).
2. **Transición 1 (`Preventa → Venta directa` + confirmación de cosecha real):**
   - En **Mis publicaciones**, comprobar el banner **`Requieren atención: N`** y el indicador de propuesta pendiente en la tarjeta del lote.
   - Entrar al detalle → panel **`Propuesta de fase`** → pulsar **`Confirmar cosecha y revisar`**.
   - Registrar la fecha real de cosecha (usar **ayer** en el selector si se va a completar la transición 3 en la misma sesión de hoy, respetando que sea una prueba autorizada sobre el lote nuevo).
   - Completar cantidad, unidad y precio en el formulario de transición reutilizado y pulsar **`Aceptar propuesta`**. Verificar que pasa a **Venta directa** y registra la apertura de inventario sin errores.
3. **Configurar regla específica de prueba (`Lote Prueba Transiciones`, cuenta Administrador):**
   - En **Catálogo → Reglas → Productos**, configurar para ese único lote: `vigente_desde = hoy`, **`dias_alternativos = 0`** y **`dias_revision_organica = 1`** (mínimo permitido por el servidor `> 0`).
4. **Transición 2 (`Venta directa → Canales alternativos`) y notificaciones internas:**
   - Volver a la cuenta del Productor, abrir **Perfil → Notificaciones** (campana) y validar que aparece la alerta interna **no leída** antes de abrirla.
   - Tocar la notificación: debe navegar a `/products/:id?propuesta=<id>` y marcarse como leída **únicamente** después de visualizar el panel **`Propuesta de fase`**.
   - Pulsar **`Aceptar propuesta`** y confirmar el paso a **Canales alternativos** reutilizando el formulario de transición existente.
5. **Transición 3 (`Canales alternativos → Aprovechamiento orgánico`):**
   - Al haber registrado cosecha real de prueba = ayer (`hoy - ayer = 1 >= dias_revision_organica`), refrescar **Mis publicaciones** / propuesta → aparecerá la sugerencia a **Aprovechamiento orgánico** con advertencia de retiro de ventas.
   - Pulsar **`Aceptar propuesta`**, confirmar el estado del producto y verificar que pasa a **Aprovechamiento orgánico**, se oculta de venta activa y la propuesta/notificación pasan a estado resuelto/leído.

### C. Posponer, rechazar y protección de stock / reservas
1. Con un segundo lote de prueba (`Lote Prueba Controles`):
   - Pulsar **`Posponer`** (fecha futura) → verificar desaparición temporal de pendientes y archivo de la notificación.
   - Tras reactivación o con otro lote candidato, pulsar **`Rechazar`** con motivo → verificar que no reaparece bajo las mismas condiciones.
2. **Protección de stock y compromisos:** con un lote de prueba en **Venta directa** que tenga una negociación pendiente/aceptada o reserva abierta, validar que el detalle muestra el bloqueo correspondiente (`pedido_abierto` / `reserva_abierta` / `negociacion_pendiente`) e impide cambiar de fase o descontar stock comprometido.

---

## 4. Consulta `READ ONLY` para verificar reglas, propuestas, notificaciones y Cron

Copiar [fase061_verificacion.sql](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/fase061_verificacion.sql) al portapapeles y ejecutar completo en Supabase SQL Editor (`REPEATABLE READ READ ONLY` + `ROLLBACK`):

```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
Get-Content -Raw -Encoding UTF8 .\agents\fase061_verificacion.sql | Set-Clipboard
```

Secciones devueltas:
- `01_reglas_comerciales`: conteo por categoría/producto y detalle de vigencia y umbrales.
- `02_cosechas_confirmadas`: últimas confirmaciones de fecha real de cosecha.
- `03_propuestas_fase`: conteo por estado, últimas 20 propuestas y verificación de cero duplicados activos (`OK`).
- `04_notificaciones_internas`: estado de bandeja (`activo`/`resuelto`/`archivado`), no leídas y confirmación de cola push pasiva (`OK_INTERNAS_ACTIVAS_PUSH_PAUSADO`).
- `05_cron_y_controles`: estado de `agro_fase024_evaluacion_periodica`, últimas corridas de `pg_cron` y `fase024_historial_programacion`, y controles (`inventario=true`, `ventas_externas=true`, `confirmar_pedidos=false`).
