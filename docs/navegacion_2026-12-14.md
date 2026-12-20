# Navegación y carga · 14 de diciembre de 2026

## Causas confirmadas y correcciones

- Crear recorrido desde Mapa redirigía a `recorridos?crear=1`; Mis recorridos cargaba tres modelos y abría otro Navigator en el siguiente frame. El planificador es ahora un destino directo. Puntos frecuentes y Nuevo punto tampoco necesitan construir la lista de recorridos como pantalla intermedia. Se mantienen los enlaces anteriores y los permisos por rol.
- Los accesos GoRouter no reservaban el destino durante una navegación. `pushOnce` evita apilarlo repetidamente y libera la reserva al regresar, sin temporizadores. Recorridos aplica la misma protección a sus pantallas imperativas; inicio de ejecución se protege antes de su operación asíncrona.
- Las páginas imperativas usaban transiciones Material distintas de las rutas de cuenta, que eran instantáneas. Comparten ahora movimiento horizontal breve y opacidad (280 ms), con salida inversa y movimiento reducido. Bienvenida y transiciones propias de autenticación se conservan.
- Volver a tocar la pestaña activa restablecía su rama. Ya no reinicia navegación, cámara ni contenido.
- Se evita mostrar simultáneamente la carga inicial general y la de programaciones en Mis recorridos. Detalle de producto y perfil reutilizan el indicador de marca. Mapa mantiene la carga independiente y progresiva; no se añadieron consultas ni esperas artificiales.
- El menú de cuenta tampoco puede apilarse varias veces ni ejecutar dos destinos durante su cierre.

## Pruebas automatizadas

- 69 pruebas focalizadas aprobadas: navegación y retorno, apertura directa, pulsaciones repetidas, movimiento reducido, navegación principal, planificador, mapas, puntos frecuentes, solicitudes, catálogo, producto/chat, notificaciones y autenticación.
- Análisis estático de módulos afectados y prueba nueva sin incidencias con Flutter 3.47.7, versión del workflow.
- Una compilación profile de diagnóstico con el SDK local; sin cambios de dependencias, Supabase ni despliegues.

## Alcance de la validación

- Xiaomi: doble pulsación en Crear recorrido desde Mapa y desde Mis recorridos; una sola pantalla y un único Atrás para regresar. Flecha de regreso equivalente, panel del mapa conservado y entrada/salida de Puntos frecuentes verificadas.
- Catálogo, detalle de una publicación y formulario Publicar abiertos y cerrados sin modificar información. Planificador con mapa y acciones visibles; evidencia local `agro_nav_planner.png`, fuera de Git.
- Validación física con la sesión productora; no se cambiaron cuentas. Los flujos compartidos con comprador se cubrieron mediante las pruebas automatizadas, no con una segunda sesión física.

No se atribuyen mejoras de FPS, memoria ni latencia de red: no se midieron. Las reducciones indicadas corresponden a pantallas y cargas eliminadas del flujo, verificables en código y pruebas. Las comprobaciones físicas usan únicamente la sesión del Xiaomi, sin publicar, comprar ni modificar registros reales.
