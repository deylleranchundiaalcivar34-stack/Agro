# Refinamiento de gestión de productos

- Inventario: márgenes de 16 px, saldo disponible destacado, reservado secundario y desplegable sin bordes duplicados.
- Historial: tarjetas con borde/radio de Agro+, separación uniforme y estado de expansión conservado por movimiento.
- Ventas externas: separación entre campos, nombre con jerarquía, observación multilínea y canal mediante el selector inferior compartido de Agro+.
- Pedidos: tarjetas y búsqueda unificadas, vacío explicativo, carga de paginación de marca y actualización deshabilitada durante una consulta.
- Navegación: historial, pedidos y conversación reutilizan las rutas protegidas contra pulsaciones repetidas y la transición común. No se cambian reglas comerciales, saldos ni permisos.

## Validación

Análisis completo sin errores ni advertencias (205 avisos informativos preexistentes).
78 pruebas focalizadas aprobadas: inventario, recuperación, historial, ventas externas
con teclado y ancho de 320 px, pedidos, edición, publicación/autocompletado y navegación.
Gemini v8 y Recorridos no se modificaron.

APK debug generado con SUPABASE_URL y SUPABASE_ANON_KEY públicas mediante
dart-define-from-file temporal, sin cargar .env ni claves privadas. Sin dependencias nuevas.
El teléfono rechazó la instalación con INSTALL_FAILED_USER_RESTRICTED; el usuario indicó
omitirla. La versión nueva no está instalada y su validación física queda pendiente.
Se conserva la instalación anterior. No se registraron ventas, movimientos ni pedidos reales.
Sin cambios en Supabase ni push. Cambios locales ajenos conservados.
