# Auditoría local de navegación y UI/UX

## Causas y correcciones

- El perfil público se abría en el navegador raíz, mientras que el detalle del
  producto pertenecía al navegador de la rama Catálogo. Al apilar desde el perfil
  otro detalle, GoRouter intentaba apilar nuevamente el mismo StatefulShellRoute.
  La reproducción con widgets produjo la aserción de claves de página duplicadas
  (`!keyReservation.contains(key)`). No era solamente un problema de colores.
- `app_router.dart` asigna explícitamente el navegador raíz a crear, detalle y
  editar producto. El catálogo permanece montado en su rama, conservando su estado.
  Las conversaciones también usan la raíz y el modo `standalone` ya existente de
  ChatRoomView, con su encabezado y acceso al contacto, evitando el mismo conflicto
  al abrir un chat desde un detalle o una pantalla exterior al shell.
- El fade compartido hacía transparente la pantalla completa, permitiendo que se
  mezclaran los encabezados y contenidos anterior/nuevo durante la animación.
  `navigation.dart` mantiene una superficie opaca del tema bajo el contenido que
  se desvanece. Conserva 240 ms y movimiento reducido. La regresión por píxeles
  falla sin esta corrección y pasa con ella.
- Inventario podía abrir su Scaffold dentro de la rama del catálogo y conservar
  otro encabezado visible. Ahora se abre en la raíz. La pantalla comercial también
  selecciona la raíz al abrirse desde su bottom sheet; no se activa esa función.
- Las aperturas imperativas de inventario y detalle administrativo usan
  `AgroPageRoute`, garantizando la misma duración y movimiento reducido.

## Alcance revisado

Revisión de composición y rutas de Inicio/Catálogo, productos, perfil público,
recorridos/mapa, chat y propuestas, publicación/reconocimiento, edición, pedidos,
perfil/configuración y superficies de administrador/productor/comprador.
El reconocimiento se presenta dentro del formulario: no añade una ruta propia.
Solicitudes conserva su encabezado del shell; no se cambia su composición.

El tema global, AgroPageAppBar y ProductScaffold ya comparten colores, tipografía,
botones y formas compactas. Se revisaron navegación inferior, SafeArea, teclado,
diálogos, bottom sheets y estados de carga/error/vacío con las pruebas existentes.
No se encontraron SlideTransition ni PageRouteBuilder laterales en `lib`.
No se rediseñaron pantallas ni se cambiaron servicios, permisos o lógica comercial.

## Validación

- 158 pruebas aprobadas en 25 suites; una omitida por inventario desactivado en la
  configuración predeterminada. Esa prueba se ejecutó por separado y aprobó con
  `--dart-define=AGRO_INVENTORY_ENABLED=true`, únicamente en el proceso de pruebas,
  con HTTP simulado y el diario en memoria existente. Total: 159 casos aprobados.
- Nuevas regresiones: propiedad del navegador raíz; Catálogo → Detalle → Perfil →
  Otro detalle → Chat → regreso por router y botón Android, un solo shell y AppBar;
  superficie del fade a mitad de animación; inventario desde navegador anidado con
  un solo encabezado y regreso a su origen.
- Se reutilizaron pruebas de roles, desplazamiento, teclado, texto ampliado,
  movimiento reducido, borradores, productos inaccesibles, recorridos compartidos,
  paneles del mapa, chat, contraofertas, notificaciones y perfiles administrativos.
- `flutter analyze --no-pub`: cero errores, cero advertencias, 308 diagnósticos
  informativos. `git diff --check`: correcto.
- No se compiló ni instaló APK, no se desplegó Supabase, no se activó PED-01 y no
  se hizo push. Los cambios ajenos quedaron fuera del commit.

## Pendiente físico

Los resultados anteriores proceden de análisis y widgets, no de una revisión
física de esta versión. Revisar posteriormente en Android el flujo completo
Catálogo → Detalle → Perfil → Otro producto y regreso con ambos botones, el fade
de entrada/salida, Perfil → Recorrido → Mapa, chat y sus hojas comerciales cuando
estén autorizadas, teclado en publicación/edición y cambio de roles permitido.
Confirmar ausencia de destellos, encabezados dobles y pérdida de filtros o scroll.
Las funciones que requieren backend siguen dependiendo de su despliegue autorizado.
