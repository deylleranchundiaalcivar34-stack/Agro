# HAB-06.2 · Validación del inventario en producción

Esta guía conserva la ventana de inventario exclusivo. Para la siguiente etapa autorizada, consultar el [candidato con ventas y PED-01 y la secuencia de apertura](hab062_ventas_pedidos.md).

**Actualización del 16 de diciembre de 2026.** El equipo confirmó inventario activo en producción. Ventas externas y confirmación de pedidos permanecen apagadas. La matriz y los pasos de apertura documentan la preparación original. No volver a activar ni reinstalar. El APK candidato mantiene el indicador de inventario únicamente durante la compilación.

## Evidencia real de Mora

La responsable informó los siguientes resultados en kg. La apertura ya existía antes de los cuatro movimientos de prueba.

| Movimiento | Operación | Saldo anterior | Cambio | Saldo posterior |
| --- | --- | ---: | ---: | ---: |
| Apertura | Saldo inicial | — | +5 | 5 |
| 20 | Entrada | 5 | +7 | 12 |
| 21 | Ajuste negativo | 12 | −2 | 10 |
| 22 | Pérdida | 10 | −5 | 5 |
| 23 | Ajuste positivo | 5 | +7 | 12 |

Tras el movimiento 21 coincidían historial y detalle en 10 kg. Se comunicaron 19 → 21 movimientos, cero productos sin libro o por revisar y cero reservas abiertas. El saldo final comunicado tras el 23 fue **12 kg**. No se extrapolan los demás contadores a ese momento.

**Lectura de recibos.** El [resumen utilizado por HAB-06.2](hab061_03_productos.sql) cuenta filas de `private.recibos_pedido` bajo el alias `recibos`. Los 14 antes y después de los movimientos 20 y 21 corresponden exclusivamente a pedidos. Se conserva el alias del generador. En inventario, el asiento y su clave por producto respaldan la consulta del recibo con los argumentos originales. Estos movimientos no demuestran por sí solos la recuperación tras perder la respuesta.

**Comprobación del nuevo candidato.** Abrir el detalle y el historial de Mora sin repetir movimientos. Con ventas deshabilitadas en Flutter no debe aparecer su aviso de pausa. Confirmar el saldo vigente, los días y horas locales, el calendario y el intervalo en español de Ecuador. La fecha efectiva conserva su día civil.

**Regresión local del candidato, 16 de diciembre.** Análisis sin incidencias. La suite Flutter sin recursos de prueba terminó con 519 aprobadas, dos omitidas por configuración explícita de PED-01 y cero fallidas. Incluye ocho combinaciones de capacidades y bandera de ventas, una prueba alrededor de medianoche y otra del selector de fechas con cambio de año. También se comprobó la fecha efectiva sin desplazar el día. Las diez pruebas nuevas ya están incluidas en el total. Falta validar esta compilación en Android.

## 1. Matriz de requisitos previos al inicio de la ventana

| Requisito | Evidencia y alcance | Estado y decisión |
| --- | --- | --- |
| Instalación en producción | El equipo confirmó REGISTRADOS, 55 versiones sin pendientes ni diferencias, 18 funciones, siete lotes conciliados y 19 movimientos. Cero sin libro o por revisar. | **Confirmado.** Conservar la evidencia. No reinstalar ni reparar el registro. |
| Corte y controles | Corte inicial conforme y tres controles apagados según el resultado comunicado. La base del verificador incluye tres pedidos canónicos, tres reservas y ninguna sin cerrar. | **Confirmado al corte.** Comprobar vigencia al iniciar la ventana autorizada. |
| Calidad local | HAB-05 cerrado, análisis sin errores, 509 pruebas aprobadas y dos omitidas por configuración. PED-01 pasó 9 con el indicador activo y 9 con él inactivo. | **Aprobado localmente.** No sumar las variantes como pruebas independientes de producción. |
| Android actual | El equipo informó 14/14 con usuarios reales y arranque resuelto sin cambios de código. | **Aprobado para el alcance reportado.** Falta evidencia específica de recuperación bajo interrupción y de cada APK antiguo. |
| Respaldo recuperable | La responsable confirmó que se dispone de respaldo de Supabase. | **Confirmado.** Conservar su referencia y el contacto de recuperación. |
| Coordinación | La responsable confirmó que el equipo está informado. | **Confirmado.** Avisar inicio, pausa y cierre de la ventana. |
| Actualización de APK anteriores | La responsable confirmó que todos pueden actualizarse. También confirmó que los demás APK estarán fuera de uso durante las pruebas. | **Confirmado por la responsable.** Comprobar el candidato en el único teléfono participante y ratificar la exclusión de los demás al abrir la ventana. |
| Ventana controlada | La responsable confirmó una ventana sin escrituras ajenas. | **Confirmada.** Detenerse si aparece una escritura sin identificar. |
| Producto de prueba | La responsable confirmó un producto disponible. | **Confirmado.** Registrar el ID, titular, fase, unidad y saldo de partida. Marcar sin cobertura los casos que requieran otro lote o fase si no están disponibles. |
| Cliente para inventario | El [JSON comercial](../config/funcionalidades_comerciales.json) continúa sin cambios. La comprobación local con Flutter confirmó la definición temporal de inventario y los otros siete indicadores. | **Configuración preparada.** La compilación y la comprobación de la huella instalada se reservan para el candidato de la ventana. |
| Recibos | La revisión del código y las pruebas locales respaldan el diseño. Los 19 movimientos no prueban la recuperación de un intento incierto. | **Pendiente de comprobación dirigida.** Identificar pendientes en los dispositivos participantes y conciliar los existentes. Sin caso real, registrar SIN DATOS. |
| Permiso para abrir y pausar | REGISTRADOS cubrió la apertura inicial de cinco productos de prueba. La activación de inventario alcanza a todos los productores elegibles. | **Inventario activo según el equipo.** Una pausa o cualquier otro cambio comercial requiere autorización. |

Los cinco requisitos operativos están confirmados. La evidencia de producción y la regresión 14/14 proceden del equipo y corresponden al candidato anterior. La comprobación local de los indicadores no acredita que el nuevo APK ya esté instalado.

## 2. Comprobación antes del cambio

### 2.1. Identificar el teléfono y cerrar el uso de versiones anteriores

La consulta local por ADB del 15 de diciembre detectó únicamente `28cfed8e`. El proceso de Agro+ estaba activo y su APK `1.0.0+1` coincidía con el archivo de depuración anterior. SHA-256 de referencia: `165f59a10fcfcedfb08d7227c557fee4e9232c5db429fe9ab2e0438c5a512c24`. La versión por sí sola no distingue compilaciones con indicadores diferentes. ADB no permite acreditar la inactividad de teléfonos desconectados.

Antes de la ventana, registrar responsable, hora, proyecto Agro `tatxjpawpldvlfsxozxd` y dispositivo participante. Ratificar que los demás APK permanecerán fuera de uso, incluidos clientes piloto con RPC. Conservar datos locales. Revisar los pendientes de la sección 4 y cerrar Agro+ en los demás equipos. No borrar datos, desinstalar ni reenviar intentos para despejar la lista. Si la interfaz anterior oculta el diario, revisarlo con el candidato en el mismo dispositivo antes de activar.

### 2.2. Compilar el candidato sin cambiar los JSON

Ejecutar en PowerShell cuando se prepare el teléfono. El archivo público va primero porque contiene indicadores anteriores. El segundo fija la configuración comercial actual. La última opción cambia exclusivamente inventario para esta compilación.

```powershell
Set-Location -LiteralPath 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter build apk --debug --no-pub `
  --dart-define-from-file="../Agro-INT05.1-android-public.json" `
  --dart-define-from-file="config/funcionalidades_comerciales.json" `
  --dart-define=AGRO_INVENTORY_ENABLED=true
if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación. No usar el APK anterior.' }
$apk = (Resolve-Path -LiteralPath '.\build\app\outputs\flutter-apk\app-debug.apk').Path
$esperada = (Get-FileHash -Algorithm SHA256 -LiteralPath $apk).Hash
if ($esperada -eq '165f59a10fcfcedfb08d7227c557fee4e9232c5db429fe9ab2e0438c5a512c24') { throw 'Se conserva la huella anterior' }
$esperada
```

Valores esperados en Flutter: Chat unificado, COMP-01, NEG-01 e inventario activos. Ventas externas, PED-01, negociación legada y edición administrativa apagados. Compilar no cambia Supabase. Mantener este APK de depuración bajo control del equipo.

### 2.3. Actualizar solo el equipo participante y comprobar la huella

Con autorización para actualizar el teléfono, usar la misma sesión de PowerShell y el APK recién compilado. Si la firma es incompatible, detenerse y resolver la actualización conservando el diario. No recurrir a una desinstalación. Si ya se instaló exactamente ese candidato, omitir la línea de instalación y su comprobación de salida.

```powershell
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$serie = '28cfed8e'
$paquete = 'com.agro.app.proyecto_agro'
if ((& $adb -s $serie get-state) -ne 'device') { throw 'Teléfono no disponible' }
if (!$apk -or !$esperada -or (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash -ne $esperada) { throw 'Verificar el candidato' }
& $adb -s $serie install -r $apk
if ($LASTEXITCODE -ne 0) { throw 'No se actualizó el APK' }

# Comprobar los bytes instalados antes de permitir escrituras.
$rutas = @(& $adb -s $serie shell pm path $paquete)
if ($rutas.Count -ne 1 -or $rutas[0] -notmatch '^package:/[a-zA-Z0-9_=~./+-]+/base\.apk$') { throw 'Revisar paquete o APK dividido' }
$base = $rutas[0] -replace '^package:', ''
$instalada = ((& $adb -s $serie shell sha256sum $base) -split '\s+')[0]
if (!$esperada -or $instalada -ne $esperada) { throw 'El APK instalado no es el candidato' }
Write-Output "Candidato verificado en $serie"
```

Abrir Agro+ en el teléfono. Con el servidor aún pausado, comprobar la lectura del titular, identificar pendientes y verificar que no se ofrecen movimientos nuevos. Registrar ID del lote de prueba, fase, unidad, saldo libre, reservado, último asiento y número de movimientos. Si falta otro producto o cuenta para aislamiento, delimitar la cobertura sin utilizar productos ajenos.

### 2.4. Verificación de solo lectura inmediatamente anterior

Seguir la [sección 5 de la guía de despliegue](hab062_despliegue.md). No continuar si falta la autorización, si interviene otro cliente, si la huella no coincide, si hay un recibo sin conciliar o si la consulta devuelve diferencias. Tras cualquier interrupción de la ventana volver a comprobar la referencia vigente.

## 3. Compatibilidad con APK anteriores

La [protección de saldo](../supabase/migrations/20261214000000_inventario_automatico.sql) ya se aplica después de insertar o actualizar un producto. Compara la proyección con el último movimiento. Al habilitar inventario aumentan las posibilidades de que una pantalla antigua conserve datos desactualizados. La activación no modifica el trigger.

| Operación del cliente anterior | Resultado esperado y respuesta operativa |
| --- | --- |
| Cambiar directamente la cantidad de un lote incorporado, incluso restar una venta o reponer stock | Si el valor difiere del libro, el PATCH se revierte con `23514` si alcanza el trigger. Actualizar el cliente y utilizar la operación autorizada correspondiente. No sustituir ventas por pérdidas o ajustes. |
| Cambiar kg, lb o unidad en un lote con libro | Una unidad distinta se rechaza aunque la cantidad coincida. Un ajuste de inventario tampoco convierte unidades. Con reservas abiertas hay una protección adicional. Escalar cualquier conversión necesaria. |
| Editar nombre, precio, descripción o foto con un formulario que reenvía saldo y unidad | Puede funcionar si ambos siguen coincidiendo. Si A abrió el editor con 10 y otra sesión dejó 12, guardar 10 puede rechazar todo el PATCH, incluidos los metadatos. Recargar y actualizar el APK. Verificar por separado las fotos, cuya carga puede ser anterior al PATCH. |
| Editar solo metadatos o alternar visibilidad sin enviar saldo, unidad, titular ni fase incorrectos | Compatible según permisos y reglas de fase. Verificar la persistencia al reabrir. El cliente actual omite los campos de inventario cuando edita solo información. |
| Alta comercial, Preventa y cambio de fase | Un alta comercial válida con cantidad inicial positiva abre una sola vez. Preventa sin libro conserva su estimación. La transición autorizada a Venta directa usa cantidad física. Un PATCH directo de fase, un alta inválida o una transición con reservas pueden rechazarse. |
| Historial y consulta de stock en versiones anteriores | Comprobar lectura y manejo del agotamiento. Si V1 devuelve `0A000` ante historial incompleto, actualizar a V2. No deducir saldo cero de una lectura fallida. |
| APK piloto que ya conoce las RPC de inventario | El permiso general es global para productores titulares elegibles, incluso con un cliente antiguo y aunque el producto esté oculto. Una distribución limitada del APK nuevo no restringe al servidor. |

**Compatibilidad fuera de la ventana.** Mantener los clientes antiguos fuera de uso en producción durante estas pruebas. Si después se autoriza una prueba aislada con una versión anterior, intentar modificar cantidad y unidad por separado y repetir una edición con datos obsoletos. Verificar saldo, unidad, metadatos y asientos antes y después. Registrar versión, acción, rol, ruta REST o RPC, código y mensaje exactos. Si falla antes de llegar al trigger puede aparecer otro error. No atribuir esta cobertura a la exclusión operativa de los APK.

Referencias de revisión: [editor](../lib/features/products/presentation/views/product_edit_view.dart), [servicio de productos](../lib/features/products/data/services/product_service.dart), [protecciones PED-01](../supabase/migrations/20261209000001_pedidos_reservas.sql) y [casos legados locales](pruebas_hab021_local.cjs). La revisión estática y los casos sintéticos no certifican un binario anterior instalado.

## 4. Recibos e idempotencia

| Flujo | Identidad y recuperación | Límite relevante |
| --- | --- | --- |
| Inventario | El diario privado guarda por cuenta y producto el tipo, cantidad, motivo, UUID y fecha antes de enviar. El servidor bloquea el producto y busca producto + UUID. Compara responsable, tipo, magnitud y motivo normalizado. `agro_verificar_movimiento_inventario` consulta el resultado. | El ajuste conserva el signo en el intento. El recibo compara tipo positivo o negativo y magnitud absoluta. Una clave distinta representa otra operación. |
| Venta externa o corrección | Comparte el diario del producto. `agro_verificar_venta_externa` compara el UUID y la solicitud original, incluidos los datos de la venta o corrección. | Un pendiente también puede bloquear nuevos movimientos del producto. Verificar si está disponible, sin reenviar ventas con el control cerrado. |
| Confirmación y ciclo de pedidos | PED-01 conserva RPC y argumentos en preferencias por cuenta y acuerdo. El servidor serializa por actor y UUID, comprueba argumentos y devuelve el recibo anterior. `agro_consultar_recibo_pedido` filtra por actor, clave, acuerdo y participación. | «Consultar recibo» y «Reintentar operación original» dependen de la interfaz PED-01. La confirmación nueva está cerrada. La resolución de pedidos existentes tiene reglas independientes. No habilitar PED-01 en esta etapa. |
| Acuerdos de compra y negociación | COMP-01 y NEG-01 conservan el intento y consultan el evento previo al repetir la misma acción con su clave. El recibo de acuerdo es independiente del de pedido. | Repetir la RPC puede escribir si el intento no llegó. No usar esa ruta como una consulta de solo lectura. Aceptar el acuerdo no reserva stock. |

**Procedimiento para un movimiento incierto**

1. Detener otros intentos para ese lote. Conservar el teléfono, los datos de la aplicación y la cuenta original. No desinstalar, borrar datos, regenerar el UUID ni ejecutar el movimiento desde otro dispositivo. El respaldo de Android excluye el directorio de inventario. Un segundo dispositivo no conoce la clave local.
2. Recuperar conexión y sesión del productor titular. Abrir **Mis publicaciones → Detalle → Inventario** en un APK con interfaz de inventario habilitada. Comparar producto, tipo, cantidad, motivo y fecha del pendiente. Pulsar **Verificar operación**. La verificación consulta sin escribir. El arranque y la recuperación de sesión no deben reenviar el movimiento.
3. Aplicar la decisión de la tabla. Tras confirmar, consultar saldo e historial y comprobar un único asiento con el efecto previsto. Si hay más actividad, conciliar cada movimiento posterior. La variación del saldo por sí sola no demuestra qué intento se confirmó.

| Resultado | Qué hacer |
| --- | --- |
| Confirmado | No reenviar. Si falla la recarga del saldo, actualizar la lectura. Si falla la limpieza usar «Limpiar registro local». Tras reiniciar, verificar de nuevo si reaparece. |
| Ausente | Puede existir una solicitud en curso. Esperar, volver a consultar y conservar el intento. Solo con autorización vigente, cuenta correcta, capacidad habilitada y misma intención pulsar «Reintentar movimiento». Vuelve a consultar el recibo antes de reutilizar UUID y argumentos. En pausa conservarlo. |
| Conflicto o `23505` | Detener el reintento, conservar evidencia y conciliar la identidad y los argumentos. No cambiar de clave para forzar la operación. |
| Sin red, sesión caducada, consulta fallida o respuesta ilegible | Mantener pendiente. Recuperar la sesión original y consultar otra vez. Si se perdió el diario, escalar a conciliación sin reconstruir una escritura desde el saldo. |
| Fallo al guardar o leer el diario | Si no se guardó, el cliente no envía. Si no se puede leer, bloquea nuevas escrituras. Resolver el almacenamiento sin borrar intentos. |
| Rechazo definitivo | Inventario puede retirar un intento nuevo rechazado. En un reintento incierto conserva el pendiente. Distinguir `42501` con detalle `operacion_pausada` de `no_autorizado`. Revisar `22023`, `23514` o `55000` con su detalle antes de corregir datos. |

**Limitaciones detectadas.** Flutter carga el diario cuando `writesEnabled` es verdadero. Durante una pausa del servidor se puede verificar con ese cliente. Un APK con inventario desactivado no carga el pendiente. Si la capacidad se desconoce por fallo de lectura, la condición local de reintento solo excluye un false explícito. Esperar confirmación de la capacidad antes de tocar el botón. El servidor vuelve a validar una escritura nueva. PED-01 trata cualquier respuesta de recibo distinta de «ausente» como resultado y retira el intento en ciertos rechazos, incluido `23505`. No extrapolarle el tratamiento de conflictos de inventario. Antes de su propia etapa probar respuestas incompletas y discrepancias de clave.

Fuentes: [diario nativo](../lib/features/products/data/services/inventory_pending_native.dart), [archivo privado](../lib/features/products/data/services/private_pending_file.dart), [ViewModel](../lib/features/products/presentation/viewmodels/product_inventory_viewmodel.dart), [RPC de inventario](../lib/features/products/data/services/product_inventory_service.dart), [pedidos](../lib/features/chat/data/repositories/chat_orders_repository.dart), [compras](../lib/features/chat/data/repositories/canonical_purchases_repository.dart), [negociaciones](../lib/features/chat/data/repositories/unified_negotiations_repository.dart), [autorización general](../supabase/migrations/20261214000001_autorizacion_comercial_general.sql) y [captura de las consultas de recibos](../supabase/conciliacion/inventario_estado_vigente.sql). La captura es una referencia histórica de lectura.

## 5. Referencia de la activación realizada y procedimiento de pausa

El [generador HAB-06.2](hab062.cjs) separa la consulta del cambio. La activación bloquea la tabla de controles, exige el esquema y permisos esperados, las 55 versiones con las tres HAB presentes y el conjunto exacto de controles apagados. Cambia una sola fila y valida la combinación antes del COMMIT. **No vuelve a comprobar los saldos, las reservas ni los diarios dentro de esa transacción.** Minimizar el intervalo desde la lectura de la sección 2 y detenerse si hubo cambios.

| Momento | Procedimiento reservado al responsable autorizado | Resultado exigido en sesión independiente |
| --- | --- | --- |
| Apertura futura | `Copiar-Hab062 activar inventario` prepara el SQL. Revisar que el único UPDATE sea de inventario y ejecutarlo solo tras la autorización expresa. | Usar `Copiar-Hab062 verificar`. Inventario true, ventas externas y confirmar pedidos false. Conservar las 55 versiones, las 18 funciones, el corte y los permisos. La activación sola aporta cero movimientos. |
| Incidente | Suspender nuevas pruebas. Con autorización de pausa, `Copiar-Hab062 pausar inventario` prepara el cambio inverso de una fila activa. | Volver a verificar las tres filas en false. Revisar por separado intentos en tránsito y movimientos ya confirmados. |

El generador de pausa permite cerrar sin exigir que la base inicial siga intacta. No confirma por sí solo el estado de las otras filas. Si hay timeout o se pierde la respuesta, leer el estado antes de decidir. La RPC toma un bloqueo compartido al comprobar el control. Una escritura ya admitida puede terminar antes de que la pausa se confirme. Pausar conserva libros, recibos y apertura automática. No borrar asientos ni reparar migraciones. Con inventario activo o tras nuevos movimientos, `corte_inicial_conforme=false` puede ser normal. Revisar los campos individuales.

## 6. Checklist posterior, solo con inventario autorizado

Registrar solo la cobertura acreditada. Usar productos de prueba autorizados. Cada operación confirmada es persistente. Registrar referencia de caso, fecha, versión de APK, rol, lote seudonimizado, libre y reservado iniciales y finales, diferencia de asientos y resultado de recibo. No publicar el diario, claves ni datos personales. Si no puede probarse el momento de una interrupción, marcar OMITIDA. Las pruebas de fallo deliberado requieren un entorno controlado y autorización.

- [ ] **I01. Estado y acceso.** Verificar las tres filas según la sección 5. Solo el titular productor puede operar su lote en Venta directa o Canales alternativos. Revisar comprador, otro productor y administrador en modo Productor. Sin acceso a recibos o saldos privados ajenos.
- [ ] **I02. Movimientos de stock.** Mora cubrió entrada, ambos signos del ajuste y pérdida con cuatro asientos. No repetirlos. Queda documentar la comparación final de detalle, tarjeta e historial y la ausencia de variación de reservas al cierre.
- [ ] **I03. Validaciones.** Probar cancelación del formulario, motivo vacío, fracción de unidad, exceso de decimales, pérdida mayor al libre y doble toque. Cero cambios en rechazos o cancelación. Un solo efecto al confirmar dos veces el mismo intento.
- [ ] **I04. Fases y agotamiento.** Revisar preventa como estimación, orgánico sin movimiento comercial y producto oculto gestionable por su titular. En un lote autorizado llevar el libre a cero y reponer. Comprobar agotamiento, historial y visibilidad sin alterar fase ni oferta orgánica.
- [ ] **I05. Interrupción anterior al envío.** Con diario guardado y sin entrega al servidor, cerrar y reabrir sin borrar datos. Recibo ausente, cero envíos automáticos y un único asiento tras reintento manual.
- [ ] **I06. Respuesta perdida después de confirmar.** Con un mecanismo de prueba autorizado, dejar llegar la solicitud y bloquear la respuesta. Acreditar el asiento mediante una lectura independiente sin abrir otro APK. Reiniciar y verificar. Debe limpiar el pendiente sin otro movimiento. En un intento distinto comprobar que el botón de reintento resuelve por recibo. Si solo se cortó la red sin demostrar la confirmación, marcar OMITIDA.
- [ ] **I07. Solicitud en curso.** Interrumpir tras persistir el intento, antes de conocer el resultado. Reintentar con la misma clave mientras se resuelve el original. Exigir un solo efecto. Dos movimientos legítimos con UUID diferentes sí deben respetar el saldo bajo concurrencia.
- [ ] **I08. Aislamiento y almacenamiento.** Cambiar de producto y de cuenta durante una verificación demorada. Volver a la cuenta original y comprobar el pendiente. En diagnóstico aislado cubrir fallos de guardado, lectura y limpieza, conflicto de clave y restauración de respaldo. Ver [AND-05 a AND-10](pruebas_inventario_android.md).
- [ ] **I09. Compatibilidad y exclusión.** Confirmar la huella del único candidato, la inactividad de las versiones anteriores y la edición de metadatos sin cambios de stock. La comprobación de que un PATCH obsoleto no revierte el movimiento se reserva para un ensayo aislado. Marcar esa parte OMITIDA si solo se verificó la exclusión.
- [ ] **I10. Límites comerciales.** Comprobar que no se ofrecen ventas, correcciones externas ni nuevas confirmaciones de pedidos. Revisar Chat, acuerdos, pedidos históricos y sus reservas sin provocar operaciones comerciales adicionales.
- [ ] **I11. Pausa controlada, solo si se autoriza.** Con un pendiente, cerrar inventario, refrescar el cliente y verificar el recibo sin nueva escritura. Confirmar que un intento nuevo no se admite en pausa. No reabrir automáticamente. Si se acuerda dejar el control activo después de una prueba satisfactoria, registrar esta prueba de pausa como OMITIDA y documentar la decisión.

**Criterio de parada.** Ante un duplicado, saldo incoherente, escritura ajena, acceso indebido, pérdida de un pendiente o apertura de otro control, suspender las pruebas y aplicar la pausa acordada. Conservar evidencia, conciliar operaciones en tránsito y exigir autorización de reapertura. Cerrar la revisión con resultados APROBADA, FALLIDA, OMITIDA o SIN DATOS por caso. No avanzar a ventas externas ni a pedidos.
