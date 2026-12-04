# Disponibilidad y cantidades

El productor propietario dispone de **Actualizar cantidad** en el detalle.
Esta acción abre `ProductEditView` en modo de solo cantidad, con el valor actual,
nombre, precio, fase y fecha estimada. La edición completa sigue disponible.
Se reutilizan el router y `ProductsViewModel`; `product_provider.dart` es un
archivo vacío, por lo que no se introduce un segundo gestor de estado.

`ProductService.updateQuantity` comprueba sesión, perfil `usuarios` con rol
`producer`, relación de propietario y valor antes de actualizar el mismo
`id_producto`, filtrando también por `id_productor`. Se comprueba el ID,
propietario y cantidad devueltos por Supabase. Solo se envía
`cantidad_disponible`; no se cambian estado, fase, fechas, precio ni fotografías.
RLS sigue siendo la protección del servidor y no se modifica.

La cantidad confirmada se aplica al estado local y se refresca el catálogo.
Si falla ese refresco, se conserva el valor confirmado localmente y se muestra
el error de carga del catálogo. No se repite la escritura automáticamente.
Los formularios y el ViewModel bloquean solicitudes duplicadas mientras guardan.

## Reglas del esquema actual

- `numeric(10,2)`: de **0,01 a 99.999.999,99**, hasta dos decimales.
- Se admite coma o punto decimal. No se redondean entradas con más decimales.
- Se rechazan vacío, texto, notación exponencial, cero, negativos y no finitos.
- La validación se comparte con la creación y edición completa.
- No hay una unidad en los modelos actuales; no se inventan kg, unidades u otras.

La fase `Preventa` se identifica por el nombre recibido de
`fases_comercializacion`, igual que en la creación existente, sin fijar IDs.
Se muestra **cantidad anunciada** para preventas y **cantidad disponible** para
las demás fases. Se conserva y muestra la fase real y la fecha de cosecha si
existe. Una fecha pasada o futura no cambia la fase ni implica agotamiento.
No se descuentan intereses de compradores de las cantidades anunciadas.

## Restricción pendiente para agotados

Con el CHECK actual `cantidad_disponible > 0`, cero no es válido. No se usa
`estado_publicacion = false` para representar agotamiento: ese campo conserva
su función de retirada lógica. No se aplicaron cambios de esquema.

Para permitir cantidades cero sería necesaria una migración revisada que
identifique la restricción real y la sustituya por `cantidad_disponible >= 0`,
acompañada de reglas explícitas de disponibilidad para cada fase, actualización
de validaciones y pruebas, y revisión de RLS. No se añade un estado de agotado
ni una columna sin acordar primero esas reglas.

## Verificación y pruebas manuales pendientes

`test/product_quantity_test.dart` cubre límites, precisión, permisos, actualización
de un solo registro/campo, conservación de fotos y fase, respuesta inesperada,
bloqueo de duplicados, refresco y el formulario con coma decimal. Las pruebas
de creación, edición y eliminación lógica permanecen en la suite.
Las respuestas de Supabase son simuladas: no verifican RLS en el servidor real.

Pendiente, cuando se pueda ejecutar Chrome o Android:

1. Abrir una publicación propia y pulsar Actualizar cantidad. Comprobar los
   datos precargados y Cancelar sin cambios.
2. Guardar `12,50`. Verificar mensaje de éxito y cantidad actualizada en detalle
   y catálogo; comprobar en Supabase que se mantuvieron ID, fase, estado y fotos.
3. Probar vacío, cero, negativos, texto, `1,234` y `100000000`: deben bloquearse.
4. Verificar una preventa con fechas pasadas y futuras: debe mostrar cantidad
   anunciada y cosecha sin cambiar la fase ni etiquetarla como agotada.
5. Como comprador u otro productor, comprobar que no se ofrece actualizar
   cantidades ajenas y que las políticas RLS también impiden esas escrituras.
6. Probar conexión interrumpida y doble pulsación. Revisar la tarjeta en un
   móvil estrecho y con texto ampliado.
7. Repetir creación, edición con imágenes y retirada lógica de publicaciones.

No se modificaron `main.dart`, autenticación, Cloudinary, dependencias ni RLS.
