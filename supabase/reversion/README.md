# Recuperación de avisos — 2026-12-09

Aplicadas únicamente las migraciones 20261210001317 y 20261210001320; send-push v14 activa con verify_jwt=true. No se sustituyeron RPC comerciales ni funciones de inventario. Los datos previos de once tablas se compararon por conteo y huella, sin diferencias.

## Reversión manual, solo ante incidente y con autorización

1. Redesplegar send-push usando index.ts y deno.json de send-push_v13/, con verify_jwt=true. Son los archivos recuperados del despliegue remoto anterior, sin credenciales.
2. Ejecutar deshabilitar_avisos_v2.sql: desactiva el trigger nuevo y revoca los accesos de las RPC nuevas. No elimina sus objetos, datos ni el historial de migraciones. La tabla de entregas queda protegida por RLS y sin acceso directo de los clientes.
3. Mantener las versiones registradas; no volver a ejecutar las migraciones CREATE. La versión anterior tiene el defecto de marcar avisos anticipadamente y no admite pushes comerciales; su restauración es una medida temporal de recuperación.

La reversión SQL se probó en PGlite con ambas migraciones instaladas: trigger desactivado y registros de avisos intactos. El original de la función sigue versionado. Para restaurar v14 después de una reversión se deben reponer explícitamente los grants previstos y habilitar el trigger; no repetir las migraciones completas.

## Activación local

config/funcionalidades_comerciales.json activa Chat unificado, COMP-01 y NEG-01. Mantiene desactivado el contrato comercial legado para no ejecutar ambos flujos. Los valores por defecto del código se conservan para compatibilidad.

En una próxima ejecución de desarrollo se puede utilizar:

~~~text
flutter run --dart-define-from-file=config/funcionalidades_comerciales.json
~~~

No se ejecutó ese comando en esta tarea. Las pruebas de los contratos nuevos usaron esa configuración; las pruebas antiguas, sus valores legados. Cuatro simulaciones antiguas fallaban al forzarlas con Chat unificado y pasaron con su configuración correspondiente, sin modificar la lógica de la aplicación.

## Alcance comprobado y límites

FCM solo se registra como aceptado después de una respuesta exitosa; las reservas y hashes se mantienen por dispositivo. Un dispositivo aceptado no se vuelve a enviar al reintentar la misma referencia. Hay hasta tres intentos por invocación, con timeout, espera exponencial, jitter y respeto de Retry-After. Una espera superior a 20 segundos o fallos agotados devuelven 503 y permiten reintentar mediante una nueva invocación; no se incorporó una cola programada permanente.

La aceptación de FCM no certifica la entrega en el celular. Una desconexión posterior a la aceptación puede dejar resultado incierto; la etiqueta estable de Android reduce la repetición visible, pero no se promete entrega exactamente una vez. Los marcadores globales históricos se respetan y no se reenvían automáticamente avisos cuyo resultado anterior no puede conocerse.

Pendiente manual: recepción y apertura del destino en teléfonos reales con app abierta, en segundo plano y cerrada; permisos de notificación y conectividad intermitente. No se abrieron emuladores ni se enviaron mensajes de prueba a usuarios reales.
