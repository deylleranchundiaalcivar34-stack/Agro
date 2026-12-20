# ORG-06.6 / ORG-05 — Matriz y preparación de pruebas reales en Android

**Estado de ejecución física:** **LISTA PARA COMPILAR Y EJECUTAR · PENDIENTE DE CONEXIÓN DE TELÉFONO ANDROID Y CONFIRMACIÓN PARA ESCRITURAS REALES**  
**Prerrequisitos en Supabase (`ORG-06.5`):** **CERRADO Y VERIFICADO** (`OK_ACTIVACION`, `12/12`, `0` alertas, `69` migraciones hasta `20261220050000`, `ORG03 = true`, `FASE073 = true`, Cron/evaluador/inventario/ventas externas/confirmación de pedidos activos).  
**Regla de código fuente:** mantener `AGRO_ORGANIC_OFFERS_ENABLED=false` y `AGRO_AGRICULTURAL_TYPES_ENABLED=false` por defecto en el repositorio.

---

## 1. Comandos exactos de compilación y ejecución en Android

Reutiliza la configuración pública [Agro-INT05.1-android-public.json](file:///C:/Users/saqui/Desktop/Proyecto_agro+/Agro-INT05.1-android-public.json) (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `AGRO_UNIFIED_CHAT_ENABLED=true`, `AGRO_INVENTORY_ENABLED=true`, `AGRO_EXTERNAL_SALES_ENABLED=true`, `AGRO_NEG01_ENABLED=true`, `AGRO_COMP01_ENABLED=true`, `AGRO_PED01_ENABLED=true`), habilitando explícitamente las banderas piloto:

### A. Ejecutar directamente por USB (`flutter run`)
```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter run --no-pub `
  --dart-define-from-file=..\Agro-INT05.1-android-public.json `
  --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true `
  --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true `
  --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=true `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true `
  --dart-define=AGRO_PED01_ENABLED=true
```
*(Conectar teléfono Android por USB con depuración USB activa y comprobar antes `flutter devices`.)*

### B. Compilar APK debug instalable (`flutter build apk`)
```powershell
Set-Location 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter build apk --debug --no-pub `
  --dart-define-from-file=..\Agro-INT05.1-android-public.json `
  --dart-define=AGRO_ASSISTED_PHASES_ENABLED=true `
  --dart-define=AGRO_AGRICULTURAL_TYPES_ENABLED=true `
  --dart-define=AGRO_ORGANIC_OFFERS_ENABLED=true `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true `
  --dart-define=AGRO_PED01_ENABLED=true
```

---

## 2. Precondiciones antes de ejecutar escrituras sobre el producto orgánico histórico (`5 lb`)

1. **Verificación de titularidad sin afectar terceros:** Producción reporta `1` producto orgánico histórico (`5 lb`, `0` movimientos, `0` pedidos/reservas, `estado_publicacion = false`, con ubicación pública). Antes de pulsar **Conciliar existencia** u **Ofrecer producto**, confirmar que ese producto pertenece a una **cuenta productora de ensayo autorizada** (nunca modificar un producto de un productor tercero sin autorización expresa; usar un lote propio de ensayo si pertenece a otro usuario).
2. **Integridad requerida para ofrecer públicamente:** foto válida en Cloudinary (`fotografias_producto`), ubicación pública vigente (`ubicaciones_productores_publicas`) y saldo conciliado (> 0).
3. **Cuentas de prueba independientes:** productor titular del lote, comprador (`buyer`), segundo productor (`producer` distinto) y, para privacidad de administrador, cuenta `admin` en modo productor.

---

## 3. Matriz de pruebas reales en Android (`Grupos A–E`)

> [!IMPORTANT]
> No marcar ninguna fila como aprobada sin evidencia directa en dispositivo físico y confirmación cuando corresponda.

| Grupo | ID | Rol | Precondiciones | Pasos resumidos | Resultado esperado | Estado |
|---|---|---|---|---|---|---|
| **A. Compilación, configuración e inicio de sesión** | `AND-ORG-A1` | Productor / Admin | APK compilado con `AGRO_ORGANIC_OFFERS_ENABLED=true` y `AGRO_AGRICULTURAL_TYPES_ENABLED=true` apuntando a Supabase remoto (`ORG03=true`, `FASE073=true`). | 1. Instalar/ejecutar en Android. 2. Iniciar sesión con productor titular y luego cambiar a comprador/segundo productor. 3. Probar también cuenta con APK por defecto (`false`, opcional) o verificar modo productor admin (`Solo lectura en modo productor.`). | Arranque sin `MissingStartupConfiguration`; sesión estable; admin en modo productor mantiene botones orgánicos/comerciales en solo lectura. | Pendiente |
| **B. Productor propietario, conciliación histórica y publicación orgánica** | `AND-ORG-B1` | Productor titular | Confirmación expresa de titularidad sobre lote orgánico de ensayo (histórico `5 lb` con `requiere_conciliacion` o lote propio en `Aprovechamiento orgánico`). | 1. Abrir Mis publicaciones → Detalle del lote. 2. En gestión orgánica intentar conciliar cantidad mayor a `5 lb` y luego confirmar cantidad real válida. 3. Pulsar `Ofrecer producto` (probar doble toque rápido) y revisar recomendaciones de compostaje/abono. | Rechaza exceso sin acreditar; tras conciliar conserva lote acreditado pero aún privado; al pulsar `Ofrecer producto` ejecuta clave idempotente única, pasa a `Oferta orgánica activa` y sigue oculto en `Comprar → Productos` comerciales. | Pendiente |
| **C. Visualización como comprador y otro productor, privacidad y exclusión comercial** | `AND-ORG-C1` | Comprador + Segundo productor | Oferta orgánica activa del titular en Grupo B y al menos ofertas propias/ajenas para el segundo productor. | 1. Con comprador, ir a `Comprar → Aprovechamiento orgánico` y revisar tarjeta y detalle. 2. Con segundo productor, abrir la misma pestaña y buscar su propio lote vs lote ajeno. | Comprador ve únicamente nombre, fotografía válida, cantidad disponible con unidad y zona aproximada (cantón/provincia), sin precio, dirección exacta ni coordenadas. El segundo productor excluye sus propias ofertas del listado público pero puede abrir `Consultar por chat` en ofertas ajenas. Ningún lote orgánico aparece en catálogo comercial. | Pendiente |
| **D. Consultas mediante chat orgánico y aislamiento de pedidos, negociaciones y reservas** | `AND-ORG-D1` | Comprador + Productor titular | Oferta ajena activa visible; conversación previa comercial si se prueba sala mixta (`AND-ORG-B13`). | 1. Comprador pulsa `Consultar por chat`, valida cantidad `0`/decimal en unidad entera/exceso y mensaje sin precio; probar fallo offline + reintento con mismo UUID. 2. Verificar push FCM (`?solicitud=`) y no marcar leído antes de abrir. 3. Productor acepta la consulta e intercambian mensajes Realtime; reiniciar app (`force stop`) y reabrir Chat. | Abre `/chat/:id?solicitud=`; tarjeta diferenciada `Consulta orgánica` sin precios, sin `UnifiedNegotiationDetails` ni sección de compras/pedidos; lecturas y mensajes persisten tras reinicio; si comparte sala con un producto comercial, la tarjeta comercial conserva su flujo independiente sin mezclar controles ni crear negociaciones/reservas orgánicas. | Pendiente |
| **E. Retiro de oferta, conservación del historial y regresiones comerciales** | `AND-ORG-E1` | Productor titular + Comprador | 1 consulta aceptada y opcionalmente 1 consulta pendiente tardía; lote comercial activo en `Venta directa` con reserva/pedido o `COMP-01`. | 1. Titular pulsa `Retirar oferta`. 2. Verificar intento tardío de aceptar la pendiente (`42501`) y escritura continua en la conversación ya aceptada (`Oferta ya no disponible`). 3. Comprobar reactivación en ciclo nuevo (`AND-ORG-B12`). 4. Comprobar regresión comercial (`Venta directa`, inventario, venta externa, compra/contraoferta `COMP-01` y pedido `PED-01` + relojes `FASE-07.3`). | Aceptación tardía bloqueada manteniendo `Rechazar`; chat aceptado conserva historial y mensajes con aviso de retiro; el ciclo nuevo no reactiva tarjetas viejas; el flujo comercial, reservas e inventario (`FASE-07.3`/`COMP-01`/`PED-01`) operan sin regresiones. | Pendiente |
