# Revisión visual final y alcance de entrega

Revisión realizada sobre la aplicación instalada en un Xiaomi Android 15. Complementa el [estado del proyecto](ESTADO_ACTUAL_AGRO_PLUS.md) y el [despliegue comercial](DESPLIEGUE_AUTOMATIZACION_COMERCIAL.md); no sustituye las pruebas automatizadas ni acredita todas las operaciones comerciales.

## Interfaces consultadas

- Comprador: inicio, notificaciones, pedidos, visitas, favoritos, seguridad, privacidad, soporte, datos de cuenta, catálogo, búsqueda y filtro de Preventa, detalle del producto, perfil público y ubicación aproximada del productor, recorrido público, formulario y mensaje editable de visita, conversaciones, solicitudes comerciales, formulario de propuesta y asistente Gemini.
- Productor: publicaciones e inventario visible, pedidos de cuenta, publicación y edición sin guardar, reconocimiento por imagen, clasificación, plazos 15/7, fecha de Preventa, recorridos guardados y salida programada, solicitudes recibidas, clima por parada, mapas y filtros, ubicación comercial y revisión comercial con Gemini.
- Administrador: acceso, resumen, Google Analytics y eventos, usuarios, publicaciones, categorías, referencias agrícolas, reportes y vista de supervisión del productor.

Se conservaron 75 capturas nuevas, separadas por rol, además del material anterior de inicio. Las imágenes, video, ZIP y hojas de contacto permanecen locales porque contienen información de cuentas, conversaciones y ubicaciones; no se incorporan al repositorio.

## Resultados observados y límites

- El reconocimiento real de una imagen agrícola de prueba sugirió Plátano y solicitó confirmación. El formulario se descartó sin publicar.
- La orientación comercial de Gemini para una publicación en Venta directa mostró tres recomendaciones. No modificó fase, fechas, precio ni inventario.
- El formulario mostró Venta directa 15 días, Alternativos 7 días y Preventa con límite inicial de 15 días. Esto no reemplaza las pruebas SQL documentadas por separado.
- El comprador vio una parada compartida y el aviso de que trayecto e inicio/fin no estaban publicados. El recorrido privado del productor conservó sus tres paradas.
- La visita de prueba ya estaba aceptada e incorporada. No se enviaron solicitudes, propuestas, mensajes ni pedidos nuevos durante las capturas.
- Se mostraron pronósticos de Open-Meteo y métricas de Google Analytics con sus períodos y horas de consulta.
- La cuenta productora mostró un pedido de compra, no una venta nueva. No se fabricaron datos para completar capturas.
- No se midieron FPS ni se repitieron todas las combinaciones de teclado, roles y operaciones. La apertura de una interfaz no certifica su operación completa.

## Pendiente: fondo gris del mapa público

Flujo observado: catálogo → Mora del productor de prueba → perfil público → Prueba Visitas - DEMO → detalle del recorrido.

El marcador de la parada y sus datos autorizados aparecieron, pero el fondo cartográfico quedó gris. El mapa general, la zona pública aproximada y el recorrido privado sí mostraron cartografía. No se determinó la causa: podría requerir revisar encuadre, nivel de zoom, carga de teselas y sus errores, sin asumir un problema de permisos.

Se deja expresamente para una revisión posterior. No se cambiaron coordenadas, autorizaciones, SQL, GPS ni el recorrido original para disimularlo. La futura comprobación deberá reproducirlo en Android y comparar con los mapas que sí cargaron.

## Otros pendientes de validación

- Observar los avisos anticipados después de una ejecución normal del cron, cuando corresponda su fecha.
- Comprobar por separado la entrega FCM; bandeja interna y notificación push son mecanismos distintos.
- Revisar nuevamente el arranque y los flujos críticos de cualquier APK generada después de esta revisión.
- PED-01 permanece desactivado. Esta preparación de entrega no despliega ni modifica Supabase.
