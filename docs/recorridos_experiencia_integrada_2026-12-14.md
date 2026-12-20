# Recorridos: flujo integrado y verificación física

## Alcance

Productor y comprador; sin Administración, Supabase, dependencias nuevas ni push. Se reutilizan JourneyDesign, paneles, planificador y componentes de estados ya existentes.

## Cambios

- Guardados destaca **Ver recorrido** en lugar de iniciar inmediatamente desde la tarjeta. La consulta usa el mapa y la geometría disponibles, sin otra consulta de capacidades ni ORS. Desde ella se puede programar o iniciar mediante las operaciones existentes; edición/duplicación siguen en el menú.
- La consulta no modifica nombre, horario, orden ni paradas; no muestra controles de edición ni pregunta por descartar un borrador inexistente al salir.
- Las secciones de Mis recorridos ocupan una fila horizontal adaptable y desplazable, conservando Guardados, Borradores, Programaciones e Historial. Se acortan los estados vacíos y se evita afirmar que no hay próxima salida mientras todavía se consulta programación.
- Continuar la misma ejecución activa no repite su lectura previa. Las programadas siguen recuperándose y comenzándose mediante la operación original.
- Ejecución reutiliza el widget cartográfico durante las actualizaciones locales del reloj; los listeners GPS conservan sus actualizaciones independientes. Cambiar ejecución/datos, tema o altura invalida el widget reutilizado.
- Teselas de ejecución y compartidos sin aparición individual animada, coherentes con el resto del módulo. No se descargan regiones offline ni se modifica el proveedor.
- Compartidos y solicitudes conservan los datos existentes durante refrescos sin insertar un cargador grande. Las revocaciones, caducidad y errores siguen retirando información conforme a las reglas existentes; no se añadió caché privada.
- Textos de privacidad más breves; se conserva la información de autorización. Formularios, GPS, cálculo, clima, programación, historial y solicitudes reutilizan el diseño y acciones existentes.

## Punto de recuperación

Implementación y pruebas focalizadas iniciales realizadas. La primera ejecución aprobó 69 casos y falló en tres pruebas por selección ambigua entre desplazamiento horizontal/vertical; se corrigieron los finders, sin cambiar el comportamiento para acomodar las pruebas. La ejecución posterior de los seis casos de refinamiento pasó completa, incluida consulta sin red/edición. Falta análisis final, compilación agrupada y comprobación en Xiaomi al escribir este punto.

No se han enviado operaciones comerciales ni cambios de Supabase. No se afirma una mejora de FPS ni de tiempos sin medición física comparable.

## Avance en Xiaomi

- Primera compilación profile: 62,4 s; un intento de reemplazo fue rechazado por confirmación USB y el siguiente se completó, sin desinstalar ni recompilar para ese reintento. Se conservaron las sesiones.
- Comprador: compartidos y solicitudes con encabezado único y aviso breve; lista real vacía. Evidencia `agro_routes_buyer.png` en el directorio de visualizaciones de esta conversación.
- Productor: activo Prueba y recorrido guardado de dos paradas visibles; Ver recorrido abre consulta, conserva 5,2 km y horarios, no muestra arrastre ni edición. No se pulsó iniciar ni se guardó programación.
- La comprobación física encontró mapa gris al abrir la consulta y atribución/ubicación detrás del panel inicial. Se ajustó la cámara al frame posterior al montaje y la referencia inicial de los controles al 36% real del panel. Estos hallazgos justifican una segunda compilación correctiva. No se da el mapa por validado hasta comprobarla.
- Pruebas de planificador/refinamiento tras esa corrección: 16 aprobadas. Análisis final previo sin incidencias; pendiente revisión final del último ajuste y segunda instalación al escribir este punto.

Evidencias provisionales `agro_routes_preview.png` y `agro_routes_preview_late.png` conservan el fallo observado; no deben presentarse como resultado correcto. No hay mediciones comparables de latencia de pantalla aún.

## Cierre de la comprobación

La segunda compilación profile (61,4 s) quedó instalada por reemplazo; Xiaomi volvió a rechazar un primer intento y aceptó el reintento de la misma APK, sin recompilar ni desinstalar. En el Xiaomi se confirmó:

- Detalle con cartografía visible, trazado guardado, marcadores A/B y dos paradas; atribución y ubicación fuera del panel. Corrección de montaje de cámara comprobada visualmente.
- Expansión hasta el 50% y visualización interna de horarios y paradas sin desbordamientos observados.
- Programar salida abre el formulario existente con el recorrido Prueba. No se guardó ni se inició nada.
- Retorno al listado, activo destacado y acceso Ver recorrido; comprador con estados vacíos y navegación independiente.

Evidencias finales: `agro_routes_preview_fixed.png` y `agro_routes_panel.png` en el mismo directorio de visualizaciones. No se afirman cifras de FPS ni mejoras porcentuales de carga. GPS en movimiento, solicitudes reales entre dispositivos y escritura de programaciones no se repitieron; sus pruebas automatizadas correspondientes pasaron en la ejecución focalizada. Administración permanece fuera del alcance.
