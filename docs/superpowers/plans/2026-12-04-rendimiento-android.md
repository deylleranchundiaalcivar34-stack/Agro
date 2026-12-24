# Auditoría de rendimiento y simplificación de Agro+

**Objetivo:** medir Inicio → Catálogo, escritura y arranque en Android; eliminar movimiento decorativo y corregir espacios inseguros sin cambiar operaciones del negocio.

**Alcance autorizado:** cambios locales, ejecución en emulador y reporte. No realizar commits, push, publicación, migraciones ni envíos de formularios reales.

**Decisión:** conservar Flutter, rutas, servicios y marca; usar cambio inmediato entre módulos con estado persistente. Mantener indicadores de actividad y feedback Material. La petición del usuario prevalece sobre los patrones de animación de las skills locales.

## Trabajo y verificación

- [x] Revisar estado previo, arranque, navegación, formularios, imágenes, consultas y documentación.
- [x] Ejecutar pruebas existentes (259 pasan) y análisis base (85 avisos informativos de deprecación).
- [x] Compilar y ejecutar la versión original en modo profile; conservar APK y trazas locales en `build/performance-audit/`.
- [x] Añadir regresiones de cambio inmediato, conservación de estado, teclado y márgenes inferiores.
- [x] Simplificar arranque y movimiento decorativo; aislar actualización de reglas de contraseña.
- [x] Evitar doble cabecera/acción de publicar; conservar un único margen de sistema; ocultar navegación al escribir.
- [x] Acotar decodificación de portadas y evitar repetir las medidas del catálogo al cambiar el teclado.
- [x] Ejecutar pruebas, análisis y nueva compilación; comparar en el mismo emulador.
- [x] Comprobar gestos y tres botones, formularios, catálogo, mapa y lista de chats sin enviar formularios; límites del recorrido documentados.
- [x] Preparar auditoría con métricas, límites, prioridades pendientes y evidencia en `docs/auditoria_rendimiento_android_2026-12-04.md`.

## Criterios

No añadir esperas artificiales. No animar el cambio entre pestañas. Conservar scroll y navegación anidada. Los campos deben permanecer editables con teclado abierto y las acciones fuera de la navegación del sistema. La auditoría distingue evidencia de código, mediciones del emulador y pendientes que requieren teléfono físico o acceso autenticado específico.
