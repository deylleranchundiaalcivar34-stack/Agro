# Auditoría física de AGRO+ — progreso

Estado: informe de las comprobaciones disponibles en dispositivo. Comprador y productor revisados parcialmente; Administración y pruebas de escritura/entre dispositivos siguen pendientes. No constituye validación integral de todos los módulos.

- Dispositivo exclusivo: Xiaomi 23028RA60L (tapas), serie 40856178, Android 15 / API 35, arm64; 1080×2400, densidad 440. RAM MemTotal: 3 737 760 kB.
- Flutter Devices confirma dispositivo físico compatible. No se intervinieron otros dispositivos.
- Compilación debug local instalada y ejecutada mediante `flutter run --debug --no-pub -d 40856178`. Sesión de herramientas 37603. No se cambió código funcional, dependencias ni Supabase.
- Gradle assembleDebug informó 36,2 s; instalación 11,8 s. Son tiempos de herramientas, NO tiempo de arranque de la app.
- Pantallas recorridas: bienvenida e Iniciar sesión. Árbol accesible disponible mediante UIAutomator. Los campos de correo/contraseña aparecen como EditText sin nombre accesible propio; confirmar con TalkBack antes de clasificarlo como defecto.
- Memoria en formulario de login, debug, una sola muestra: TOTAL PSS 382 216 kB; TOTAL RSS 483 888 kB; swap PSS 19 319 kB. Una muestra no demuestra fuga ni rendimiento en profile.
- Logcat filtrado al proceso AGRO+ (PID inicial 11890): sin entradas de error flutter:E / AndroidRuntime:E en la consulta inicial. No equivale a ausencia de errores en otros niveles.
- El SDK local avisó de futuras incompatibilidades de Gradle, AGP y Kotlin y de discrepancia de versión XML de herramientas Android. No bloqueó la instalación; no se actualizaron versiones.
- No se guardaron credenciales ni capturas de datos personales. El usuario iniciará sesión directamente en el teléfono.

## Continuación

### Avance posterior

### Reanudación en profile

- La APK profile existente (42 566 582 bytes) se instaló correctamente con `adb -s 40856178 install -r`, sin recompilar ni desinstalar. La sesión productora se conservó.
- Lanzamiento Android `am start -W`: COLD; TotalTime 1856 ms, WaitTime 1872 ms. Mide la actividad Android, no disponibilidad completa de datos de Inicio.
- PID profile 22828, motor Impeller/OpenGLES. Servicio Dart VM utilizado solo mediante forward local para diagnósticos; no se guardaron credenciales de cuentas.
- Primera muestra profile en Inicio: PSS 253 846 kB, RSS 369 708 kB, swap PSS 387 kB. Tras visitar puntos/mapas/ejecución/clima: PSS 331 491 kB, RSS 450 876 kB, swap PSS 266 kB. Son dos escenarios diferentes; NO demuestran fuga ni mejora frente a debug.
- Se capturaron 81 eventos Flutter.Frame en una ventana de 45 s durante la navegación Puntos frecuentes → Nuevo punto → teclado. Ejemplos observados: build 31,897 ms y raster 39,382 ms, superiores a un presupuesto de 16,67 ms. Hubo frames lentos; no se calculó FPS promedio ni percentiles ni se aisló aún el coste de teselas, teclado y transición. El contador no incluye frames no emitidos durante inactividad. La instrumentación de builds se desactivó antes de la muestra.
- Logcat flutter:E y AndroidRuntime:E del proceso profile: sin entradas en la muestra posterior a Clima. No se examinó el registro privado de otras apps.

| Pantalla / flujo | Resultado observado | Alcance pendiente |
| --- | --- | --- |
| Inicio productor | Sesión conservada, clima visible, navegación operativa | Cronometrar datos esenciales completos, consentimiento Analytics pendiente sin tocar |
| Catálogo | 8 lotes reales visibles, categorías y pestaña de publicaciones disponibles | Búsquedas/filtros en detalle, inventario y pedidos sin escrituras reales |
| Mapa principal | Productor público, pestañas y atribución visibles; retorno conserva panel | GPS denegado; no se concedió ni se compartió ubicación |
| Mis recorridos | Ejecución de prueba recuperada y plan de 2 paradas / 5,2 km / 13 min visible | Programaciones vacías; no crear ni cancelar sin datos de prueba confirmados |
| Puntos frecuentes | Dos lugares existentes visibles con menús | Edición/eliminación no ejecutadas |
| Nuevo punto | Formulario vacío y selector de mapa visibles; Guardar sigue accesible con teclado | Identificación geográfica/GPS y persistencia no probados |
| Ejecución Prueba | Recupera 0/2 paradas y acción Llegué; avisa permiso GPS faltante | No registrar llegada/salida/finalización; falta permiso y desplazamiento físico |
| Clima por parada | Temperatura, lluvia, viento, ETA y atribución para ambas paradas | Aviso de antigüedad aparece pese a consulta del mismo minuto; investigar reloj de ejecución frente a fetchedAt |
| Solicitudes de visita productor | Estado vacío correcto y acceso a actualizar | No existen solicitudes de prueba para transiciones/Realtime/FCM |

Hallazgos provisionales adicionales:

- Alta (rendimiento a confirmar por escenario aislado): frames UI/raster por encima de 16,67 ms al abrir formulario con mapa y teclado. Próximo paso: perfilar por separado transición, primera carga de teselas y teclado, sin atribuir causalidad todavía.
- Media (UX/estado): Clima muestra «Dato guardado sin actualizar» con consulta del mismo minuto. Código de solo lectura: la condición usa `forecast.stale(model.now)` y considera antiguo también un fetchedAt posterior a now. Posible desfase del reloj de la ejecución; hipótesis, no corrección aplicada.
- Baja (consistencia): iconos/labels de volver, atribución y selector geográfico alternan español/inglés (`Attributions`); revisar traducción accesible.
- Evidencia adicional sin información personal: `C:/Users/deyll/.codex/visualizations/2026/12/04/01a241eb-c44c-7423-b833-069921e12d38/agro_audit_requests.png` (estado vacío de solicitudes).

No se enviaron mensajes, compras, solicitudes, comparticiones ni modificaciones del recorrido activo. Faltan auditorías de comprador/administrador, reportes y pruebas entre dispositivos. Las cuentas adicionales se introducirán manualmente por el usuario, sin registrar contraseñas.

## Resultados finales de esta pasada

Se comprobó el acceso de comprador y de dos cuentas productoras. La última cuenta proporcionada también redirige a productor: menú PRODUCTOR y ausencia de Administración. No se alteraron roles para forzar acceso administrativo. El usuario autorizó después la introducción de credenciales mediante ADB; no se incluyen aquí ni en capturas.

| Comprobación adicional | Resultado y límite |
| --- | --- |
| Inicio comprador | Saludo y composición propios del rol; pestañas Inicio/Comprar/Mapa/Chat; no aparece Publicar |
| Mapa comprador | Dos productores agrupados, atribución, búsqueda/filtros y acceso a compartidos; no se verificó GPS concedido |
| Compartidos y solicitudes comprador | Estados vacíos reales; dos encabezados verdes consecutivos confirmados en captura |
| Chat comprador | Lista de tres conversaciones cargada y controles de búsqueda/solicitudes presentes; no se exportaron mensajes ni se enviaron nuevos |
| Seguridad | Estados de Ubicación y Notificaciones sin permiso del sistema explicados; acceso a ajustes disponible; consentimiento Analytics no se decidió por el usuario |
| Mis pedidos productor | Pedidos históricos entregados/cancelados visibles; sin confirmar entregas ni alterar estados |
| Mis publicaciones | Siete lotes, seis visibles y uno oculto; etiquetas de fase, visibilidad y cantidad presentes; sin editar |
| Detalle de producto | Foto, categoría, precio/unidad, cantidad y fecha visibles; desplazamiento hasta acciones de fase, edición y cantidad funciona; ninguna acción ejecutada |
| Publicar / catálogo agrícola | Al escribir Mora aparecen Mora y Mora de Castilla, ambas Frutas; categoría informada por catálogo; selección comprobada sin publicar |
| Regreso del formulario de publicación | Tras escribir/seleccionar Mora y regresar por flecha, vuelve al catálogo sin confirmación observable de descarte; revisar protección de cambios locales |

Última muestra profile, tras cambio de cuentas y navegación: PSS 315 813 kB, RSS 399 744 kB y swap PSS 36 218 kB, una Activity. El proceso no creció monótonamente entre las muestras, pero esto tampoco descarta fugas. Logcat filtrado flutter:E / AndroidRuntime:E seguía sin entradas en esa muestra. No se obtuvieron trazas ANR ni una prueba de larga duración.

Una segunda ventana de 20 s del servicio de frames durante catálogo no recibió eventos. Se descarta: no representa cero frames lentos, cero actividad ni una medición de FPS. No se publican percentiles de esa ventana.

## Priorización y reproducción

| Prioridad | Hallazgo | Reproducción / evidencia | Propuesta concreta |
| --- | --- | --- | --- |
| Crítica | Ninguna confirmada en lo observado | Cobertura parcial, sin pruebas destructivas ni auditoría RLS remota | Completar matriz pendiente antes de afirmar seguridad integral |
| Alta | Frames lentos en navegación hacia formulario con mapa | Puntos frecuentes → Nuevo punto → teclado; eventos profile con build 31,897 ms y raster 39,382 ms | Aislar primeras teselas, transición y teclado en una traza; optimizar solo la causa medida |
| Media | Encabezados duplicados | Comprador → Mapa → Recorridos compartidos → Mis solicitudes | Abrir vistas de detalle fuera del encabezado persistente o coordinar un solo encabezado |
| Media | Aviso meteorológico posiblemente incorrecto | Recorrido activo de prueba → Clima: consulta del mismo minuto marcada antigua | Comparar relojes/instantes UTC y tolerancia de fetchedAt futuro antes de corregir |
| Media | Descubribilidad del nombre en planificador | Crear recorrido vacío, panel compacto; nombre parcialmente oculto por pie | Ajustar espacio reservado o jerarquía del nombre sin reducir el mapa |
| Media | Posible pérdida de entrada en publicación | Escribir Mora, seleccionar sugerencia y pulsar flecha; no se observó confirmación | Incorporar protección de cambios locales coherente con otros formularios, previa aprobación |
| Baja | Nombres accesibles/idioma inconsistentes | EditText sin nombre propio en árbol, `Attributions`, `Tab 1 of 4`, textos sin tildes | Probar TalkBack y unificar labels/localización; no desactivar escalado de texto |

## Pendientes y condiciones para cerrarlos

- **Administrador, dashboard y Excel/CSV:** falta cuenta con rol administrativo real autorizado. Ninguna de las cuentas revisadas abrió Administración; no se cambiaron roles ni permisos.
- **Pedidos/inventario, negociación, creación/edición de puntos y persistencia/programación:** se verificó lectura o acceso, no transiciones completas. Se necesitan registros aislados inequívocamente de prueba y operaciones reversibles acordadas; no usar stock real para comprobar descuentos.
- **ORS:** se visualizó un cálculo guardado de 5,2 km; no se validó una nueva llamada multiparada desde este dispositivo. Requiere seleccionar puntos de prueba y cálculo explícito sin guardar sobre un recorrido existente.
- **GPS/ubicación compartida:** permisos de ubicación no concedidos en la muestra; requiere autorización en el teléfono y desplazamiento físico para proximidad/desvíos, además de un segundo dispositivo para observar revocación/caducidad desde comprador.
- **FCM/Realtime:** listas vacías no prueban actualizaciones. Se necesitan dos sesiones/dispositivos y eventos reales sobre datos de prueba; no se marcaron notificaciones históricas como leídas para simular resultados.
- **Registro, recuperación de contraseña, biometría y accesibilidad asistida:** no se crearon cuentas, no se enviaron correos de recuperación ni se configuró biometría. TalkBack, texto ampliado, navegación de tres botones y batería prolongada no se midieron físicamente.
- **Rendimiento restante:** no hay tiempo de datos completos por pantalla, análisis de consultas HTTP duplicadas, traza de heap comparativa con GC, FPS general ni autonomía medidos. La caché visual observada no demuestra por sí sola aciertos HTTP; pendiente inspección de tráfico sin tokens ni payloads privados.

Plan para aprobación: (1) aislar frames lentos y completar permisos/datos de prueba; (2) resolver encabezados, reloj meteorológico y protección de formularios; (3) unificar localización/accesibilidad; (4) repetir únicamente los escenarios corregidos y completar Administración/FCM cuando existan accesos.

La APK profile queda instalada y la aplicación abierta. No se recompiló durante la reanudación, no se modificó código funcional ni Supabase, no se añadieron dependencias y no hubo push.

## Correcciones autorizadas posteriormente — 14/12/2026

Esta sección corresponde a la nueva autorización de modificar código; no altera el registro de la auditoría anterior.

- Mapa → Recorridos compartidos se abre ahora en el Navigator raíz, fuera de los encabezados y pestañas persistentes. Solicitudes hereda esa navegación independiente.
- Publicar reutiliza UnsavedChangesGuard: flecha, Atrás y Cancelar comprueban campos, fase, categoría, unidad, foto y cosecha; se impide salir durante envío o selección de imagen. Seguir editando conserva el contenido.
- Antigüedad meteorológica: tolerancia de cinco minutos para fetchedAt futuro por desfase de reloj; datos de más de una hora siguen antiguos y un desfase futuro mayor sigue invalidando la frescura. No se modificaron relojes de autorización, seguridad ni GPS.
- Selector de mapa: teselas sin animación individual, RepaintBoundary para aislar pintura de formulario/teclado, controles de zoom de 48 px y atribución OSM visible con el componente común, sin etiqueta inglesa desplegable.
- Planificador: panel inicial al 36%, conservando minimización y máximo del 50%, para mejorar visibilidad inicial de configuración y nombre.
- Comprobaciones: primera ejecución focalizada con 56 pruebas aprobadas; segunda ejecución con 18 pruebas aprobadas (incluye algunas repetidas) y análisis de siete archivos sin incidencias, usando Flutter 3.47.7. No sumar ambas cifras como casos únicos.
- Se inicia una sola compilación profile agrupada con el SDK local para comparar con la auditoría física anterior en el mismo entorno. Verificación en teléfono y medición posterior pendientes al escribir este punto de recuperación.

No se modificó Supabase ni se enviaron operaciones comerciales. No se añadieron dependencias ni se hizo push. Advertencias de toolchain permanecen pendientes de una actualización autorizada; no se cambiaron versiones.

### Verificación física del conjunto corregido

- Una compilación profile agrupada (61,8 s) y reemplazo mediante `adb install -r`, sin desinstalar. Sesión conservada. Arranque Android COLD: TotalTime 2841 ms / WaitTime 2850 ms, frente a 1856/1872 ms de la muestra anterior. No es una comparación controlada ni demuestra una mejora de arranque.
- Publicar: escribir Mora y pulsar flecha muestra Descartar cambios; Seguir editando conserva Mora. Atrás de Android con teclado cerrado también muestra el diálogo. Solo se descartó la entrada local de prueba, sin publicar.
- Planificador vacío: Nombre del recorrido, Hora de salida y Clima son visibles inicialmente, junto con Añadir parada y Guardar. Se conserva la cartografía como área principal.
- Selector de ubicación: Guardar punto accesible con teclado; atribución OSM permanente y controles unificados. Ningún punto se guardó.
- Cuenta compradora: Mapa → Recorridos compartidos → Mis solicitudes muestra un único encabezado en ambas vistas y sin navegación inferior superpuesta; se comprobaron estados vacíos reales. No se enviaron solicitudes.
- Ventana profile de 60 s con selector y teclado: 183 eventos; UI máximo 26,767 ms / p95 7,174 ms / 1 evento >16,667 ms; raster máximo 32,888 ms / p95 16,185 ms / 8 eventos >16,667 ms. Persisten frames lentos. Duración de ventana, cuenta y estado del caché difieren de la muestra original; no se atribuye causalidad ni se declara un porcentaje de mejora o FPS sostenido.
- Datos numéricos completos sin información personal: `C:/Users/deyll/.codex/visualizations/2026/12/04/01a241eb-c44c-7423-b833-069921e12d38/agro_profile_after.json`.
- Evidencias corregidas en ese mismo directorio: `agro_fix_discard.png`, `agro_fix_planner.png`, `agro_fix_selector.png`, `agro_fix_shared.png`. Se conservaron las evidencias originales para comparación.
- Logcat flutter:E / AndroidRuntime:E del proceso corregido 27544: sin entradas en la muestra final. No equivale a una prueba de larga duración ni a ausencia absoluta de errores.

Pendiente: verificar el aviso meteorológico en una ejecución activa con la cuenta original (la tolerancia tiene prueba automatizada), aislar los frames lentos restantes y completar Administración con una cuenta de ese rol. No se actualizaron Gradle, AGP, Kotlin ni dependencias por las advertencias de build. No se afirma que todos los problemas de toda la aplicación estén resueltos.

- Sesión iniciada personalmente por el usuario. Navegación de lectura confirmada: Inicio → Catálogo → Mapa → pestaña Recorridos → Crear recorrido → regreso al mapa. No se crearon registros ni se modificaron inventarios.
- Consentimiento de Analytics pendiente: no se eligió por el usuario.
- Evidencia sin datos personales: `C:/Users/deyll/.codex/visualizations/2026/12/04/01a241eb-c44c-7423-b833-069921e12d38/agro_audit_planner.png`.
- Hallazgo medio, descubribilidad: en Crear recorrido vacío, posición compacta, el nombre queda parcialmente visible detrás del pie; ampliar/desplazar el panel permite consultarlo. Propuesta pendiente: reservar espacio visible o integrar el nombre claramente en el encabezado del panel. No se corrigió.
- La compilación profile terminó en 79,7 s, archivo de desarrollo de 40,6 MB. La instalación fue bloqueada por Xiaomi: `INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`. Se detuvo Flutter al iniciar su recuperación automática para evitar más operaciones de instalación/desinstalación. El paquete sigue presente; es necesario verificar sesión tras desbloquear la instalación USB. En adelante utilizar `adb -s 40856178 install -r` sin recuperación automática.
- Condiciones iniciales: batería 31%, teléfono reporta alimentación AC, temperatura 27 °C. La alimentación impide deducir autonomía a partir de una observación breve.
- No existen mediciones profile de frames ni arranque todavía. No confundir los tiempos de build/instalación con rendimiento de AGRO+.

1. Confirmar sesión y rol; registrar capturas solo de pantallas sin información sensible.
2. Auditoría de solo lectura de módulos disponibles; escrituras únicamente con registros inequívocos de prueba. Falta confirmar acceso de comprador y administrador. No operar inventarios reales.
3. Compilar/instalar profile justificadamente para mediciones de arranque, frames y memoria. No comparar FPS debug con profile.
4. Comprobar recuperación de navegación, GPS en primer plano/segundo plano y Realtime. Documentar pruebas que requieran segundo dispositivo o desplazamiento.
5. Completar informe con reproducción, severidad, evidencias y plan priorizado; no aplicar correcciones sin aprobación.

Cambios ajenos preexistentes conservados: pubspec.lock, registrante macOS y archivos locales de compilación/documentación/scripts. Sin commits ni push en esta auditoría hasta el momento.
