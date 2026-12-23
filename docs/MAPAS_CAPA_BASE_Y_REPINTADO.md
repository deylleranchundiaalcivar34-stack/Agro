# Mapas: capa base compartida y repintado

## Arquitectura auditada

Motor real: `flutter_map 7.0.2`, `latlong2 0.9.1`, teselas raster OpenStreetMap y caché `CachedNetworkImageProvider` existente. No se cambian coordenadas, cámaras, GPS ni contratos.

Cinco implementaciones de capa base pasan a `AgroMapTiles`:

| Componente | Pantallas cubiertas |
| --- | --- |
| `MapView` | Mapa principal comprador/productor y vistas previas que lo reutilizan. |
| `MapPointPicker` | Ubicación comercial, zona del perfil público, puntos frecuentes, elección de ubicación de visita y mapa de incorporación de visitas. |
| `JourneyPlannerView` | Crear/editar recorridos, paradas, ruta calculada. |
| `JourneyExecutionView` | Seguimiento privado del productor y ejecución GPS. |
| `SharedJourneysView` | Salidas compartidas y paradas autorizadas para el comprador. |

La vista pública de recorridos conserva los puntos y mapas que su contrato autoriza. No se añade geometría, GPS real ni acceso a paradas privadas.

## Fallo reproducido y corrección

El `Tile` interno de flutter_map 7.0.2 se suscribe a `TileImage` en `initState`, pero no cambia la suscripción cuando recibe otra instancia para las mismas coordenadas. Además, `TileImage` compara igualdad por coordenadas. Una imagen nueva puede terminar de cargar sin provocar reconstrucción del widget que todavía escucha a la anterior: queda vacía hasta otra reconstrucción externa.

Se reprodujo con una prueba sin gestos: primera imagen lista, reemplazo por otra instancia en las mismas coordenadas y finalización asíncrona. El widget original sigue con `RawImage.image == null`, incluso después de dar los mismos frames que a la corrección. La capa corregida sí pinta la imagen automáticamente.

`AgroMapTile` escucha y reemplaza las suscripciones comparando **identidad** en `didUpdateWidget`; libera listeners al salir y no conserva teselas desmontadas en el seguimiento de carga. La imagen se reconstruye al recibir sus datos. No hay desplazamientos ficticios, zooms de desbloqueo, gestos simulados ni esperas artificiales para dibujar.

Esto prueba una causa concreta del gris bajo sustitución de teselas; no demuestra que explique cualquier fallo gráfico, de GPU o red en un dispositivo. En la inspección inicial del Xiaomi, el mapa principal de la APK anterior se dibujó sin tocarlo: allí no se reprodujo el defecto durante esa visita.

## Estilo y compatibilidad con Positron

La [referencia de OpenFreeMap](https://tiles.openfreemap.org/styles/positron) es JSON de estilo vectorial, no una imagen raster. [flutter_map v7 no lo renderiza de forma nativa](https://docs.fleaflet.dev/v7/getting-started/explanation/raster-vs-vector-tiles). Su capa vectorial compatible `vector_map_tiles 8.0.0` aparece [descontinuada en pub.dev](https://pub.dev/packages/vector_map_tiles/versions/8.0.0); incorporarla introduce otro renderizador, fuentes/sprites y nuevas condiciones de caché y rendimiento sin validación en este proyecto.

**Positron vectorial no queda aplicado.** Se escoge la alternativa conservadora autorizada: mismo proveedor raster, URL real, identificación AGRO+ y atribución OpenStreetMap; filtro neutro de baja saturación exclusivamente sobre las imágenes de la base, inspirado en la claridad de Positron. Los iconos verdes, marcadores, agrupaciones, políneas y texto de interfaz conservan sus colores. No se añaden dependencias, fuentes externas ni URLs raster inventadas.

La URL y el aspecto se centralizan en `agro_map_tiles.dart`. Las cinco capas utilizan presentación instantánea; no se añade animación costosa ni se cambia el fade de navegación.

## Red, carga y reintento

El mapa principal conserva su estado y reintento existente. Los otros mapas reciben un aviso compacto de carga hasta el primer dibujo, un límite de 12 segundos para informar indisponibilidad y un reintento que reconstruye solo la capa de teselas, conservando cámara y capas de negocio. Este plazo es un límite de carga, no un retraso previo a dibujar. Los errores del proveedor tienen callback explícito: flutter_map no notifica siempre el error por `TileImage` cuando no se configura una imagen sustitutiva.

Una base no disponible no oculta marcadores ni polilíneas ni bloquea el resto de la app. No hay carga infinita. Esto es independiente del arreglo de suscripción.

## Validación

- **92 pruebas Flutter aprobadas**: sustitución de teselas sin interacción, primer dibujo asíncrono, error de proveedor, límite de carga, reintento sin mover cámara, navegación/regreso, mapa principal, perfiles, ubicación pública, recorridos, GPS, visitas y rutas.
- Se actualiza una expectativa obsoleta en `map_loading_performance_test`: el buscador actual es un campo visible, no el antiguo botón «Buscar en el mapa».
- `flutter analyze`: sin errores ni advertencias; 342 avisos informativos del SDK y estilo.
- La regresión del widget original se conserva en un diagnóstico local ignorado (`.dart_tool/map_gray_baseline_test.dart`); no se incorpora una prueba fallida a la suite.
- No se ejecuta SQL ni se despliega Supabase. Sin cambios en inventario, PED-01, Gemini o notificaciones.

## Android 15: evidencia y pendiente

El Xiaomi `40856178` estaba conectado. En la APK anterior, al abrir la pestaña Mapa y esperar la carga sin tocar el mapa, se dibujaron teselas y productores. Esta visita no reprodujo el gris y no constituye validación del código nuevo.

Se informó previamente el alcance de compilación/actualización y se generó la APK release con `--dart-define-from-file=config/funcionalidades_comerciales.json`, conservando el certificado actual `34f1a88e…`. Un intento de `adb install -r` fue rechazado por Xiaomi con **`INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`**. No hubo desinstalación, limpieza, cambio de cuenta ni más intentos. La app anterior permanece instalada con su sesión.

La APK nueva se conserva en `build/app/outputs/flutter-apk/app-release.apk`. Falta autorizar la instalación USB y comprobar físicamente primer dibujo, regreso, zona del perfil y recorridos en esa APK. También falta revisión de GPU y conectividad real en todos los mapas; las 92 pruebas automatizadas no certifican 60 FPS ni rendimiento vectorial.
