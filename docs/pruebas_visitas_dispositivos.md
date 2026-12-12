# Visitas comerciales: comprobación en dos dispositivos

Servidor activo: Agro, migración `20261212221824`, `send-push` v15. Usar la aplicación que incluya el commit `f1d50b8` o posterior. No hacen falta claves del servidor, nuevas cuentas ni cambios de permisos administrativos.

Usar comprador y productor existentes y una visita comercial realmente acordada, para evitar registros ficticios persistentes. Los horarios se muestran en Ecuador continental. Anotar dispositivo/versión de Android, hora y resultado; no adjuntar contraseñas, tokens, claves ni coordenadas privadas a los reportes.

## Realtime y flujo

- [ ] El productor comparte una salida programada o activa. El comprador entra en Mapa → Recorridos compartidos → Solicitar visita comercial y selecciona expresamente su punto comercial, nombre y horario.
- [ ] Con Solicitudes de visita abierta en ambos equipos, la nueva solicitud aparece al productor sin actualizar manualmente. Solo se ven los datos de esa visita.
- [ ] El productor propone otro horario; el comprador lo recibe automáticamente. El proponente no puede aceptar su propia propuesta. La contraparte acepta y ambos ven el mismo horario/estado.
- [ ] Probar rechazo y cancelación cuando corresponda a una visita real. Un estado terminal no permite aceptar después; una pantalla antigua debe pedir actualizar, sin sobrescribir respuestas recientes.
- [ ] El productor incorpora una visita aceptada a un borrador: aparece una sola parada, conserva el orden y se recalcula mediante ORS. Guardar, salir y abrir conserva la información.
- [ ] Al cancelar una visita incorporada se retira de la plantilla y queda pendiente recalcular. Las salidas ya generadas conservan su snapshot; el productor debe revisar las que ya estén en marcha.
- [ ] Desconectar internet temporalmente: la operación no debe aparentar confirmación ni duplicarse al reintentar. Al recuperar conexión o volver del segundo plano, comprobar el estado actualizado.
- [ ] Con otra cuenta, comprobar que la solicitud y sus coordenadas no aparecen. El mapa compartido no debe mostrar puntos privados adicionales.

## FCM y navegación

Activar Notificaciones tanto en Seguridad de AGRO+ como en Android. Mantener la sesión iniciada. Para cada cambio, el aviso corresponde a la contraparte, no al emisor.

- [ ] App abierta: aparece el aviso; pulsarlo abre la solicitud exacta.
- [ ] App en segundo plano: llega la notificación del sistema; pulsarla abre esa solicitud.
- [ ] App cerrada desde recientes: pulsar el aviso inicia AGRO+ y abre la solicitud después de recuperar la sesión. No usar «Forzar detención»: Android puede bloquear FCM hasta abrir manualmente la app.
- [ ] Alternativa, aceptación, rechazo y cancelación generan el aviso correcto, sin duplicados al repetir una acción o reconectar.
- [ ] Con Notificaciones desactivada, no aparece push; el estado y el aviso de la bandeja interna permanecen disponibles según los permisos existentes.
- [ ] Regresión: un mensaje abre su conversación exacta; las notificaciones de solicitudes de producto, negociaciones y compras mantienen sus destinos anteriores.

La aceptación del mensaje por FCM no demuestra recepción o lectura en el teléfono. La entrega física, la navegación en los tres estados y el comportamiento con ahorro de batería quedan pendientes de esta comprobación. Los reintentos del servidor y la autorización SQL ya se probaron sin enviar push reales ni acceder a secretos.
