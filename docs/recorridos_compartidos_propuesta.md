# Visitas comerciales compartidas — propuesta local

Aplicada en Agro con autorización expresa el 12 de diciembre de 2026:
`20261212194322_compartir_visitas_comerciales_privadas.sql`. Versión original registrada.

- Reutiliza ejecuciones y sus snapshots; una autorización por salida materializada.
  Las siguientes repeticiones permanecen privadas hasta autorizarlas por separado.
- Añade únicamente `private.recorridos_compartidos`: selección de puntos, etiquetas
  públicas, autorización, versión, sesión y una posición vigente. Sin historial GPS.
- El productor elige puntos, nombres públicos y horarios. No se copian nombres
  privados por defecto. Los compradores reciben solo esos puntos, horarios
  autorizados, identidad pública del productor y estado de la salida. Nunca la
  geometría, órdenes privados, referencias, IDs privados ni paradas no elegidas.
- RLS de propietario/productor sobre el almacenamiento privado; sin escritura
  directa de authenticated/anon. RPC públicas invoker y helpers privados definer
  con Auth, rol de base de datos, dueño y versión. Compradores no pueden consultar
  las tablas privadas; su RPC construye una proyección limitada a 100 salidas,
  priorizando activas y próximas programadas.
- GPS exige consentimiento separado durante una ejecución activa. Se advierte
  que puede revelar posiciones entre los puntos autorizados. Una sesión por
  ejecución, versión de autorización y token revocable rechazan envíos antiguos.
  Al reabrir la pantalla se confirma de nuevo el GPS público; el seguimiento GPS
  privado sigue siendo independiente. Una desactivación sin red no lo reactiva
  automáticamente al volver a abrir la aplicación.
- Actualizaciones con movimiento >=15 m cada >=12 s, heartbeat hasta cada 24 s
  si GPS sigue siendo reciente. El servidor limita a >=10 s y caduca la posición
  a los 35 s desde la captura como máximo. Sin ORS adicional.
- Ocultar/cerrar pantalla, segundo plano, GPS no vigente o fin/cancelación detienen
  envío y revocan sesión. Un trigger revoca el GPS al cerrar la ejecución, incluso
  si el cliente falla. Las visitas autorizadas pueden conservar estado finalizado;
  desactivar compartir toda la salida las retira también de la consulta pública.
- Realtime privado: topic `agro-recorridos-compartidos`, evento `cambio`. Solo
  UUID público, versión e invalidación; nunca coordenadas. Política SELECT por rol
  para ese topic. Suscripción no concede lectura de tablas ni envío de ubicaciones.
  Un fallo del aviso no bloquea las transacciones comerciales o de ejecución.
- Revocación inmediata en el servidor. Clientes conectados invalidan su vista al
  recibir el aviso. Sin conexión no puede garantizarse borrado instantáneo de un
  dato ya recibido: posición con TTL <=35 s, datos públicos con caché <=30 s y
  retirada al detectar error/desconexión. No se promete revocación instantánea offline.
- Accesos: productor en Programados → Compartir visitas o ejecución → Compartir;
  comprador en Mapa → Recorridos compartidos. Sin polilíneas privadas en su mapa.
- Reversión operativa: `supabase/reversion/deshabilitar_recorridos_compartidos.sql`
  revoca RPC nuevas conservando datos. No elimina ni modifica snapshots existentes.

Pruebas locales SQL y Flutter aprobadas. Verificación real adicional en producción:
`test/journey_sharing_production_rollback.sql`, con roles existentes y reversión
total de la transacción. Aprobados aislamiento, proyección comercial sin privados,
caducidad, sesión única, revocación y cierre, snapshots e invalidaciones en la
implementación real de realtime.messages. Ningún aviso de QA contiene coordenadas.
WebSocket real con clave pública anon: conexión establecida y acceso al canal
privado rechazado. La recepción autenticada de Broadcast entre clientes sigue
pendiente: la revisión automática bloqueó recuperar secretos de producción para
esa prueba por no existir autorización explícita para leerlos. No se recuperaron,
imprimieron ni guardaron claves de servidor. La prueba SQL no equivale a entrega
confirmada por un cliente WebSocket autenticado ni a una prueba entre celulares.
Huellas y cantidades conservadas: 8 recorridos, 20 paradas/cálculos y 4 puntos;
0 programaciones, 0 ejecuciones, 0 compartidos y 0 mensajes QA restantes.
Historial local/remoto conciliado. Sin emulador, compilación Android ni push.
