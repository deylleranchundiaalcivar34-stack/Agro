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
