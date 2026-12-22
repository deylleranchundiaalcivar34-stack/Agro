# Cálculo de Prueba · Visitas: corregido

## Causa comprobada

La visita aceptada y Market comparten ubicación. Las coordenadas guardadas solo diferían por precisión numérica; al enviarse a la función, ambas ubicaciones resultaban iguales. `calculate-route` rechazaba las paradas consecutivas coincidentes con HTTP 400, antes de consultar OpenRouteService. No era una prueba de que el proveedor estuviera caído.

## Cambio aplicado

Se conservan todas las paradas del plan. Solo para la petición vial se agrupan ubicaciones consecutivas idénticas. Al recibir el cálculo, se restituyen los tramos correspondientes a cada parada: entre dos visitas en la misma ubicación hay cero metros y cero segundos de conducción. La duración comercial de cada visita sigue contándose por separado.

No se crean líneas rectas ni se estiman tramos ausentes. El trayecto y los tiempos de conducción entre ubicaciones distintas vienen del proveedor. Se conserva el formato de segmentos usado por Flutter ([documentación de OpenRouteService](https://giscience.github.io/openrouteservice/api-reference/endpoints/directions/requests-and-return-types)).

La corrección mantiene autenticación, cuotas, límites de 2–12 puntos, validación de geometría y permisos. Un recorrido cuyas ubicaciones sean todas idénticas sigue rechazándose; no se presenta como trayecto vial.

## Despliegue y verificación

- Desplegada únicamente la Edge Function `calculate-route`, versión 14, con verificación JWT. Sin migraciones, cambios de secretos ni reinstalación de APK.
- Prueba de regresión falló antes del cambio con `400 != 200` y pasó después. Incluye coincidencias al principio/final, visitas repetidas, una cuota por consulta y traducción de errores a la parada original.
- 15 pruebas Flutter aprobadas: cálculo, errores, persistencia de tramos, visita vinculada y duración de la visita. Análisis sin errores ni advertencias.
- En Xiaomi se calculó y guardó Prueba · Visitas: 5.179,5 metros, aproximadamente 8 minutos de conducción y 20 minutos de visitas, excluyendo la estancia del origen.
- Se cerró y volvió a abrir desde Guardados: el mapa muestra el trayecto vial y las tres paradas. B y C aparecen agrupadas en el mapa porque comparten ubicación, pero siguen siendo dos paradas.
- La base confirma tres paradas, dos tramos y una solicitud vinculada; el último tramo tiene cero metros.
- Comparación antes/después confirmó sin cambios el registro del recorrido original, los datos comerciales de las tres paradas y la solicitud aceptada.

Se dejó visible el mapa guardado en el productor. No se inició, programó ni publicó esta copia y no se hizo push.

Evidencias locales ignoradas por Git: `.dart_tool/android_release_validation/route_fix_*.xml`, `route_fix_reopened.png` y registros `route_fix_*` en `.dart_tool/`.
