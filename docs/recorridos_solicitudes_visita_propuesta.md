# Solicitudes de visita comercial — pendiente de aprobación

Migración: `20261212214931_solicitudes_visita_comercial.sql`.

- Tabla `solicitudes_visita`: lectura RLS exclusiva de comprador y productor participantes; escritura solo mediante RPC con validación de rol, estado, versión y horario futuro.
- Envío desde una salida compartida vigente. Solo se transmite el punto comercial que el comprador selecciona expresamente; no sus puntos frecuentes ni otros clientes del productor.
- Estados: pendiente, alternativa, aceptada, rechazada y cancelada. Solo la contraparte acepta/rechaza o propone otro horario. Cancelar una visita incorporada retira atómicamente su parada de la plantilla, conserva el orden e invalida su cálculo. Las ejecuciones ya generadas conservan su snapshot; el productor recibe el aviso y debe revisar las salidas que ya estén en marcha.
- Vínculo opcional de la parada con la solicitud, validado por trigger. Incorporación atómica e idempotente, hasta 12 puntos, exclusivamente en borradores propios. Se invalida el cálculo anterior; «Incorporar y recalcular» abre el planificador y solicita ORS una sola vez. Guardar conserva el cálculo resultante. No cambia snapshots, ejecuciones ni programaciones ya generadas.
- Horario acordado almacenado en UTC y presentado en Ecuador continental. Las llegadas del planificador siguen siendo estimaciones: el productor debe revisar su compatibilidad con lo acordado.
- Avisos persistentes por transición y Broadcast privado por usuario, sin coordenadas en mensajes Realtime. La vista refresca al reconectar o volver al primer plano y libera su canal al salir.
- `send-push` agrega `visit_request`, valida el actor con una RPC exclusiva del servidor y reutiliza reservas/reintentos por dispositivo. El payload identifica la solicitud exacta para abrirla desde primer plano, segundo plano o arranque cerrado mediante el manejador existente.

La migración amplía `rec01_guardar_borrador` para conservar el vínculo durante edición/reordenamiento y permite el nuevo evento en `chat05_reservar_dispositivo_v2`, manteniendo los contratos anteriores. No elimina registros ni altera stock, pedidos o geometrías históricas.

Activación pendiente: aprobar/aplicar la migración y desplegar `send-push`. Mientras tanto la interfaz muestra la falta de habilitación. Reversión operativa: `supabase/reversion/deshabilitar_solicitudes_visita.sql` y restaurar la versión previa de `send-push` desde Git. No se borran solicitudes ni paradas. La deshabilitación no revoca la consulta RLS de registros históricos.

Pruebas locales: PGlite para estados, RLS, duplicados, atomicidad, orden, invalidación, snapshots, avisos, canales y permisos de push; Flutter para modelo, ViewModel, widgets y navegación; Edge Function con transporte FCM simulado. Pendiente validación real de Realtime y push después de activar el servidor.

Resultado: SQL y simulaciones FCM aprobados; 32 pruebas Flutter aprobadas, con las seis nuevas repetidas tras los ajustes finales; análisis focalizado sin incidencias con Flutter 3.47.7 (versión del workflow). Se aisló temporalmente la caché de paquetes para evitar mezclar los dos SDK locales y se restauró al terminar. Sin emulación ni compilación Android.
