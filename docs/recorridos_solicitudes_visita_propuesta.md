# Solicitudes de visita comercial — activadas en Agro

Migración aprobada: `20261212214931_solicitudes_visita_comercial.sql`. Supabase asignó la versión `20261212221824`; se concilió renombrando el archivo local a `20261212221824_solicitudes_visita_comercial.sql`, con el SQL intacto. No se modificó manualmente el historial remoto ni se volvió a ejecutar la migración.

- Tabla `solicitudes_visita`: lectura RLS exclusiva de comprador y productor participantes; escritura solo mediante RPC con validación de rol, estado, versión y horario futuro.
- Envío desde una salida compartida vigente. Solo se transmite el punto comercial que el comprador selecciona expresamente; no sus puntos frecuentes ni otros clientes del productor.
- Estados: pendiente, alternativa, aceptada, rechazada y cancelada. Solo la contraparte acepta/rechaza o propone otro horario. Cancelar una visita incorporada retira atómicamente su parada de la plantilla, conserva el orden e invalida su cálculo. Las ejecuciones ya generadas conservan su snapshot; el productor recibe el aviso y debe revisar las salidas que ya estén en marcha.
- Vínculo opcional de la parada con la solicitud, validado por trigger. Incorporación atómica e idempotente, hasta 12 puntos, exclusivamente en borradores propios. Se invalida el cálculo anterior; «Incorporar y recalcular» abre el planificador y solicita ORS una sola vez. Guardar conserva el cálculo resultante. No cambia snapshots, ejecuciones ni programaciones ya generadas.
- Horario acordado almacenado en UTC y presentado en Ecuador continental. Las llegadas del planificador siguen siendo estimaciones: el productor debe revisar su compatibilidad con lo acordado.
- Avisos persistentes por transición y Broadcast privado por usuario, sin coordenadas en mensajes Realtime. La vista refresca al reconectar o volver al primer plano y libera su canal al salir.
- `send-push` agrega `visit_request`, valida el actor con una RPC exclusiva del servidor y reutiliza reservas/reintentos por dispositivo. El payload identifica la solicitud exacta para abrirla desde primer plano, segundo plano o arranque cerrado mediante el manejador existente.

La migración amplía `rec01_guardar_borrador` para conservar el vínculo durante edición/reordenamiento y permite el nuevo evento en `chat05_reservar_dispositivo_v2`, manteniendo los contratos anteriores. No elimina registros ni altera stock, pedidos o geometrías históricas.

Activación: migración aplicada y `send-push` v15 desplegada con `verify_jwt=true`. Se verificó que su fuente coincide con la versión local aprobada. Reversión operativa: `supabase/reversion/deshabilitar_solicitudes_visita.sql` y restaurar `send-push` v14 desde el commit `460f522`, cuya fuente se comparó con la versión remota antes de reemplazarla. No se borran solicitudes ni paradas. La deshabilitación no revoca la consulta RLS de registros históricos.

Pruebas locales: PGlite para estados, RLS, duplicados, atomicidad, orden, invalidación, snapshots, avisos, canales y permisos de push; Flutter para modelo, ViewModel, widgets y navegación; Edge Function con transporte FCM simulado. Pendiente validación real de Realtime y push después de activar el servidor.

Resultado: SQL y simulaciones FCM aprobados; 32 pruebas Flutter aprobadas, con las seis nuevas repetidas tras los ajustes finales; análisis focalizado sin incidencias con Flutter 3.47.7 (versión del workflow). Se aisló temporalmente la caché de paquetes para evitar mezclar los dos SDK locales y se restauró al terminar. Sin emulación ni compilación Android.

Validación remota: `test/visit_requests_production_rollback.sql` pasó en Agro con los roles reales, incluyendo RLS entre compradores/productores, canales Realtime privados, estados, alternativas, duplicados, incorporación/reordenamiento/cancelación e invariancia de snapshots. Reservas, confirmación y deduplicación funcionan para `visit_request` y para `message`, `contact_request`, `contact_response`, `negotiation` y `purchase`. Todas las escrituras se revirtieron mediante `ROLLBACK`; no se invocó FCM ni se leyeron secretos. La función HTTP rechazó una petición sin credenciales con 401.

Los conteos y huellas de usuarios, productos, puntos frecuentes, recorridos, paradas, programaciones, ejecuciones y avisos anteriores permanecieron iguales. Cero solicitudes, eventos y Broadcast de QA persistentes. Evidencia: `supabase/conciliacion/verificacion_solicitudes_visita.json`.

Advisors: los avisos sobre `rec06_crear`/`rec06_responder` ejecutables como SECURITY DEFINER se revisaron como intencionales: validan sesión, rol, participación, estado y versión; `search_path` vacío y acceso anónimo revocado. `private.rec06_eventos` tiene RLS sin políticas y sin concesiones a clientes, deliberadamente accesible solo por funciones de servidor autorizadas. No se ampliaron permisos para silenciar avisos.

La revisión automática rechazó reescribir el identificador del historial remoto por su riesgo para futuras conciliaciones; se resolvió conservando el registro de Supabase y renombrando exclusivamente el archivo local. Pruebas físicas pendientes: `docs/pruebas_visitas_dispositivos.md`.
