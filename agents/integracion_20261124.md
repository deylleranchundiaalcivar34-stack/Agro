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
