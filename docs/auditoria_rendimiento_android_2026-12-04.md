# Auditoría de rendimiento y adaptación Android de Agro+

Fecha: 4 de diciembre de 2026. Revisión del checkout local sobre `374696d`, sin commit ni push.

## Resultado

Se corrigieron esperas y movimiento decorativos, trabajo innecesario al escribir contraseñas, duplicaciones de Catálogo y errores reproducibles de adaptación. La comparación en el emulador muestra menos cuadros al alternar Inicio y Catálogo y menor coste de construcción de esos cuadros. **La lentitud del teclado no puede darse por resuelta por completo:** permanecen cuadros lentos al abrirlo y la escritura del formulario de productos tiene tiempos de construcción prácticamente iguales en esta muestra.

No se publicaron productos, crearon cuentas, enviaron mensajes ni ejecutaron migraciones. Los datos utilizados en Catálogo, Mapa y lista de chats pertenecen a la sesión que ya estaba disponible. No se incluyen credenciales ni el contenido de conversaciones en este informe.

## Entorno y método

- Flutter 3.50.1, Dart 3.14.0, Android Emulator `AgroPlus_API_37`, x86_64, Impeller/OpenGLES.
- Resolución de referencia 1080 × 2400, densidad 420, pantalla a 60 Hz. Presupuesto por cuadro: aproximadamente 16,67 ms.
- Aplicación compilada en **profile**. Se conservó el APK original para volver a medirlo con el mismo colector.
- El colector utiliza los eventos `Flutter.Frame` del servicio de la VM: `build` y `raster` provienen de `FrameTiming`, no de un cálculo de FPS a partir de capturas.
- Navegación: seis recorridos Inicio → Comprar → Inicio, con 650 ms entre pulsaciones y un recorrido previo para calentar las vistas.
- Teclado: abrir el campo Nombre del producto, introducir texto ficticio y realizar cuatro pares de borrado/escritura. Nunca pulsar Publicar.
- El script obtiene los puntos de pulsación del árbol de accesibilidad, verifica el módulo seleccionado o el estado del teclado y texto del borrador, comprueba que Agro+ permanezca delante y rechaza muestras vacías. Filtra eventos históricos fuera de la ventana de medición.
- Se descartaron las primeras capturas exploratorias y las muestras del colector anteriores a esas validaciones. Los resultados usados abajo terminan en `-verified.json`.

Los percentiles describen los cuadros de este recorrido, no el tiempo total que una persona tarda en completar una tarea. La carga de CPU/GPU del equipo, la red y las cachés afectan al emulador. Son una comparación local, no una certificación de rendimiento para todos los teléfonos. Flutter recomienda medir el rendimiento final en dispositivos físicos: [guía oficial](https://docs.flutter.dev/perf/ui-performance).

## Prueba de rendimiento: Inicio y Catálogo

| Métrica | Original | Optimizada |
|---|---:|---:|
| Cuadros registrados | 468 | 240 |
| Construcción media | 1,193 ms | 0,971 ms |
| Construcción p95 | 2,010 ms | 1,291 ms |
| Rasterización media | 2,393 ms | 2,138 ms |
| Rasterización p95 | 3,932 ms | 3,391 ms |
| Cuadros con construcción o rasterización >16,67 ms | 0 | 0 |

En este recorrido se produjeron **48,7 % menos cuadros** y el p95 de construcción bajó aproximadamente **35,8 %**. No significa que toda la aplicación sea un 35,8 % más rápida. La versión original ya mantenía esos cuadros dentro del presupuesto; el desplazamiento de las pestañas añadía una demora perceptible aunque no perdiera cuadros. Ahora el destino se muestra directamente y se conserva el estado de cada módulo.

Evidencia local: `build/performance-audit/baseline-navigation-verified.json`, `after-navigation-verified.json` y sus trazas `-timeline.json`.

## Prueba de rendimiento: teclado y escritura

| Métrica | Original | Optimizada |
|---|---:|---:|
| Cuadros registrados | 49 | 48 |
| Construcción media | 2,060 ms | 2,058 ms |
| Construcción p95 | 4,065 ms | 5,736 ms |
| Rasterización media | 5,197 ms | 4,441 ms |
| Rasterización p95 | 29,417 ms | 20,526 ms |
| Cuadros >16,67 ms en alguna fase | 4 | 3 |

La construcción media prácticamente no cambió y su p95 empeoró en esta muestra pequeña. La rasterización tuvo menos coste, pero **todavía supera el presupuesto en algunos cuadros**. No hay evidencia suficiente para afirmar que el teclado ya es siempre fluido. El cambio del tamaño visible provocado por el teclado y su animación de Android siguen participando en esta interacción; no se modificaron globalmente las animaciones del sistema.

Sí se corrigieron causas concretas en el código:

1. En Registro, cada cambio de contraseña ejecutaba `setState` sobre la pantalla completa. Un `ValueListenableBuilder` actualiza ahora solamente los requisitos de contraseña.
2. Registro combinaba transición entre pasos y entradas con fade/desplazamiento. Se retiraron.
3. Catálogo medía los textos de todos los productos repetidamente al reconstruirse. Las alturas se reutilizan mientras no cambien producto, ancho, tipografía, dirección o escala de texto.
4. La navegación principal ocupaba espacio incluso con el teclado abierto. Ahora se oculta durante la escritura.

Evidencia local: `baseline-keyboard-verified.json`, `after-keyboard-verified.json`, `after-keyboard.png`, y las pruebas de `test/form_performance_test.dart`.

### Segunda medición del teclado

Se midieron por separado la apertura y la escritura en el campo Nombre del producto. Se hicieron tres repeticiones por versión y por modo de navegación en el emulador a 1080 × 2400, densidad 420 y 60 Hz. La escritura se reprodujo con ADB y se comprobó el texto del borrador. Los cuadros lentos superaron 16,67 ms en construcción o rasterización.

| Navegación | Cuadros lentos al abrir, antes → después | Rasterización p95 al abrir | Cuadros lentos al escribir |
|---|---:|---:|---:|
| Gestos | 11/86 → 12/89 | 20,38 → 22,38 ms | 0/56 → 0/56 |
| Tres botones | 18/86 → 12/86 | 29,49 → 23,87 ms | 0/56 → 1/60 |

La apertura mejoró con tres botones y se mantuvo variable con gestos. Android tardó aproximadamente 465–516 ms entre solicitar y mostrar el teclado en las ejecuciones con ambos eventos registrados. La escritura del nombre no mostró una mejora clara.

El teclado ajusta el área del módulo visible mientras los módulos ocultos conservan su altura. La barra de acciones de edición recibe los cambios de tamaño del teclado sin reconstruir el tema del formulario. En Registro se aisló el campo de contraseña para evitar reconstruir los demás campos con cada tecla. La prueba automatizada verifica que la contraseña y su confirmación siguen mostrando sus errores al intentar crear la cuenta.

La compilación Android en modo `profile` se instaló y ejecutó. También se verificó en ambos modos la escritura dentro de Editar publicación con las acciones sobre el teclado. Se descartó el borrador sin guardarlo. Pasaron 269 pruebas. Los resultados separados y las capturas están en `build/keyboard-audit/`.

## Prueba de rendimiento: arranque

El arranque original imponía un mínimo de 800 ms y después hacía una transición de 300 ms entre dos árboles de aplicación. La ruta Splash también contenía una espera de 550 ms. Se eliminaron estas esperas decorativas y las entradas animadas del splash; los servicios siguen terminando su inicialización antes de utilizarse.

En tres reinicios originales, el registro de servicios/perfil indicó 1111, 800 y 800 ms. Las ejecuciones optimizadas observadas indicaron 474, 572 y 1248 ms. La última sigue mostrando variación de inicialización/red. Estos valores no incluyen todo el arranque nativo ni permiten prometer un tiempo fijo. Los tres arranques nativos originales reportaron 2713, 1190 y 1097 ms con `am start -W`; no se dispone de una serie equivalente final para comparar ese indicador.

Firebase todavía se inicializa antes de `runApp`, y recuperar un perfil autenticado puede esperar a la red. Conviene medir ambos tramos por separado en un teléfono antes de alterar su orden o introducir recuperación parcial de sesión.

## Auditoría de márgenes y adaptación

| Problema reproducido | Corrección y comprobación |
|---|---|
| Formularios de acceso, registro y recuperación calculaban alturas mínimas negativas con pantalla de 320 × 480 y teclado de 320 px | Alturas limitadas a cero como mínimo; cuatro pruebas fallaban y ahora pasan |
| Acciones inferiores de productos no protegidas por un área segura común | `SafeArea` en el contenedor compartido, probado con margen de 24 y 48 px |
| El shell conservaba una barra vacía en rutas secundarias y Flutter retiraba el margen inferior del cuerpo | La barra ausente es ahora `null`; regresiones mediante la ruta anidada de edición con ambos márgenes |
| Barra del productor desbordaba con escala de texto 2,5 | Altura adaptada al texto y etiquetas de 12; prueba específica del rol productor |
| Tarjetas de elección de rol tenían altura rígida | Altura mínima y contenido adaptable; ambas tarjetas se alinean a la mayor altura |
| Catálogo mostraba dos cabeceras y dos accesos de publicación | Una cabecera y el acceso de publicación del shell cuando la vista está integrada; se conserva el acceso en la vista independiente |

Se recorrieron Inicio, Catálogo, creación de producto sin guardar, Mapa y lista de chats en el emulador. Se comprobó visualmente la barra de tres botones en Mapa y Chat, con el contenido de la aplicación por encima del área del sistema. El mapa presentó algunos mosaicos todavía grises durante la carga; queda como observación de red/carga pendiente, sin atribuirlo a una animación.

También se abrió una vista aislada de Registro, sin sesión ni escrituras, en resolución reducida. Al forzar esa resolución el emulador mostró franjas negras dentro de su ventana; era un efecto temporal de la prueba. **Se restauraron 1080 × 2400, densidad 420 y navegación por gestos**, y quedó abierta la aplicación principal en Inicio. La prueba de escritura de contraseña de Registro está verificada por widgets; no se completó un registro real en Android.

Capturas locales: `after-three-button-map.png`, `after-three-button-chat.png`, `compact-register.png` y `restored-home.png` dentro de `build/performance-audit/`.

## Simplificación aplicada

- Cambio de módulos mediante `IndexedStack`; se conservan navegación y scroll, se silencian tickers y se excluye el foco en módulos ocultos.
- Duraciones decorativas compartidas a cero. Bienvenida con cambio de frases manual.
- Eliminados fade, escala y desplazamiento de splash, registro, confirmación, favoritos y detalle/fases de productos. Se retiraron `flutter_animate` y su dependencia `flutter_shaders`.
- Se mantiene el feedback Material al pulsar y los indicadores que comunican actividad real.
- Portadas del catálogo decodificadas con un ancho máximo de 1024 píxeles, ajustado al espacio y densidad; avatares ajustados a su tamaño. Se eliminó su fundido de carga.
- Tema compartido reutilizado; iconos de acción/navegación de 24, icono decorativo principal reducido y áreas táctiles de favoritos de 48 × 48.

El límite de decodificación reduce memoria de imagen, pero **no reduce por sí mismo los bytes descargados**. Las galerías de detalle y adjuntos de chat todavía requieren una revisión específica de imágenes grandes.

## Pendientes priorizados de la auditoría de código

| Prioridad | Hallazgo y evidencia | Próximo trabajo recomendado |
|---|---|---|
| Alta | Catálogo y Mis publicaciones recuperan la lista completa, sin paginación (`products_repository.dart`, `getPublishedProducts`/`getMyProducts`) | Paginación de datos y filtros en servidor; probar con cientos/miles de productos antes de ampliar el uso |
| Alta | Mensajes se consultan/observan completos; `_decodeMessages` firma adjuntos uno por uno (`chat_repository.dart`) | Historial paginado, caché de URLs con vencimiento y firma por lotes/concurrencia limitada; evitar volver a firmar todo ante cada actualización |
| Alta | Registro de notificaciones falla con `firebase_messaging_installation_id_enabled` desactivado; el error aparece dos veces al iniciar | Revisar configuración de la versión instalada y evitar intentos simultáneos. El fallo se observó; no se cambió el contrato de notificaciones dentro de esta optimización |
| Alta | Sigue habiendo cuadros lentos al abrir teclado | Repetir trazas en un Android físico de gama baja, incluyendo Registro y búsqueda con más productos; separar tiempo de IME, layout, imágenes y red |
| Media | Fuentes Google Fonts sin archivos de fuente declarados entre los assets | Empaquetar las familias/pesos usados y probar una primera ejecución sin red; evitar depender de descargas de fuentes |
| Media | Catálogo todavía hace una medición inicial de todos los productos; el buscador filtra localmente en cada tecla | Medir con carga real alta; combinar paginación y un debounce corto si la traza lo justifica |
| Media | Fotos de catálogo todavía se descargan desde sus URLs originales; detalle/chat no limitan todas sus decodificaciones | Miniaturas desde el proveedor de imágenes y tamaños separados para tarjeta/detalle, conservando originales |
| Media | Pedidos privados se recuperan sin paginación (`profile_orders_repository.dart`) | Carga por páginas antes de crecer el historial |
| Media | Mapa decodifica polígonos JSON en el isolate principal al primer uso; mosaicos dependen de la red | Medir la primera resolución de cantón y la carga/política de caché de mosaicos; pasar cálculo a otro isolate si aparece en una traza lenta |
| Media | Hay componentes con tamaños, radios y espaciados locales distintos; el texto de tarjetas de producto incluye tamaños de 11–12 | Consolidar tokens visuales y revisar legibilidad bajo luz solar y texto ampliado sin aumentar arbitrariamente todos los iconos |
| Media | Flutter informa deprecaciones de `material.dart`; Gradle/AGP/Kotlin muestran avisos de futura compatibilidad | Planificar una migración separada con compilación y pruebas; estos avisos no demuestran por sí solos la causa de la lentitud |
| Documentación | La guía general fechada en noviembre describe Mapa y Chat como pendientes, aunque el código actual los implementa | Actualizar el inventario funcional y cruzarlo con el cronograma que aporte el usuario; no se inventaron fechas de entrega |

Administración ya tiene contratos paginados mediante RPC; no necesita aplicarse ciegamente la misma solución que al catálogo público. Las cargas de categorías/productos y los conteos de Inicio ya se ejecutan en paralelo, y el catálogo reutiliza cargas completadas/en curso: se conservaron esas optimizaciones existentes.

No se ejecutaron `EXPLAIN`, auditorías RLS ni pruebas de carga contra Supabase. Los hallazgos de consultas se basan en el código cliente; los índices, permisos y planes reales del servidor requieren una revisión aparte. Tampoco se afirma haber verificado envío de notificaciones, compras o escrituras reales.

## Verificación y reproducción

- Base: 259 pruebas aprobadas.
- Entrega: 268 pruebas aprobadas, incluyendo fallos reproducidos antes de corregirlos en teclado, márgenes, texto ampliado y pantallas bajas.
- `flutter analyze`: 87 avisos informativos de deprecación, sin errores ni advertencias de análisis. La base tenía 85; los dos nuevos corresponden a archivos de pruebas/diagnóstico que usan el mismo import de Flutter. El comando devuelve estado distinto de cero por los avisos; no es un análisis completamente limpio.
- Compilación e instalación Android profile de la aplicación principal completadas. Se mantuvieron los cambios generados que ya existían al comenzar.
- `git diff --check` sobre archivos del trabajo sin errores de whitespace.

```powershell
flutter test
flutter analyze
flutter run --profile -d emulator-5554 -t lib/main.dart
```

Con la URL local del servicio VM que imprime Flutter, estando en un módulo principal y con teclado cerrado:

```powershell
dart scripts/performance_audit.dart '<URL_VM>' navigation build/performance-audit/navigation.json
```

Para escritura, abrir primero Publicar producto, situar el formulario arriba y cerrar el teclado:

```powershell
dart scripts/performance_audit.dart '<URL_VM>' keyboard build/performance-audit/keyboard.json
```

La vista de diagnóstico `scripts/auth_layout_preview.dart` permite inspeccionar formularios sin sesión; no se importa desde la aplicación principal. Los APK, trazas, logs y capturas permanecen locales en `build/`, ignorado por Git. No hacer push hasta que el usuario lo indique.

Referencias técnicas: [buenas prácticas de rendimiento Flutter](https://docs.flutter.dev/perf/best-practices), [SafeArea y MediaQuery](https://docs.flutter.dev/ui/adaptive-responsive/safearea-mediaquery). Las recomendaciones sobre reconstrucciones, composición y áreas seguras se contrastaron con estas fuentes y con el SDK instalado.
