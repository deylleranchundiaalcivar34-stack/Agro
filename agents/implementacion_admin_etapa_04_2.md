# RF-ADM04.2 — Creación y edición administrativa de categorías

## Cierre del bloque de seguridad de roles

La usuaria confirmó la instalación manual en Supabase de `supabase/migrations/20261201000000_seguridad_tipos_usuario.sql`. El error inicial `42601: syntax error at end of input` quedó corregido al encerrar el `CASE` entre paréntesis en `DO $verificacion$`. Se registraron **17 comprobaciones SQL, 11 aprobadas y 6 omitidas**. La comparación de las fotografías verificó el `ROLLBACK` con la misma huella antes y después, `f959c17659b479a284c88c4f35fed79e`.

Permisos efectivos finales comunicados para `tipos_usuario` y su secuencia:

| Rol | Tabla | Secuencia |
| --- | --- | --- |
| `anon` | Sin SELECT, INSERT, UPDATE, DELETE ni TRUNCATE | Sin SELECT, UPDATE ni USAGE |
| `authenticated` | SELECT permitido. INSERT, UPDATE, DELETE y TRUNCATE denegados | Sin SELECT, UPDATE ni USAGE |
| `postgres` y `service_role` | Permisos consultados conservados | SELECT, UPDATE y USAGE conservados |
| `agro_direct_sale_executor` | Sin permisos generales. SELECT por columna en `id_tipo_usuario` y `nombre_tipo` | Sin SELECT, UPDATE ni USAGE |

La usuaria comunicó **19/19 comprobaciones reales aprobadas en Android** tras la instalación. Administrador 5/5, comprador 4/4, productor 5/5, transiciones comerciales 3/3 y registro 2/2. Las transiciones comerciales funcionaron después de instalar la migración. Estos resultados funcionales mantienen las seis omisiones en el resumen SQL.

En `usuarios_update_self`, la inspección previa comunicada mostró que `private.is_assignable_role` solo admite los roles `producer` y `buyer` para la actualización del perfil propio. El cliente consulta `tipos_usuario` y actualiza `usuarios.id_tipo_usuario`. Los intentos de escritura directa no autorizada, asignación indebida de admin, autorización mediante JWT reales y otras verificaciones sin ejecutar siguen pendientes. El detalle está en [Seguridad de asignación de roles](seguridad_asignacion_roles.md).

## Migración local de categorías

`supabase/migrations/20261202000000_admin_gestionar_categorias.sql` está preparada para instalación manual. La inspección documentada en 04.1 confirma que el catálogo y las relaciones embebidas de productos y favoritos leen categorías con sesión autenticada. Las recomendaciones se relacionan por ID. Las RPC administrativas de listado conservan sus contratos.

- La transacción exige `postgres`, comprueba la estructura, la secuencia asociada a la PK, la restricción UNIQUE de nombre, RLS y la política de lectura conocida. Mantiene un bloqueo exclusivo durante la validación y creación del índice, con `lock_timeout` de cinco segundos.
- Retira las concesiones de `PUBLIC`, `anon` y `authenticated` en la tabla, sus columnas y la secuencia. Restituye SELECT de tabla a `authenticated`. Los permisos legítimos de otros roles se conservan. Una comparación de permisos efectivos de tabla, columnas y secuencia antes y después aborta ante diferencias para cualquier otro rol. También se comprueban los permisos heredados y los alcanzables por `SET ROLE` de ambos roles cliente. Si una concesión a PUBLIC sostiene permisos de otro rol, o si una membresía permite acceso incompatible, la migración aborta y se revisa la dependencia concreta.
- Mantiene la restricción UNIQUE original. La nueva restricción exige nombres no vacíos y ya recortados. El índice único sobre `lower(btrim(nombre_categoria, caracteres))` cubre variantes de mayúsculas y espacios exteriores incluso cuando dos sesiones escriben a la vez. La equivalencia de mayúsculas depende de la colación.
- Las claves foráneas, los triggers de productos y las políticas RLS existentes quedan intactos. Al renombrar se conserva el ID. Los filtros de otras pantallas que ya tengan seleccionado el nombre anterior pueden requerir recarga.

### Contratos RPC

| RPC | Parámetros JSON | Resultado |
| --- | --- | --- |
| `public.agro_admin_crear_categoria(text)` | `{"p_nombre":"Frutas"}` | `{"id":7,"nombre":"Frutas"}` |
| `public.agro_admin_editar_categoria(integer,text)` | `{"p_id_categoria":7,"p_nombre":"Fruta fresca"}` | `{"id":7,"nombre":"Fruta fresca"}` |

Las dos funciones son `SECURITY DEFINER`, pertenecen a `postgres` y fijan `search_path = pg_catalog, pg_temp`. Usan SQL estático y validan `auth.uid()` y `private.has_role('admin') IS TRUE` antes de escribir. Entre los roles de API, solo `authenticated` recibe EXECUTE. La migración verifica concesiones explícitas, permisos efectivos y acceso a través de roles asumibles por `anon` o `service_role`.

Flutter y las RPC recortan en ambos extremos el conjunto Unicode White_Space explícito (`U+0009–U+000D`, `U+0020`, `U+0085`, `U+00A0`, `U+1680`, `U+2000–U+200A`, `U+2028–U+2029`, `U+202F`, `U+205F` y `U+3000`). Esto incluye tabulaciones, saltos de línea y espacios no separables. Los caracteres interiores, los acentos, `U+200B` y `U+FEFF` se conservan. El límite de 1 a 100 puntos de código se aplica después de recortar. La restricción, el índice y la comprobación previa usan la misma lista explícita. [Funciones de cadena de PostgreSQL 17](https://www.postgresql.org/docs/17/functions-string.html)

La migración distingue tres incompatibilidades preexistentes y aborta con un mensaje específico por cada una. Busca nombres que queden vacíos al recortar, grupos duplicados al recortar y pasar a minúsculas, y nombres que aún tengan caracteres recortables en los extremos. Las filas existentes quedan disponibles para revisión manual, sin cambios ni eliminaciones automáticas.

La creación usa el valor por defecto respaldado por la secuencia. La edición escribe solo `nombre_categoria` y permite enviar el mismo nombre. El índice resuelve los conflictos de unicidad en base de datos.

| SQLSTATE | Resultado |
| --- | --- |
| `42501` | Acceso administrativo requerido |
| `22023` | Nombre vacío, en blanco, demasiado largo o ID de edición nulo |
| `23505` | Conflicto de unicidad de nombre |
| `P0002` | El ID de edición no corresponde a una categoría existente |
| `55000` | La secuencia generó un ID ya existente. Revisar su estado en una base aislada |

### Flutter

El flujo existente de servicio, repositorio, ViewModel y vista incorpora las dos escrituras. El formulario muestra el nombre actual al editar, valida y cuenta caracteres del nombre normalizado, e impide otro envío durante el guardado. Los errores de negocio se presentan en el formulario. Tras guardar, vuelve a consultar el listado y sus contadores globales con la búsqueda vigente. Si la escritura se confirma y falla la recarga, la vista conserva el aviso de éxito y ofrece reintentar el listado.

### Búsqueda administrativa sin tildes

La migración 04.2 exige que exista `public.agro_admin_listar_categorias(text)` con propietario `postgres`. Usa `CREATE OR REPLACE FUNCTION` para conservar la firma, el propietario y los permisos EXECUTE. Mantiene la autorización administrativa antes de procesar el término y el `search_path = pg_catalog, pg_temp`. [CREATE FUNCTION en PostgreSQL 17](https://www.postgresql.org/docs/17/sql-createfunction.html)

Flutter recorta los espacios exteriores Unicode y envía `p_busqueda` conservando las mayúsculas y tildes escritas. La RPC también recorta los extremos del término, compara en minúsculas, descompone las letras con NFD y retira las marcas combinantes `U+0300–U+036F`. Usa `strpos` para coincidencias parciales literales. `cafe`, `café` y ` CAFE ` encuentran **Café y cacao**. `tuberculos` y `TUBERCULOS` encuentran **Tubérculos**. `legum` encuentra **Legumbres**. La respuesta conserva los nombres originales, los conteos por categoría y los contadores globales. La unicidad de nombres sigue distinguiendo tildes.

Al evaluar `unaccent`, PGlite con PostgreSQL 17.5 devolvió valores nulos para las versiones disponible e instalada y para el esquema. La disponibilidad y el esquema en Supabase quedan sin confirmar. Las funciones nativas de `pg_catalog` evitan requerir la extensión. Esta consulta opcional de solo lectura identifica su estado en una base. [Extensión unaccent en PostgreSQL 17](https://www.postgresql.org/docs/17/unaccent.html)

```sql
SELECT a.default_version AS disponible, e.extversion AS instalada, n.nspname AS esquema
FROM (VALUES ('unaccent')) AS x(nombre)
LEFT JOIN pg_catalog.pg_available_extensions a ON a.name = x.nombre
LEFT JOIN pg_catalog.pg_extension e ON e.extname = x.nombre
LEFT JOIN pg_catalog.pg_namespace n ON n.oid = e.extnamespace;
```

La cabecera y navegación siguen en el contenedor administrativo. La vista incorpora un botón de creación, una acción de edición por tarjeta, contadores compactos y recarga junto al buscador cuando hay espacio. El candado indica que la categoría tiene productos o recomendaciones asociados. Activación, desactivación, eliminación, Dashboard y RF-ADM06 quedan fuera de esta etapa.

### Archivos de la etapa

| Archivo | Cambio |
| --- | --- |
| `supabase/migrations/20261202000000_admin_gestionar_categorias.sql` | Nuevo. Permisos, integridad y RPC de creación y edición |
| `agents/pruebas_admin_etapa_04_2.sql` | Secciones separadas de lectura y escritura aislada. Verificación de identidad y rol, resumen y variantes Unicode |
| `agents/pruebas_admin_etapa_04_2_reversible.sql` | Migración y sección A integradas en una transacción REPEATABLE READ con ROLLBACK |
| `agents/verificacion_estado_admin_etapa_04_2.sql` | Fotografía JSON y huella. Incluye definición, propietario y ACL de la RPC de listado |
| `lib/features/admin/data/services/admin_categories_service.dart` | Llamadas a las RPC |
| `lib/features/admin/data/repositories/admin_categories_repository.dart` | Operación de guardado |
| `lib/features/admin/presentation/viewmodels/admin_categories_viewmodel.dart` | Validación, errores, exclusión de envíos y recarga |
| `lib/features/admin/presentation/views/admin_categories_view.dart` | Formularios y ajustes de diseño |
| `test/admin_categories_test.dart` | Contratos simulados, validación, guardado y pruebas de interfaz |
| `agents/seguridad_asignacion_roles.md` y este documento | Cierre comunicado del bloque anterior y documentación de 04.2 |

### Verificaciones locales

- **Análisis y pruebas Flutter:** `flutter analyze --no-pub` sin incidencias. Pasaron las 8 pruebas dirigidas y las 264 de la suite completa con `flutter test --no-pub --no-test-assets`. Se verificaron el término de búsqueda enviado, los nombres originales recibidos, los contadores y los conteos de relaciones. Las llamadas HTTP se simularon. Se deshabilitó el empaquetado de assets para excluir `.env`.
- **Comprobaciones estáticas:** UTF-8 estricto, delimitadores SQL y `git diff --check` verificados. La migración y la sección A integradas coinciden con los archivos de origen al quitar los límites exteriores de cada transacción.
- **PGlite con PostgreSQL 17.5 y datos simulados:** el guion integrado dio 19 aprobadas y 0 omitidas. La fotografía JSON, incluida la definición original del listado y el estado de la secuencia, coincidió antes y después del rollback con huella `01b2c9bd80d840ae4d53c315cabad9ab`. Sin productor dio 15 aprobadas y 4 omitidas. Sin Legumbres dio 18 aprobadas y una omitida. Con un rol simulado incorrecto la prueba falló. Se verificaron también consultas vacías, sin coincidencias y denegaciones `42501`.
- **Migración y guion separado en PGlite:** se confirmó el cambio de definición del listado con el mismo propietario y ACL, el aborto sin cambios ante datos incompatibles y las reglas de `CHECK` y del índice único. La sección A dio 19 aprobadas. La sección B aislada verificó creación, edición, variantes Unicode, duplicados, conteos y relaciones. Tras su rollback, las filas se restauraron y la secuencia quedó avanzada.

### Instalación manual y comprobaciones pendientes

1. En una base aislada con el esquema desplegado, verificar la existencia y el contrato de `agro_admin_listar_categorias(text)`. Como `postgres`, antes de instalar 04.2, guardar la fila de `agents/verificacion_estado_admin_etapa_04_2.sql`. Ejecutar el guion reversible completo. Tras confirmar el `ROLLBACK` en el cliente, ejecutar de nuevo la fotografía en una consulta aparte. Comparar tanto `fotografia` como `huella_estado`, evitando cambios concurrentes entre capturas. El resumen se devuelve antes del rollback. Ante un error, cerrar la transacción con `ROLLBACK` antes de volver a capturar.
2. Contrastar las dependencias concretas de lectura anónima y de la secuencia en la base aislada y ejecutar allí la migración como `postgres`. Ejecutar la sección A del guion separado para verificar permisos e identidades después de instalarla. La sección B requiere una base aislada y habilitar el `SET LOCAL` indicado. Las filas se revierten con `ROLLBACK`. Los valores consumidos de secuencia quedan consumidos, incluso ante un conflicto de unicidad. No restablecer secuencias compartidas con `setval`. [Funciones de secuencia de PostgreSQL 17](https://www.postgresql.org/docs/17/functions-sequence.html)
3. Completar en ese entorno las pruebas con JWT reales de admin, comprador, productor y anónimo, así como los intentos de escritura directa sin autorización. Probar dos sesiones administrativas concurrentes con variantes del mismo nombre y verificar que solo una operación confirma y la otra devuelve `23505`. La ejecución local comprobó el índice y conflictos secuenciales.
4. Tras validar la instalación en el entorno aislado, instalar la migración manualmente en el proyecto objetivo antes de distribuir la interfaz. Verificar ACL y listado, y probar en Android la creación, edición, búsqueda, contadores, errores, navegación y texto ampliado. Revalidar catálogo, favoritos, formularios de productos y recomendaciones con sesiones de comprador y productor.

La migración 04.2 sigue pendiente de instalación en Supabase PostgreSQL 17.11 y de validación en Android. Los resultados reales comunicados arriba corresponden a la migración de seguridad de roles.
