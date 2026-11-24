# Preventa → Venta directa: propuesta local pendiente de aplicar

El SQL revisable es [migrations/20261106_product_direct_sale.sql](migrations/20261106_product_direct_sale.sql).
No se ha ejecutado esta migración en Supabase. Es una instalación única dentro
de BEGIN/COMMIT; si falla un preflight o una comprobación, no deben persistirse
cambios. Si ya existen la RPC, su dueño dedicado o el logger de una propuesta
anterior, aborta y exige preparar una migración incremental.

## Esquema verificado en Supabase

- historial_fases_producto tiene id_historial UUID con default, id_producto UUID,
  id_fase_nueva INTEGER y una fecha con default now(). No existe id_fase_anterior.
- El trigger inicial registra la fase al insertar un producto.
- set_updated_at solo actualiza updated_at.
- authenticated tiene UPDATE efectivo de productos.id_fase_actual e INSERT
  sobre historial_fases_producto. Las políticas actuales permiten esas
  operaciones en productos propios bajo sus condiciones; no obligan a usar la RPC.

El preflight comprueba los tipos de los tres campos conocidos, el default del UUID,
la existencia de una fecha timestamp con default y que no haya otros campos
obligatorios sin default. No presupone el nombre de la fecha, no exige almacenar
la fase anterior y no compara fechas para identificar transacciones.
Resuelve Preventa y Venta directa por nombre y exige una sola fila de cada fase;
no fija sus IDs.

## Contrato Flutter y transacción

La única entrada de transición usada por Flutter es public.agro_pasar_a_venta_directa:

| Parámetro | Tipo SQL | Uso |
|---|---|---|
| p_id_producto | text | Se convierte a UUID para buscar el producto. |
| p_cantidad | numeric | Cantidad real, positiva, máximo 99999999.99 y dos decimales. |
| p_precio | numeric | Finito y mayor o igual a cero. |
| p_unidad | text | Debe coincidir con la registrada: kg, lb o unidad. |
| p_fase_esperada | bigint | Debe ser el ID real de Preventa. |
| p_disponible | boolean DEFAULT false | Flutter debe enviar true tras confirmar disponibilidad. |

La RPC obtiene auth.uid(), bloquea la fila con SELECT FOR UPDATE y comprueba
propietario, rol persistido producer y fase actual Preventa. Una fila ajena puede
quedar filtrada por RLS antes de la comprobación explícita. Para unidad se exige
cantidad entera. Valores NULL, NaN e infinitos de cantidad/precio se rechazan.

Actualiza únicamente id_fase_actual, cantidad_disponible y precio_unitario. Inserta
una sola fila de historial con id_producto e id_fase_nueva; UUID y fecha proceden
de sus defaults. No hay logger adicional, helper privado ni deduplicación por fecha.
Conserva el trigger inicial existente.

Antes y después cuenta el historial del producto; exige un incremento de uno y
comprueba por UUID la fila insertada. Relee el producto y confirma fase, cantidad,
precio, propietario, unidad y visibilidad. Si algo falla, una excepción revierte
tanto el UPDATE como el INSERT. No escribe en fotografias_producto ni en Cloudinary.

Devuelve un objeto jsonb con la fila actualizada y estos campos:

- fase_anterior: actual.id_fase_actual, tomado de la fila bloqueada antes del UPDATE.
  Es un campo de respuesta, no una columna del historial.
- historial_registrado: true, solo después de las comprobaciones.

Flutter sigue validando identidad, fase anterior/nueva, cantidad, precio, unidad,
visibilidad y confirmación de historial. No tiene fallback a UPDATE + INSERT.

## Permisos de clientes y edición normal

El SQL revoca UPDATE de tabla en productos e INSERT de tabla en el historial
a PUBLIC, anon y authenticated. También revoca los grants por columna de esas
operaciones: quitar solo UPDATE(id_fase_actual) no elimina un UPDATE de tabla.

Después concede UPDATE a authenticated únicamente sobre:

- id_categoria, nombre_producto, cantidad_disponible, unidad_medida;
- precio_unitario, fecha_estimada_cosecha, estado_publicacion.

Las políticas existentes de clientes se conservan. SELECT del historial no se
retira. Tampoco se cambia INSERT de productos ni permisos de fotografías.
La creación de preventas mantiene id_productor e id_fase_actual en su INSERT.

El PATCH de edición local ya omite id_fase_actual e id_productor en
ProductService.updateProduct. Las ediciones de cantidad y visibilidad usan las
columnas autorizadas. Desplegar ese cambio con la migración: un cliente antiguo
que envíe fase en UPDATE fallará aunque mande el mismo valor.

La revisión de membresías recorre todos los roles padres alcanzables desde anon
y authenticated, incluso sin herencia automática. Comprueba permisos efectivos
por columna, INSERT efectivo en cualquier columna del historial, propiedad de
las tablas, superusuario y BYPASSRLS. Si detecta una vía peligrosa, aborta toda la
migración indicando el rol. No revoca automáticamente ACL o membresías de padres
compartidos: hay que revisar su origen con
[inspect_product_phase_transition.sql](inspect_product_phase_transition.sql) y
preparar el REVOKE correspondiente sin perjudicar a otros consumidores.
Una instalación confirmada no puede dejar esos permisos efectivos abiertos.

## Elevación y ejecución restringida

La RPC usa SECURITY DEFINER con el dueño nuevo agro_direct_sale_executor:

- NOLOGIN, NOINHERIT, NOSUPERUSER, NOCREATEDB, NOCREATEROLE,
  NOREPLICATION y NOBYPASSRLS; no es dueño de tablas.
- USAGE en public/auth, EXECUTE de auth.uid(), SELECT de productos para conservar
  la respuesta completa y SELECT de las columnas necesarias de perfiles y fases.
- UPDATE de solo fase, cantidad y precio en productos; INSERT de solo producto y
  fase nueva en historial y SELECT de sus identificadores para verificar el registro.
- Políticas RLS dedicadas: producto e historial propios, perfil propio y lectura
  de tipos/fases. No se amplían políticas de clientes.

La función fija search_path vacío, usa objetos calificados, mantiene row_security=on
y lock_timeout de cinco segundos. Las comprobaciones de autorización siguen
dentro de la función aunque disponga de los privilegios del dueño dedicado.

CREATE en public y la membresía del administrador en el dueño son temporales para
transferir la función y se retiran antes de COMMIT. Se comprueba que el dueño no
conserve CREATE efectivo en public. EXECUTE se retira de PUBLIC, anon y otros
grants originados por defaults; se concede únicamente a authenticated como rol
cliente. El dueño conserva los derechos inherentes de propiedad y los
administradores conservan su capacidad administrativa.

## Conservación del historial inicial y límites de instalación

No se modifica el trigger de inserción inicial ni set_updated_at. El preflight
identifica un único trigger inicial activo cuya función referencia al historial
y exige SECURITY DEFINER con un dueño que pueda insertar producto/fase nueva.
Repite la comprobación de esos permisos después de los REVOKE.

Que el trigger inicial se ejecute en Supabase no demuestra que ya sea DEFINER.
Si es INVOKER o su dueño depende del permiso retirado al cliente, la propuesta
aborta para no romper la creación. Falta revisar esa definición completa y
preparar su adaptación con privilegios limitados si corresponde; este SQL no
la cambia automáticamente. La búsqueda por texto tampoco sustituye revisar
posibles funciones auxiliares.

También aborta si detecta triggers diferibles o auditoría UPDATE que referencia al
historial. No instala un segundo mecanismo de auditoría ni modifica eliminación,
RLS de otros módulos o configuración de servicios externos.

## Pruebas de base de datos pendientes

Ejecutar en staging con identidades reales; las pruebas HTTP simuladas de Flutter
no demuestran ACL, RLS, defaults, atomicidad ni bloqueos de PostgreSQL.

1. Instalar y confirmar las ACL efectivas por tabla/columna y la ausencia de vías
   heredadas peligrosas. Verificar que el dueño dedicado no tiene login, membresías
   cliente, BYPASSRLS ni CREATE efectivo y que anon no ejecuta la RPC.
2. Crear una preventa y confirmar exactamente su historial inicial. Probar edición
   completa, cantidad, visibilidad y relación de foto con el PATCH actualizado.
3. Como propietario authenticated, intentar UPDATE directo de fase, incluso al mismo
   valor, e INSERT directo de historial: ambos deben fallar sin cambios.
4. Probar RPC como propietario, otro productor, comprador y sin sesión; probar
   fase distinta, unidad cambiada, cantidades y precios inválidos.
5. Confirmar transición válida: conserva unidad, fotos y visibilidad; agrega solo
   un UUID nuevo de historial con fase nueva y fecha por default; la respuesta
   contiene fase_anterior desde la fila bloqueada. Un segundo intento se rechaza.
6. Inducir fallo del INSERT solo en una fixture aislada: debe revertir también
   fase, cantidad y precio.
7. En dos conexiones independientes, ejecutar contra la misma preventa. B espera
   el bloqueo de A; al confirmar A antes de cinco segundos, B rechaza la fase y
   queda una sola fila nueva de historial. Probar también timeout de B y rollback
   de A; si A revierte, B puede completar una única transición.

El plan detallado está en
[product_direct_sale_verification.md](../docs/product_direct_sale_verification.md).
No aplicar las migraciones de eliminación como requisito de esta funcionalidad.
