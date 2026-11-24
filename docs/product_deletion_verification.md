# Eliminación lógica de publicaciones

Implementada en el detalle de publicaciones propias. El botón muestra una
confirmación; Cancelar no envía ninguna actualización. Eliminar usa
`UPDATE productos SET estado_publicacion = false`, con filtros por
`id_producto` e `id_productor`. Se verifica el ID, propietario y estado devueltos.

La identidad se comprueba con el perfil de `usuarios` y su rol `producer` mediante
`ProfileRepository`. `UserProfile` documenta que `usuarios.id_usuario` corresponde
al UUID de Auth; no se usan metadatos editables para conceder permisos.
Las políticas RLS siguen siendo la protección del servidor y no se modifican.

El ViewModel retira el producto localmente y vuelve a consultar el catálogo.
Las consultas del catálogo filtran `estado_publicacion = true`; la vista aplica
el mismo filtro antes de buscar. El detalle oculta productos inactivos ajenos.
El propietario conserva acceso a sus registros inactivos mediante su URL para
gestionarlos, si RLS lo permite. No se añade una pantalla de gestión de inactivos.

Se conservan fases, registros de fotografías y archivos de Cloudinary. No se usa
DELETE ni se modifica el servicio de carga de imágenes o `main.dart`.

## Verificación automática

`test/product_delete_test.dart` usa respuestas HTTP simuladas para verificar:

- Actualización de un único ID y propietario con solo el campo booleano.
- Conservación de fase y fotografías; ausencia de DELETE y peticiones a fotos.
- Rechazo de sesiones ausentes, compradores y propietarios ajenos.
- Rechazo de una respuesta con un ID inesperado.
- Filtro de publicaciones activas y ocultación de detalles inactivos ajenos.
- Refresco del catálogo y manejo de errores RLS simulados.
- Confirmación, cancelación, permisos del botón y bloqueo durante el guardado.

Las pruebas anteriores de creación y edición se mantienen en la suite.
Las simulaciones no verifican las políticas ni las credenciales del servidor real.

## Pruebas manuales pendientes

No se ejecutaron pruebas visuales ni operaciones con Supabase/Cloudinary reales.
Cuando haya un dispositivo disponible:

1. Desde `Agro`, ejecutar `flutter run -d chrome` o `flutter run` para Android.
2. Como productor, abrir una publicación propia y pulsar Eliminar publicación.
   Cancelar debe conservarla y no mostrar éxito.
3. Confirmar la eliminación y comprobar el indicador y el bloqueo de acciones.
   Debe aparecer «Publicación eliminada del catálogo correctamente» y regresar
   al catálogo sin esa publicación, conservando filtros y otras publicaciones.
4. Buscar el producto desde una cuenta compradora. No debe aparecer ni ofrecer
   acciones de eliminación. Un productor distinto tampoco debe ver el botón.
5. Comprobar en Supabase que solo cambió `estado_publicacion`, que se conservan
   el producto, la fase y todas sus relaciones de fotografías. Verificar que
   las URLs de Cloudinary continúan disponibles.
6. Verificar con sesiones reales que RLS impide modificar publicaciones ajenas
   y que permite al productor actualizar las propias. No desactivar RLS.
7. Repetir creación de preventa y edición con y sin nueva fotografía.
8. Simular un fallo de conexión: debe mostrarse el mensaje de error sin
   anunciar éxito. Si la respuesta se pierde, refrescar para confirmar el estado;
   repetir la eliminación es seguro porque actualiza el mismo booleano.
