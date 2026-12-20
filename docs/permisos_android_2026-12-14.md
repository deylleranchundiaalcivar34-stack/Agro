# Permisos Android · 14 de diciembre de 2026

- Seguridad reutiliza el mismo componente para todos los roles. Se separan permisos reales, GPS y preferencias internas; Analytics, biometría y compartir ubicación conservan sus autorizaciones independientes.
- El canal nativo solo consulta permisos declarados y restricciones de Android. Conserva localmente si se solicitó un permiso; no añade permisos al manifiesto.
- La lectura al regresar de Ajustes descarta respuestas antiguas. Las solicitudes ocurren por acciones explícitas; los controles se bloquean mientras se procesan.
- Ubicación centralizada para Seguridad, Mapa y Recorridos. Los accesos a ajustes distinguen permiso bloqueado y servicio GPS apagado.
- FCM revalida al volver a primer plano, respeta la revocación nativa y evita procesar registros tardíos sin autorización. No se cambió el servidor ni el esquema de Supabase.
- Cámara y fotografías usan los selectores del sistema. La preferencia interna puede impedir abrirlos; no se pide acceso general a la galería. Los errores de selección ya no atribuyen cualquier fallo a permisos.

## Comprobaciones

- Flutter 3.47.7 (workflow): análisis de archivos modificados sin incidencias. SDK local 3.50.1 conserva avisos preexistentes de Material; no se actualizaron dependencias.
- 6 pruebas de permisos/FCM, 15 de seguimiento GPS, aviso de ubicación y selección de zona pública: aprobadas (23 en total). Incluyen restricciones simuladas, solicitud explícita, GPS independiente, regreso desde Ajustes y aislamiento del consentimiento interno.
- Xiaomi Android 15, instalación sin desinstalar: solicitud nativa de ubicación y notificaciones, apertura de ficha de AGRO+ y ajustes GPS, revocación de permisos, recuperación de sesión y actualización del estado al volver.
- GPS apagado/encendido contrastado con Android; se restauró encendido. Ubicación y notificaciones se restauraron denegadas, como antes de las pruebas.
- Fotos: preferencia apagada muestra aviso; activarla abre Android Photo Picker. Se canceló sin seleccionar/subir imágenes y se restauró la preferencia apagada.

## Límites

- Restricciones de administración empresarial solo simuladas; no se alteraron políticas del teléfono.
- No se enviaron notificaciones reales ni se probaron entregas entre dispositivos. La validación física se hizo con la sesión productora; Administración se cubrió mediante el componente compartido y pruebas de widgets.
- No se capturaron fotografías nuevas. La cámara sigue usando la aplicación de cámara del sistema, sin permiso CAMERA adicional.
- Evidencia local de Seguridad: `agro_permisos_final.png` en el directorio de visualizaciones de esta sesión, fuera de Git.
