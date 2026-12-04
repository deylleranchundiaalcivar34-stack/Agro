# Etapa 04.1: listado administrativo de categorías

## Cierre: resultados comunicados posteriormente

El usuario comunicó que la prueba SQL reversible se ejecutó sin errores y que verificó el `ROLLBACK`. Instaló manualmente `agro_admin_listar_categorias(text)` con propietario `postgres`, `SECURITY DEFINER`, `search_path=pg_catalog, pg_temp`, `authenticated_execute=true`, `anon_execute=false`, `service_role_execute=false` y ACL `{postgres=X/postgres,authenticated=X/postgres}`. Estos resultados actualizan las referencias históricas siguientes a pruebas e instalación pendientes; no se consultó Supabase durante esta actualización.

En Android se aprobaron 26 de 26 comprobaciones funcionales: listado, búsqueda, contadores, recarga, navegación e indicadores de dependencias. Legumbres y Verduras no muestran el indicador porque tienen cero productos y recomendaciones; las categorías con productos lo muestran correctamente. Quedan pendientes las pruebas de autorización mediante sesiones reales y la cobertura de recomendaciones con conteos positivos. Las 259 pruebas Flutter y el análisis sin incidencias se detallan abajo.

Se preparó una consulta de solo lectura y la pantalla administrativa para listar y buscar categorías. Las tarjetas muestran productos de todas las fases y estados, recomendaciones específicas y un indicador cuando existe alguna dependencia. Los tres contadores son globales e independientes de la búsqueda. No se añadieron acciones de gestión ni estados de activación.

## Backend y seguridad

La migración local `supabase/migrations/20261127000000_admin_listar_categorias.sql` define `agro_admin_listar_categorias(text)` con propietario `postgres`, `SECURITY DEFINER`, `search_path=pg_catalog, pg_temp`, comprobación de `auth.uid()` y `private.has_role('admin')`, y límite de 200 caracteres. La búsqueda usa `lower`, `btrim` y `strpos` literalmente, sin tratar `%` ni `_` como comodines; el orden es por nombre e ID. `NULL` y cadenas de más de 200 caracteres se rechazan con `22023`.

Los conteos por categoría se calculan en subconsultas independientes, sin multiplicar productos y recomendaciones. Los contadores globales incluyen todas las categorías y no cambian con la búsqueda. Solo se cuentan recomendaciones cuyo ID corresponde a la categoría; las generales con ID nulo no se asignan a ninguna. La respuesta no está paginada, decisión adecuada para el tamaño comunicado actualmente, pero debe revisarse si el catálogo crece.

Se revoca EXECUTE de `PUBLIC`, `anon`, `authenticated` y `service_role` sobre la nueva función y se concede a `authenticated`; la migración comprueba ACL adicionales y permisos efectivos de `anon` y `service_role` antes de terminar. Si hay concesiones predeterminadas o membresías incompatibles, la instalación abortará y deben revisarse; esto no constituye una auditoría exhaustiva de todos los roles heredados. `postgres`, como propietario, conserva sus derechos y puede omitir RLS: la validación interna es indispensable.

La migración **no se ejecutó ni instaló**. Antes de instalarla con autorización, revisar definición existente, versión, dependencias, roles y ACL efectivas de todos los roles relevantes; ejecutar primero una prueba reversible en un entorno apropiado y probar con sesiones reales de administrador, comprador, productor, anónimo y service_role. Verificar `42501`, parámetros inválidos, búsqueda, resultados y conteos globales frente a tablas, así como la falta de escrituras. La instalación y las pruebas remotas no están acreditadas por el análisis local.

Los permisos amplios comunicados en categorías, recomendaciones y secuencia permanecen pendientes de revisión para 04.2. No se modificaron RLS, tablas, secuencias, roles, permisos existentes sobre productos ni sus triggers.

## Flutter y recomendaciones

El modelo, servicio, repositorio y ViewModel de categorías siguen el patrón administrativo existente. La vista distingue carga, error y reintento, resultados vacíos y recarga; descarta respuestas antiguas ante búsquedas concurrentes. No inventa categorías ni recomendaciones si falla la RPC.

En el código actual, las recomendaciones orgánicas se leen de Supabase: primero las específicas de la categoría y, si no hay, hasta una recomendación general con ID nulo. No se encontró contenido de respaldo fijo en Flutter. Los conteos comunicados por el usuario no explican por sí solos las recomendaciones vistas anteriormente en otro momento o contexto.

## Verificaciones

### Guion SQL reversible preparado

Se creó `agents/pruebas_admin_etapa_04_1.sql`; no se encontró previamente otro guion equivalente. Contiene una copia de la migración sin su `BEGIN`/`COMMIT` exteriores, dentro de una única transacción de prueba con `REPEATABLE READ` y `ROLLBACK`. Es necesario ejecutarlo completo en una sola sesión como `postgres` en un entorno de pruebas donde la firma todavía no exista. Si ocurre un error, ejecutar `ROLLBACK` en esa sesión y confirmar su cierre. El `SELECT` de éxito aparece antes del `ROLLBACK` y, por tanto, no demuestra por sí solo que se haya revertido.

El guion selecciona identidades por `id_tipo_usuario` y verifica sus roles, simula claims, contrasta denegaciones con SQLSTATE y mensaje específico, y compara dinámicamente el JSON, los conteos, orden y búsquedas con los datos existentes. Los avisos `SIN DATOS` indican casos no cubiertos; la ausencia de recomendaciones específicas, productos o nombres representativos no se considera aprobación de esos casos. La verificación de ACL y permisos efectivos de `anon` y `service_role` no sustituye una auditoría de todas las membresías de roles. Las pruebas simuladas no demuestran autenticación real, RLS ni llamadas mediante la API.

En esta preparación no se ejecutó SQL ni se instaló la RPC. Las pruebas funcionales y de seguridad del guion, la verificación del `ROLLBACK`, la revisión del despliegue y las sesiones reales siguen pendientes. Revisar que el esquema y las identidades existan en el destino antes de ejecutarlo; una firma ya instalada hace fallar `CREATE FUNCTION` y no se debe borrar para permitir esta prueba.

La comprobación estática confirmó que el archivo existe, es UTF-8 sin U+FFFD, incluye la migración idéntica sin su transacción exterior y contiene un `BEGIN` y un `ROLLBACK` sin `COMMIT` intermedio. No se encontró un analizador PostgreSQL local; la revisión textual no acredita sintaxis ni ejecución en PostgreSQL.

- `flutter analyze --no-pub`: sin incidencias, código 0.
- `flutter test test/admin_categories_test.dart test/admin_navigation_test.dart`: 6 pruebas aprobadas; usa respuestas simuladas.
- `flutter test`: 259 pruebas aprobadas, código 0. Los mensajes de errores que aparecen en algunos casos corresponden a respuestas simuladas esperadas.
- Revisión de codificación: UTF-8 válido y sin U+FFFD en los archivos verificados. La migración se revisó estáticamente, sin ejecución ni análisis sintáctico de PostgreSQL.
- El primer intento de `dart format` en el entorno restringido quedó sin salida y se interrumpió; el intento posterior con acceso a la caché del SDK terminó correctamente.
- Pendientes: pruebas SQL reales y reversibles, instalación autorizada, sesiones reales y comprobación visual en teléfono.
