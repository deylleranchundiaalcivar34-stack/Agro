# Recuperacion de calculate-route

Original remoto: version 8, verify_jwt=true. Guardado antes del refuerzo, sin credenciales. Para revertir ante un incidente autorizado: redesplegar index.ts de esta carpeta como calculate-route, manteniendo verify_jwt=true; despues ejecutar ../deshabilitar_cuota_ors.sql. Se conservan tabla, contadores e historial. La version antigua no tiene los nuevos controles: su restauracion debe ser temporal.

La cuota privada es atomica por usuario: 10 llamadas por ventana de un minuto desde su inicio y 100 por dia UTC. Los intentos que llegan a ORS consumen cuota aunque el proveedor falle; entradas invalidas o sesiones rechazadas no la consumen. Se bloquea el proveedor si no se puede verificar Auth o la cuota. Cada usuario ocupa una fila y no se almacenan coordenadas, claves ni payloads; la referencia al usuario se elimina por cascada solo si se elimina la cuenta Auth.

La identidad procede de /auth/v1/user y el RPC solo admite service_role. La tabla tiene RLS sin politicas publicas ni grants directos para clientes o service_role. El contrato origin/destination y la respuesta points/distanceMeters/durationSeconds se conservan. Se mantienen el perfil driving-car y el maximo previo de geometria. El consentimiento de ubicacion y el acceso a GPS siguen bajo los controles actuales de Flutter; la funcion no consulta ubicaciones privadas de productores.

ORS_API_KEY se obtiene exclusivamente de Deno.env. No se copiaron secretos a Flutter, Git ni SQL. Las futuras rutas con paradas requeriran un contrato y presupuesto revisados; no se implementaron en esta tarea.

Pruebas: Edge con Auth/ORS simulados, cuotas y errores; SQL en PGlite con limites, aislamiento, permisos y reversion sin borrado; siete pruebas Flutter del repositorio y panel. No se consumio la cuota real de ORS ni se abrio un emulador. La cuota distribuida usa bloqueo de fila PostgreSQL; el test local verifica multiples solicitudes, sin simular una infraestructura de multiples regiones.
