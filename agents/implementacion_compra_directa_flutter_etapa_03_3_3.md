# Agro+ · Etapa 03.3.3 · Compra directa en Flutter

Implementación local en `feature/products-crud`, HEAD `e3330f3`. Se conservaron RF-ADM06.3.1 y los cambios preexistentes. Referencias: [modelo híbrido](diseno_inventario_hibrido_etapa_03_2_1.md), [compra directa 03.2.3](implementacion_compra_directa_etapa_03_2_3.md), [negociación 03.2](implementacion_negociacion_etapa_03_2.md), [diario de ventas externas](implementacion_ventas_externas_flutter_etapa_03_3_2.md) y [SQL de compra directa](../supabase/migrations/20261205000002_compra_directa.sql).

## Detalle y contacto

**Comprar → Detalle → Solicitar compra** aparece para comprador o productor autenticado sobre un producto ajeno, visible, con unidad, precio válido y disponibilidad positiva en preventa o venta directa. Se conserva «Consultar al productor». Preventa muestra cantidad proyectada y venta directa muestra stock disponible. Se excluyen canales alternativos, orgánico y el modo productor del administrador. «Negociar precio» queda como punto de extensión del detalle para 03.3.4, sin botón nuevo.

El flujo busca un chat existente del comprador para el producto mediante las lecturas autorizadas de `chats_negociacion` y, si falta, consulta si hay contacto pendiente. El servidor aplica la autorización final con `private.can_access_chat`. El formulario reutiliza `ContactRequestFormSheet` y su repositorio si se necesita iniciar contacto. Cuando se acepta, el comprador actualiza el contacto y las condiciones. Ese paso no envía una propuesta. Solo el botón «Confirmar solicitud» envía la operación comercial. La compra directa no crea conversaciones, pedidos, reservas ni movimientos de stock.

## Condiciones y comprobante

La vista presenta producto, foto o marcador, productor según su nombre público, fase, disponibilidad, unidad, precio de catálogo de solo lectura, cantidad e importe estimado y observación opcional. Valida decimales, cantidades indivisibles, disponibilidad y máximo monetario. Calcula la estimación con enteros y redondeo a centavos. El importe definitivo se toma de PostgreSQL.

| Contrato | Uso |
| --- | --- |
| `agro_solicitar_compra_directa` | Envía producto, chat, cantidad, precio esperado, UUID y observación si existe. El precio esperado sirve para detectar cambios y la RPC congela el precio autorizado del producto. |
| `agro_consultar_negociacion` | Lee la negociación indicada en el recibo. Selecciona exactamente el ID y versión devueltos por el escritor, verifica chat, producto y origen `precio_publicado`, y muestra cantidad, unidad, precio, importe, estado y referencia. |

Se releen el producto y el chat antes de enviar. Si cambian fase, unidad, titular o disponibilidad incompatible, se cargan las condiciones actuales y se requiere otra confirmación. El conflicto `P0001` con detalle `precio_publicado_cambio` informa que el UUID no obtuvo las condiciones pedidas. Se recargan precio e importe y la nueva solicitud exige confirmación expresa. Tras un commit, el reenvío autorizado con los mismos argumentos recupera el precio original. El contrato SQL compara el precio esperado bajo bloqueo y no recibe unidad/fase esperadas. Si la unidad o fase cambia entre la última lectura Flutter y el bloqueo SQL y la propuesta sigue siendo elegible, el comprobante muestra los valores del servidor y advierte la diferencia. Una comprobación atómica de las expectativas de unidad y fase requeriría ampliar el contrato.

## Recuperación y banderas

El diario guarda antes del primer envío la cuenta, el producto, el chat, el tipo, UUID, cantidad, precio esperado, observación y contexto leído de unidad/fase. Reutiliza el mecanismo de bloqueo y escritura atómica de inventario, con nombre independiente bajo el directorio `inventory_pending/` excluido de respaldo Android. Los nombres y el formato del diario de inventario se conservan. Una operación comercial pendiente por cuenta/producto bloquea nuevos intentos y solo conserva una conversación original. Abrir el detalle o reiniciar la aplicación no reejecuta la operación. Cuando se llega al detalle de una publicación que dejó de estar disponible, solo aparece recuperación si hay un intento local para esa cuenta/producto. No se añade un listado global de pendientes.

La RPC comercial no ofrece consulta de recibo por UUID. La recuperación requiere confirmación explícita para reenviar argumentos originales y usa la idempotencia de negociación. Si solo falla cargar el detalle después de un resultado confirmado, se informa «Solicitud confirmada» y se mantiene el diario hasta obtener el comprobante. Mientras la pantalla conserve el recibo en memoria, repetir consulta vuelve a leer el comprobante. Tras reiniciar, el reenvío idempotente obtiene el mismo recibo si el servidor lo confirma y no crea otra negociación. Si el reintento devuelve un conflicto de precio después de la búsqueda de recibo en SQL, se solicitan condiciones nuevas. Una denegación o un conflicto de clave en recuperación conserva el intento. Si no se puede guardar el registro, la UI bloquea el envío. El archivo es privado por aislamiento de aplicación y no guarda credenciales.

`AGRO_COMMERCIAL_NEGOTIATION_ENABLED` está apagada por defecto y no activa inventario. Apagada, no se muestran acciones ni se consultan RPC comerciales. En Flutter web no se muestran escrituras comerciales porque el diario nativo no está disponible. La bandera no sustituye JWT, RLS ni los permisos de las RPC.

## Archivos y siguiente etapa

- `direct_purchase.dart` define el intento y la proyección de recibo, negociación y propuesta reutilizable en tarjetas de 03.3.4. Incluye origen, revisión, autor y vínculo a propuesta anterior si están presentes.
- `direct_purchase_service.dart` invoca compra y consulta con errores de dominio y resuelve acceso al contacto mediante lectura, sin insertar chats.
- `direct_purchase_slot.dart`, `direct_purchase_pending_native.dart`, `direct_purchase_pending_platform.dart` y `private_pending_file.dart` implementan persistencia por ámbito. `inventory_pending_native.dart` comparte la primitiva sin cambiar la codificación del diario legado.
- `direct_purchase_viewmodel.dart` coordina validación, envío, recuperación y recibos. `products_repository.dart` y `products_viewmodel.dart` conectan los servicios y la sesión.
- `direct_purchase_entry.dart`, `direct_purchase_view.dart` y `product_detail_view.dart` integran el detalle, formulario y comprobante. Pruebas en `product_direct_purchase_test.dart`.

Antes de activar en Android queda verificar JWT efectivos, lectura de contactos/chats, codificación decimal de parámetros PostgREST, convivencia con clientes anteriores, cambio de cuenta, terminación de proceso, exclusión del respaldo y cortes de red antes y después del commit. La confirmación de pedidos y la reserva siguen en Etapa 04.

## Resultados locales

- `flutter analyze --no-pub` terminó sin incidencias.
- `flutter test --no-pub --no-test-assets --reporter expanded` aprobó 340 pruebas, incluidas doce nuevas. Cubren condiciones, contacto pendiente, reconfirmación, comprobante, reintento con diario nativo, fallo de persistencia, sesión y pantalla estrecha con teclado.
- La suite se ejecutó sin preparar activos. Las RPC se simularon y las migraciones siguen inéditas.
