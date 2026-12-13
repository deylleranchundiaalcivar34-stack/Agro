# Pronóstico por destino — implementación local

«Clima por parada» está disponible en el planificador, recorridos guardados, programaciones y ejecución. Reutiliza las llegadas del módulo: salida, tramos ORS, permanencias y marcas reales. Las variaciones de horario seleccionan otra hora de las series descargadas, sin consultar ORS ni escuchar GPS. La ejecución revisa las estimaciones cada minuto únicamente mientras la vista climática está visible y en primer plano.

La consulta comienza al abrir la vista, sin bloquear el arranque ni las pestañas. Se informa cuando falta una salida/cálculo, el horario ya pasó o la fecha supera los 16 días disponibles. Se muestran temperatura °C, condición WMO, probabilidad de lluvia y viento km/h. Son datos horarios, no una predicción exacta para cada minuto. «Consultado» indica la descarga, no la fecha de generación del modelo.

Las recomendaciones generales cubren lluvia, tormenta, viento ≥35 km/h, temperatura ≥30 °C o ≤3 °C. Deben adaptarse al producto; no son alertas oficiales ni asesoramiento agronómico específico.

## Caché y privacidad

Consultas de hasta 12 coordenadas únicas por lote, redondeadas a tres decimales; 16 días, `timeformat=unixtime` y `timezone=America/Guayaquil`. No se envían nombres, referencias, identificadores de usuario, JWT ni horas personales. La conexión HTTPS comunica al proveedor las coordenadas solicitadas y la IP habitual del dispositivo.

Caché compartida solo en memoria, acotada a 32 destinos: vigencia de una hora y respaldo antiguo rotulado hasta seis horas. No se guarda clima en Supabase ni en disco. Descargas concurrentes compartidas, un intento por destino por minuto, respeto de `Retry-After` en 429 y espera máxima de 12 segundos. Errores parciales, datos ausentes y reintento explícito no impiden continuar el recorrido. Agrupar reduce conexiones HTTP, sin garantizar una reducción de las unidades de cuota del proveedor.

Inicio conserva su repositorio actual/diario; las series horarias de destinos tienen otra responsabilidad. Solo se comparte la traducción WMO. No se encontró un cliente OpenWeather activo en `lib`; no se eliminaron configuraciones ni otros servicios.

## Producción pendiente de aprobación

No se requieren migraciones ni despliegues de Supabase. La API gratuita de Open-Meteo permite exclusivamente uso no comercial, sujeto a sus límites y atribución. Desarrollo está habilitado; release queda deshabilitado por defecto. Si AGRO+ cumple el supuesto no comercial y se aprueba expresamente, una futura compilación autorizada puede usar `--dart-define=AGRO_ROUTE_WEATHER_NONCOMMERCIAL=true`. Este indicador no es una clave ni autoriza uso comercial.

Para uso comercial se debe aprobar primero un plan compatible y preparar acceso por servidor autenticado con cuotas; cualquier clave permanecerá en el servidor. No se ha contratado ni desplegado esa infraestructura. Las condiciones del servicio climático existente de Inicio también deben revisarse al decidir el uso de producción.

Referencias oficiales revisadas durante la implementación: [Forecast API](https://open-meteo.com/en/docs), [condiciones y límites](https://open-meteo.com/en/terms), [licencia](https://open-meteo.com/en/licence). La vista incluye enlaces a Open-Meteo y CC BY 4.0 e identifica las etiquetas y recomendaciones como elaboración de AGRO+.

## Verificación

Ya se aprobaron las pruebas de agrupación, caché, errores de red/429, datos parciales, UTC/Ecuador, horizonte, descarte de respuestas antiguas, widget y atribución, además de regresiones de cálculo, ejecución, programación e Inicio. La consulta real previa con dos centros urbanos públicos devolvió HTTP 200, dos destinos, 384 horas por destino, °C/%/km/h y UTC−5; no se enviaron datos de usuarios ni se repitió esa consulta al retomar.

Al retomar se ejecutaron únicamente las dos comprobaciones pendientes: tiempo límite y compatibilidad entre horarios guardados, programados y activos. Ambas aprobadas; análisis estático focalizado sin incidencias con Flutter 3.47.7. Se corrigió una descarga redundante al pasar una parada a horario pasado, reutilizando las series aún disponibles para los destinos restantes. Las comparaciones de los tests se normalizan a UTC, independientemente de la zona horaria del equipo.

Sin mediciones de rendimiento real ni validación visual en dispositivo. No se modificó producción, no se compiló Android ni se utilizó emulador.
