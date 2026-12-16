# RF-ADM06.2 · Selector de modo y navegación

## Estado de Git

El trabajo se inició en `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`, rama `feature/products-crud`, HEAD `7dd87d3`, alineada con la referencia local de `origin/feature/products-crud`. Ya existían cambios de categorías, documentación y scripts de seguridad, migraciones anteriores, respaldos y evidencia de RF-ADM06.1. Se conservaron los cambios preexistentes. La rama y HEAD se mantuvieron hasta el cierre de la etapa.

## Estado del modo y navegación

`AuthViewModel` conserva el rol de la cuenta y almacena `AdminNavigationMode` en memoria como estado independiente. Solo un perfil administrativo confirmado para el usuario autenticado puede alternar. El selector cambia el modo y la navegación con la sesión existente. La pantalla y la API de selección de tipo de cuenta en Flutter quedan bloqueadas para administradores. Los guardias comerciales de escritura existentes conservan su comprobación del rol real.

Una sesión administrativa recién iniciada o restaurada entra en Administración. Un refresco de la misma sesión conserva el modo. El cierre de sesión, un UUID distinto o la pérdida del rol administrativo restablecen el modo. La carga de perfil descarta las respuestas que corresponden a una hidratación invalidada.

El menú de cuenta conserva la etiqueta **Administrador** bajo el nombre. En una cuenta administrativa confirmada aparecen los chips **Administrador** y **Productor** con iconos y selección visible. Seleccionar otra opción cierra el menú y navega al inicio del modo. La navegación reutiliza `AdminNavigation` y `MainNavigationView`. Las rutas incompatibles redirigen al inicio del modo vigente y `go` sustituye la ruta al alternar. Compradores y productores conservan su navegación.

En modo Productor, las pantallas existentes muestran Inicio, Comprar, Mis publicaciones, Chat, Mapa y el clima cuando hay una ubicación configurada. El menú también permite consultar perfil, pedidos, favoritos y notificaciones. Mis publicaciones usa la consulta ordinaria filtrada por UUID, con RLS y el ViewModel comercial. Los datos administrativos de usuarios, productos y categorías pertenecen al shell de Administración. Los avisos comerciales recibidos en Administración indican cómo entrar a Productor, y desde Productor pueden abrir la ruta habitual.

## Operaciones en esta etapa

| Funcionalidad | Comportamiento para la cuenta administrativa |
| --- | --- |
| Alta, edición, cantidad, precio, fotos, ocultación, eliminación y cambio de fase de productos | Publicar está deshabilitado en la barra. Mis publicaciones y el detalle se pueden consultar y muestran el límite cuando corresponde. Las rutas directas de alta y edición muestran un estado temporal sin montar los formularios. |
| Contacto y chat | Los accesos al catálogo y conversaciones se conservan. Se deshabilitan iniciar contacto y responder solicitudes, y el chat queda en consulta temporal sin envío, adjuntos, escritura de marcas de lectura ni eventos de escritura. |
| Ubicación y clima | Se reutilizan mapa y clima. Mi zona pública muestra el estado temporal al intentar abrir la edición. |
| Datos de perfil | El perfil de administración se consulta en ambos modos. Guardar datos y subir un avatar quedan deshabilitados para evitar un guardado parcial. |
| Favoritos, pedidos, seguridad y notificaciones | Se reutilizan los accesos existentes según el modo, el rol real y la sesión. Los favoritos siguen las políticas existentes por usuario y producto ajeno disponible. Las notificaciones conservan la marca de lectura existente. |

Estas restricciones son de presentación y navegación. Supabase sigue tomando las decisiones de autorización. La lectura propia y las capacidades sujetas a RLS necesitan verificación funcional con una sesión real.

## Archivos modificados

| Archivos | Motivo |
| --- | --- |
| `lib/features/auth/presentation/viewmodels/auth_viewmodel.dart` | Estado tipado, verificación del perfil, reinicio e invalidación de hidratación. |
| `lib/core/router/app_router.dart`, `lib/app.dart` | Redirecciones, rutas temporales sin formularios de escritura y avisos comerciales. |
| `lib/features/profile/presentation/widgets/account_navigation_drawer.dart`, `lib/features/main/presentation/views/main_navigation_view.dart`, `lib/features/home/presentation/views/home_view.dart` | Selector, navegación inferior y reutilización de Inicio y clima. |
| `lib/features/products/data/repositories/products_repository.dart`, `lib/features/products/presentation/views/products_catalog_view.dart`, `lib/features/products/presentation/views/product_detail_view.dart` | Lectura propia por UUID y presentación de publicaciones y catálogo sin activar escrituras pendientes. |
| `lib/features/chat/presentation/views/chat_list_view.dart`, `lib/features/chat/presentation/views/contact_requests_view.dart`, `lib/features/chat/presentation/views/chat_room_view.dart` | Reutilización de solicitudes y conversaciones en modo consulta. |
| `lib/features/profile/presentation/views/profile_data_view.dart` | Consulta del perfil sin edición para la cuenta administrativa. |
| `test/admin_producer_mode_test.dart`, `test/chat_flow_test.dart`, `test/product_read_compatibility_test.dart` | Cobertura de sesión, selector, rutas, lectura propia y chat sin escrituras. |
| `agents/implementacion_admin_etapa_06_2.md` | Registro de la etapa y verificación manual. |

## Validación automatizada

- `flutter analyze --no-pub` terminó sin incidencias.
- `flutter test --no-test-assets` terminó con **275 aprobadas, 0 fallidas y 0 omitidas**. Incluye nueve pruebas nuevas de esta etapa.

Las pruebas del selector simulan una sesión restaurada y dos administradores, un comprador y un productor. Cubren inicio por defecto, cambio en ambos sentidos, UUID y perfil, renovación, logout, pérdida de rol, carreras de hidratación, ausencia de selector en cuentas comunes, guardias de ruta, retroceso, cambio de menú y barra, reutilización de pantallas y ausencia de llamadas de escritura de rol. Los tests de lectura y chat comprueban el filtro por UUID y que la consulta del chat omita el compositor y las marcas de lectura. El clima se verificó como componente montado, sujeto a ubicación, Supabase y disponibilidad de red para mostrar datos reales.

## Guion manual y criterios de aceptación en Android

1. Iniciar sesión con un administrador y comprobar que la primera pantalla sea Administración, con Inicio, Usuarios, Productos y Categorías. Abrir el menú y comprobar que el perfil siga identificado como administrador y que el chip Administrador esté seleccionado.
2. Elegir Productor. Comprobar el cierre del menú, Inicio y la barra de Productor. Abrir Comprar, Mis publicaciones, Chat y Mapa. Revisar la tarjeta de clima y su estado sin ubicación. Probar el menú de Perfil, Favoritos y pedidos.
3. Intentar publicar, editar un producto, responder solicitudes, escribir en un chat y modificar la ubicación o los datos del perfil. Comprobar los avisos y que las acciones pendientes no intenten guardar. Verificar que la lista propia no muestre publicaciones de otro administrador.
4. Abrir enlaces internos y notificaciones comerciales en ambos modos. Confirmar que la notificación no cambie el modo por sí sola y que una ruta administrativa abierta en Productor vuelva al inicio de Productor. Desde Administración, una ruta comercial incompatible vuelve a su inicio administrativo.
5. Regresar a Administración desde el selector sin volver a ingresar datos de sesión. Usar Atrás en cada modo y verificar que no se recupere una pantalla incompatible.
6. Cerrar y volver a abrir la app con la sesión guardada. Verificar que inicia en Administración. Repetir tras logout y con una segunda cuenta de administración. Confirmar que comprador y productor carecen del selector y mantienen su navegación y operaciones habituales.

## Pendientes de RF-ADM06.3 y pruebas reales

Quedan la autorización comercial de escritura, la edición del perfil con tipo 3 y las diferencias de despliegue indicadas en RF-ADM06.1. Antes de habilitar esas acciones, verificar permisos y aislamiento con JWT reales y registros propios, ajenos y con dependencias. Esta etapa se limitó a Flutter y documentación, sin ejecutar SQL remoto ni modificar Supabase.

## Pruebas Android reportadas y corrección del inicio de sesión

Se reportaron **30 aprobadas de 30, 0 fallidas, 0 omitidas y 0 pendientes** para el guion funcional previo en Android. Durante el inicio de sesión se observó una incidencia adicional fuera de ese recuento. Una cuenta compradora o productora veía un aviso de error y a continuación accedía normalmente. El selector administrativo funcionó en el teléfono.

El origen reproducido antes del cambio fue `LoginView._submit`. Si `AuthViewModel.signIn` devolvía `false` sin error específico, mostraba «No se pudo iniciar sesion.». El formulario y el listener de Supabase podían iniciar dos cargas del perfil del mismo usuario. El contador de solicitudes incorporado en 06.2 descartaba el resultado de la primera carga, incluso cuando la llamada explícita de `signIn` la estaba esperando. Si la segunda seguía en curso, el estado era `loading` y `signIn` devolvía `false`. Cuando terminaba la segunda carga, el estado pasaba a autenticado y el router abría la interfaz correcta. El controlador de modo ya exigía un perfil administrativo confirmado. La reproducción ocurrió sin intentar cambiar el modo.

Se corrigió `lib/features/auth/presentation/viewmodels/auth_viewmodel.dart`. `_hydrateAuthenticatedUser` comparte la carga en curso del mismo UUID con el listener y el formulario. `_loadAuthenticatedProfile` conserva la comprobación que descarta respuestas obsoletas. `_invalidateProfileRequest` invalida la carga al salir o desechar el ViewModel. `signIn` confirma que la sesión y el perfil correspondan al usuario del intento. El formulario y las redirecciones conservan su tratamiento de los errores reales.

`test/auth_login_hydration_test.dart` reproduce el solapamiento con autenticación simulada y comprueba comprador, productor y administrador, cambio de modo y avisos por credenciales inválidas y error de perfil. La suite existente de RF-ADM06.2 conserva la cobertura de restauración, cambio de cuenta y descarte de hidratación tardía.

Tras la corrección, `flutter analyze --no-pub` terminó sin incidencias. La ejecución dirigida aprobó 5 de 5 pruebas. `flutter test --no-test-assets` terminó con **280 aprobadas, 0 fallidas y 0 omitidas**.

## Cierre de RF-ADM06.2

En Android se aprobaron las siete pruebas de regresión del inicio de sesión, con cero fallidas y cero pendientes. Durante las pruebas no se reprodujo el aviso incorrecto de inicio de sesión.

| Validación | Resultado de cierre |
|---|---|
| Pruebas automatizadas de Flutter | 280/280 aprobadas |
| Pruebas funcionales de Android | 30/30 aprobadas |
| Pruebas de regresión de Android | 7/7 aprobadas, 0 fallidas y 0 pendientes |
| `flutter analyze --no-pub` | Sin incidencias |

Con estos resultados, RF-ADM06.2 queda completada.
