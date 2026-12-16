# Integración de origin/main — 24 de noviembre de 2026

Estado inicial: feature/products-crud en a4614fa, MERGE_HEAD 31831972fd36b382847cebb02a27930108d41fc2. La rama backup/products-crud-20261124 apunta a a4614fa; se observaron tres stashes y no se modificaron. Los archivos generados de macOS y Windows ya tenían modificaciones sin preparar.

## Decisiones de conflictos

- product_service.dart: se conserva la regla de no editar fase ni propietario mediante PATCH.
- products_viewmodel.dart: se conservan la eliminación definitiva protegida y el registro de interés.
- product_create_view.dart: se conserva la selección de fase inicial y se incorpora la cabecera compartida.
- product_edit_view.dart: se conserva la restricción de visibilidad para productos orgánicos y la cabecera compartida de main.
- product_scaffold.dart: se conserva el componente común y el estilo de main.
- product_detail_view.dart: se combinan la galería, favoritos, datos públicos y solicitudes de main con las transiciones, recomendaciones, interés y eliminación protegida de productos. El contacto conserva la nueva interfaz de solicitudes.
- Las cinco pruebas en conflicto se recuperaron; también se restauraron las otras pruebas eliminadas por main para evaluar su aplicabilidad.
- products_repository.dart: se restaura el registro de interés retirado en la fusión automática. No se reincorpora el catálogo de ofertas orgánicas revertido.

## Migraciones

Las ocho migraciones de productos existentes en HEAD permanecen en el resultado, junto con las ocho migraciones nuevas de main. La comparación de ramas muestra que main no contiene las de productos, pero el merge las conservó; no se renombró ni eliminó ninguna. Hay versiones cortas duplicadas 20261106 y 20261112, y nombres de longitud distinta a los identificadores de 14 dígitos. Antes de desplegar hay que comparar versiones, orden, dependencias y contenido contra supabase_migrations.schema_migrations y la configuración real; no se puede deducir el historial desplegado de Git. No se ejecutó SQL.

## Validación pendiente

La integración necesita completar flutter analyze y flutter test y revisar sus resultados, así como validar el recorrido real de solicitudes, notificaciones, fases y controles en teléfono y las políticas y migraciones desplegadas en Supabase. No se ha hecho commit, push ni recuperación del stash.

## Ajuste del contacto y validación posterior

Se compararon clima, autenticación, mapas, chat y notificaciones con 3183197 sin diferencias. El detalle mantiene las condiciones y el formulario de contacto de main; se retiraron el botón, formulario y escritura anteriores de interés. Las pruebas de contacto se adaptaron para comprobar la solicitud y el cierre de su formulario. La prueba de MFA se eliminó del resultado porque main retiró la ruta y el flujo que examinaba; no se modificó autenticación.

El sandbox impedía escribir los bloqueos del SDK de Flutter; Dart informó además acceso denegado al crear su configuración en AppData. Con acceso autorizado fuera del sandbox, flutter analyze --no-pub terminó sin incidencias. Las cuatro pruebas dirigidas de contacto, recomendaciones y UTF-8 terminaron con 35 casos aprobados. Se corrigió un error real en la confirmación de fase: setState devolvía un Future; se conservó el aviso de éxito. Los test de detalle reciben consultas públicas simuladas, sin alterar las consultas predeterminadas.

La suite completa anterior a las últimas correcciones terminó con 221 casos aprobados y 10 fallos: cuatro de navegación antigua, dos de detalle orgánico sin los servicios públicos simulados, uno de transición de fase, uno de codificación que prohibía acentos, uno de tarjeta sin el proveedor de autenticación y uno por desbordamiento de 71 píxeles en el detalle con texto ampliado. Las pruebas dirigidas posteriores confirmaron las correcciones de fase, orgánicos y codificación, pero la prueba de pantalla pequeña sigue fallando. La suite completa debe repetirse tras los cambios y aún hay que adaptar las pruebas de navegación y de tarjeta al diseño y proveedores de main, sin modificar esos módulos. Los logs reflejan la ejecución anterior, no la última versión de los archivos.

No se ejecutó SQL. Sigue pendiente verificar migraciones, RLS y RPC en el entorno desplegado, y probar clima, solicitudes, chat, notificaciones y productos en teléfono.

## Ajuste de seis pruebas de integracion

- Main en 3183197 usa NeverScrollableScrollPhysics y mantiene visible la barra en destinos principales. Las cuatro pruebas de navegacion verifican esos comportamientos, el cambio mediante pestanas y la conservacion del desplazamiento entre ramas. No se modifico la implementacion de navegacion.
- El desbordamiento de 71 pixeles ocurria en la fila de estado de _OwnerActions, en el detalle del producto. Expanded permite ajustar el texto en el ancho disponible. La prueba conserva el control de desbordamiento y comprueba el texto de estado.
- ProductCard requiere AuthViewModel y FavoritesViewModel; ambos se inyectan en la raiz real de la aplicacion. La prueba aislada ahora usa ambos proveedores, una publicacion de otro productor y comprueba el boton de favoritos, fase, cantidad, unidad, fecha y ausencia de desbordamiento en varios tamanos y escalas.
- Las tres suites afectadas y product_initial_phase_test.dart pasaron juntas: 44 casos, incluidas las fases Preventa y Venta directa. Los clientes y respuestas de base de datos de estas pruebas son simulados.
- No hay diferencias frente a 3183197 en los modulos de navegacion, chat, favoritos, clima, mapas, autenticacion y notificaciones. No se encontraron referencias a ofertas organicas para compradores en lib ni en migraciones.

La suite completa flutter test --no-pub --reporter expanded termino con 231 pruebas aprobadas. Los resultados automatizados no verifican el comportamiento desplegado en Supabase ni en el telefono.
flutter analyze --no-pub: sin incidencias. git diff --cached --check y git diff --check: sin errores. La validacion genero el directorio no versionado android/.kotlin/, que se deja sin preparar.

## Recuperacion selectiva del respaldo 20261124

- Punto de partida: feature/products-crud en 70b16f5, con main 3183197 integrado. Stash inspeccionado: 73e05b0001a48a143c9845d8a7922974b52010a0; su base es a4614fa. Los tres stashes y las dos ramas de respaldo se conservaron.
- Se integraron los diagnosticos seguros de lectura privada y catalogo, y el reintento para unidad_medida ausente. Solo se retira la columna opcional identificada por 42703; filtros, relaciones y demas errores se mantienen. Los mensajes remotos se limitan a texto permitido y codigo, sin imprimir cuerpo ni datos privados.
- Se reservo una franja propia al boton Publicar para mantener accesible Reintentar. Se integraron los dos casos de fallo privado en movil y la prueba product_read_compatibility_test.dart.
- agricultural_product.dart no tenia diferencia respecto a la base; las dos fases de creacion y las funcionalidades existentes se conservaron. La politica UTF-8 ya estaba integrada; se recuperaron los informes de rutas y errores de lectura de archivos.
- Se recuperaron documentos historicos y propuestas en agents, docs y supabase sin sobrescribir archivos. Los SQL y diffs son historicos y no se ejecutaron. Los documentos de ofertas organicas describen trabajo revertido; no activan esa funcionalidad en la aplicacion ni en migraciones.
- Los dos ZIP se dejaron locales y fuera del indice. Un archivo raiz del stash incluye comillas y caracteres privados incompatibles con nombres de Windows; contiene una estadistica de Git de 17 archivos, no codigo. Se dejo una copia exacta en agents/respaldo_nombre_invalido_stash_20261124.txt y el original permanece en el stash.
- Se compararon los modulos de chat, navegacion, favoritos, clima, notificaciones, mapas y autenticacion con 3183197 sin diferencias. No hay referencias a ofertas organicas en lib ni en supabase/migrations.
- Validacion enfocada: 27 pruebas aprobadas. Suite completa flutter test --no-pub --reporter expanded: 238 pruebas aprobadas. Estas pruebas usan respuestas simuladas y no prueban la configuracion de Supabase desplegada ni el telefono.
Validacion final tras formateo: flutter analyze --no-pub sin incidencias y flutter test --no-pub --reporter expanded con 238 pruebas aprobadas. Los ZIP y cambios preexistentes de archivos generados permanecen fuera del indice.
Cinco archivos historicos recuperados se conservan literalmente fuera del indice: dos SKILL.md, la guia completa y dos archivos .diff. Sus lineas vacias o espacios originales producen avisos en git diff --cached --check; se preservaron sin modificar. Los dos ZIP tambien permanecen fuera del indice.

## INT-01 · Preparación de integración · 10 de diciembre de 2026

### Referencias y estado inicial

- `git fetch origin` completado. `feature/products-crud` y `origin/feature/products-crud` coinciden en `2be2a6a`. `origin/main`, `origin/HEAD` y `origin/feature/jhonatan-auth` apuntan a `6af2677`. `origin/feature/map-chat` apunta a `576e2ee` y sus commits ya son alcanzables desde `origin/main`. La rama local `main` sigue en `3f0638e`. No aparece una referencia remota `origin/feature/comprador`.
- Ancestro común `7dd87d349a19c6c143c8b36a5a5f1ee5b77a386c`. Hay dos commits exclusivos locales, `e3330f3` (categorías/modo productor) y `2be2a6a` (COMP-01/chat), y 47 exclusivos en `origin/main`. El fetch mantuvo los HEAD reportados. El inventario completo de commits y rutas está en `comparacion.json` del respaldo.
- Estado inicial con 30 archivos modificados y 147 sin seguimiento. Índice limpio. Se cruzaron por ruta los cambios desde el ancestro común y los archivos sin seguimiento: 109 coincidencias, de las cuales 49 tienen texto equivalente al normalizar saltos de línea, 59 tienen texto diferente y una fue movida por main. Esto identifica puntos de revisión, sin predecir la resolución de Git. Ocho archivos sin seguimiento tienen contenido distinto en una ruta incorporada por main y otros 16 coinciden tras normalizar saltos. Debe respaldarse y representarse el trabajo sin seguimiento antes de integrar para que Git no bloquee su reemplazo.

### Funcionalidades y contratos a conservar

| Área | Integración propuesta y puntos de revisión |
| --- | --- |
| Productos e inventario | Combinar paginación, caché, optimización de imágenes y autocompletado de main con gestión del titular, saldo libre/comprometido, historial V2, recibos de venta externa, compatibilidad legada y recuperación manual con la misma clave. Revisar repositorio, servicio, ViewModel, catálogo, detalle, edición y tarjetas. Mantener fase orgánica fuera de ventas y visibilidad según activación del propietario, con los datos públicos permitidos. |
| Chat, NEG-01 y COMP-01 | Unificar `chat_room_view.dart`, `chat_repository.dart`, consultas, tarjetas y Realtime. Conservar historial de propuestas, condición aceptada, participantes, ruta por acuerdo, recibos y recuperación de COMP-01, junto con `commercial_push.dart` y avisos de main. Mantener los indicadores del flujo legado y del canónico coherentes con el servidor. |
| PED-01 y Mis pedidos | Incorporar los repositorios, tarjetas, rutas y pruebas locales aún fuera de HEAD. Preservar `agro_confirmar_pedido`, `agro_operar_pedido`, las lecturas por acuerdo/recibo y `agro_listar_mis_pedidos` con filtros, cursor, históricos y RLS. Conservar la confirmación limitada en el servidor a la autorización vigente para producto y actor. Mango es el alcance informado. Las reservas existentes se pueden resolver tras expirar el permiso. |
| Navegación y roles | Integrar arranque, bienvenida y transiciones de autenticación de main con hidratación de sesión, rutas de inventario/pedidos, puntos frecuentes y acción de cambio de tipo. Revisar `app.dart`, `app_router.dart`, `app_routes.dart`, `auth_viewmodel.dart`, `profile_repository.dart` y drawer. Mantener el modo visual productor dentro de la sesión admin y comprobar guardas, enlaces de avisos y regreso para los tres roles. |
| Administración | Conservar catálogo de referencia, vista del productor, detalle, informes, estadísticas/consentimiento y categorías de main. Mantener protección por dependencias y conciliar `agro_admin_actualizar_mi_perfil` con la protección local de roles y `agro_cambiar_tipo_propio`. El SQL de cambio de tipo local requiere revisión independiente frente al SQL de perfil registrado. |
| Mapas, recorridos y Android | Usar consultas del mapa y paneles de main, conservando edición de ubicación y navegación del productor. Comparar `map_view.dart`, `public_location_edit_view.dart`, `frequent_point_form_view.dart` (nuevo en ambos, distinto) y manifiesto Android. La migración de recorridos `20261208184643` y varios archivos de puntos frecuentes tienen texto equivalente. Mantener permisos, rutas privadas y proveedor de archivos del informe. |
| Notificaciones y Edge | Conservar autenticación y cuota de ORS de `calculate-route` de main (la copia local difiere), y `send-push` de main con reintentos por evento/dispositivo y navegación de avisos. Revisar Realtime y FCM en los recorridos de COMP/NEG. PED-01 actualiza la señal Realtime y no inserta el evento comercial de NEG-01. |
| Dependencias y CI | Revisar `pubspec.yaml` y `pubspec.lock` juntos. Main añade `archive` y `firebase_analytics` y retira `flutter_animate`; ajustar según imports finales. Main cambia AGP 9.1.1 a 9.1.0 y Kotlin 2.4.10 a 2.4.0. El workflow de ambas copias fija Flutter 3.47.7; validar la combinación del SDK, Gradle y plugins con análisis, pruebas y compilación Android del resultado autorizado. |

### Conciliación Supabase

Los 42 archivos activos de main coinciden por versión y nombre con las 42 filas de su manifiesto archivado. Al sumar `20261209000001_pedidos_reservas`, `20261209000002_resolucion_reservas`, `20261209000003_pedidos_lectura_chat` y `20261209000004_mis_pedidos`, se obtiene el conjunto esperado de 46 versiones únicas. La instalación de las cuatro y el alcance Mango se toman del reporte de la etapa. La conciliación es documental y requiere contrastar la lista de 46 con una exportación autorizada del historial vigente.

Los seis marcadores de main corresponden a:

| Versión | Implementación local preservada |
| --- | --- |
| `20261204000000` | Base de inventario |
| `20261204000001` | Historial |
| `20261204000002` | Recibos |
| `20261205000001` | Ventas externas |
| `20261208000000` | Piloto de inventario básico |
| `20261208000001` | Piloto de ventas externas |

El manifiesto de main registra `statements=NULL` para las seis. El SQL local se preservó byte por byte en el respaldo con sus SHA-256. Falta establecer su correspondencia con las definiciones aplicadas. Conservar los marcadores y sus guardas en la secuencia activa durante la integración y preparar una copia histórica separada del SQL local, con procedencia y huellas. Comparar objetos, firmas, RLS, ACL, triggers y efectos de piloto en un entorno autorizado antes de decidir una estrategia para instalaciones limpias. La diferencia adicional en `20261208000005_negociacion_canonica.sql` es una línea vacía final.

Main archivó 13 scripts históricos. Conservar por separado la revisión local modificada de `20261201000000_seguridad_tipos_usuario.sql` y el antecedente de main. Clasificar `20261203000000`, `20261205000000`, `20261205000002`, `20261205000003` y `20261206000000` como SQL local fuera del conjunto esperado de 46 mientras se comprueba su relación con perfil, NEG-01, COMP-01 y firmas canónicas. Preservar sus implementaciones fuera de la cola activa hasta esa decisión. Son diez los archivos activos presentes en main y ausentes en la carpeta local. La comparación adjunta enumera esos archivos y todas las versiones.

### Respaldo y siguiente etapa

Respaldo previo a este asiento fuera del repositorio, en `../Agro-INT-01-respaldo-2026-12-10T13-09-08-335Z.zip`. Contiene 175 archivos, manifiesto de recuperación con base Git y SHA-256 por archivo, inventario de rutas, listado de commits y comparación de migraciones. Se extrajo en una carpeta separada y se verificaron los 175 hashes contra el ZIP y los originales. SHA-256 del ZIP `ac20c98ffd444b79ffa7e9bba5ad5416bc09f0f4db3bde71a1f0ddcbed0729f9`. Los dos ZIP históricos generados dentro de `agents/` se mantuvieron en su ubicación y quedaron fuera del paquete por tratarse de respaldos anteriores. Se excluyeron configuración secreta, dependencias y salidas generadas.

Tras autorización, fijar estas referencias, volver a verificar el respaldo y preparar un punto de recuperación local que represente el trabajo sin seguimiento. Resolver por módulo con sus responsables, empezando por migraciones y contratos, seguido de perfiles/rutas, productos/chat y Edge/Android. Revisar el árbol integrado antes de publicar o desplegar. Comprobar Flutter con indicadores comerciales y configuración por defecto, contratos PostgreSQL y Android con dos participantes y una tercera cuenta. El piloto de Mango requiere comprobar la vigencia de su autorización; conservar cerrada la activación general.

La verificación de INT-01 fue estática. `git diff --check` local pasó antes del asiento y el remoto marcó una línea en blanco al final de `supabase/reversion/calculate-route_v8/index.ts`. Las 370 pruebas Flutter, análisis limpio y ensayos PostgreSQL corresponden a la evidencia de PED-01. Sigue pendiente Android. El PDF de formalización no se encontró en las ubicaciones revisadas. No se cambió de rama, ni se ejecutó integración, SQL remoto, despliegue o publicación.

## INT-02 · Punto de recuperación Git · 10 de diciembre de 2026

Se verificó la base local `2be2a6a` en `feature/products-crud`, `origin/main` en `6af2677` y el ancestro común `7dd87d3`. El ZIP de INT-01 conservó su SHA-256 y los 175 archivos del manifiesto coincidieron con la extracción y el árbol actual. El único cambio observado desde la captura fue el asiento de INT-01. Antes del checkpoint había 31 archivos modificados, 147 sin seguimiento y ninguna eliminación ni cambios preparados.

El checkpoint se identifica mediante la rama local `backup/products-crud-int-02-20261210`. Incluye 165 rutas (134 nuevas y 31 modificadas) del proyecto, entre ellas Flutter, Edge, SQL, configuración Android y CI, pruebas y documentación. Incluye las cuatro migraciones de PED-01, la integración de Chat y Mis pedidos, los ensayos y las verificaciones. Los seis archivos históricos de inventario y ventas conservaron sus rutas y SQL.

Se dejaron fuera dos ZIP históricos, ocho CSV de inspección, el JSON de titularidad y dos scripts SQL generados para ensayo/corte CHAT-05 con datos concretos de titularidad. El generador de esos scripts se incluye. Los archivos excluidos permanecen en disco. Las credenciales y la configuración privada quedaron fuera del índice. Se revisaron rutas y contenido preparado para detectar secretos y verificar que correspondan a los archivos del árbol de trabajo.

Para INT-03, el checkpoint y su referencia deben resolver al mismo árbol. Contra `origin/main` se esperan tres commits exclusivos locales y 47 exclusivos remotos. Las 46 versiones registradas en Supabase corresponden a la consulta directa informada por el equipo. Las 370 pruebas pertenecen a la etapa previa. Siguen pendientes las pruebas físicas de PED-01 y la autorización para integrar.

## INT-03 · Inicio del merge controlado · 10 de diciembre de 2026

El checkpoint `c90a73b48f993c3b8e20a81f707ab8f3a3d79a8b` coincide con `backup/products-crud-int-02-20261210`. Tras `git fetch origin`, `origin/main` siguió en `6af2677`. Se ejecutó `git merge --no-commit --no-ff origin/main`. `HEAD` permanece en el checkpoint, `MERGE_HEAD` apunta a `6af2677` y la rama local `main` sigue en `3f0638e`. Los 13 archivos sin seguimiento mantienen rutas y SHA-256 y siguen fuera del índice.

### Conflictos reales de Git

Se registran **49 rutas sin resolver**. Hay 24 altas en ambos lados (AA) y 25 conflictos de contenido (UU). Los archivos se mantienen en el estado producido por Git.

### Migraciones · 7

Seis versiones enfrentan SQL local completo con marcadores de main. Conservar huellas y procedencia del SQL local en el histórico y contrastar definiciones, ACL, RLS y triggers con la evidencia de despliegue antes de decidir el archivo activo. El séptimo conflicto, NEG-01 canónico, solo difiere por una línea vacía final entre commits. Elegir la representación histórica comprobada tras verificar su huella.

- AA `supabase/migrations/20261204000000_base_inventario.sql`
- AA `supabase/migrations/20261204000001_historial_inventario.sql`
- AA `supabase/migrations/20261204000002_recibo_inventario.sql`
- AA `supabase/migrations/20261205000001_ventas_externas.sql`
- AA `supabase/migrations/20261208000000_piloto_inventario_basico.sql`
- AA `supabase/migrations/20261208000001_piloto_ventas_externas.sql`
- AA `supabase/migrations/20261208000005_negociacion_canonica.sql`

### Pruebas · 5

Combinar casos de roles, categorías, Realtime, compra directa y lecturas compatibles. Mantener las pruebas de PED-01 y ejecutar variantes con indicadores por defecto y habilitados una vez resuelto el árbol.

- UU `test/admin_categories_test.dart`
- AA `test/auth_login_hydration_test.dart`
- AA `test/chat05_realtime_test.dart`
- AA `test/product_direct_purchase_test.dart`
- UU `test/product_read_compatibility_test.dart`

### Documentación · 1

Conciliar contratos actuales de inventario, dependencias de consumidores y estado del piloto. Diferenciar código, evidencia de despliegue y QA física.

- AA `agents/contratos_integracion_inventario.md`

### Avisos y FCM · 3

Conservar reintentos por dispositivo, rutas por acuerdo y entrega de avisos de main junto con suscripciones, referencias y roles del cliente local. Comprobar que PED-01 invalida lecturas por Realtime sin duplicar avisos de negociación.

- UU `lib/core/notifications/push_notifications_service.dart`
- UU `lib/features/profile/presentation/views/profile_notifications_view.dart`
- UU `supabase/functions/send-push/index.ts`

### Mapas y recorridos · 3

Combinar rendimiento, filtros y panel del mapa con edición y puntos frecuentes del productor. Mantener la autenticación y la cuota ORS de la Edge de main y comprobar su contrato con el cliente.

- UU `lib/features/map/presentation/views/map_view.dart`
- AA `lib/features/producer_routes/presentation/views/frequent_point_form_view.dart`
- AA `supabase/functions/calculate-route/index.ts`

### Chat, NEG-01 y COMP-01 · 11

Conservar solicitudes, historial y estado del acuerdo, Realtime, confirmación/recibo y recuperación idempotente. Integrar avisos comerciales de main y restaurar el enlace desde las tarjetas canónicas al pedido de PED-01 en ambos orígenes.

- AA `lib/features/chat/data/models/unified_chat.dart`
- AA `lib/features/chat/data/repositories/canonical_purchases_repository.dart`
- AA `lib/features/chat/data/repositories/chat_realtime.dart`
- AA `lib/features/chat/data/repositories/unified_negotiations_repository.dart`
- UU `lib/features/chat/presentation/views/chat_list_view.dart`
- UU `lib/features/chat/presentation/views/chat_room_view.dart`
- UU `lib/features/chat/presentation/views/contact_requests_view.dart`
- AA `lib/features/chat/presentation/widgets/canonical_purchase_card.dart`
- AA `lib/features/chat/presentation/widgets/conversation_request_card.dart`
- AA `lib/features/chat/presentation/widgets/unified_negotiation_details.dart`
- AA `lib/features/chat/utils/chat_notification_route.dart`

### Productos y compras · 8

Integrar paginación, catálogo de referencia, fotos y caché de main con gestión del titular, historial V2, ventas externas, saldo libre/comprometido y recibos. Preservar fase orgánica separada del catálogo de venta y limitar los datos públicos.

- UU `lib/features/products/data/repositories/products_repository.dart`
- AA `lib/features/products/data/services/direct_purchase_service.dart`
- UU `lib/features/products/presentation/viewmodels/products_viewmodel.dart`
- AA `lib/features/products/presentation/views/direct_purchase_view.dart`
- UU `lib/features/products/presentation/views/product_detail_view.dart`
- UU `lib/features/products/presentation/views/product_edit_view.dart`
- UU `lib/features/products/presentation/views/products_catalog_view.dart`
- AA `lib/features/products/presentation/widgets/canonical_purchase_dialog.dart`

### Administración · 3

Integrar categorías y dependencias, navegación, catálogo, informes y estadísticas con modo productor bajo la sesión admin. Revisar permisos de lectura y borrar categorías solo bajo la protección existente.

- UU `lib/features/admin/data/services/admin_categories_service.dart`
- UU `lib/features/admin/presentation/viewmodels/admin_categories_viewmodel.dart`
- UU `lib/features/admin/presentation/views/admin_categories_view.dart`

### Navegación, roles y Android · 8

Conciliar arranque, hidratación del perfil y bienvenida de main con rutas de pedidos, inventario y puntos frecuentes. Revisar protecciones del rol persistido y los enlaces de avisos. Conservar reglas Android de copia de datos y los componentes que requiere main.

- UU `android/app/src/main/AndroidManifest.xml`
- UU `lib/app.dart`
- UU `lib/core/router/app_router.dart`
- UU `lib/features/auth/presentation/viewmodels/auth_viewmodel.dart`
- UU `lib/features/home/presentation/views/home_view.dart`
- UU `lib/features/main/presentation/views/main_navigation_view.dart`
- UU `lib/features/profile/presentation/views/profile_data_view.dart`
- UU `lib/features/profile/presentation/widgets/account_navigation_drawer.dart`

### Cruces semánticos sin conflicto textual

- `profile_repository.dart` contiene ambas RPC, `agro_cambiar_tipo_propio` y `agro_admin_actualizar_mi_perfil`. Revisar las guardas, los permisos, la hidratación y la actualización de sesión si cambia el rol. Git movió automáticamente 13 scripts al histórico, incluida la revisión local de `20261201000000_seguridad_tipos_usuario.sql`. Contrastar esa revisión con el antecedente conservado en main y clasificar los cinco SQL locales fuera del conjunto esperado de 46 antes de preparar una cola activa.
- `product_service.dart`, `product_card.dart`, `product_phase_section.dart` y `app_routes.dart` se combinaron automáticamente. Revisar que los puntos de entrada sigan conectando con inventario y venta externa, y que `agro_consultar_pedido_acuerdo`, las acciones de pedido y `agro_listar_mis_pedidos` mantengan navegación y autorización por participante. El archivo comercial de main activa CHAT/NEG/COMP y no incluye los indicadores de inventario, ventas externas ni PED-01. Revisar las configuraciones de prueba y conservar el alcance del piloto Mango.
- `pubspec.yaml` y `pubspec.lock` se combinaron sin conflicto. Comprobar imports, dependencia de informes/analítica, plugins registrados y compatibilidad de Flutter/Gradle/Android. Revisar la edición de ubicación, las rutas privadas y sus pruebas aunque algunos archivos se hayan combinado automáticamente.
- Revisar conjuntamente el trigger de avisos comerciales, `commercial_push.dart`, `send-push`, el enrutamiento de avisos y la invalidación del chat por Realtime. Validar que la alerta y el push correspondan al acuerdo y al destinatario y que confirmar o resolver el pedido no duplique un aviso de NEG/COMP.

### Integridad de PED-01

Las cuatro migraciones quedaron en sus rutas, fuera de conflicto. Su contenido en el índice coincide con el checkpoint y sus huellas SHA-256 en disco coinciden con la captura anterior al merge.

- `20261209000001_pedidos_reservas.sql` · `935e471e89b24b8f6033a54ed26fa201a68f873ddda323564baa924b7cbb73a2`
- `20261209000002_resolucion_reservas.sql` · `bc69c7fa553307b3b539407e60238278ecaeb5d15f80a87ea5cd9e2700fcc5e4`
- `20261209000003_pedidos_lectura_chat.sql` · `46515f3d21abc3888d5adafb7081d5ca724e5b61c2d55ed9abdc1179d0fad9c2`
- `20261209000004_mis_pedidos.sql` · `adff4a42bb746ab7e37ab19ca4948b4394a408b6f95714e6d7115356d17cda58`

### Orden recomendado para INT-04

1. Conciliar primero contratos SQL y versiones registradas. Mantener el SQL local de los seis marcadores recuperable y fuera de la cola automática mientras se establece su procedencia. Conservar las cuatro huellas de PED-01.
2. Resolver por módulo con los responsables de perfiles, administración, mapas y productos. Revisar después Chat/NEG/COMP/PED desde la tarjeta y la ruta hasta RPC, recibos, Realtime y FCM. Conservar los comportamientos comprobados de ambos lados.
3. Revisar el árbol y el índice completos, incluidas las combinaciones automáticas. Ejecutar análisis y pruebas Flutter focalizadas, y ensayos PostgreSQL locales con datos sintéticos tras resolver. Dejar la validación física de PED-01 y las comprobaciones en Supabase para la autorización correspondiente.

El registro queda actualizado en el árbol de trabajo. Los conflictos siguen abiertos y el merge permanece sin commit.

## INT-04.1 · Conciliación de migraciones y contratos SQL · 10 de diciembre de 2026

El índice conserva el merge entre `c90a73b` y `6af2677`. Se resolvieron las siete rutas de migraciones. Quedaron 42 conflictos abiertos en los demás módulos. Los 13 archivos excluidos siguen sin seguimiento y conservan sus SHA-256. El ZIP de INT-01 conserva su huella. La rama local `main` sigue en `3f0638e`.

### Migraciones resueltas y conservación de las fuentes

Las seis versiones de inventario y ventas externas conservan el marcador exacto de `origin/main` en `supabase/migrations/`. Cada guarda exige el catálogo de historial, su propia versión y `public.movimientos_inventario`. En PGlite se comprobaron los tres rechazos y el paso con las precondiciones, sin instalar tablas ni funciones mediante los marcadores. El historial archivado contiene las seis versiones y la captura del esquema contiene el libro. Las guardas son compatibles con esa evidencia y solo verifican esas precondiciones.

Los 11 originales locales se preservaron en `supabase/historico_no_ejecutar/int-04.1/`. Proceden de los bytes capturados en INT-01 y se cotejaron con el checkpoint, normalizando saltos de línea únicamente para el cotejo entre el respaldo y el blob de Git. El archivo histórico y el índice conservan exactamente los bytes de la captura mediante un atributo local al directorio. Las seis filas remotas tienen `statements=NULL` según el historial archivado. La procedencia local de los originales no certifica que esos bytes fueran los ejecutados en Supabase.

| Archivo | SHA-256 del original local archivado | SHA-256 del marcador activo |
| --- | --- | --- |
| `20261204000000_base_inventario.sql` | `42f15ff527baf1e25c35b2f78f19c7da95d78074476083c089be671dc45340a2` | `694f1806ebf5368928ff5950d5b39e370a203535572e964c132db75124278207` |
| `20261204000001_historial_inventario.sql` | `70d0b2ebfcf9f40b2ea30ce49d9c45f58afa5ab835af446bc612a9a779ef6ef8` | `434c44f7996dbed4a9880ca3c9c9a90a61c505f5bcbd21ba264289c8da822f8c` |
| `20261204000002_recibo_inventario.sql` | `7805adde29c3cf7274701864bc99213e5f867a4af455f6709fdb10fdf8b0eb20` | `80b045fe58cbbfdb419bb0180df7706b9f4a2d645a4750fe11a0c63ba3c4e8ed` |
| `20261205000001_ventas_externas.sql` | `81ea1fd1d130e123859f32b230b6b73bb27da2aeeaf0d039a301bb1646baf076` | `0dbe29938bfdfea3b80262b4b5ed3a4d8635a38078d014d4b54015b834b5e7bd` |
| `20261208000000_piloto_inventario_basico.sql` | `f90775b168b4d1c8cd37b0f68a33b68ced0fa24189ace58ee39f64cc0f331569` | `de14dd9f289a6bf32a7848c99540356caef73b4ee6269399489c70e8bd38f30a` |
| `20261208000001_piloto_ventas_externas.sql` | `42d3299a8c2e73bca875efa158a1d17a8a2b4dff23e3a9de0f6718d7d9cc607f` | `1153a3826b8f6393b1febcb2a2ec84cd04db1ae9c498907e74371adbff563260` |
| `20261203000000_proteger_rol_perfil.sql` | `1b4c57a0627a32e4ceb7458a46d1b0758f217649d355a2b3a0a89f82a5a9de1d` | Fuera de la secuencia activa |
| `20261205000000_negociacion_comercial.sql` | `b901696bccac16d87c36b34353a9a7b895591fdeca2e0428d205a2deedcbf111` | Fuera de la secuencia activa |
| `20261205000002_compra_directa.sql` | `0451aad4b4032e7d78c9da3613f0f98950bc11eb1f54b340fd29a5510dc9ff18` | Fuera de la secuencia activa |
| `20261205000003_negociacion_condiciones.sql` | `2a8d17a175db913380ebc4fd0699128cbb2f49da750f765177a662c99e5c45b0` | Fuera de la secuencia activa |
| `20261206000000_endurecer_firmas_comerciales.sql` | `aa5dd6f3d7dc61b91aaf6a1680f126e88a39b42d651e869a4c52224b37e0eb93` | Fuera de la secuencia activa |

`20261208000005_negociacion_canonica.sql` queda con el blob del checkpoint. Al comparar los blobs, la única diferencia es una línea vacía final adicional en el local. SHA-256 del blob local `55d9193233e02384f1f6261826a0a831dda72d9176af37b4d7fdc129d738e9f5`.

### Cinco scripts fuera de las 46 versiones

| Versión | Clasificación | Motivo y condición |
| --- | --- | --- |
| `20261203000000` | Funcionalidad pendiente de despliegue | Protege el rol y añade `agro_cambiar_tipo_propio`. Su separación conserva el contrato sin instalarlo implícitamente. |
| `20261205000000` | Histórico sustituido | La base legada crea las mismas tres tablas privadas que NEG-01 canónico, con un contrato diferente. La cadena histórica sigue disponible para ensayos. |
| `20261205000002` | Histórico sustituido | Introduce el origen y la compra legada sobre el esquema anterior. COMP-01 canónico ofrece `comp01_operar` y `comp01_listar` sobre la nueva base. Reproducir la migración anterior sobre esa base alteraría sus objetos. |
| `20261205000003` | Dependencia necesaria del flujo legado | Provee `agro_operar_negociacion_v2` que sigue referenciada en el servicio Flutter de compra directa en conflicto. Depende de los escritores históricos. En INT-04.2 hay que resolver explícitamente ese camino frente a NEG-01/COMP-01. |
| `20261206000000` | Dependencia necesaria del flujo legado | Define `agro_consultar_recibo_comercial` y limita las firmas legadas. Flutter aún referencia ese recibo. Verificar recuperación de pendientes y compatibilidad de clientes al resolver la integración. |

En PGlite se probó primero la edición administrativa de main y luego la protección local del rol. Admin guardó nombre y foto conservando su rol. Admin no pudo degradarse, comprador no pudo invocar la edición administrativa y sí pudo cambiar de comprador a productor. Sigue pendiente comprobar ACL y políticas efectivas del destino antes de autorizar el SQL de rol y decidir el recorrido Flutter que depende de esa RPC.

### Secuencia activa y PED-01

El índice contiene exactamente 46 SQL activos con 46 identificadores únicos. Coinciden por versión y nombre con las [42 versiones del historial archivado](../supabase/conciliacion/historial_migraciones.json) más las cuatro de PED-01 que el equipo confirmó instaladas. La secuencia coloca la base de inventario antes de historial y recibos, éstos antes de ventas, y chat unificado antes de NEG-01, COMP-01 y los cuatro incrementos de PED-01. Los ensayos aportan los prerrequisitos de inventario con el DDL histórico. Las guardas bloquean una reconstrucción desde cero mediante la secuencia activa. La captura de objetos y los arneses no constituyen una base reconstruible por sí solos.

Las huellas de PED-01 coinciden en el árbol con el respaldo de INT-01 y con el manifiesto regenerado del lote de instalación. Los cuatro blobs del índice coinciden con el checkpoint. El manifiesto de salida de la ejecución remota no estaba disponible entre los artefactos revisados.

- `20261209000001_pedidos_reservas.sql` · `935e471e89b24b8f6033a54ed26fa201a68f873ddda323564baa924b7cbb73a2`
- `20261209000002_resolucion_reservas.sql` · `bc69c7fa553307b3b539407e60238278ecaeb5d15f80a87ea5cd9e2700fcc5e4`
- `20261209000003_pedidos_lectura_chat.sql` · `46515f3d21abc3888d5adafb7081d5ca724e5b61c2d55ed9abdc1179d0fad9c2`
- `20261209000004_mis_pedidos.sql` · `adff4a42bb746ab7e37ab19ca4948b4394a408b6f95714e6d7115356d17cda58`

### Verificaciones locales y trabajo pendiente

Se adaptaron las rutas en `inventory_base_pglite.cjs`, `admin_profile_pglite.cjs`, `ensayo_bloque_comercial_etapa_03_4.cjs`, `pruebas_chat03_local.cjs` y `lotes_despliegue_qa_03.cjs`. Pasaron los ensayos PGlite de inventario, ventas, negociación legada, compra directa, recuperación, ACL y rollback, además de 21 comprobaciones de perfil. Se verificó la generación local de los lotes históricos y de PED-01. PostgreSQL 17 nativo en un clúster temporal de loopback aprobó CHAT-03, PED-01.2, PED-01.3, PED-01.4, PED-01.5 y el ensayo reversible de PED-01.6. El clúster se detuvo al terminar. Avisó que el nivel WAL era insuficiente para suscripciones lógicas. La entrega Realtime real queda fuera de esta prueba.

Quedan pendientes la resolución de los contratos Flutter, las comprobaciones físicas de PED-01 y la evidencia de ejecución remota para contrastar el manifiesto de instalación. La reconstrucción desde cero requiere recuperar o reconstruir el historial de los marcadores y validarlo por separado. El merge sigue abierto para INT-04.2.

## INT-04.2 · Autenticación, navegación, roles y Android · 10 de diciembre de 2026

Se resolvieron ocho rutas de la integración entre `c90a73b` y `6af2677`. Quedaron 34 conflictos. La rama `main` sigue en `3f0638e` y el merge permanece abierto.

| Archivo resuelto | Decisión |
| --- | --- |
| `android/app/src/main/AndroidManifest.xml` | Conserva permisos de biometría, notificaciones y ubicación, las dos reglas de copia de datos, el enlace de Auth, FileProvider e inicio de main. FCM permanece configurado y Analytics empieza desactivado. |
| `lib/app.dart` | Conserva la puerta biométrica, analítica con contexto de mercado y enlaces de Auth. Los avisos esperan la hidratación y el primer frame, llevan identificadores de compra/negociación y respetan el modo activo y la cuenta de destino. |
| `lib/core/router/app_router.dart` | Combina transiciones de Auth y guardas de administrador verificado con el modo visual Productor. Propaga `readOnly`, `compra` y `negociacion` al chat. El enlace antiguo de selección vuelve a registro o al inicio según sesión. |
| `lib/features/auth/presentation/viewmodels/auth_viewmodel.dart` | Comparte la consulta de perfil por UID entre inicio de sesión y evento Auth. La recuperación conserva timeouts y carga el avatar aparte. Descarta respuestas de otra sesión y conserva separado el modo visual del rol real. |
| `lib/features/home/presentation/views/home_view.dart` | Conserva precarga y suscripciones selectivas al catálogo, clima y accesos del productor. En modo Productor de admin muestra el aviso de consulta y mantiene las guardas locales existentes. |
| `lib/features/main/presentation/views/main_navigation_view.dart` | Usa la navegación efectiva de productor, incluida la sesión admin en ese modo, y mantiene destinos y acciones según el perfil. |
| `lib/features/profile/presentation/views/profile_data_view.dart` | Usa la edición admin instalada y conserva privacidad de teléfono, datos propios y comprobación de permiso de fotos. El formulario se recrea al cambiar cuenta o tipo persistido. |
| `lib/features/profile/presentation/widgets/account_navigation_drawer.dart` | Conserva el selector Administrador ↔ Productor, vista previa, reportes, Mis pedidos, favoritos, publicaciones y recorridos. El selector usa la misma sesión y no escribe el perfil. |

### Contratos y configuración

Se conserva `id_tipo_usuario = 3` con ambos modos administrativos. `agro_admin_actualizar_mi_perfil` queda detrás de `AGRO_ADMIN_PROFILE_EDITING`, apagado por defecto. Comprador y productor guardan únicamente sus datos personales por las rutas existentes. El cliente no invoca `agro_cambiar_tipo_propio` ni envía una escritura directa del rol. El alta pública sigue admitiendo comprador y productor. El cambio posterior de tipo queda pendiente del contrato de servidor, como se documentó en INT-04.1.

`direct_purchase_service.dart` conserva conflictos y todavía referencia `agro_operar_negociacion_v2` y `agro_consultar_recibo_comercial`. INT-04.3 e INT-04.4 deben decidir sus puntos de entrada y recuperación frente a `neg01_operar` y `comp01_operar` y sus lecturas canónicas, sin dar por equivalentes firmas ni recibos previos. También queda pendiente resolver `ProductsViewModel` con la API de carga/paginación que consume Inicio, y los contratos de `ChatRoomView` y `chatNotificationRoute` que consumen el router y los avisos. El acceso a inventario y ventas externas sigue por productos. Mis pedidos, administración, mapas, recorridos y clima conservan sus puntos de entrada.

Se conservaron `pubspec.yaml` y `pubspec.lock` integrados con `archive`, `firebase_analytics`, `firebase_messaging` y `local_auth`. Se comprobó la ausencia de imports de `flutter_animate`. Android mantiene AGP 9.1.1, Kotlin 2.4.10 y Gradle 9.3.1 del árbol integrado. CI conserva Flutter 3.47.7 y exige el lockfile. El SDK local fue Flutter 3.47.6 con Dart 3.13.5. Los indicadores de inventario, ventas externas, chat, NEG-01, COMP-01, PED-01 y edición admin permanecen independientes. Inventario, ventas externas, PED-01 y edición admin quedan apagados en la configuración base.

### Verificación

- Pasaron 20 pruebas Flutter focalizadas de perfil, inicio de sesión y permisos en una copia sin `.env`, con recursos gráficos y la versión de main del servicio de avisos solo en la copia de ensayo. Se usó la prueba de hidratación de main en esa copia, dejando su conflicto pendiente en el repositorio. Los casos de perfil verificaron la RPC instalada, el indicador apagado, el rechazo del cambio de tipo y el descarte de un guardado tardío.
- Pasaron 12 casos de la función de redirección extraída del router, incluidos roles comerciales, modo admin y acceso a rutas protegidas. Se analizaron el XML del manifiesto y sus tres recursos referenciados. La comprobación offline del lockfile con `--enforce-lockfile` pasó.
- El análisis focalizado del árbol real terminó con 22 diagnósticos en los puntos de llamada a `ProductsViewModel`, `ChatRoomView` y `chatNotificationRoute`, todos aún en conflicto. La compilación integral, la compilación Android y la prueba biométrica en teléfono quedan pendientes. No se repitió la suite completa.
- Se verificaron las 46 versiones activas, las cuatro huellas de PED-01, los 13 archivos excluidos y el ZIP de INT-01. El SQL activo e histórico no se editó en esta etapa.

## INT-04.3 · Productos, inventario, ventas externas y compras · 10 de diciembre de 2026

Se resolvieron ocho conflictos en `feature/products-crud`. `HEAD` sigue en `c90a73b` y `MERGE_HEAD` en `6af2677`. Quedan 26 conflictos. `main` permanece en `3f0638e`. Se comprobaron 46 versiones activas, las cuatro huellas de PED-01, los 13 archivos excluidos y el respaldo de INT-01. El SQL activo e histórico quedó intacto.

| Archivo resuelto | Decisión |
| --- | --- |
| `products_repository.dart` | Conserva paginación, catálogo de referencia, búsqueda y caché de categorías de main con inventario, historial, recibos y diarios por cuenta y producto del checkpoint. |
| `products_viewmodel.dart` | Combina autocompletado, paginación y administración de snapshots con inventario y modelos por sesión. Un fallo de refresco conserva la ficha cuyo saldo confirmó la operación de cantidad. |
| `products_catalog_view.dart` | Compra usa paginación y filtros de main. Mis publicaciones conserva filtros locales, categorías y contadores horizontales y acceso a gestión por el productor titular. El modo Productor de admin se mantiene en consulta. Los productos orgánicos quedan fuera de Compra. |
| `product_detail_view.dart` | Combina galería optimizada y vista previa de main con saldo, historial, ventas externas, fases, recomendaciones y borrado protegido. |
| `product_edit_view.dart` | Conserva edición de nombre, descripción, fotos, precio, unidad y cantidad según elegibilidad. Un guardado de metadatos no reenvía saldo o unidad sin cambios. Ocultar y republicar conservan su operación separada. |
| `direct_purchase_service.dart` | En ejecución de la app bloquea el escritor y el recibo legados antes de hacer RPC. Mantiene las firmas para ensayos aislados con RPC inyectada. |
| `direct_purchase_view.dart` | Conserva las guardas de sesión y administrador y carga la miniatura optimizada de main. La entrada del detalle usa COMP-01 para escrituras nuevas. |
| `canonical_purchase_dialog.dart` | Conserva validación de cantidad y total e incorpora las miniaturas con caché de main. |

### Contratos y caché

Inventario mantiene `agro_consultar_inventario`, `agro_registrar_entrada_inventario`, `agro_ajustar_inventario_libre`, `agro_registrar_perdida_inventario`, `agro_verificar_movimiento_inventario` y el historial V2 con fallback V1. Las ventas externas conservan `agro_registrar_venta_externa`, `agro_corregir_venta_externa` y `agro_verificar_venta_externa`. El servidor conserva el cálculo y las restricciones de saldo libre, recuperación física y piloto. Los ensayos de PED-01 comprobaron NEG-01/COMP-01 como orígenes, reserva única, concurrencia con inventario, recuperación, resolución, protección de unidad, fase y borrado, y continuidad con publicación oculta. El cierre consume la reserva sin volver a descontar del libre. Solo la mercancía recuperada apta vuelve al libre. La guardia del libro y la de PED-01 siguen en el servidor.

`MarketplaceRevision` invalida tras una escritura de inventario o venta externa validada, una verificación de recibo confirmado y una respuesta o recuperación confirmada de PED-01. El catálogo descarta páginas y respuestas en curso de una revisión anterior. Mis publicaciones y el catálogo de Inicio consultan un snapshot de la sesión y la revisión vigentes. La vista activa programa la recarga; al navegar se comprueba de nuevo la revisión. Las escrituras de otros dispositivos conservan la recarga al volver o la actualización periódica existente. La edición de metadatos evita sobrescribir la visibilidad, que se gestiona con su operación separada.

### Pendientes del flujo legado e INT-04.4

El diario nativo legado conserva operaciones por cuenta y producto en `compra_directa/<cuenta>/<producto>`, con su clave y argumentos originales. No se inspeccionaron datos de dispositivos. Si el detalle detecta un pendiente o no puede leer el diario, bloquea una creación canónica para ese producto y deja disponible la recuperación de un intento canónico que ya exista. El pendiente legado se conserva sin reenviar, borrar ni traducir. Las llamadas `agro_operar_negociacion_v2` y `agro_consultar_recibo_comercial` quedan bloqueadas en la app. COMP-01 inicia con `comp01_operar`; NEG-01 y PED-01 conservan `neg01_operar`, `agro_confirmar_pedido`, `agro_operar_pedido` y las lecturas de pedido y recibo. En INT-04.4 hay que cerrar el panel de chat legado frente a las tarjetas canónicas, completar el enlace al acuerdo/pedido y revisar notificaciones, recibos y permisos del lector. Ningún SQL archivado vuelve a la secuencia activa.

### Validación

- El árbol real quedó bloqueado en Flutter por marcadores de Chat, empezando en `unified_chat.dart`, y sus dependencias de repositorio, vistas y avisos. La prueba aislada omitió el recurso de entorno del manifiesto y usó versiones de referencia para 18 dependencias Dart aún en conflicto, con el indicador local de PED-01 en el modelo de chat. Esas sustituciones fueron exclusivas de la copia de ensayo.
- La corrida focalizada aislada obtuvo 184 aprobadas y dos fallos en las dos variantes del archivo aún en conflicto `product_read_compatibility_test.dart`. La variante local espera que el error de categorías ponga todo el catálogo en error. Se mantuvo la carga separada de main. La variante de main espera impedir toda lectura de publicaciones propias a admin. Se mantuvo la vista de consulta del titular para el modo Productor local. Estas dos expectativas se dejan para la conciliación del archivo de pruebas.
- La repetición de edición y paginación tras separar el PATCH de visibilidad aprobó 33 casos. El análisis focalizado de los 16 archivos Dart de producción quedó sin incidencias en la copia aislada. El caso de caché cubre invalidación durante una consulta y recarga desde la primera página sin reaparecer la cantidad anterior.
- PGlite aprobó inventario, historial, ventas y correcciones, ACL, recibos y reversión. PostgreSQL 17 local aprobó PED-01.2, PED-01.3 y PED-01.5 con datos sintéticos. Se detuvo el clúster temporal al terminar. Quedan pendientes la compilación integral de INT-05, las pruebas físicas y cualquier validación autorizada en Supabase.

## INT-04.4 · Chat unificado, NEG-01, COMP-01, PED-01, avisos y FCM · 10 de diciembre de 2026

Se resolvieron 14 conflictos en `feature/products-crud` (11 de Chat/NEG-01/COMP-01 y 3 de avisos/FCM). `HEAD` sigue en `c90a73b`, `MERGE_HEAD` en `6af2677` y `main` en `3f0638e`. Quedan 12 conflictos pendientes (3 de administración, 3 de mapas/recorridos, 5 de pruebas y `agents/contratos_integracion_inventario.md`). Se verificaron las 46 migraciones activas, las cuatro huellas SHA-256 de PED-01 y los 13 archivos sin seguimiento excluidos; el SQL activo e histórico no se modificó.

| Archivo resuelto | Decisión |
| --- | --- |
| `unified_chat.dart` | Conserva los valores predeterminados de `main` (`AGRO_UNIFIED_CHAT_ENABLED`, `AGRO_NEG01_ENABLED`, `AGRO_COMP01_ENABLED` en `true`) y añade `ped01Enabled` (`AGRO_PED01_ENABLED` apagado por defecto). |
| `canonical_purchases_repository.dart` | Combina invalidación de caché (`MarketplaceRevision.invalidate()`) y `sendCommercialPush` de `main` con verificación de sesión tras leer el diario, limpieza acotada al primer intento rechazado y detección de ciclos por cursor. |
| `chat_realtime.dart` | Conserva la suscripción única por sesión (`Expando`) e incluye `ped01Enabled` en la escucha de `neg01_actualizaciones`. |
| `unified_negotiations_repository.dart` | Integra el diario persistente por cuenta y solicitud (`pending`, `_slot`, `previousKey` e inyección `storage`) con `MarketplaceRevision.invalidate()`, `sendCommercialPush` y limpieza acotada a rechazos determinísticos en el primer intento. |
| `chat_list_view.dart` | Adopta el diseño compartido (`AgroPanel`, `AgroTag`, `AgroModuleLoading`) y `changes` inyectable de `main`, conservando búsqueda, contadores, lecturas y modo `readOnly`. |
| `chat_room_view.dart` | Combina apertura de avisos comerciales (`purchaseId`, `negotiationId`, `_focusPurchaseNotice`, `_focusRequestNotice`), permiso de fotos y miniaturas con caché de `main`, conservando lectura, adjuntos, chat unificado, modo `readOnly` y cierre del botón legado `CommercialChatButton`. |
| `contact_requests_view.dart` | Conserva la vista y respuestas canónicas en modo normal y `readOnly` adoptando los componentes visuales de `main`. |
| `canonical_purchase_card.dart` | Combina las miniaturas con caché de `main` y la sección `ChatOrderSection` cuando el acuerdo está aceptado y `ped01Enabled` está activo, respetando `readOnly`. |
| `conversation_request_card.dart` | Adopta `CachedNetworkImage` y `AgroImageSource.thumbnail` conservando el detalle comercial y acciones del destinatario. |
| `unified_negotiation_details.dart` | Combina el filtro opcional `negotiationId` de `main` con la lectura inicial del diario (`_journalReady`), `ChatOrderSection` en acuerdos aceptados y limpieza de `_retry` únicamente ante rechazo determinístico del primer intento. |
| `chat_notification_route.dart` | Conserva las rutas de `main` para `negotiation` y `purchase` con parámetros `solicitud`, `negociacion` y `compra`, junto con `contact_request`, `contact_response` y `message`. |
| `push_notifications_service.dart` | Adopta la serialización por dispositivo, `registerIfAllowed`, `onRegistered`/`onUnregistered`, control de `DeviceFeature.notifications` y deduplicación en primer plano de `main`. |
| `profile_notifications_view.dart` | Integra `chat06_resolver_aviso` y los renglones de `main`, manteniendo la captura segura de cuenta antes de marcar como leída cuando el aviso tiene referencia navegable. |
| `supabase/functions/send-push/index.ts` | Conserva la versión de `main` con soporte para `negotiation` y `purchase`, `chat06_autorizar_push`, reserva por dispositivo (`chat05_reservar_dispositivo_v2`/`chat05_finalizar_dispositivo_v2`), reintentos con `Retry-After` y tiempos límite. |

### Contratos y decisiones de integración

- **Contratos activos**: Chat unificado conserva `chat03_enviar_solicitud`, `chat03_responder_solicitud`, `chat03_tarjetas_solicitud`, `chat04_marcar_lectura` y la lectura unificada de hilos históricos. NEG-01 y COMP-01 operan con `neg01_consultar`, `neg01_operar`, `comp01_operar` y `comp01_listar`. PED-01 conserva `agro_confirmar_pedido`, `agro_operar_pedido`, `agro_consultar_pedido_acuerdo`, `agro_consultar_recibo_pedido` y `agro_listar_mis_pedidos`.
- **Operaciones legadas**: El botón legado `CommercialChatButton` se retiró de `chat_room_view.dart`; `direct_purchase_service.dart` mantiene bloqueados `agro_operar_negociacion_v2` y `agro_consultar_recibo_comercial` en la app sin eliminar, reenviar ni traducir diarios legados locales.
- **Notificaciones y Realtime**: `ChatRealtime` comparte un único canal por sesión para Chat, NEG-01, COMP-01 y PED-01. Confirmar o operar un pedido invalida `MarketplaceRevision` sin emitir avisos comerciales `purchase`/`negotiation`. Se corrigió la respuesta simulada faltante (`request: request`) en `test/ped01_chat_order_test.dart` para el ensayo de recuperación de NEG-01.

### Validación focalizada

- `flutter analyze --no-pub` sobre `lib/app.dart`, `lib/core/router/app_router.dart`, `lib/core/notifications/push_notifications_service.dart`, `lib/features/chat`, `lib/features/profile/presentation/views/profile_notifications_view.dart`, `lib/features/profile/presentation/views/canonical_profile_orders_view.dart`, `lib/features/profile/data/repositories/profile_orders_repository.dart` y `test/ped01_chat_order_test.dart`: sin incidencias.
- Pruebas focalizadas con configuración predeterminada (`--no-pub --no-test-assets`) sobre 11 archivos (`unified_chat_test.dart`, `comp01_purchase_card_test.dart`, `comp01_purchase_dialog_test.dart`, `neg01_proposal_history_test.dart`, `ped01_chat_order_test.dart`, `ped01_profile_orders_test.dart`, `profile_notifications_test.dart`, `chat_flow_test.dart`, `chat_repository_test.dart`, `product_chat_navigation_test.dart`, `chat_contact_dialog_test.dart`): **31 pruebas aprobadas**.
- `test/ped01_profile_orders_test.dart` con `--dart-define=AGRO_PED01_ENABLED=true`: **4 pruebas aprobadas**. En la corrida combinada de `ped01_chat_order_test.dart` y `ped01_profile_orders_test.dart` con `AGRO_PED01_ENABLED=true` pasaron 10 casos funcionales y falló únicamente la aserción que verifica que `ped01Enabled` sea `false` por defecto.
- Respaldo legado (`AGRO_UNIFIED_CHAT_ENABLED=false`, `AGRO_NEG01_ENABLED=false`, `AGRO_COMP01_ENABLED=false`) en `chat_flow_test.dart` y `chat_repository_test.dart`: **7 pruebas aprobadas**.
- La compilación completa del árbol sigue bloqueada por los 12 conflictos pendientes de INT-04.5 e INT-04.6. Quedan pendientes la validación física en Android y cualquier prueba contra el entorno remoto.

## INT-04.5 · Administración, mapas y recorridos · 10 de diciembre de 2026

Inicio con 12 conflictos en `feature/products-crud`, HEAD `c90a73b` y MERGE_HEAD `6af2677`. Se resolvieron seis y el merge queda abierto con seis pendientes. `main` sigue en `3f0638e`.

| Archivo resuelto | Resolución |
| --- | --- |
| `admin_categories_service.dart` | Conserva las cuatro RPC administrativas y la invalidación de referencias solo tras guardar o eliminar correctamente. |
| `admin_categories_viewmodel.dart` | Mantiene búsqueda, contadores, recarga, control de escrituras simultáneas y mensajes por dependencias, permisos y datos inexistentes. |
| `admin_categories_view.dart` | Mantiene el diseño y filtros integrados, formulario y confirmación. Presenta publicaciones, recomendaciones y referencias del catálogo. Bloquea la eliminación si hay dependencias o falta el conteo de referencias. |
| `map_view.dart` | Integra carga y reintentos de teselas, filtros, panel de ruta, cancelación visual, distancia y duración. Conserva el consentimiento de ubicación y calcula solo hacia la zona pública. Eliminado el segundo botón de ruta que quedó de la fusión automática. |
| `frequent_point_form_view.dart` | Carga la preferencia de ubicación antes de solicitar permiso. Conserva selección manual, aviso de permisos y guarda contra resultados tardíos que pudieran reemplazar un punto elegido. |
| `supabase/functions/calculate-route/index.ts` | Coincide con main. Valida Bearer y usuario con Auth, valida coordenadas y parámetros, y reserva cuota mediante `ors01_reservar_consulta(p_usuario)` con el rol de servicio. Conserva timeout, manejo de errores, `Retry-After` y evita registrar coordenadas o credenciales. |

### Dependencias estrictas

- `app_router.dart` conserva una sola ruta de Recorridos y Puntos frecuentes. El modo visual Productor de admin se mantiene en consulta. `producer_map_entry.dart` excluye orgánicos y lotes sin saldo del mapa comercial. `canonical_profile_orders_view.dart` declara los pedidos de ese modo como solo lectura.
- `admin_producer_mode_test.dart` y `admin_producer_preview_test.dart` conservan las comprobaciones de sesión, rol, escrituras y acceso. Se ajustaron al destino Catálogo, al selector que convive con Vista previa y a la consulta opcional de avatar durante la hidratación. El ensayo de navegación espera las transiciones verificadas y usa un catálogo simulado.
- El registro se actualizó sin preparar el cambio de BOM que ya estaba en el árbol de trabajo.

### Contratos y permisos

Categorías usa `agro_admin_listar_categorias`, `agro_admin_crear_categoria`, `agro_admin_editar_categoria` y `agro_admin_eliminar_categoria`. Las funciones activas comprueban el rol y el borrado revalida dependencias en PostgreSQL. El estado de activación se conserva donde existe, en las referencias del catálogo agrícola. Las categorías carecen de operación instalada de activación o desactivación. El mapa de productos se apoya en la proyección de zonas públicas y conserva separados los puntos y recorridos privados del productor. El dashboard, Analytics, usuarios, productos, reportes y el contrato de perfil administrativo permanecen en la navegación integrada. No se introdujeron nuevas rutas de entrega, GPS en tiempo real ni intercambio de direcciones de PED-01.

### Resultados

- Análisis Dart focalizado de los módulos resueltos y sus dependencias directas sin incidencias. La corrida Flutter inicial obtuvo 65 aprobaciones y tres fallos en aserciones del selector o de la vista previa. La repetición de esos dos archivos aprobó sus 10 casos tras ajustar los escenarios de sesión, catálogo y transición. Los resultados proceden de una copia aislada sin recurso de entorno, con la variante de main de `admin_categories_test.dart` exclusivamente para el ensayo. El archivo real sigue en conflicto.
- Los ensayos locales de categorías aprobaron la búsqueda NFD, creación, edición, contadores, rechazo de productor y bloqueo por referencia. El arnés reversible recogió sus omisiones de fixture y confirmó la restauración de huellas. La prueba local de recorridos comprobó privacidad entre productores, comprador, administrador y anónimo, FK de puntos y rollback.
- calculate-route pasó autenticación, parámetros, coordenadas, cuota y errores del proveedor con mocks. PGlite comprobó 10 por minuto y 100 al día, aislamiento y reinicio de cuota. Se usaron datos sintéticos. La comprobación física, el despliegue y la validación remota quedan pendientes.
- Se verificaron las 46 versiones activas, las cuatro huellas de PED-01, los 13 excluidos y los respaldos. Quedan exactamente `agents/contratos_integracion_inventario.md` y los cinco conflictos de pruebas. Se conservan para INT-04.6 las expectativas de compatibilidad y de indicadores documentadas en INT-04.3 e INT-04.4.

## INT-04.6 · Conciliación final de pruebas y documentación · 10 de diciembre de 2026

Se resolvieron los seis conflictos restantes en `feature/products-crud`. El índice queda sin etapas sin resolver ni marcadores accidentales. `HEAD` y el respaldo `backup/products-crud-int-02-20261210` siguen en `c90a73b`. `MERGE_HEAD` sigue en `6af2677` y `main` en `3f0638e`. El merge queda abierto y sin commit para INT-05.

| Archivo conciliado | Cobertura o resultado |
| --- | --- |
| `test/admin_categories_test.dart` | Listado, búsqueda y contadores, alta, edición, errores de permiso, dependencias de publicaciones, recomendaciones y referencias, confirmación, recarga y diseño estrecho. |
| `test/auth_login_hydration_test.dart` | Restauración sin duplicar la consulta, sesión inicial, ingreso comprador/productor/admin, entrada administrativa dedicada y general, rol persistido, cambio de cuenta y rechazo de un desbloqueo anterior. |
| `test/chat05_realtime_test.dart` | Recarga y agrupamiento, enlaces de chat histórico, solicitud, NEG-01 y COMP-01, cierre de consulta pendiente y rechazo de suscripción de una cuenta anterior. |
| `test/product_direct_purchase_test.dart` | Recibos y diarios históricos en simulación. En la app, escritor y recibo antiguos permanecen bloqueados antes de la red y el intento local se conserva. El acceso COMP-01 es independiente del indicador legado. |
| `test/product_read_compatibility_test.dart` | Un fallo de categorías deja el catálogo disponible con aviso y filtros sin datos inventados. Mis publicaciones permite la lectura de admin limitada a su UUID bajo los permisos existentes. La supervisión conserva el filtro de publicación visible y las guardas de escritura se probaron con el selector de modo. Mantiene compatibilidad con unidad ausente y diagnósticos sin datos privados. |
| `agents/contratos_integracion_inventario.md` | Distingue contratos vigentes, comprobaciones sintéticas, antecedentes archivados, despliegue, piloto y validación física pendiente. Las guardas siguen impidiendo reconstruir la base desde cero. |

### Ajustes y verificaciones

`test/ped01_chat_order_test.dart` separa valor predeterminado, activación y desactivación explícitas. Los ocho indicadores coinciden con la configuración de referencia. PED-01 y el flujo legado quedan apagados por defecto. `chat_realtime.dart` conserva un flujo por cliente y cuenta y evita abrir el canal de una sesión anterior. `biometric_lock_gate.dart` vincula la respuesta de desbloqueo al usuario y revisión que solicitaron el aviso y conserva la posibilidad de reintentar.

- `flutter analyze --no-pub` en el árbol integrado sin incidencias. La corrida focalizada final aprobó **104 pruebas** con dos casos de indicador reservados para las variantes explícitas. En variantes separadas pasaron **11 casos** con PED-01 activo y **26 casos** con PED-01 y COMP-01 explícitamente apagados. Las pruebas utilizaron una copia sin el recurso de entorno, SDK local Flutter 3.47.6 y dobles para los servicios.
- PostgreSQL 17 local aprobó PED-01.2, PED-01.3 y PED-01.5 con datos sintéticos y confirmó las protecciones de reserva, cancelación, concurrencia con ventas y continuidad de pedidos ocultos. Node y PGlite aprobaron los ensayos de avisos y FCM por evento y dispositivo, con permisos, deduplicación y reintentos. No hubo operaciones en Supabase.
- Se cotejaron las 46 versiones activas por nombre y blob, las cuatro huellas de PED-01, las 11 copias exactas de INT-04.1, la ausencia de rutas duplicadas y los 13 archivos excluidos con sus huellas. El ZIP de INT-01 se conserva. Las RPC comerciales legadas permanecen detrás del bloqueo de ejecución de la app.
- `git diff --cached --check` señaló únicamente dos líneas vacías finales preexistentes. Proceden del piloto de inventario archivado del checkpoint y de `supabase/reversion/calculate-route_v8/index.ts` de main. Se conservaron sus bytes. El ajuste previo del BOM de este registro y el registrador generado de macOS permanecen fuera del índice de esta etapa.

INT-05 queda pendiente para la suite completa, la compilación Android y los ensayos integrales. Sigue pendiente la comprobación física de PED-01, Realtime y FCM.

## INT-05 · Validación integral local · 11 de diciembre de 2026

### Estado del merge e integridad

`feature/products-crud` sigue en `c90a73b`, con `MERGE_HEAD` y `origin/main` en `6af2677`, `main` en `3f0638e` y el checkpoint `backup/products-crud-int-02-20261210` en `c90a73b`. Cero entradas sin resolver y cero marcadores accidentales en las rutas revisadas. `git diff --cached --check` conserva dos avisos heredados de línea vacía final en el piloto SQL archivado y la copia de reversión `calculate-route_v8/index.ts`.

Se comprobaron 46 versiones activas únicas y sus blobs de procedencia. Las cuatro migraciones PED-01 coinciden con el checkpoint y con las huellas del respaldo de INT-01. Los once SQL de `supabase/historico_no_ejecutar/int-04.1/` coinciden con las huellas originales. Los trece excluidos mantienen ruta y huella y siguen fuera del índice. Coincidieron la huella del ZIP de INT-01, las de los dos ZIP históricos y los 175 archivos del respaldo extraído. Los marcadores históricos requieren el esquema vigente y sus guardas. Los ensayos sobre bases sintéticas usan los arneses históricos correspondientes.

### Herramientas y pruebas Flutter

Flutter 3.47.6 y Dart 3.13.5 locales. CI fija Flutter 3.47.7. Gradle 9.3.1 arrancó con el JBR 25.0.3 instalado. Android declara AGP 9.1.1, plugin Kotlin 2.4.10 y destino JVM 17. `pub get --offline --enforce-lockfile` resolvió el manifiesto con el lockfile intacto en la copia de QA. `flutter analyze --no-pub` terminó sin incidencias en el repositorio.

- `flutter test --no-pub --no-test-assets --reporter expanded` en el árbol real arrojó 478 aprobadas, 8 fallidas y 2 omitidas. Las ocho dependían del paquete de recursos visuales de marca, mapa, inicio o bienvenida. Se contrastaron con la copia local y sus recursos normales.
- Suite completa con recursos y manifiesto de QA que solo omite la declaración de `.env` arrojó 486 aprobadas, 0 fallidas y 2 omitidas por los indicadores por defecto. Una corrida de preparación de esa copia había omitido tres archivos de plataforma y el README, requeridos por cuatro pruebas. Se agregaron esas entradas de prueba desde el árbol integrado.
- Con los indicadores del piloto pasaron 74 casos, con 0 fallidas y 2 omitidas por configuración. Las pruebas de compra previa a PED-01 y de sondeo con indicadores apagados se ejecutaron en la configuración que ejercita esa expectativa. Con indicadores comerciales explícitamente apagados se obtuvieron 76 aprobadas, 0 fallidas y 4 omitidas por configuración. El primer intento amplio incluyó un archivo de soporte sin `main` y cuatro casos que suponían indicadores incompatibles con el perfil activo.
- Recuento por archivo y nombre en la unión de la suite final y las dos matrices arrojó 488 aprobadas, 0 fallidas y 0 omitidas en todas las configuraciones. Los fallos de preparación se resolvieron en el entorno de ensayo. El único archivo actualizado en el repositorio es este registro.

Por defecto, Chat unificado, NEG-01 y COMP-01 están activos. Inventario, ventas externas, PED-01, edición administrativa de perfil y escritor comercial legado requieren activación explícita. Con el perfil de QA se mantiene apagada la escritura legada, se ejercitan COMP-01, NEG-01 y PED-01 y se conservan las operaciones pendientes para verificación manual. Los escenarios locales cubren separación de roles y modo Productor del administrador, aislamiento de sesiones y suscripciones en Flutter, recibos e idempotencia. La entrega real de eventos Realtime y FCM sigue pendiente de dos dispositivos.

### PostgreSQL local y Edge

- En PostgreSQL 17, CHAT-03 y PED-01.2, .3 y .4 aprobaron concurrencia, permisos, privacidad, reservas, recibos, entrega, cancelación y reversión. PED-01.5 y .6 también aprobaron. Los primeros intentos de ambos agotaron el límite del arnés durante la creación de la base. Se repitieron en un clúster desechable nuevo con sincronización a disco desactivada y un límite de sentencia ampliado en memoria. La repetición verificó Mis pedidos y la reversión del lote en conexiones independientes. Los dos ajustes se limitaron al ensayo local.
- En PGlite pasaron inventario e historial, ventas externas, NEG-01, COMP-01, cierre del escritor legado, avisos transaccionales, deduplicación y reintentos FCM, cuota y privacidad de recorridos. El arnés de categorías usó el SQL archivado desde su ubicación actual y aprobó los bloqueos por dependencias con datos sintéticos. Sus escenarios omitieron casos cuando faltaban las identidades requeridas o había efectos de trigger o regla sin auditar. El ensayo de recorridos comprobó el rollback y cero filas residuales.
- Los ensayos de `send-push` y `calculate-route` con simulaciones pasaron, incluidos autenticación, cuotas, recuperación por dispositivo y rutas de avisos. Los archivos de ambas funciones coinciden con `6af2677`, cuya evidencia archivada registra `send-push` v14 y `calculate-route` v9 con verificación JWT y equivalencia de código. La integración local no aporta un cambio que requiera redespliegue. La versión remota actual y el recorrido completo quedan pendientes de confirmación autorizada.

### Android e INT-06

APK de depuración pendiente. `pubspec.yaml` declara `.env` como recurso y `lib/main.dart` lo carga al arrancar. Empaquetar el proyecto real incluiría dicho archivo, y la validación actual excluye acceder a su contenido o copiarlo al APK. La copia aislada se usó para pruebas Flutter y no para generar un APK. Falta una configuración autorizada para compilar la aplicación real en INT-06.

Con autorización de INT-06 y la configuración de arranque aprobada, ejecutar desde la raíz de Agro en dos consolas PowerShell:

```powershell
$agroFlags = @(
  '--dart-define=AGRO_UNIFIED_CHAT_ENABLED=true'
  '--dart-define=AGRO_INVENTORY_ENABLED=true'
  '--dart-define=AGRO_EXTERNAL_SALES_ENABLED=true'
  '--dart-define=AGRO_NEG01_ENABLED=true'
  '--dart-define=AGRO_COMP01_ENABLED=true'
  '--dart-define=AGRO_PED01_ENABLED=true'
  '--dart-define=AGRO_COMMERCIAL_NEGOTIATION_ENABLED=false'
  '--dart-define=AGRO_ADMIN_PROFILE_EDITING=false'
)
flutter devices
# Ejecutar una línea de arranque por consola y repetir la declaración de $agroFlags.
flutter run --debug -d 28cfed8e @agroFlags
flutter run --debug -d 105d60eb0506 @agroFlags
```

1. Entrar como comprador y productor en terminales distintos. Comprobar biometría, cierre de sesión e inicio con otra cuenta. Con un administrador, alternar Administrador ↔ Productor con la misma sesión y comprobar la separación de permisos y el acceso al módulo administrativo.
2. Abrir COMP-01 y NEG-01 desde producto y Chat. Aceptar un acuerdo y verificar que no cambia el saldo. Si el piloto de Mango sigue vigente para ese productor y producto, confirmar una vez y verificar reserva, reintento/recibo e historial en Mis pedidos. Si venció, verificar la denegación y usar pedidos existentes para comprobar entrega sin segundo descuento, cancelación y recuperación apta, según los datos autorizados.
3. Verificar conversaciones, lecturas y adjuntos entre participantes con Realtime. Recibir FCM en primer plano, segundo plano y arranque en frío. Abrir el aviso correcto una sola vez. Cambiar de sesión y contrastar que pedidos, mensajes, avisos y recibos ajenos permanecen fuera de alcance.
4. Revisar catálogo y sus filtros, autocompletado, paginación, publicaciones y ofertas orgánicas. Con permisos vigentes, comprobar inventario y ventas externas, actualización del saldo, historial y protección del stock comprometido.
5. Revisar paneles y categorías, mapa con ubicación autorizada y denegada, puntos frecuentes y privacidad de recorridos, previsualización de ruta y clima. Registrar dispositivo, cuenta de prueba, acción y resultado.

El merge permanece abierto. La etapa física, la comprobación de vigencia del piloto y las verificaciones remotas quedan pendientes.

## INT-05.1 · Configuración pública de arranque Android

El arranque obtiene `SUPABASE_URL` y `SUPABASE_ANON_KEY` mediante `String.fromEnvironment`. Si falta cualquiera, la pantalla informa que a la compilación le falta la configuración pública, sin mostrar valores ni intentar una conexión. La inicialización de Supabase, la recuperación de sesión y la inicialización Android de Firebase conservan su secuencia con configuración válida.

Se retiraron la entrada de `.env` en recursos, el paquete `flutter_dotenv` del manifiesto y el lockfile, y el paso de CI que creaba un archivo vacío. La resolución offline con lockfile obligatorio pasó. Se comprobó que el código, las pruebas y CI quedaron sin referencias a dotenv. La guía histórica conserva sus instrucciones previas. Para esta compilación aplican los comandos de este asiento.

### APK y arranque con los indicadores de INT-06

La plantilla `../Agro-INT05.1-android-public.json` está fuera del repositorio. Completar manualmente los dos campos vacíos con la URL y la clave pública autorizada del proyecto. La plantilla ya contiene los ocho indicadores de la etapa. Los valores que recibe Flutter quedan en el APK, por lo que los secretos del servidor deben permanecer en su entorno.

Desde la raíz de `Agro`, con el archivo completado y la autorización correspondiente:

```powershell
$publicConfig = (Resolve-Path -LiteralPath '..\Agro-INT05.1-android-public.json').ProviderPath
flutter build apk --debug --dart-define-from-file="$publicConfig"
# Para INT-06, ejecutar un arranque por consola.
flutter run --debug -d 28cfed8e --dart-define-from-file="$publicConfig"
flutter run --debug -d 105d60eb0506 --dart-define-from-file="$publicConfig"
```

### Verificación

`flutter analyze --no-pub` terminó sin incidencias. Aprobaron 27 pruebas focalizadas de arranque y autenticación, incluida la prueba del aviso cuando faltan las definiciones públicas. La suite general de INT-05 no se repitió.

La generación de la APK con los valores autorizados y las pruebas físicas quedan pendientes. El merge permanece abierto con `HEAD` en `c90a73b` y `MERGE_HEAD` en `6af2677`, sin entradas sin resolver. Las 46 migraciones activas, el SQL histórico y los 13 archivos excluidos se conservaron. El archivo `.env` local permaneció fuera de estas operaciones.

## INT-06.4 · Diagnóstico de confirmación de Lechuga · 14 de diciembre de 2026

Compra directa reportada de 15 unidades a USD 0,25 (USD 3,75), con 20 unidades libres. El acuerdo aparece pendiente en ambas cuentas, probadas sucesivamente en un solo Android al cerrar e iniciar sesión. Esto comprueba el estado mostrado en cada sesión y deja pendiente la entrega simultánea por Realtime. La inspección inicial reportó inventario sin incorporar y piloto inactivo. Si ambos seguían así al confirmar y la función desplegada coincide con la local, la primera barrera del escritor es el piloto y devuelve `42501`. Con piloto válido pero libro sin apertura o sin conciliación devuelve `23514`. Falta el resultado del SQL posterior y el error del intento original para atribuirle una causa exacta. La plantilla local de piloto termina en `ROLLBACK`; comprobar el cierre del SQL que efectivamente se ejecutó, la identidad del titular y la caducidad.

- `CanonicalPurchaseCard` muestra el acuerdo aceptado y monta `ChatOrderSection` con PED-01 activo. El acuerdo puede seguir rotulado como aceptado tras el éxito, pero debajo debe aparecer el pedido. La sección toma `confirmar` de `agro_consultar_pedido_acuerdo`. El SQL local solo lo devuelve al productor titular para la versión aceptada, con fase, saldo, libro y piloto válidos. Si esos requisitos nunca estuvieron vigentes, una respuesta fresca del contrato local no explica ese botón para el mismo acuerdo. Comprobar identidad del acuerdo, versión desplegada y antigüedad de la lectura.
- `ChatOrderSection` envía `p_negociacion` (UUID del acuerdo, distinto del UUID del producto), `p_propuesta` (UUID de la propuesta vigente) y `p_version` (versión aceptada, 1 en compra directa). El repositorio añade `p_clave` (UUID del intento). Coinciden con `public.agro_confirmar_pedido(uuid,uuid,integer,uuid)` de 20261209000001. La revisión del ciclo corresponde a `agro_operar_pedido`. El escritor es `SECURITY DEFINER` con ejecución para `authenticated`; comprueba `auth.uid()`, rol persistido `producer`, titularidad, contexto y fase. Un `PGRST202` con firma y nombres correctos en PostgreSQL orienta a exposición o caché de esquema de PostgREST.
- `_fresh` indica que hubo una lectura válida, sin TTL. Caducar el piloto o cambiar el inventario mientras el diálogo está abierto no obliga a releer antes del envío. El escritor sí revalida. El mensaje pendiente aparece cuando la vista no tiene pedido ni acción de confirmación. Flutter traduce el SQLSTATE a un aviso, pierde el detalle de servidor y una recuperación posterior puede limpiar el aviso. El búfer Flutter del único Android accesible por ADB no contenía coincidencias con los nombres de estas RPC ni los códigos buscados. Revisar la respuesta del intento original en los logs API/PostgREST, por hora y ruta, compartiendo solo código y mensaje sin cabeceras, tokens ni claves.
- El diario `agro.ped01.<cuenta>.<acuerdo>` guarda RPC y argumentos antes del envío. Al abrir o volver se consulta el recibo para el mismo actor, acuerdo y clave. Si está ausente se conserva el intento y el reenvío explícito usa la misma clave. La implementación elimina el asiento al recibir éxito o ciertos rechazos PostgREST, incluidos `42501`, `23514` y `PGRST202`. Conservar lo que siga pendiente y consultar el recibo antes de cualquier reenvío. Un recibo de otra clave no identifica el intento original.
- La RPC confirma en una transacción el pedido, reserva, movimiento 20 → 5, saldo del producto, recibo y señal `neg01_actualizaciones`. Chat relee tras el intento y Chat y Mis pedidos usan la señal de Realtime para releer sus RPC. El respaldo periódico de Realtime actúa cuando el canal está desconectado. `MarketplaceRevision` invalida cachés en el proceso que obtiene un éxito o recupera el recibo. El otro teléfono depende de sus propias recargas para el catálogo. Si SQL confirma la transacción y la lectura manual muestra el pedido, investigar recepción de Realtime o refresco de catálogo. Si SQL devuelve saldo 20 sin pedido, reserva ni recibo, investigar rechazo o ausencia de envío antes de atribuirlo a caché.
- Corrección mínima según evidencia. Si falta el requisito remoto, conciliar la apertura y comprobar el permiso temporal PED-01 del titular con el procedimiento autorizado. Si el botón quedó obsoleto, releer la proyección justo antes del envío y conservar un aviso accionable al perder elegibilidad. Si la firma falta o difiere, conciliar el contrato desplegado; si coincide y hay `PGRST202`, verificar exposición y caché de esquema. Si el SQL muestra éxito, limitar el ajuste al lector, Realtime o caché que falle.

### Verificación local

Con PED-01 activo aprobaron 11 pruebas focalizadas de pedidos y Realtime. Las dos pruebas reservadas para otras configuraciones del indicador se omitieron. El merge sigue abierto (`HEAD c90a73b`, `MERGE_HEAD 6af2677`), con 46 migraciones activas. La consulta siguiente se cotejó con las migraciones locales y queda pendiente de ejecución en el proyecto compartido.

### Consulta de solo lectura para Supabase

Ejecutar con el rol autorizado del SQL Editor para las tablas privadas. La primera consulta verifica firmas, ACL y huella de la definición instalada, incluso si falta alguna RPC. La segunda muestra una fila por acuerdo del producto, o el producto aunque todavía no tenga acuerdo. Localizar el acuerdo por UUID y condiciones pactadas. El permiso se cruza con el titular actual y se devuelve también su coincidencia con el productor del acuerdo. No se muestran claves del diario.

```sql
SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS firma,
       p.prosecdef AS security_definer,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') AS ejecuta_authenticated,
       has_function_privilege('anon', p.oid, 'EXECUTE') AS ejecuta_anon,
       md5(pg_get_functiondef(p.oid)) AS huella
FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
WHERE s.nspname = 'public' AND p.proname IN
  ('agro_confirmar_pedido','agro_consultar_pedido_acuerdo',
   'agro_consultar_recibo_pedido','agro_listar_mis_pedidos')
ORDER BY 1, 2;

SELECT EXISTS (
  SELECT FROM pg_publication_tables
  WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
    AND tablename = 'neg01_actualizaciones'
) AS senal_publicada_en_realtime;

SELECT statement_timestamp() AS consultado_en, p.id_producto, f.nombre_fase,
       p.estado_publicacion, p.cantidad_disponible AS libre_producto, p.unidad_medida,
       u.tipo AS ultimo_tipo, u.saldo_posterior AS libre_libro, u.unidad_medida AS unidad_libro,
       EXISTS (SELECT FROM public.movimientos_inventario a
               WHERE a.id_producto = p.id_producto AND a.tipo = 'apertura') AS tiene_apertura,
       t.nombre_tipo AS rol_titular, n.id_productor = p.id_productor AS titular_del_acuerdo,
       pi.vence_en, coalesce(pi.vence_en > statement_timestamp(), false) AS piloto_activo,
       n.id_negociacion, n.id_conversacion, n.origen, n.estado AS estado_acuerdo,
       c.habilitada_en, q.id_propuesta, q.version, q.estado AS estado_propuesta,
       q.cantidad, q.unidad, q.precio_unitario, q.total, q.moneda,
       o.id_pedido, o.estado_pedido, o.confirmado_en, o.version_propuesta,
       coalesce(o.revision_ciclo, 0) AS revision_ciclo, r.id_reserva,
       m.id_movimiento, m.cantidad AS reservado, m.saldo_anterior, m.saldo_posterior,
       rc.resultados AS recibos_confirmacion, rt.revision AS revision_realtime
FROM public.productos p
LEFT JOIN public.fases_comercializacion f ON f.id_fase = p.id_fase_actual
LEFT JOIN public.usuarios titular ON titular.id_usuario = p.id_productor
LEFT JOIN public.tipos_usuario t ON t.id_tipo_usuario = titular.id_tipo_usuario
LEFT JOIN private.ped01_confirmacion_piloto pi
  ON pi.id_producto = p.id_producto AND pi.id_actor = p.id_productor
LEFT JOIN private.negociaciones_comerciales n ON n.id_producto = p.id_producto
LEFT JOIN private.propuestas_comerciales q
  ON q.id_negociacion = n.id_negociacion AND q.id_propuesta = n.id_propuesta_actual
LEFT JOIN public.conversaciones_privadas c ON c.id_conversacion = n.id_conversacion
LEFT JOIN public.pedidos o ON o.id_negociacion = n.id_negociacion
LEFT JOIN private.reservas_pedido r ON r.id_pedido = o.id_pedido
LEFT JOIN public.movimientos_inventario m ON m.id_reserva = r.id_reserva AND m.tipo = 'reserva'
LEFT JOIN public.neg01_actualizaciones rt ON rt.id_conversacion = n.id_conversacion
LEFT JOIN LATERAL (
  SELECT jsonb_agg(x.recibo->>'resultado' ORDER BY x.recibo->>'resultado') AS resultados
  FROM private.recibos_pedido x
  WHERE x.id_pedido = o.id_pedido AND x.id_actor = n.id_productor
    AND x.argumentos = jsonb_build_array(n.id_negociacion, o.id_propuesta, o.version_propuesta)
) rc ON true
LEFT JOIN LATERAL (
  SELECT tipo, saldo_posterior, unidad_medida FROM public.movimientos_inventario l
  WHERE l.id_producto = p.id_producto ORDER BY l.id_movimiento DESC LIMIT 1
) u ON true
WHERE p.id_producto = 'abb2f1b5-6b83-480d-854a-6758d9fd2d69'::uuid
ORDER BY n.creado_en DESC;
```

## INT-06.4.1 · Navegación desde Mis pedidos · 14 de diciembre de 2026

La pantalla roja se reprodujo en una prueba con GoRouter y el mismo orden de páginas que en Android. Desde Inicio se apila Mis pedidos en el navegador raíz. Al hacer `push` de `/chat/:roomId`, GoRouter vuelve a incorporar el `StatefulShellRoute` de mercado por encima de Mis pedidos. Las dos páginas del shell reservan la misma `Page.key` y Flutter falla en `_debugCheckDuplicatedPageKeys`. Afecta incluso a la primera apertura, con independencia de que los pedidos compartan una sala. Las `ValueKey` de las tarjetas y las claves globales del chat no son la causa.

La apertura desde el listado y el detalle de Mis pedidos usa `/profile/orders/chat/:roomId`, una ruta del navegador raíz con la misma `ChatRoomView` y una barra propia para regresar y consultar el contacto. Se conserva el ID de sala y el detalle vuelve al acuerdo que ya estaba abierto. La ruta hereda la clasificación de mercado de Mis pedidos y aplica el modo de solo lectura de administrador en vista Productor. Las rutas de chat principal y notificaciones conservan su resolución y sus parámetros.

La regresión recorre Inicio → Mis pedidos → conversación → Atrás para dos pedidos con acuerdos distintos en una misma sala y para un tercer pedido en otra sala. Otra prueba cubre la apertura desde el detalle y su recarga al regresar. La reproducción previa a la corrección obtuvo la aserción exacta de Android. Queda pendiente repetir el recorrido en el teléfono con la compilación corregida.

`flutter analyze --no-pub` terminó sin incidencias. Con PED-01 activo pasaron las 16 pruebas focalizadas de Mis pedidos, Realtime y modo Productor del administrador. Merge abierto en `feature/products-crud` (`HEAD c90a73b`, `MERGE_HEAD 6af2677`), con las 46 migraciones activas.
