# Agro+ · Etapa 03.3.2 · Ventas externas en Flutter

Trabajo local en `feature/products-crud`, HEAD `e3330f3`. Se conserva RF-ADM06.3.1 y el estado preexistente. Referencias: [diseño híbrido](diseno_inventario_hibrido_etapa_03_2_1.md), [diario 02.4](implementacion_inventario_etapa_02_4.md), [backend 03.2.2](implementacion_ventas_externas_etapa_03_2_2.md), [historial V2](implementacion_historial_v2_etapa_03_3_1.md) y [SQL inédito](../supabase/migrations/20261205000001_ventas_externas.sql).

## Formulario y escrituras

**Mis publicaciones → Detalle → Inventario → Registrar venta externa** reutiliza Inventario. El diálogo muestra producto, saldo libre y unidad. Solicita cantidad, canal, fecha efectiva opcional, precio unitario opcional y observación. Valida cantidad, stock, unidad, canal, hasta cuatro decimales y total dentro de rango. El importe estimado se calcula con enteros y se diferencia entre nulo y cero. El usuario confirma expresamente. El servidor sigue comprobando titularidad, incorporación, fase, disponibilidad, unidad y precisión, y calcula el resultado definitivo. Los productos ocultos son elegibles según las mismas reglas. La fase que usa la UI proviene del detalle abierto y PostgreSQL comprueba la fase actual al enviar.

**Inventario → Historial → Venta externa → Corregir venta** muestra el ID original, magnitudes, correcciones previas, cantidad pendiente y saldo estimado. Solicita motivo y confirmación de que la cantidad fue recuperada en condiciones comercializables. Permite parciales y completas. El contrato SQL no ofrece un acumulado de correcciones por venta. Para calcular el límite se toma la venta original persistida en V2 y se recorren todas las páginas autorizadas filtradas por `correccion_venta_externa`, sumando solo las que referencian ese ID. La consulta se interrumpe ante una página incompatible, un cursor que no avanza o un cambio de sesión. La cantidad pendiente mostrada puede cambiar entre la lectura y el envío. El escritor SQL vuelve a comprobar el acumulado bajo bloqueo. No se modificó SQL ni se implementaron correcciones monetarias.

| RPC | Uso |
| --- | --- |
| `agro_registrar_venta_externa` | Cantidad, unidad, canal, UUID y opcionales de fecha, precio y observación. Se omite el importe declarado porque el formulario calcula una estimación a partir del precio y el servidor devuelve el definitivo. |
| `agro_corregir_venta_externa` | Producto, referencia bigint exacta, cantidad, motivo, confirmación física y UUID. |
| `agro_verificar_venta_externa` | Verifica producto, UUID y JSON canónico completo, con nulos explícitos y referencia original decimal en texto si aplica. |
| `agro_listar_movimientos_inventario_v2` y `agro_consultar_inventario` | Comprueban disponibilidad de historial, proporcionan originales y correcciones, y releen historial y saldo independientes. |

Una escritura confirmada relee el saldo. Al registrar una venta o resolverla desde el diario se abre el historial actualizado si la lectura de saldo pudo completarse. Al corregir desde historial se selecciona el filtro de correcciones y se quita el intervalo anterior para mostrar el movimiento nuevo. El detalle vuelve a consultar el producto al regresar desde Inventario. Si falla la consulta de saldo posterior, la confirmación se conserva y se muestra el error de lectura. El formulario nunca actualiza saldos a partir de su estimación.

## Recuperación, privacidad y activación

Se reutiliza el único archivo pendiente por cuenta y producto, con la exclusión Android de `inventory_pending/` ya configurada. El formato anterior sigue siendo legible. Los intentos externos añaden un objeto con unidad, canal, fecha, precio decimal, referencia original y confirmación física. Cantidad, texto, UUID, tipo, cuenta, producto y fecha del intento se conservan en el registro existente. El archivo queda privado por el aislamiento de la aplicación y el JSON se guarda en claro dentro de ese ámbito. No se incluyen tokens ni se introducen campos privados en el catálogo.

El modelo guarda antes de enviar, bloquea duplicados, reusa el UUID y los mismos argumentos y consulta primero el recibo. Reabrir la pantalla lee el diario y el saldo sin escribir. Una respuesta incierta requiere acción explícita. Si el almacenamiento falla, no se inicia la RPC. Se conserva el bloqueo del diario en web, independientemente de las banderas. Las consultas y la presentación quedan ligadas a la sesión del productor titular y un cambio de cuenta impide entregar un nuevo intento desde un formulario abierto.

`AGRO_EXTERNAL_SALES_ENABLED` está desactivada por defecto y se combina con `AGRO_INVENTORY_ENABLED`. Las escrituras nuevas requieren además una consulta V2 exitosa y fase compatible. Con inventario apagado no se inicia ninguna consulta del flujo. Con solo ventas externas apagadas se mantienen los recorridos previos de inventario, incluido historial V2, y se bloquean escritura y recuperación externa. Las banderas controlan el cliente. La autorización y la prevención de escrituras remotas requieren controles y coordinación de servidor.

Antes de activar escrituras externas, todos los clientes afectados deben adoptar V2. V1 conserva su error explícito para productos con asientos externos. Quedan por comprobar en Android el transporte real de PostgREST, desconexión antes y después del commit, cierre forzado y recuperación con el UUID original, y exclusión efectiva del diario del respaldo y la transferencia. También quedan pendientes QA alojada, JWT reales y concurrencia en PostgreSQL.

## Archivos

- Modelo de inventario y diario nativo en `product_inventory.dart` e `inventory_pending_native.dart`.
- Contratos RPC y delegación en `product_inventory_service.dart`, `products_repository.dart` y `products_viewmodel.dart`.
- Confirmación, refresco y correcciones en `product_inventory_viewmodel.dart` y `product_inventory_history_viewmodel.dart`.
- Integración de rutas en `product_detail_view.dart`, `product_inventory_view.dart` y `product_inventory_history_view.dart`, con `external_inventory_dialog.dart` para ambos formularios.
- Pruebas de esta etapa en `product_external_sales_test.dart` y cobertura legada en `product_inventory_test.dart`.

## Resultados locales

- `flutter analyze --no-pub`: sin incidencias.
- `flutter test --no-pub --no-test-assets --reporter expanded`: 328 pruebas aprobadas, incluidas diez nuevas. Cubren contratos RPC simulados, validación decimal, paginación de correcciones, confirmación física, formulario estrecho con teclado, recuperación, aislamiento, errores y banderas.
- Esta etapa no preparó activos ni instaló migraciones. Las pruebas de Flutter no acreditan el transporte con Supabase ni la recuperación tras terminar un proceso Android real.
