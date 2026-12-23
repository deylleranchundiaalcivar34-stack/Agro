# Auditoría UI/UX previa a la siguiente APK

Revisión sobre `0efbd18`. Inspección estática y pruebas Flutter; no revisión física de todas las pantallas. Se conservan los cambios ajenos, las reglas comerciales y la arquitectura.

## Módulos y componentes revisados

| Ámbito | Componentes y observaciones |
| --- | --- |
| Inicio, roles y menús | `MainNavigationView`, `AdminNavigation`, `AccountNavigationDrawer`, `AppTheme`, `AgroIcons` y `AgroUi`: ya comparten iconos, áreas táctiles y escala de espacios. |
| Catálogo, crear/editar y detalle | `ProductScaffold`, `AgroPageAppBar`, `AgroSelectField`, `AgroPanel`, campos de cantidad y estilos del producto. Se conserva el tratamiento del teclado y de borradores. |
| Perfil público, productos y recorridos | AppBar común, navegación por ID, paneles, mapas autorizados y transiciones existentes. No se agrega otro Scaffold contenedor ni otra ruta. |
| Chat, propuestas, contraofertas y pedidos | Cabecera controlada por el shell, formularios comerciales desplazables, SafeArea, ajustes por teclado y acciones existentes. No se modifican precios ni validaciones comerciales. |
| Asistente | Se conserva la interfaz simplificada de `b2f73a5`, sin manos libres. No se cambia Gemini ni su contrato. |
| Mapas, ubicación, recorridos y visitas | Las cinco implementaciones usan `AgroMapTiles`, directa o mediante `MapPointPicker`. Solo hay un `TileLayer` definido, dentro de la capa compartida. Se conserva íntegro `0efbd18`. |
| Inventario y fases | Se revisan las envolturas y navegación de productos; no se modifican saldos, transiciones o reglas. |
| Reportes y administración | `ProfileSubpage`, `AdminChartCard`, selectores, tarjetas y navegación por rol. Se conservan permisos y exportación. |
| Notificaciones, perfil y configuración | AppBar y subpágina comunes, filtros, `AgroFeedback`, consentimiento y estados de marca. |

Se mantienen los estilos especializados `ProductScaffold` y `JourneyDesign`: reutilizan el tema base y responden a necesidades del módulo. No se reemplazan por otro sistema de diseño. Una revisión estática no certifica ausencia de todos los defectos visuales en estas pantallas.

## Defectos reproducidos y corregidos

1. **Progreso falso con movimiento reducido o módulo oculto.** `AgroBrandProgress` pasaba `value: .5`, comunicando 50 % sin medición. Se mantiene un indicador indeterminado y se silencia su animación con `TickerMode`. Respeta también el TickerMode del padre, conserva la marca, la etiqueta y el tamaño reservado. Afecta favorablemente las cargas compartidas de inicio y módulos.
2. **Contraste del error de consentimiento.** El texto conservaba blanco explícito del antiguo fondo de SnackBar; el componente compartido usa ahora fondo claro de error. Se elimina únicamente ese color para heredar el contraste correcto de `AgroFeedback`. No cambia la elección voluntaria, su persistencia ni la activación de Analytics.

Las dos pruebas fallaron antes del arreglo. No se generalizó el cambio a textos blancos legítimos sobre círculos verdes ni a botones o tarjetas que ya eran legibles.

## Navegación

Se conservan `pushOnce`, `AgroPageRoute`, el fade de 240 ms y la superficie opaca de cada ruta; movimiento reducido mantiene la transición inmediata. No se encontró un defecto nuevo reproducible de stack que requiera cambiar rutas. La regresión verifica navegación y regreso, filtros y composición sin otro shell; esto no equivale a comprobar todas las animaciones en un Android físico.

## Validación y límites

`flutter analyze` termina sin errores ni advertencias, con 342 avisos informativos existentes de SDK/estilo. **144 pruebas focalizadas aprobadas en 23 archivos** abarcan los dos arreglos, componentes, consentimiento, roles, navegación, formularios, teclado, perfiles, chat, reportes, notificaciones y mapas. Se reutilizan las pruebas existentes y solo se añaden aserciones para los dos defectos corregidos.

No se ejecutan SQL, llamadas Gemini/FCM reales, despliegues, compilaciones APK ni instalaciones. No se cambian paquetes. La APK compilada en la etapa anterior no contiene estos dos ajustes.

## Recorridos físicos pendientes

- Android con movimiento reducido → Inicio/Catálogo/Reportes → actualizar y observar la carga: sin animación continua ni anuncio de 50 %.
- Inicio → consentimiento pendiente o Perfil → Seguridad → Estadísticas: revisar márgenes, botones y texto grande. No forzar fallos de almacenamiento en el teléfono; el contraste del error se cubre con almacenamiento simulado en la prueba.
- Catálogo → Producto → Perfil público → Recorrido → Atrás; repetir Perfil → Producto → Atrás y comprobar posición/filtros.
- Chat → Propuestas comerciales → Contraofertar → abrir teclado → Atrás, sin enviar. Productor → Publicar/Editar → teclado → regresar conservando datos.
- Productor → Recorridos → Solicitudes; Reportes → inventario/detalle; Notificaciones → contenido → Atrás. Revisar especialmente encabezados, barras Android y SafeArea.
- Comprador/productor → Mapa; Perfil público → zona; Recorridos → mapa: primer dibujo sin gestos, reintento de red, cámara al volver y marcadores autorizados. La instalación anterior de la corrección de mapas quedó bloqueada por Xiaomi, por lo que esta revisión física sigue pendiente.

No se certifican 60 FPS ni ausencia absoluta de desbordamientos sin una nueva revisión física.
