# Inicio: reorganización UI/UX, etapa 2

## Auditoría y decisiones

| Elemento anterior | Resultado |
| --- | --- |
| Encabezado institucional, campana, perfil y barra inferior | Se conservan en el shell existente; Inicio no crea otro encabezado. |
| Saludo y búsqueda | Nombre disponible y mensaje por rol; mismo ProductSearchField e historial catalogue por cuenta. |
| Asistente | Tarjeta verde compacta arriba; destino existente, sin anunciar manos libres. |
| Clima al final del Inicio del productor | Resumen arriba, junto al asistente cuando cabe; apilado en pantallas estrechas o con texto ampliado. |
| Inventario y recorridos | Botones compactos existentes; se añade Reportes hacia el destino autorizado. Publicar sigue en la barra inferior. |
| Categorías horizontales | Acceso secundario al Catálogo, donde está su selector existente. No se replica el filtro. |
| Carrusel de ocho productos | Lista vertical de hasta tres publicaciones reales, con miniatura, fase, categoría y precio/unidad del modelo existente. |
| Productores cercanos | Acceso al mapa público, sin afirmar cercanía, distancias o disponibilidad de ubicación no calculadas. |
| Resumen de actividad del catálogo | Se retira de Inicio y de su carga inicial; no representaba actividad personal. Su modelo y pruebas existentes se conservan. |
| Conversaciones | Se retira el acceso repetido; Chat permanece en la barra inferior. Pedidos, visitas y avisos conservan sus destinos. |
| Soporte | Pie discreto hacia Ayuda y soporte existente. |

## Roles, datos y navegación

- Productor: inventario, recorridos, reportes y clima de su zona pública aproximada registrada voluntariamente. Se mantienen el repositorio, caché y API meteorológica existentes.
- Comprador: pedidos y visitas; descubre publicaciones y productores. No se añade clima porque el contrato existente depende de una zona de productor; no se solicita GPS ni se publica una zona para el comprador.
- Administración: dashboard, permisos y rutas intactos. El modo de consulta de productor conserva sus restricciones e historial desactivado.
- La selección de productos usa la misma lista pública ya cargada; excluye publicaciones ocultas y orgánicas y, para el productor, sus propios productos. No introduce recomendaciones ni otro orden.
- Preventa conserva el aviso de cosecha estimada y disponibilidad futura. Las fases alternativas conservan su advertencia pública.
- Producto, asistente, ayuda y reportes usan navegación existente con protección de pulsaciones duplicadas. Regresar conserva el estado y desplazamiento de Inicio.
- El resumen meteorológico abre el detalle reutilizando el mismo modelo y pronóstico, sin otra consulta al abrir. Muestra carga, falta de zona, error, reintento y pronóstico guardado.
- La carga del catálogo se programa al activar Inicio, no en cada notificación de su modelo; evita el ciclo de reintentos al fallar. Se conserva el refresco manual y la política de frescura existente.
- Ancho centrado máximo de 760 px, alturas naturales y adaptación al texto ampliado. Se mantienen el fade global de 240 ms, movimiento reducido, feedback Material y skeleton compartido. Sin dependencias nuevas.

## Validación

161 pruebas aprobadas en 21 archivos, con una omisión preexistente. Cubren Inicio por rol, accesos, historial, filtros, publicaciones, paginación, caché, composición de navegación, administración, asistente, clima de recorridos, ubicación pública, perfil público y arranque.

Las 16 pruebas de Inicio y accesos se repitieron después del ajuste final del detalle meteorológico: todas aprobadas. Incluyen 320 px con texto al 180 %, 390 px y 1100 px, movimiento reducido, regreso sin recarga ni pérdida de scroll, vacíos, errores y pronóstico guardado sin conexión.

`flutter analyze --no-pub`: sin errores ni advertencias; quedan avisos informativos del proyecto y del SDK, incluida la deprecación general de la importación Material. `git diff --check`: sin errores de espacios.

Pendiente: revisión física en Android de proporciones, teclado real, historial, permisos/zona, retorno desde detalle y clima, y fluidez del scroll. Las pruebas usan datos simulados; no equivalen a comprobar APIs ni dispositivos físicos.

Sin cambios en Supabase, SQL, Gemini, FCM, inventario, PED-01 o reglas comerciales. Sin compilación de APK, instalación, despliegue ni push. Los cambios ajenos permanecen fuera del commit.
