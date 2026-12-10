# Seguridad de asignación de roles

## Evidencia comunicada de Supabase

El usuario informó que `public.usuarios` pertenece a `postgres`, tiene RLS y políticas de selección y actualización del perfil propio. `usuarios_update_self` exige `id_usuario = auth.uid()` y `private.is_assignable_role(id_tipo_usuario)`. `authenticated` dispone de UPDATE por columna para nombres, apellidos, nombre_empresa e id_tipo_usuario, sin UPDATE general; existe `usuarios_set_updated_at`. Se comunicaron privilegios amplios de `anon` sobre usuarios, fuera del alcance de este bloque.

Según la inspección comunicada, `private.has_role(text)` y `private.is_assignable_role(integer)` son STABLE, SECURITY DEFINER, de `postgres`, con `search_path` vacío y EXECUTE para postgres y authenticated. `has_role` consulta usuarios y tipos usando `auth.uid()`; `is_assignable_role` acepta únicamente `producer` y `buyer`. Los resultados informados fueron producer=1 y buyer=2 permitidos, admin=3 denegado. La política comunicada protege la actualización directa del perfil propio contra asignar admin; no acredita la ausencia de otras vías de elevación. Estas son observaciones comunicadas, no consultas realizadas en este bloque.

En la inspección previa de `tipos_usuario` se comunicaron propiedad de postgres, RLS habilitada sin FORCE, lectura para authenticated y para `agro_direct_sale_executor` mediante políticas distintas y una ACL amplia para postgres, anon, authenticated y service_role. RLS no protege TRUNCATE ni todas las demás operaciones. Atributos comunicados: postgres y service_role tienen BYPASSRLS; anon, authenticated y agro_direct_sale_executor no son superusuarios ni tienen BYPASSRLS; el ejecutor tiene NOINHERIT. Los permisos finales de la tabla y su secuencia se detallan abajo.

## Dependencias y riesgo de registro

Flutter envía el rol seleccionado en metadatos al registrar y rechaza admin en el cliente. `ProfileRepository.updateCurrentRole` consulta `tipos_usuario` y actualiza el perfil propio; el cliente no es una frontera de seguridad. La implementación local del trigger o función que crea perfiles en Auth y su tratamiento de metadatos no se encontró en las migraciones revisadas. Es indispensable inspeccionar la implementación remota, sus privilegios efectivos, owner, SECURITY DEFINER y validaciones, incluyendo solicitudes directas de registro con `role=admin`; el script de inspección enumera candidatos sin imprimir sus cuerpos. Revisar estos cuerpos en un canal seguro y sin divulgar secretos. No puede asumirse que las migraciones locales coincidan con el despliegue.

La migración histórica de venta directa concede al ejecutor SELECT de `id_tipo_usuario` y `nombre_tipo` y define `agro_rpc_tipo_select`. Las RPC comerciales y administrativas locales relacionan usuarios con tipos. Las funciones comunicadas `private.has_role` e `is_assignable_role` dependen de la lectura; la propuesta no las modifica. Investigar también funciones SECURITY DEFINER, triggers, invocadores y clientes externos que escriban o lean la tabla o usen la secuencia; la búsqueda textual y `pg_depend` no detectan todo el SQL dinámico. No se identificó una dependencia legítima local que requiera escritura de anon/authenticated en la tabla o acceso a la secuencia, pero no se descarta una remota.

## Migración instalada y alcance

La usuaria confirmó la instalación manual en Supabase de `supabase/migrations/20261201000000_seguridad_tipos_usuario.sql`. En una transacción revoca en estos dos objetos los privilegios de PUBLIC, anon y authenticated, incluidas ACL de columnas; concede SELECT de tabla a authenticated. No cambia políticas, usuarios, funciones, triggers, roles, permisos predeterminados, otros objetos ni concesiones explícitas de postgres, service_role o ejecutor. Comprueba que el ejecutor tenga lectura de ambas columnas y compara antes y después todos los privilegios efectivos de tabla, columnas y secuencia de esos tres roles internos; si cambian, aborta, incluso cuando se deban a PUBLIC. Comprueba permisos efectivos y roles alcanzables por membresía de los clientes, incluidos roles asumibles sin herencia automática; aborta si encuentra permisos incompatibles, sin revocar roles padres. La lectura de authenticated continúa sujeta a RLS.

La migración no puede identificar automáticamente toda dependencia legítima ni demostrar que registro, APIs o RPC sigan funcionando. La secuencia y las dependencias remotas deben inspeccionarse antes de instalar; si un cliente o rol interno depende de un permiso a retirar, detenerse y diseñar una solución específica. Tampoco se modifican en este bloque los permisos amplios reportados en usuarios, categorías, productos y alternativas.

## Inspección y pruebas

`agents/inspeccion_seguridad_roles.sql` es de solo lectura y obtiene ACL de tabla y columnas, permisos efectivos, roles y membresías, políticas, triggers, metadatos de rutinas y dependencias registradas, sin listar usuarios ni cuerpos de funciones. Ejecutarlo manualmente como postgres en el proyecto correcto y revisar resultados, especialmente PUBLIC, secuencia, rutas de membresía, registro y propietarios. Puede revelar nombres de objetos de la base; no incluye tokens ni credenciales intencionadamente. Lecturas de catálogos y búsqueda de texto no prueban ausencia de accesos indirectos.

`agents/pruebas_seguridad_roles.sql` se ejecuta en una sola sesión después de instalar la migración en un entorno de pruebas. Comprueba permisos efectivos, SELECT autenticado y autorización de las tres RPC con identidades dinámicas y claims simulados. Informa cada comprobación aprobada u omitida y un resumen; si hay un error el resumen no se completa. No ejecuta UPDATE de perfil ni INSERT, UPDATE o DELETE directos sobre tipos: aun sin filas podrían ejecutarse triggers por sentencia o reglas, y no se conocen todas sus definiciones y efectos remotos. Esas pruebas quedan pendientes hasta auditar triggers, funciones, reglas y efectos externos o no transaccionales y diseñar una prueba aislada. Los permisos efectivos no prueban por sí solos la denegación de una asignación administrativa por la política RLS. No se ejecutan TRUNCATE, nextval ni setval. `SIN DATOS` y pruebas omitidas son cobertura pendiente; las simulaciones no prueban autenticación real ni el recorrido por API.

### Rol de venta directa

El usuario comunicó que postgres tiene `rolsuper=false`, `rolbypassrls=true` y una membresía directa al ejecutor con `admin_option=true`, `inherit_option=false`, `set_option=false`. Esa membresía directa no autoriza SET ROLE; podría existir otra ruta efectiva, que no se puede descartar solo con esa fila. BYPASSRLS no permite asumir otro rol. El guion consulta `pg_has_role('postgres', ..., 'SET')` y también la facultad efectiva de la sesión original; solo si ambas lo permiten intenta asumir el ejecutor. Si no, registra la lectura bajo ese rol como omitida y presenta sus permisos efectivos de tabla, columnas y secuencia. Las transiciones comerciales se probaron por separado en Android después de la instalación. No se modifican roles ni membresías.

### Prueba integrada y estado posterior

Durante el primer intento de ejecución manual en Supabase se reportó `ERROR: 42601: syntax error at end of input`. La migración definitiva y su copia integrada corrigieron el error al encerrar la expresión `CASE` completa entre paréntesis en la condición `IF c.permitido IS DISTINCT FROM (CASE ... END) THEN` del bloque `DO $verificacion$`. La usuaria confirmó la corrección y comunicó **17 comprobaciones registradas, 11 aprobadas y 6 omitidas**. Verificó el `ROLLBACK` al comparar las fotografías. La huella original y posterior al rollback fue `f959c17659b479a284c88c4f35fed79e`.

`agents/pruebas_seguridad_roles_reversible.sql` contiene una única transacción `REPEATABLE READ`: imprime la BASE ORIGINAL, incorpora literalmente la migración sin su BEGIN/COMMIT exterior, ejecuta las pruebas sin sus límites exteriores, restablece el rol de sesión, muestra el resumen y termina con ROLLBACK. Guarda externamente todos los resultados de la BASE ORIGINAL antes de seguir; las tablas temporales desaparecen con la transacción. Un error requiere ROLLBACK manual. El resumen se emite antes del rollback y no demuestra su finalización. Las comprobaciones omitidas no se consideran aprobadas. La prueba integrada no modifica secuencias ni ejecuta transiciones comerciales, y no ejecuta DML sobre usuarios ni tipos.

`agents/verificacion_rollback_seguridad_roles.sql` es de solo lectura. Después de confirmar el cierre del rollback, ejecutarlo y comparar **todas** las filas de su fotografía con la BASE ORIGINAL guardada: ACL de tabla y columnas, secuencia, permisos efectivos de los cinco roles, políticas RLS de usuarios y tipos, y los tres tipos. También contrasta la ACL de tabla con los cuatro grants comunicados. La ACL de la secuencia y las ACL por columna originales no fueron comunicadas: sin una fotografía previa no puede demostrarse su restauración. Si la base cambia por operaciones concurrentes durante la prueba o entre capturas, una diferencia es inconclusa y debe investigarse; utilizar una base aislada. Una coincidencia no demuestra por sí sola sesiones reales ni comportamiento comercial.

Las firmas locales revisadas son `agro_admin_listar_usuarios(text,text,integer,integer)`, `agro_admin_listar_productos(text,bigint,text,boolean,integer,integer)` y `agro_admin_listar_categorias(text)`. Los parámetros del guion respetan sus límites y las tres implementaciones locales esperan `42501` con `Acceso administrativo requerido` para usuarios no administradores. Cada llamada reinicia su resultado y mensaje. Revisar que las definiciones desplegadas coincidan antes de interpretar el resultado.

### Permisos finales y validación funcional comunicada

Tras instalar la migración, la usuaria verificó los siguientes permisos efectivos en Supabase. La secuencia es `public.tipos_usuario_id_tipo_usuario_seq`.

| Rol | Tabla `public.tipos_usuario` | Secuencia |
| --- | --- | --- |
| `anon` | Sin SELECT, INSERT, UPDATE, DELETE ni TRUNCATE | Sin SELECT, UPDATE ni USAGE |
| `authenticated` | SELECT permitido. INSERT, UPDATE, DELETE y TRUNCATE denegados | Sin SELECT, UPDATE ni USAGE |
| `postgres` y `service_role` | Permisos consultados conservados | SELECT, UPDATE y USAGE conservados |
| `agro_direct_sale_executor` | Sin permisos generales de tabla. SELECT por columna en `id_tipo_usuario` y `nombre_tipo` confirmado | Sin SELECT, UPDATE ni USAGE |

En Android se aprobaron **19 de 19** pruebas reales. Administrador 5/5, comprador 4/4, productor 5/5, transiciones comerciales 3/3 y registro 2/2. Las transiciones comerciales funcionaron después de la instalación. Las seis omisiones del guion mantienen su estado en el resumen SQL.

Quedan pendientes las pruebas de escritura directa no autorizada, asignación indebida de admin, autorización mediante JWT reales y las demás verificaciones que no fueron ejecutadas.

## Procedimiento de referencia para futuras instalaciones

1. Revisar esquema, historial de migraciones, dependencias reales y resultado de la inspección de solo lectura, incluidos registro y seguridad de asignación. Confirmar que retirar los permisos no rompe consumidores legítimos, y revisar que no existan efectos no transaccionales de los triggers de usuarios.
2. Antes de instalar, en una base aislada y compatible con PostgreSQL 17, revisar el guion integrado y ejecutarlo completo en una sola sesión como postgres. Conservar fuera de la transacción la BASE ORIGINAL y el resumen. Si aborta, ejecutar ROLLBACK y revisar la causa; no modificar roles padres indiscriminadamente.
3. Confirmar la respuesta de ROLLBACK y ejecutar la verificación posterior de solo lectura; comparar toda la fotografía con la base guardada. Una omisión, error o diferencia queda pendiente. Auditar triggers y reglas antes de preparar una prueba separada de asignación de admin y DML; revisar si hay efectos externos o no reversibles. Probar por separado sesiones reales, registro, selección de perfil y venta directa.
4. Solo después de revisar resultados y dependencias, considerar instalar manualmente la migración en el proyecto objetivo. El guion standalone de pruebas presupone esa instalación; no confundirlo con el integrado reversible.

## RF-ADM06: modo productor futuro

Se planifica que una cuenta administrativa pueda alternar modos administrador y productor sin cambiar `usuarios.id_tipo_usuario` ni perder su rol, reutilizando funcionalidades existentes del productor. Deberán revisarse RLS, RPC, capacidades comerciales y la actualización del perfil administrativo sin perder el rol. No se modificará globalmente `private.has_role` para equiparar admin con producer. Esta funcionalidad no está implementada.
