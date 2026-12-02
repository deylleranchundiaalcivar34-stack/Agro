# Etapa 03: consulta administrativa de publicaciones agrícolas (RF-ADM03)

La consulta es de solo lectura y devuelve publicaciones de distintos productores. La RPC valida `auth.uid()` y `private.has_role('admin') IS TRUE`; incluye fotos, descripciones y recomendaciones, y devuelve precio nulo para productos orgánicos. Los contadores aplican búsqueda, categoría y visibilidad antes del filtro de fase.

## Resultados reales comunicados

Según la validación manual comunicada por el usuario, la prueba SQL reversible terminó sin errores y se verificó su `ROLLBACK`. Posteriormente se instaló manualmente `agro_admin_listar_productos` en Supabase. La revisión comunicada indica propietario `postgres`, `SECURITY DEFINER` activo, `search_path=pg_catalog, pg_temp`, `authenticated_execute=true` y `anon_execute=false`. En esta actualización no se ejecutó SQL remoto ni se verificó de nuevo el despliegue.

Se comunicaron **22 de 22 comprobaciones funcionales aprobadas en un teléfono Android**: inicio de sesión administrativo; publicaciones de varios productores; búsqueda por producto y productor; filtros por categoría, fase y visibilidad; contadores y paginación; fotos, cantidad, unidad, precio y descripción; detalle de solo lectura; productos orgánicos sin precio y con recomendaciones; ausencia de navegación administrativa para comprador y productor; conservación del catálogo comercial y Mis publicaciones. Este resultado es evidencia funcional reportada, no equivale a una prueba de llamadas directas a la RPC con esos roles.

## Pruebas SQL con identidades simuladas

El usuario comunicó como satisfactorias las pruebas SQL con identidades simuladas de administrador, comprador y productor. El guion `agents/pruebas_admin_etapa_03.sql` selecciona identidades existentes por `id_tipo_usuario`, comprueba `private.has_role` y captura denegaciones esperadas. Los claims se configuran dentro de la transacción; no prueban emisión o validación real de JWT ni solicitudes de clientes reales. Los avisos `SIN DATOS` deben examinarse al interpretar cobertura.

El guion incluye una creación temporal y termina con `ROLLBACK`; su mensaje de éxito aparece antes de este y no confirma por sí mismo que el rollback haya terminado. Como la RPC ya está instalada, su `CREATE FUNCTION` fallará en un entorno donde exista la misma firma. Si se desea repetir, revisar primero el guion y usar un entorno de pruebas apropiado donde la firma no exista; no retirar ni reemplazar la RPC instalada para esta prueba sin autorización expresa.

## Verificaciones automatizadas y estáticas

- `flutter analyze --no-pub`: finalizó con código 0 y `No issues found!` (217,1 s).
- `flutter test`: finalizó con código 0 y `All tests passed!` (256 pruebas). Algunas pruebas imprimen errores de acceso y lectura simulados como parte de sus casos esperados.
- Los primeros intentos de ambos comandos en el entorno restringido se interrumpieron tras permanecer sin salida; no se consideraron aprobados. Los resultados anteriores corresponden a ejecuciones posteriores con acceso a la caché del SDK.

La revisión estática de esta actualización comprueba UTF-8 y conservación de la selección automática, el aviso y la estructura transaccional del guion. No equivale a ejecutar SQL ni a verificar el estado de Supabase.

## Seguridad pendiente y mecanismos existentes

`test/admin_products_service_test.dart` usa `MockClient` para devolver una respuesta HTTP 403 con código `42501` y comprobar su propagación. `test/admin_navigation_test.dart` comprueba localmente la redirección de roles. Ambas son pruebas simuladas: no prueban autorización en el servidor. `test/product_integration_test.dart`, pese a su nombre, comprueba un modelo local y no es una prueba de sesión real. No se encontró una suite `integration_test` dedicada a este recorrido.

El proyecto ya cuenta con `SupabaseClient`, inicio de sesión mediante `signInWithPassword` y la invocación `client.rpc` en `AdminProductsService`. Para verificar la denegación real en una futura prueba autorizada, se pueden usar sesiones separadas y reales de comprador y productor en un entorno de pruebas, llamar directamente a `agro_admin_listar_productos` con cada sesión y comprobar el error de autorización `42501` y que no se devuelvan datos; contrastar con un administrador real como control positivo. No registrar tokens, contraseñas ni datos personales. Estas llamadas no se ejecutaron en esta actualización.

También quedan pendientes una comprobación real de acceso anónimo y sin identidad por el canal de cliente, la revisión de privilegios efectivos y de las dependencias de `private.has_role` en el entorno correspondiente, y la confirmación de que los casos relevantes con datos existentes se ejercitaron. La ausencia del menú administrativo no garantiza por sí sola la denegación de acceso directo. El propietario `postgres` dispone de BYPASSRLS: la función debe mantener su validación interna y revisarse ante cambios de firma, permisos, dependencias o columnas.

## Reversión

La retirada de la RPC instalada requiere autorización expresa y comprobación previa de dependencias. Eliminar la función impediría la consulta administrativa de productos hasta reinstalar una versión válida; no se realizó ninguna retirada en esta actualización.
