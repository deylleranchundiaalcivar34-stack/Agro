# RF-ADM04.4 · Eliminación protegida de categorías

La pantalla Categorías conserva las tarjetas, la búsqueda y los contadores globales de 04.2. La papelera aparece a la derecha del lápiz. Es roja para las categorías libres y gris para las que tienen productos o recomendaciones. La papelera gris explica el bloqueo y conserva el aviso con candado. La roja pide confirmación. El ViewModel comparte el bloqueo de escritura con creación y edición y vuelve a consultar el listado con el filtro vigente. Si el servidor detecta una dependencia nueva o una categoría ya eliminada, la pantalla también actualiza los datos.

## Archivos de la etapa

| Archivo | Cambio |
| --- | --- |
| `lib/features/admin/presentation/views/admin_categories_view.dart` | Papelera, confirmación y mensajes |
| `lib/features/admin/presentation/viewmodels/admin_categories_viewmodel.dart` | Bloqueo de escrituras, tratamiento de errores y recarga |
| `lib/features/admin/data/repositories/admin_categories_repository.dart` | Delegación al servicio |
| `lib/features/admin/data/services/admin_categories_service.dart` | Invocación de la RPC con `p_id_categoria` |
| `supabase/migrations/20261202000001_admin_eliminar_categoria.sql` | RPC y comprobaciones de integridad y permisos |
| `test/admin_categories_test.dart` | Contrato RPC, bloqueo, mensajes, confirmación y disposición estrecha |
| `test/admin_categories_delete_pglite.cjs` | Reproducción local, pruebas aisladas de dependencias y comparación posterior al rollback |
| `agents/pruebas_admin_etapa_04_4.sql` | Guion reversible para usar después de instalar 04.4 |
| `agents/pruebas_admin_etapa_04_4_reversible.sql` | Migración y pruebas dentro de una sola transacción reversible |
| `agents/verificacion_estado_admin_etapa_04_4.sql` | Consulta de solo lectura para comparar el estado antes y después |
| `agents/implementacion_admin_etapa_04_4.md` | Registro de implementación e instalación |

## RPC y permisos

`public.agro_admin_eliminar_categoria(integer)` valida `auth.uid()` y exige que `private.has_role('admin')` devuelva verdadero. Tiene propietario `postgres`, usa `SECURITY DEFINER` y restringe `search_path` a `pg_catalog, pg_temp`. Entre los roles de API, solo `authenticated` recibe `EXECUTE`. La migración verifica los permisos efectivos de ejecución y borrado directo según las membresías y conserva las ACL de la tabla.

La RPC bloquea la fila de la categoría con `FOR UPDATE` y verifica las dos tablas de dependencias por ID, sin condiciones de fase, publicación o activación. Las claves foráneas existentes coordinan las inserciones concurrentes de dependencias con el borrado. La migración comprueba que las claves esperadas estén validadas y sean inmediatas, y rechaza reglas entrantes que puedan modificar dependencias durante el borrado. Las claves foráneas conservan sus definiciones. La RPC tampoco escribe en la secuencia.

| SQLSTATE | Resultado |
| --- | --- |
| `42501` | Sesión ausente o acceso administrativo denegado |
| `P0002` | Categoría inexistente |
| `23503` | Categoría con dependencias, incluidas las detectadas por una FK |

## Validación local

En la implementación inicial, `flutter analyze --no-pub` terminó sin incidencias y `flutter test --no-test-assets` aprobó 266 pruebas. También se comprobó la regresión SQL de creación, edición y búsqueda sin tildes. Esta validación final solo cambia SQL de pruebas, el comprobador de PGlite y esta documentación. Conserva la evidencia previa de Flutter.

PGlite aplicó 04.1 y 04.2 a un esquema simulado y ejecutó los guiones de 04.4. Cada guion devuelve una fila con `aprobadas`, `omitidas`, `registradas` y `motivos_omision`. Una comprobación fallida aborta el guion.

| Escenario en PGlite | Aprobadas | Omitidas | Registradas | Motivos de omisión |
| --- | ---: | ---: | ---: | --- |
| Integrado o posterior a la instalación con esquema auditado | 7 | 2 | 9 | Producto y recomendación reservados para pruebas aisladas |
| Integrado con trigger sin auditar | 5 | 4 | 9 | Las dos pruebas aisladas, la eliminación por el trigger y el caso de ID inexistente que requiere la fila eliminada |
| Posterior a la instalación con regla sin auditar | 5 | 4 | 9 | Las dos pruebas aisladas, la eliminación por la regla y el caso de ID inexistente que requiere la fila eliminada |
| Posterior a la instalación sin admin ni productor | 4 | 5 | 9 | Las dos pruebas aisladas, la denegación para productor, la eliminación para admin y el caso de ID inexistente que requiere la fila eliminada |

En las pruebas aisladas pasaron **3 de 3** casos. Se usaron tres categorías simuladas, con un producto no publicado de fase 3, una recomendación y una referencia respaldada por una FK adicional, respectivamente. Las tres llamadas devolvieron `23503` con el mensaje de dependencias y las categorías se conservaron dentro de la transacción. Estas pruebas usan ID explícitos y no invocan la RPC de creación.

En consultas separadas tras cada rollback, coincidieron tanto la fotografía completa como su huella. El guion integrado dejó la RPC ausente. El guion posterior a la instalación conservó su definición, propietario y permisos. En ambos quedaron intactas las categorías, las FK y la secuencia. El comprobador también verifica que el cuerpo SQL integrado coincida con la migración definitiva al retirar solo `BEGIN;` y `COMMIT;`, y que ambos guiones compartan exactamente las mismas pruebas. La comparación de archivos normaliza los finales de línea.

Para repetir la prueba desde la raíz del repositorio con el paquete local ya disponible:

```powershell
node test/admin_categories_delete_pglite.cjs "$env:TEMP/agro-rf-adm04-pglite/node_modules/@electric-sql/pglite"
```

## Validación reversible e instalación manual

1. Con autorización, confirmar que el entorno de destino tiene 04.2 instalada. Como `postgres`, ejecutar `verificacion_estado_admin_etapa_04_4.sql` en una consulta separada y guardar la fila como **BASE ORIGINAL**. Para la prueba integrada, la fotografía debe mostrar que la RPC de eliminación está ausente.
2. Ejecutar completo `pruebas_admin_etapa_04_4_reversible.sql`. El guion abre una sola transacción `REPEATABLE READ`, aplica la migración y ejecuta las pruebas antes del `ROLLBACK` final. Comprueba ACL y denegaciones con identidades existentes. Antes de insertar, consulta `pg_trigger` y `pg_rewrite` bajo un bloqueo de tabla que estabiliza el catálogo. Solo admite los triggers internos conocidos de comprobación de FK. Cualquier otro trigger o regla, incluso deshabilitado, deja la escritura omitida y se registra por nombre. Cuando la escritura procede, usa un ID negativo libre y ambos valores explícitos. Las pruebas de bloqueo por dependencias se ejecutan en PGlite.
3. Confirmar que el cliente cerró la transacción con `ROLLBACK`. Si se interrumpió el guion, cerrar la transacción antes de continuar. Ejecutar la fotografía en una consulta nueva y comparar `fotografia` y `huella_estado` con **BASE ORIGINAL**. Usar la misma configuración de sesión y una ventana sin cambios concurrentes en los objetos fotografiados. El resumen previo al rollback registra cobertura. La consulta posterior comprueba la restauración.
4. Para instalar 04.4 con autorización, ejecutar la migración definitiva completa como `postgres`, con su transacción incluida. Si una verificación la aborta, revisar el esquema y los permisos antes de repetirla. Para validar una instalación existente, tomar una nueva **BASE ORIGINAL** con la RPC presente y usar `pruebas_admin_etapa_04_4.sql` entre las dos fotografías.

## Cierre funcional con evidencia comunicada

| Verificación | Resultado |
| --- | --- |
| `flutter analyze --no-pub` | Sin incidencias |
| Suite automatizada de Flutter | 266 aprobadas |
| PGlite con datos simulados | Eliminación y dependencias aprobadas |
| Guion reversible en Supabase | 7 aprobadas, 2 omitidas, 9 registradas |
| Fotografía previa y posterior al `ROLLBACK` | Misma huella `f19db0224c777a79d60d60f014cc0975`. Secuencia conservada |
| Instalación manual en Supabase | `20261202000001_admin_eliminar_categoria.sql` ejecutada sin errores |
| Android con la migración instalada | 10 de 10 aprobadas |

El bloqueo por productos y por recomendaciones se omitió en el guion reversible de Supabase. Ambos casos pasaron en PGlite con datos simulados. El bloqueo por productos también se confirmó en Android.

1. Papelera al lado del lápiz.
2. Eliminación sin dependencias.
3. Confirmación de eliminación.
4. Cancelación.
5. Bloqueo por productos asociados.
6. Mensaje explicativo de la papelera gris.
7. Actualización de contadores.
8. Conservación de la búsqueda.
9. Ausencia de la categoría eliminada al publicar productos.
10. Regresión de creación, edición y búsqueda.

Pendientes fuera del recuento de aprobadas: fotografía posterior a la instalación, ejecución del guion SQL posterior a la instalación, pruebas de autorización con JWT reales, concurrencia entre dos sesiones y bloqueo real por recomendaciones. La huella registrada corresponde al rollback de la prueba reversible.
