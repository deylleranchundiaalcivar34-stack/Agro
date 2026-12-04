# Etapa 04.2: revisión inicial, implementación pendiente

## Actualización: inspecciones comunicadas y seguridad previa

El usuario comunicó que `usuarios_update_self` exige el perfil propio y `private.is_assignable_role(id_tipo_usuario)`, que solo acepta `producer` y `buyer`; el resultado para `admin` es false. Esto confirma esa protección concreta de actualización, pero no descarta otras vías de elevación. También comunicó privilegios amplios para anon y authenticated sobre `tipos_usuario`; RLS no protege todas las operaciones. Los detalles de `private.has_role`, políticas, ACL, secuencia aún no inspeccionada y la propuesta independiente se registran en `agents/seguridad_asignacion_roles.md`. Esta información actualiza la incertidumbre histórica del apartado siguiente.

Se prepararon `agents/inspeccion_seguridad_roles.sql`, `agents/pruebas_seguridad_roles.sql` y `supabase/migrations/20261201000000_seguridad_tipos_usuario.sql`. La migración no se ha ejecutado y su instalación depende de inspeccionar registro, secuencia, membresías y demás dependencias remotas. RF-ADM06, modo productor de una cuenta administrativa sin cambiar su rol, queda planificado en el documento de seguridad y no se implementa aquí.

La etapa de creación y edición de categorías aún no está implementada: no se han creado sus RPC, formularios ni pruebas. La migración independiente de seguridad de roles descrita arriba está preparada, pero no instalada. No se ejecutó SQL remoto.

## Dependencia de seguridad del rol

`ProfileRepository.updateCurrentRole` consulta `tipos_usuario` y actualiza directamente `usuarios.id_tipo_usuario` de la cuenta activa. El rechazo del valor `admin` en Flutter no protege frente a llamadas directas. Según la inspección remota comunicada, la política `usuarios_update_self` usa `private.is_assignable_role`, que no permite asignar admin: esto protege la vía de actualización propia descrita. Aún deben revisarse otras vías, especialmente el registro y las funciones que crean perfiles, y comprobar la protección mediante sesiones reales antes de instalar futuras RPC de escritura.

## Permisos y pruebas pendientes

Los resultados comunicados indican privilegios amplios de `anon` y `authenticated` en categorías y su secuencia. El catálogo Flutter consulta categorías con sesión autenticada; productos y favoritos usan la relación de categorías. La revisión textual local no descarta usos indirectos ni clientes externos, ni demuestra membresías o ACL desplegadas. Revisar las dependencias y permisos efectivos antes de instalar revocaciones. Los permisos amplios comunicados en productos y `alternativas_aprovechamiento` requieren revisión independiente y no se han modificado.

Preparar la migración, contratos, interfaz y pruebas solicitadas. Comprobar ACL de tabla y columnas, herencias y secuencia, escritura directa y RPC con sesiones reales. Las pruebas de creación deben utilizar una base aislada: `nextval()` y `setval()` no se revierten con `ROLLBACK`, y no debe restaurarse una secuencia compartida con `setval`. Verificar además Android, navegación, búsqueda, contadores y dependencias.
