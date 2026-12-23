# Pulido final local de UI/UX sobre 7a8dbf2

Revisión de calidad mediante fuentes y pruebas de widgets. No es un rediseño ni
una comprobación física en Android.

## Inconsistencias reproducidas y corregidas

- Los FilterChip nativos seleccionados conservaban texto verde oscuro sobre verde.
  El tema compartido resuelve el color de texto y marca por estado: blanco al
  seleccionar, verde oscuro sin seleccionar y gris legible al deshabilitar.
  También se protege ChoiceChip seleccionado/deshabilitado. No cambia el filtrado.
- Los AppBar planos recibían automáticamente una elevación de 3 al desplazar una
  lista. Se fija elevación de scroll cero y superficie sin tinte en el tema; el
  encabezado compartido también fija ese comportamiento cuando cambia el tema local.
- El diálogo de calendario administrativo combinaba fondo verde con texto oscuro.
  Su contraste medido en widgets llegó a 1.04:1. Usa ahora una cabecera neutra del
  mismo estilo que otros diálogos, conservando título, cierre y acciones. La prueba
  exige al menos 4.5:1. No se modifican reglas ni contratos comerciales.

Las pruebas de estos casos fallaron antes de las correcciones y pasan después.
Las modificaciones de producción se limitan a AppTheme, AgroPageAppBar y los
colores/elevación del encabezado de ese diálogo.

## Navegación y rendimiento visual

Se conserva 7a823af y el fade de 240 ms con movimiento reducido. La regresión de
composición ahora prueba volver al mismo producto y abrir otro desde el perfil,
un solo shell conservado, un encabezado visible y regreso por interfaz y Android.
La captura de píxeles comprueba que las superficies no se mezclan durante entrada
ni salida; la página anterior reaparece al terminar el regreso.

Se revisaron el shell con ramas persistentes, las rutas principales, Scaffold y
encabezados compartidos. No se encontraron SlideTransition ni PageRouteBuilder
laterales en lib. No fue necesario modificar el sistema de navegación.

Catálogo y pedidos usan slivers diferidos; chat usa ListView.builder. Las tarjetas
de productos reservan altura para portada, placeholder y error. Se reutilizaron
pruebas de formularios/carga, teclado, texto ampliado, cámaras del mapa y estado al
regresar. No se demostró otro problema que justificara refactorizar listas, mapas
o reconstrucciones. No se midieron FPS ni se afirma una mejora de rendimiento físico.

## Pantallas cubiertas y validación

Inicio/navegación principal; catálogo, búsqueda y filtros; crear/editar/detalle de
producto; reconocimiento y asistente Gemini; perfil público; chat y tarjetas
comerciales/contraofertas; pedidos/notificaciones; mapas, recorridos y visitas con
mensaje editable; perfil y administración. Se revisaron las estructuras compartidas
de configuración y presentación de inventario sin cambiar sus funcionalidades.

- 238 pruebas aprobadas en 33 suites Flutter; una omitida por la bandera existente
  de inventario, que permanece desactivada. Se incluyen regresiones nuevas de
  contraste, elevación al scroll, cierre de diálogo y regreso entre productos.
- `flutter analyze --no-pub`: 0 errores, 0 advertencias, 311 avisos informativos
  (principalmente deprecaciones existentes del SDK). `git diff --check` correcto.
- Sin cambios de lógica comercial, autenticación, inventario, PED-01, privacidad,
  automatización, SQL ni funciones de Supabase. Sin paquetes nuevos.
- No se compiló APK, instaló, desplegó ni hizo push. Cambios ajenos conservados.

Pendiente físico: verificar en Android los fades y regreso con ambos botones,
contraste real, teclado/scroll, SafeArea, barras del sistema y mapas con teselas.
La estabilidad a 60 FPS requiere medición en el dispositivo; las pruebas locales
no la acreditan. Los contratos de backend pendientes de las etapas anteriores
siguen pendientes y no se activaron para esta revisión.
