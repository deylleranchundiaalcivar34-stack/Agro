# Recorridos: estabilización y medición en dispositivo

Comprobación focalizada del 13/12/2026. No se midieron FPS, memoria ni batería reales y no se ejecutó Android.

## Correcciones verificables

- Las ráfagas Realtime de solicitudes se agrupan durante 120 ms. Al ocultar o liberar la vista se cancela la recarga diferida. El refresco posterior a una operación absorbe los eventos ya recibidos.
- La sesión comparte lecturas concurrentes de la ejecución activa para la misma revisión. Un cambio de cuenta o ciclo de vida invalida las respuestas anteriores; no se reactiva GPS después del cierre de sesión.
- El clima conserva series al cambiar ETA u orden, pero ya no bloquea permanentemente los reintentos de una misma parada tras un error o la caducidad. Se mantiene el intervalo mínimo de un minuto entre intentos y la antigüedad máxima de seis horas para datos de respaldo.
- Open-Meteo serializa también tres o más lotes concurrentes; conserva agrupación de hasta 12 coordenadas, límites, timeout y caché acotada a 32 series.
- El proveedor de teselas reutiliza `CachedNetworkImageProvider`, ya instalado: caché local HTTP compartida, identificación AGRO+ y URL pública estable, sin precargar regiones ni duplicar teselas por pantalla. La implementación instalada de la caché usa Cache-Control y ETag, con siete días por defecto cuando falta Cache-Control. No modifica la caché global de imágenes ni sus límites. La persistencia real del caché en Android queda para la comprobación física.
- El pie del panel puede desplazarse si su contenido supera la altura disponible, evitando el desbordamiento detectado con 12 paradas en 320 × 640.

## Conservado tras revisión

- El mapa principal conserva cámara/zoom y reutiliza su widget al abrir controles o cambiar de panel. En ejecución, el marcador animado GPS y sus resúmenes escuchan actualizaciones por separado del mapa base.
- GPS privado solo en primer plano: detención por permisos, logout, finalización/cancelación y segundo plano; continuidad al abrir pantallas internas. No se alteró su frecuencia sin mediciones de batería. Android solicita muestras cada 3 s; el modelo filtra por precisión, movimiento y tiempo, y detecta señal antigua a los 35 s.
- La ubicación autorizada se publica con separación mínima de 12 s; se mantienen caducidad, revocación y fallo cerrado de Realtime. No se amplió la caché de datos privados.
- ORS sigue siendo explícito: el planificador impide cálculos simultáneos, conserva el cálculo válido y lo invalida al cambiar paradas. GPS y clima no generan solicitudes ORS por muestra. Autenticación y cuotas del servidor no se modificaron.
- Controladores, animaciones, listeners, streams y temporizadores mantienen sus cierres. El cliente meteorológico compartido permanece durante la vida de la aplicación para reutilizar consultas.

## SDK sin actualizar

| Entorno | Flutter | Dart |
| --- | --- | --- |
| PATH local | 3.50.1 | 3.14.0 |
| GitHub Actions (`verificar_flutter.yml`) | 3.47.7 | 3.13.5 |

Pruebas y análisis de esta tarea usan el SDK 3.47.7 ya disponible, restaurando después la configuración local de paquetes. No se cambiaron versiones ni dependencias.

## Comprobación personal en modo profile

1. En tu celular físico, ejecuta `flutter run --profile -d <id-del-dispositivo>` con la configuración habitual. Usa el SDK del workflow para una comparación reproducible. No compartas `.env` ni claves.
2. En DevTools Performance, registra por separado apertura del planificador, desplazamiento del mapa, expansión del panel, 12 paradas y cambio de pestañas. Compara tiempos de UI/raster y frames lentos en el mismo dispositivo y escenario; no tomes debug como medición de rendimiento.
3. En DevTools Memory, toma instantáneas tras varios ciclos de abrir/cerrar planificador, ejecución, Clima y Compartir. Busca crecimiento sostenido de mapas, controladores, listeners e imágenes después de GC; el caché acotado por sí mismo no implica fuga.
4. Con una ejecución de prueba, verifica GPS al moverte, al permanecer quieto, al abrir Clima/Compartir y al apagar pantalla o pasar a segundo plano. Confirma que se detiene fuera del primer plano y al cancelar/finalizar/logout. Comprueba también permisos revocados y señal imprecisa. No uses operaciones comerciales reales.
5. Compara batería y actividad GPS durante períodos equivalentes, con brillo, red y trayecto similares. Observa solicitudes de ubicación y consumo con Android Studio/ADB; no atribuyas cambios al código sin una línea base comparable.
6. Inspecciona tráfico: volver sobre las mismas teselas debe reutilizar caché; abrir Clima varias veces no debe descargar series frescas; cambiar ETA no debe consultar ORS. Recalcular explícitamente debe producir una sola solicitud. No generes descargas masivas para medir.
7. Corta/restaura internet: conserva el recorrido privado, verifica mensajes y recuperación, ausencia de ubicaciones compartidas caducadas y revalidación de autorización al volver. Comprueba FCM/Realtime real desde tus dos dispositivos; las pruebas automatizadas usan servicios simulados.

## Condiciones de los proveedores

Se conserva la atribución visible. [OpenStreetMap exige identificación y caché HTTP y prohíbe descargas masivas/offline](https://operations.osmfoundation.org/policies/tiles/). La caché local guarda cartografía pública visitada, no nombres de clientes ni un historial de muestras GPS; el sistema puede desalojarla.

La API gratuita de [Open-Meteo es exclusivamente para uso no comercial, con límites y atribución](https://open-meteo.com/en/terms). Se conserva el bloqueo de release por defecto y la documentación de [pronóstico por destino](recorridos_pronostico_destinos.md). No se habilitó ningún servicio comercial ni se modificó producción.
