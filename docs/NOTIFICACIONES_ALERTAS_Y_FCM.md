# Notificaciones, alertas y FCM de AGRO+

## Resultado y límites

Se conserva el sistema existente: feedback inmediato en Flutter, bandeja persistente por cuenta y envío FCM autorizado por el servidor. No se creó otro bus de eventos ni se cambió SQL, inventario, pedidos, fases o PED-01. Las modificaciones de `send-push` están **solo locales**, pendientes de despliegue autorizado.

## Auditoría de mecanismos

| Evento real | Mecanismo existente | Resultado de esta revisión |
| --- | --- | --- |
| Solicitud comercial y respuesta | Bandeja, contrato de chat y FCM autorizado | Destino consultado con RLS; conserva solicitud/conversación canónica. |
| Mensajes | Realtime, bandeja y `send-push` | Filtrado por sesión en primer plano, deduplicación y navegación sin reemplazar el historial. |
| Contraoferta y pedido | Avisos transaccionales y `chat06_resolver_aviso` | Resuelve identificadores vigentes en servidor; no modifica operación ni disponibilidad. |
| Solicitud de visita y respuesta | `rec06`, bandeja y FCM | Comprueba que la solicitud siga siendo accesible antes de abrirla. |
| Propuesta de fase | Bandeja privada de fases, espejo público y envío existente | Lectura por RPC privada; evita contar dos veces el espejo; conserva fallback público si el contrato privado aún no responde. |
| Revisión comercial anticipada | Aviso persistente del motor existente | Abre el producto propio; no se conecta artificialmente a propuestas ni se añade un job push. |
| Stock bajo/agotado | Indicadores reales de Reportes | Banner determinista con cantidades y umbral recibidos. No crea notificaciones persistentes o pushes nuevos. |
| Gemini | Recomendación voluntaria | No genera eventos, hechos, alarmas, predicciones de stock ni envíos automáticos. |

La existencia de un contrato en el repositorio no demuestra por sí misma que esté desplegado o que un evento haya llegado a Firebase. En esta tarea las comprobaciones de servidor fueron locales.

## Cambios de Flutter

- `lib/core/widgets/agro_feedback.dart`: cuatro severidades, iconos y contraste comunes; una sola SnackBar activa, sin cola de avisos viejos; conserva acciones y duración. Respeta movimiento reducido y el posicionamiento de Flutter sobre el teclado. Los emisores antiguos sin severidad explícita utilizan información; se conservan las señales explícitas de error y advertencia.
- Los emisores existentes reutilizan ese componente en autenticación, productos, chat, recorridos, perfil, administración, mapas y reportes; no cambian sus operaciones.
- El diálogo de reglas administrativas muestra la confirmación dentro de su contenido: la prueba detectó que una SnackBar podía cubrir «Editar». No se cambió ninguna regla comercial.
- La bandeja deduplica filas e indicadores, muestra tipo, fecha y lectura; las propuestas privadas se marcan mediante su RPC, sin intentar actualizar sus IDs en la tabla pública.
- El marcado masivo y las respuestas asíncronas respetan el cambio de cuenta. No se reutiliza información de otra sesión.
- `notification_destination.dart` comparte la resolución entre bandeja y push: consulta el registro con la sesión actual y RLS; comprueba IDs, propiedad cuando procede, eliminación e inaccesibilidad. No acepta rutas externas del payload.
- La navegación utiliza `pushOnce`, conservando el regreso y el fade existente de 240 ms. Los payloads antiguos sin destinatario abren únicamente la bandeja propia; el acceso directo requiere `recipient_id` verificado por servidor.

## Android y privacidad

- Se mantienen los permisos y la API de registro de instalaciones del SDK FCM ya instalado (`register`, `onRegistered`, `unregister`, `onUnregistered`). No se cambió a una API antigua de tokens.
- Primer plano: se exige sesión vigente, permiso del sistema y cuenta destinataria compatible. Se deduplica por evento/mensaje; el texto nativo es genérico y el contenido comercial se consulta dentro de la sesión.
- Al cambiar de cuenta se descartan los eventos vistos de la sesión anterior, se limpia la notificación del sistema y se renueva el registro. La limpieza conserva las notificaciones de servicios en primer plano, como el seguimiento del recorrido.
- El canal `agro_updates` se crea al iniciar Android, con icono monocromático propio y visibilidad privada; se configura como canal predeterminado de FCM.
- La tabla existente identifica dispositivos por `(id_usuario, token)`. Una fila antigua tras un cierre anormal no puede reasignarse de forma segura desde el JWT de otra cuenta. Sigue pendiente comprobar en backend la exclusividad de asociación si se exige eliminar incluso avisos genéricos de cuentas anteriores en segundo plano. No se añadió una RPC que permita borrar o apropiarse de dispositivos ajenos.

## Edge Function pendiente de despliegue

`supabase/functions/send-push/handler.ts` fija `recipient_id` desde la decisión autorizada del servidor, ignorando un receptor enviado por el cliente. Conserva JWT, autorización por evento, exclusión del propio actor, reservas por dispositivo, deduplicación y reintentos.

El payload Android local añade canal, icono y visibilidad privada. El texto visible de la notificación es genérico incluso en segundo plano; los identificadores necesarios para el destino se mantienen en `data`. Estos cambios no están operativos en producción hasta desplegar esta función con autorización específica. No hay migraciones nuevas en esta entrega.

## Validación automatizada

- Dos regresiones de bandeja se reprodujeron antes del arreglo: filas repetidas y pérdida del aviso público de fase sin contrato privado disponible.
- **63 pruebas Flutter focalizadas aprobadas**: deduplicación, badge, lecturas, cuentas, filtros, destinos inaccesibles, referencias malformadas, fases, navegación, componentes, administración y reportes.
- Regresión completa final: **897 aprobadas, 3 omitidas y 8 fallidas**. Los ocho fallos también se reprodujeron en una copia aislada de HEAD, sin estos cambios: `app_motion_policy_test`, `map_loading_performance_test`, `product_alternative_channels_test`, dos casos de `product_delete_test`, `product_organic_utilization_test`, `product_read_compatibility_test` y `startup_loading_view_test`. No se declaran corregidos ni se alteraron contratos comerciales para hacerlos pasar.
- `flutter analyze`: sin errores ni advertencias; 335 avisos informativos del SDK y estilo. `flutter pub get` completado.
- `node --test test/send_push_retry_test.mjs`: transporte FCM simulado, entrega parcial, deduplicación, destinatario verificado, payload genérico y reintentos 429/503 con Retry-After.
- Dos suites SQL ejecutadas en PGlite existente: autorización, reservas por dispositivo, reintentos, idempotencia, avisos transaccionales, destinatarios y denegación a terceros. No ejecutan SQL remoto ni equivalen a una prueba real de Firebase.

## Revisión física

ADB reconoció el Xiaomi `40856178`; Android tenía `POST_NOTIFICATIONS` denegado. `flutter build apk --release --dart-define-from-file=config/funcionalidades_comerciales.json` generó una APK de 75,9 MiB con la configuración existente. SHA-256: `7AD29EBCB1048D8EAC650224B9B63EC0D18F48B86143960EC70295578217C9CB`.

Un único intento de `adb install -r` fue rechazado con **`INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match`**. Se detuvo la instalación. No se desinstaló, limpió, cambió la firma ni cerró sesión. La APK se conserva en `build/app/outputs/flutter-apk/app-release.apk`; para actualizar sin perder datos se necesita compilar con la clave original que firmó la aplicación instalada. No es un bloqueo USB ni de Play Protect.

Por este bloqueo, **la interfaz nueva no se comprobó físicamente**: siguen pendientes sus avisos, navegación y teclado en Android. No se ha declarado recepción FCM real ni medición de 60 FPS. Las comprobaciones físicas de esta entrega se limitan a conexión, versión instalada, permiso y rechazo seguro de actualización.

Para completar FCM se necesita: permiso concedido, registro vigente del dispositivo QA, despliegue autorizado de `send-push` para probar el contrato nuevo y un evento QA nuevo y reversible entre cuentas autorizadas. Comprobar primer plano, segundo plano, arranque desde notificación y cambio de cuenta. No reenviar avisos comerciales antiguos ni usar chats/pedidos existentes como generadores de pruebas.
