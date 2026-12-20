# HAB-06.2 · Ventas externas y confirmación de pedidos

## Conciliación del 16 de diciembre de 2026

**Manifiesto vigente de 59 versiones.** Se contrastaron los 59 identificadores del panel con la salida generada. El conjunto incluye 46 versiones base, seis de mapas anteriores a HAB, tres HAB, dos de reconocimiento y dos posteriores de visitas. La comparación exige los nombres exactos de las ocho de mapas y visitas y las dos de reconocimiento. Ante otra diferencia, detener la apertura. Descartar los bloques generados para 55, 56 o 57 versiones. No borrar ni registrar versiones.

**Estado comunicado al corte de 57.** Inventario y ventas externas activos, ventas validadas, confirmación apagada. Tres registros HAB, 18 funciones sin errores, 26 movimientos, cinco registros de ventas y correcciones, cero productos por revisar y cero reservas abiertas. No repetir ventas ni asumir el saldo anterior de Mora. Comprobar el acuerdo de V04 y el saldo vigente antes de confirmar.

### Versiones 58 y 59 · Precisión de visitas

Se leyeron las dos definiciones en el visor de migraciones de Supabase y se contrastó la vinculación del trigger con [la migración original REC06 en GitHub](https://github.com/deylleranchundiaalcivar34-stack/Agro/blob/bcb093324874d9c06d3e2811db9e20201c7d0e74/supabase/migrations/20261212221824_solicitudes_visita_comercial.sql).

- `20261216220439_preservar_precision_incorporacion_visitas` fija `extra_float_digits=3` solo en `public.rec06_incorporar(uuid,integer,uuid)`. No altera su cuerpo ni cambia el parámetro global.
- `20261216221007_conservar_coordenadas_visitas_al_guardar` reemplaza `private.rec06_validar_parada()`, función del trigger BEFORE INSERT OR UPDATE en `public.recorrido_paradas`. Conserva SECURITY DEFINER, fija `search_path` vacío y `extra_float_digits=0`. Al incorporar o cambiar una parada vinculada exige una visita aceptada del productor autenticado y bloquea su fila en `public.solicitudes_visita`. Acepta las coordenadas originales o su conversión por texto a doble precisión y guarda las originales. Si falla la comprobación lanza `23514`.
- Son compatibles con HAB. Ninguna cambia permisos, políticas RLS ni triggers de productos, fotografías, publicaciones, inventario, ventas, reservas o pedidos. La verificación de HAB sigue exigiendo las 18 funciones comerciales. No se probaron operaciones de visitas en producción.

### Versión 57 · Validación de fotos y presupuesto de Gemini

Se leyó el SQL de `20261216175927_validar_fotos_y_presupuesto_gemini` en el [historial del proyecto](https://supabase.com/dashboard/project/tatxjpawpldvlfsxozxd/database/migrations). El encabezado «PENDIENTE DE APROBACIÓN» es un comentario del SQL que figura registrado en el panel. La revisión cubre el SQL registrado, sin ejecutar las funciones ni verificar el servicio externo.

- Crea e inicializa una fila en `public.gemini_presupuesto_global`. Habilita RLS en esa tabla, revoca el acceso directo a PUBLIC, anon y authenticated y no crea políticas. La función `public.agro_reservar_llamada_gemini()` usa SECURITY DEFINER y actualiza únicamente esa fila. Limita a 30 llamadas por ventana de un minuto y 500 por día UTC. Revoca ejecución a PUBLIC, anon y authenticated y la otorga a service_role.
- `public.agro_resolver_producto_imagen(text)` es STABLE y SECURITY INVOKER. Busca un nombre de 3 a 80 caracteres o su alias normalizado en `productos_referencia`, `alias_producto_referencia` y `categorias_agricolas`. Solo devuelve referencias aprobadas, hasta dos coincidencias. Revoca ejecución a PUBLIC y anon y la concede a authenticated. Respeta los permisos y RLS del invocador. Ambas funciones fijan `search_path` vacío.
- Compatible con HAB. No escribe en `public.productos`, fotografías, almacenamiento, publicación, inventario, ventas, pedidos ni reservas. No añade validaciones de fotos al guardar o publicar, triggers ni cambios de políticas o permisos comerciales.

### Antecedente · Versión 56

**Inspección anterior.** En el corte anterior se contrastaron las 56 versiones y se leyó «Ver migración SQL» de `20261216170405_limitar_reconocimiento_producto`. El cotejo automático valida versión y nombre de ambas entradas de reconocimiento, sin atribuirles una huella de contenido.

- La tabla nueva `public.reconocimiento_producto_limites` usa `usuario_id` como clave y referencia a `auth.users` con borrado en cascada. Activa RLS y revoca acceso directo a PUBLIC, anon y authenticated.
- La función nueva `public.agro_reservar_reconocimiento_producto()` es SECURITY DEFINER con `search_path` vacío. Devuelve false sin `auth.uid()`. Un INSERT con ON CONFLICT limita a cinco análisis por usuario en una ventana de un minuto. Revoca ejecución a PUBLIC, anon y authenticated y vuelve a otorgarla a authenticated.
- La reserva es de cupo de análisis de imágenes. No se modifican productos, stock, ventas, reservas de pedido, pedidos, controles, RPC ni permisos comerciales. La migración es compatible con HAB. No copiarla al lote ni registrar de nuevo ninguna versión.

### Validación del manifiesto de 59 y siguiente paso

Usar las lecturas de esta guía y después la etapa 2. Preparar en otra pestaña `Copiar-Hab062 pausar confirmar_pedidos` antes de activar. Las pausas no dependen del recuento remoto.

**Regresión específica.** [25 casos aprobados](pruebas_hab062_local.cjs) en PostgreSQL 17 local desechable con el manifiesto final de 59. El ensayo previo de 57 rechazó correctamente la llegada de dos versiones sin revisar. El final acepta las 59 exactas y rechaza el corte anterior, sustituciones que conservan el total, nombres nulos o incorrectos, filas faltantes o adicionales y apertura fuera de orden. Las tres pausas cambiaron solo su fila sin historial disponible. Una segunda pausa del mismo control se rechazó. El esquema y los permisos se simularon. Queda pendiente verificar el estado real con el bloque actualizado.

**Preparación del 16 de diciembre de 2026.** La responsable autorizó avanzar por etapas. Producción comunicada al iniciar la revisión: inventario activo, ventas externas y confirmación apagadas. Mora tiene 12 kg libres después de los movimientos 20 a 23. La referencia anterior de Flutter es 519 aprobadas, dos omitidas y cero fallidas. No se ejecutó SQL remoto ni se instaló un APK en esta revisión.

## Evidencia de la preparación local

- `flutter analyze --no-pub` terminó sin incidencias. Las pruebas dirigidas se ejecutaron con `flutter test --no-pub --no-test-assets` y definiciones temporales, sin cargar la configuración pública en las pruebas.
- Con las tres banderas activas pasaron 44 pruebas en nueve archivos de Flutter. Se omitieron las dos variantes de PED-01 incompatibles con la definición explícita en true. La prueba de COMP-01 necesitó un repositorio de pedidos simulado para no depender del almacenamiento nativo al montar la tarjeta aceptada. La aplicación conserva el repositorio habitual. Se repitieron los tres archivos de ventas, tarjeta y perfil con la configuración de solo inventario y pasaron sus 17 pruebas. No sumar esas variantes a la referencia de 519.
- En [PostgreSQL 17.12 local](pruebas_hab022_local.cjs), proponer y aceptar mantuvo intactos el libro y los 5 disponibles de un lote sintético. Confirmar 2 dejó 3 libres, un pedido y una reserva por 2. Repetir con la misma clave y con una distinta mantuvo un único asiento. También pasaron la carrera de venta contra reserva, los permisos, las pausas, los recibos, la entrega y la cancelación. El clúster quedó detenido.
- Se probaron las dos consultas nuevas en datos sintéticos. Las 14 firmas permitieron ejecutar a authenticated y lo denegaron a anon. Se comprobó el seguimiento por separado con una venta corregida y con una reserva abierta. Se generaron y revisaron como texto los cuatro bloques de control y la verificación general. Quedan pendientes las lecturas actuales de Supabase y las pruebas Android del candidato.

## Qué decide el avance

| Requisito | Cuándo detenerse |
| --- | --- |
| Ventana y recuperación | La responsable ya confirmó respaldo, equipo avisado, posibilidad de actualizar APK, ventana controlada y producto de prueba. Detenerse si cambió alguna condición, hay escrituras ajenas o falta quien pueda pausar. Ambas aperturas son globales para titulares elegibles. |
| Cliente y diario | Antes de ventas, comprobar la huella del candidato, que los demás APK sigan fuera de uso y que todos los que vuelvan a operar admitan historial V2. V1 puede rechazar un libro con ventas incluso después de corregirlas. Resolver cualquier intento incierto sobre el lote o acuerdo antes de escribir. Conservar datos y firma de Android. |
| Verificación actual | Bloquean una discrepancia de esquema, permisos o controles, historial incompleto, desajuste de libro, reserva inexplicada, datos ajenos visibles, acceso indebido, fallo de V2 o imposibilidad de reconciliar el resultado de una operación. No activar a partir de una captura antigua. |
| Confirmación | Requiere terminar V01–V04, ventas activas, cuentas distintas de comprador y productor y un acuerdo vigente con producto publicado en Venta directa, unidad compatible y libre suficiente. Sin estas condiciones no se abre la segunda etapa. Un acuerdo de precio publicado no requiere una solicitud de contacto. NEG-01 sí requiere una solicitud aceptada y coherente con la conversación. |
| Cobertura que no bloquea por sí sola | Una prueba deliberada de red perdida, una carrera de dos teléfonos, restauración de respaldo o una pausa de ensayo pueden quedar OMITIDAS en esta ventana. No forzar incidentes en producción. Un fallo real de recuperación, duplicado o pérdida de evidencia sí obliga a detenerse. Un único teléfono con sesiones sucesivas no acredita Realtime entre dos dispositivos. |

## Mis pedidos y Chat

El [selector del perfil](../lib/features/profile/presentation/views/profile_orders_view.dart) consulta `listMine()` con PED-01 apagado. Era la configuración del candidato de inventario. Con PED-01 activo y sesión válida usa [la pantalla completa](../lib/features/profile/presentation/views/canonical_profile_orders_view.dart) y `agro_listar_mis_pedidos`. El productor tiene Mis ventas y Mis compras. El comprador ve Mis compras. «Pedidos asociados» desde un producto sigue siendo la lista filtrada por lote. Los pedidos históricos siguen siendo consultables y no se les inventa un acuerdo.

Comprobar búsqueda, filtros, contadores, paginación cuando haya más de una página, detalle, chat y regreso al listado. Si falta la interfaz completa, revisar huella, cuenta, rol y ruta. Si hay error de carga, registrar la RPC, código y mensaje sin datos privados. No abrir el control del servidor para corregir una pantalla. El servidor limita **nuevas confirmaciones**. La gestión de pedidos existentes conserva sus permisos incluso en pausa. No tocar pedidos históricos durante las pruebas.

NEG-01 y COMP-01 muestran la [sección compartida de pedido](../lib/features/chat/presentation/widgets/chat_order_section.dart) al aceptar. El productor confirma desde el acuerdo en Chat. La consulta `agro_consultar_pedido_acuerdo` determina acciones y motivos. Mis pedidos y Chat comparten el diario y las acciones sobre pedidos existentes. Actualizar tras volver de otra sesión o cambiar un control. El cambio de control por sí solo no garantiza una señal Realtime.

## Candidato único para ambas etapas

El primer archivo aporta la configuración pública. El segundo conserva los indicadores comerciales actuales. Las tres definiciones finales solo afectan a esta compilación. Mantener Chat unificado, COMP-01 y NEG-01. Negociación legada y edición administrativa permanecen apagadas.

```powershell
Set-Location -LiteralPath 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
flutter build apk --debug --no-pub `
  --dart-define-from-file="../Agro-INT05.1-android-public.json" `
  --dart-define-from-file="config/funcionalidades_comerciales.json" `
  --dart-define=AGRO_INVENTORY_ENABLED=true `
  --dart-define=AGRO_EXTERNAL_SALES_ENABLED=true `
  --dart-define=AGRO_PED01_ENABLED=true
if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación. No instalar el APK anterior.' }
$apk = (Resolve-Path -LiteralPath '.\build\app\outputs\flutter-apk\app-debug.apk').Path
$esperada = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash
$esperada
```

Actualizar el teléfono participante `28cfed8e` sin desinstalar. Usar únicamente el [bloque de instalación y comparación de huella de la sección 2.3](hab062_activacion_inventario.md) en la misma sesión. No recompilar con el bloque anterior de solo inventario. Si falla la firma o difiere el hash, detenerse.

## Preparar las lecturas y el portapapeles

Cargar una vez la función **Copiar-Hab062** de la [sección 2 del despliegue](hab062_despliegue.md). No repetir instalación ni registro. Cada comando siguiente sustituye el portapapeles. Revisar y ejecutar manualmente **un bloque por vez** en una pestaña nueva del SQL Editor de `tatxjpawpldvlfsxozxd`. No pegar un bloque anterior si falla la generación. Esperar a que termine y conservar el resultado antes de copiar el siguiente.

1. `Copiar-Hab062 verificar` debe producir una transacción READ ONLY con ROLLBACK. Exigir `historial_conforme=true`, total 64 (59 base previas + 5 migraciones formales `20261218000001..000005` comprobadas previamente con `fase051_inspeccion_previa.sql`), registradas 3, pendientes y diferencias nulas, instaladas 18, tablas 1, errores nulos, corte, RLS del control, resumen y ejecución correcta verdaderos, sin acceso directo al control. Cero sin libro o por revisar. Conciliar todos los cambios desde el corte. Con inventario activo se espera `corte_inicial_conforme=false`. El contador `recibos` es de pedidos. `ventas` cuenta fichas de ventas y correcciones. Una reserva abierta es válida mientras exista un pedido activo coherente. (No habilitar `confirmar_pedidos` durante FASE-05.1).
2. Comprobar las [firmas y privilegios](hab062_permisos_comerciales.sql) complementarios. Cada fila debe existir, permitir ejecución a authenticated y denegarla a anon. La prueba del actor real corresponde a Android.

```powershell
Get-Content -LiteralPath '.\agents\hab062_permisos_comerciales.sql' -Raw -Encoding UTF8 -ErrorAction Stop | Set-Clipboard
```

3. Tomar la [lectura por producto](hab062_seguimiento_comercial.sql) antes de cada etapa y después de cada operación. Repetir este comando en cada punto de comparación.

```powershell
Get-Content -LiteralPath '.\agents\hab062_seguimiento_comercial.sql' -Raw -Encoding UTF8 -ErrorAction Stop | Set-Clipboard
```

Exigir una coincidencia. Ante homónimos sustituir `NULL::uuid` por el UUID autorizado entre comillas seguido de `::uuid` en el editor. Mantener el mismo lote. Verificar libre igual a libre_libro, unidad, anomalias_libro cero, reservado y controles. En `ultimos` cada fila contiene movimiento, tipo, magnitud, saldo anterior, posterior, original y reserva. Comparar también los totales y el acuerdo por su ID. No inferir operaciones contando huecos en la secuencia. No publicar identificadores ni diarios.

## Secuencia manual y pruebas Android

El ejemplo parte de **12 kg libres y 0 reservados**, solo si la lectura lo confirma. Usar operaciones de prueba acordadas con el equipo. Cada asiento es permanente. Si cambia el saldo, conciliar la diferencia antes de recalcular. No repetir los movimientos 20–23.

### Etapa 1 · Ventas externas

**Antes.** Lecturas 1–3 con controles `true / false / false` en orden inventario, ventas, confirmación. En el candidato ya se ve Mis pedidos completo. Inventario permite movimientos. Ventas muestra su pausa específica y no ofrece escrituras. Revisar el historial V2 del titular y los pendientes. Un fallo de lectura o un aviso de función incompatible exige parar.

**Cambio manual.** Ejecutar en PowerShell `Copiar-Hab062 activar ventas_externas`. Revisar BEGIN, bloqueo, comprobaciones, único UPDATE de esa fila de false a true, estado final y COMMIT. Ejecutar el bloque íntegro en SQL Editor una vez. Si hay error o respuesta incierta, comprobar primero el estado en otra sesión. Tras el COMMIT repetir lecturas 1 y 3. Exigir `true / true / false` y ningún asiento por el cambio de control. Actualizar saldo y comprobar que aparece «Registrar venta fuera de Agro+». El sondeo V2 específico se hace al refrescar con ventas habilitadas.

| Caso | En Android | Resultado esperado en el lote |
| --- | --- | --- |
| V01 | Comprobar que comprador, tercero y administrador en modo productor no pueden registrar una venta del titular. Cancelar el formulario del titular y probar cantidad superior al libre sin forzar la RPC. | Sin escritura ni exposición de datos privados. |
| V02 | Titular, venta de prueba de 2 kg por feria a USD 3/kg. Confirmar una vez. | 12 → 10 libres, reservado 0. Una venta y un movimiento, importe USD 6 en V2. Sin pedido ni reserva nuevos. Reabrir y comparar tarjeta, detalle e historial. |
| V03 | Revisar el límite de corrección. Solo si los 2 kg están físicamente recuperados y aptos, corregir 2 con motivo y confirmación física. No simular devoluciones. | 10 → 12, una corrección enlazada al original, venta intacta y sin segunda restitución. Si no procede corregir, registrar SIN DATOS y continuar con 10 únicamente tras conciliar la venta y documentar la decisión. |
| V04 | Abrir una solicitud aceptada de Chat y acordar 2 kg con el comprador. Leer antes de proponer, después de proponer y tras aceptar. Cambiar de cuenta y actualizar. | Mismo libre, reservado, último movimiento y número de asientos. Acuerdo y propuesta aceptados, sin pedido ni reserva asociados. El productor ve la pausa de confirmación. |

**Punto de parada.** Registrar V01–V04, conciliar venta y posible corrección, descartar intentos inciertos y comprobar que el único acuerdo de prueba sigue siendo elegible. Ante una anomalía no pasar a pedidos. Una negociación no garantiza disponibilidad futura.

### Etapa 2 · Confirmación de pedidos

Repetir lecturas 1 y 3 inmediatamente antes. Con `true / true / false` y ventas verificadas, generar `Copiar-Hab062 activar confirmar_pedidos`. Revisar el único UPDATE, su condición y el estado final. Ejecutar manualmente el bloque completo una vez. Repetir lecturas 1 y 3 en sesión nueva. Exigir `true / true / true`, saldos y acuerdos sin cambios. Refrescar Chat con «Actualizar pedido». En la tabla, L es el libre verificado en V04.

| Caso | En Android | Resultado esperado |
| --- | --- | --- |
| P01 | Revisar el mismo acuerdo aceptado en ambas cuentas. | Solo el productor titular puede confirmar. Comprador en espera. Tercero sin detalle privado. Sin cambios de stock. |
| P02 | Productor, confirmar una vez los 2 kg desde Chat y volver a consultar. | L → L−2 libres, reservado 0 → 2. Un pedido confirmado, un detalle, una reserva, un asiento de reserva por 2 y una confirmación para ese acuerdo. Si L=12 quedan 10 libres. Si L=10 quedan 8. |
| P03 | Actualizar Chat, salir y entrar, abrir Mis ventas y Mis compras, ver detalle, conversación y regresar. Revisar búsqueda, filtros e históricos. | Mismo pedido, precio y cantidades. Sin segunda reserva ni nueva confirmación. Ante respuesta incierta seguir recuperación. No crear otra compra para comprobar un reintento. |
| P04 | Cerrar el pedido según el resultado real autorizado. Si es una prueba sin despacho, solicitar cancelación y conciliar 2 kg aptos solo si corresponde. | La solicitud sola no libera. Con recuperación completa, cancelado, reservado 0, libre L. La reserva histórica permanece. Si hubo despacho, respetar autorización del comprador cuando se requiera. |
| P05 | Alternativa de entrega real, solo cuando proceda. Preparar y despachar como productor, confirmar recepción como comprador. | Preparación y despacho mantienen el compromiso. Entrega deja reservado 0 y libre L−2, sin segundo descuento. Una pérdida tampoco vuelve al disponible. No ejecutar ambas salidas sobre el mismo pedido. |

Verificar el origen a precio publicado con un acuerdo independiente si hay otro caso autorizado. Aceptar la compra tampoco reserva. No generar pedidos adicionales solo para completar cobertura. Al cerrar, repetir lecturas 1 y 3 y documentar controles, variaciones, comprobaciones por rol, compromisos aún abiertos y casos sin datos.

## Pausa y recuperación

Suspender envíos en todos los clientes ante errores de permisos, incoherencia, duplicación, respuesta indeterminada o acceso ajeno. Una pérdida de red aislada requiere primero consultar el recibo. Ante un incidente que exija pausa, quien esté autorizado genera y revisa cada bloque por separado. Ejecutar en SQL Editor y volver a leer controles y lote después de **cada** COMMIT.

| Situación | Comando manual | Estado esperado |
| --- | --- | --- |
| Incidente de pedidos con ambos activos | `Copiar-Hab062 pausar confirmar_pedidos` | true / true / false |
| Fallo de ventas antes de pedidos o tras pausar pedidos | `Copiar-Hab062 pausar ventas_externas` | true / false / false |
| Incidente compartido | Primero pedidos si está activo, verificar y después ventas si está activa. | Inventario se conserva activo. |

Los controles son independientes. Pausar ventas no pausa pedidos y también impide nuevas correcciones externas. Pausar confirmación deja operables los pedidos ya creados conforme a sus permisos. Una escritura admitida antes de la pausa puede terminar. Si se necesita detener toda actividad, coordinar además el cese de uso. No borrar asientos, revertir migraciones, forzar saldos ni reabrir por defecto.

- **Venta o corrección.** En la cuenta y lote originales, conservar el diario y pulsar «Verificar operación». `agro_verificar_venta_externa` coteja UUID y solicitud. Confirmado implica actualizar y conciliar sin reenviar. Ausente exige esperar, consultar otra vez y solo con capacidad vigente usar «Reintentar movimiento». Un conflicto exige revisar la solicitud original. Nunca inventar una corrección para resolver una duda.
- **Pedido.** Conservar cuenta, conversación, acuerdo y dispositivo. Reabrir Chat consulta el pendiente. Usar «Consultar recibo» y contrastar pedido, detalle, reserva y libro. Solo si sigue ausente, sin solicitud en curso y con la operación autorizada, «Reintentar operación original» consulta primero y reutiliza clave y argumentos. La propuesta tiene versión y el ciclo tiene revisión. Nunca intercambiarlas. El UUID del movimiento de reserva es independiente de la clave del recibo del pedido.
- **Límite del cliente PED-01.** El repositorio toma como recibo cualquier mapa sin `estado_recibo=ausente` y puede retirar el intento ante `23505`. Una respuesta incompleta, conflicto o pérdida del diario impide dar por confirmado o reenviar. Detener el caso, conservar la evidencia y contrastar el estado persistido antes de decidir. Una nueva clave para el mismo acuerdo puede producir un recibo «existente» sin duplicar la reserva. No usar el contador global de recibos como prueba de unicidad.
- **Sin conexión o sesión distinta.** No desinstalar, borrar datos, cambiar la clave ni reenviar desde otro teléfono. Recuperar la cuenta original y consultar. La ausencia de una notificación no determina el resultado. Las escrituras de NEG-01 y COMP-01 no sirven como consultas de recibos de pedidos.
