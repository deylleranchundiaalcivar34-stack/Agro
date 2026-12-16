# Agro+ · Etapa 03.3.5 · Consolidación y seguridad comercial

Rama `feature/products-crud`, HEAD `e3330f3`. Se conservaron RF-ADM06.3.1 y los cambios previos. Referencias: [diseño híbrido](diseno_inventario_hibrido_etapa_03_2_1.md), [tarjetas comerciales](implementacion_negociacion_flutter_etapa_03_3_4.md), [contratos de integración](contratos_integracion_inventario.md) y [plan 02.5](plan_validacion_inventario_etapa_02_5.md).

## Permisos y contratos

| Firma pública de escritura | Contrato anterior | Contrato local después del endurecimiento |
| --- | --- | --- |
| `agro_solicitar_compra_directa(uuid,uuid,numeric,numeric,uuid,text)` | Comprueba identidad, disponibilidad y precio esperado. La unidad y fase iniciales se derivan del producto, sin compararlas con las revisadas por el comprador. | Retirada de clientes. |
| `agro_crear_negociacion(uuid,numeric,text,numeric,text,uuid)` | Comprueba cantidad, precio propuesto, unidad y fase elegible. No recibe fase esperada. | Retirada de clientes. |
| `agro_crear_contraoferta(uuid,uuid,integer,numeric,text,numeric,text,uuid)` | Comprueba participante, revisión vigente, cantidad, precio propuesto, unidad y fase elegible. No recibe fase esperada. | Retirada de clientes. |
| `agro_aceptar_propuesta(uuid,uuid,integer,uuid)` | Comprueba destinatario, revisión, fase y unidad de la propuesta y disponibilidad. | Retirada de clientes. La aceptación se concentra en V2. |
| `agro_rechazar_propuesta(uuid,uuid,integer,uuid)` y `agro_cancelar_negociacion(uuid,uuid,integer,uuid)` | Comprueban actor y revisión vigente. | Retiradas de clientes para mantener una sola entrada de escritura. |
| `agro_operar_negociacion_v2(text,uuid,uuid,uuid,text,text,uuid,uuid,integer,numeric,numeric,text)` | Compara unidad y fase esperadas bajo bloqueo para creación, contraoferta y aceptación. En directa compara el precio publicado. Comprueba saldo, participante y revisión mediante el escritor interno. | Única firma de escritura de negociación habilitada a `authenticated`. Se preservan los auxiliares privados del propietario. |

La búsqueda local en Flutter y Edge Functions identificó V2 como único escritor comercial consumido por la app. Los escritores legados aparecen en las migraciones y matrices históricas. Los auxiliares privados siguen siendo dependencias de V2. La [migración inédita](../supabase/migrations/20261206000000_endurecer_firmas_comerciales.sql) conserva los objetos y retira EXECUTE a todos los beneficiarios distintos del dueño, incluido PUBLIC y roles que transmitían el permiso. Las cuatro firmas públicas autorizadas son V2, `agro_consultar_recibo_comercial`, `agro_consultar_negociacion` y `agro_listar_negociaciones_chat`. Comprueba ACL efectivas y alcanzables, dueño, `SECURITY DEFINER`, `search_path` vacío y sobrecargas inesperadas. No cambia membresías ni concesiones de chat, catálogo, inventario o ventas externas. Un cliente con escrituras legadas necesita actualizarse. Chat y catálogo siguen usando sus contratos anteriores.

## Diario y recuperación

La operación comercial conserva cuenta, producto, conversación, negociación y versión si existen, contrato, UUID y argumentos. Verificar y reintentar son acciones expresas. Al retomar, la RPC de solo lectura consulta por actor y UUID, comprueba el alcance y coteja la forma original de los argumentos, sea histórica o V2. Devuelve `confirmado` con recibo, `ausente` o `conflicto`. Si devuelve recibo confirmado, Flutter carga la propuesta por ID y versión sin invocar el escritor. Si falla esa lectura, conserva el estado confirmado y el diario. El resultado puede recuperarse de nuevo después del reinicio.

Los diarios 03.3.3 sin campo de acción se reconocen como legados. Los de 03.3.4 con acción y los nuevos registros marcados V2 conservan su contrato. Ante ausencia, solo un reintento V2 confirmado por el usuario puede reenviar argumentos originales. Un intento legado ausente, un conflicto, una denegación o un error al verificar dejan el registro intacto para conciliación. Una lectura ausente por sí sola no prueba que un envío en curso no vaya a confirmar. Los reenvíos V2 conservan la protección transaccional del escritor. El diario de inventario mantiene sus recibos anteriores y el de venta externa sigue cotejando sus metadatos por su RPC propia. Los tres conservan persistencia previa, aislamiento e inhibición de escrituras automáticas.

## Qué se verificó y qué queda por desplegar

La [matriz híbrida](matriz_integracion_modelo_hibrido.md) relaciona los recorridos, la evidencia y los pendientes. La [matriz SQL](pruebas_integracion_hibrida_etapa_03_3_5.sql) comprueba saldo inicial, venta externa hasta agotar, corrección, historial V2, conservación de términos, contraoferta, acuerdo, recibos y ausencia de pedidos/reservas. La misma conversación conserva propuestas independientes. El panel comercial, catálogo, contacto y mensajes mantienen sus recorridos. No se agregaron formularios ni botones.

Las banderas `AGRO_INVENTORY_ENABLED`, `AGRO_EXTERNAL_SALES_ENABLED` y `AGRO_COMMERCIAL_NEGOTIATION_ENABLED` siguen apagadas por defecto. La venta externa depende de inventario y de una lectura V2 exitosa en Flutter. La negociación es independiente y no abre el inventario. Estas banderas controlan el cliente; los permisos y las reglas transaccionales controlan la escritura en el servidor.

La instalación futura requiere autorización y un ensayo primero en PostgreSQL nativo. Para un proyecto que aún no tenga las migraciones comerciales, aplicar las definiciones 03.2, 03.2.3 y 03.3.4 junto con este endurecimiento en **una sola transacción**, en su orden, con registro de migraciones reconciliado. Usar los archivos íntegros salvo sus límites exteriores `BEGIN`/`COMMIT` al construir el lote. La migración independiente de ventas externas requiere la base de inventario, historial y recibos. Puede quedar en su posición cronológica si todo se aplica en el mismo lote, pero requiere sus propios controles de compatibilidad. No confirmar las definiciones comerciales antes del endurecimiento ni confiar en las banderas para impedir esa exposición. Si el mecanismo de despliegue no admite el lote transaccional o el preflight detecta consumidores ajenos de las firmas legadas, mantener la activación bloqueada. Verificar el catálogo efectivo, dependencias, caché de PostgREST, JWT/dos sesiones y restauración antes de habilitar escrituras. Los ensayos PGlite no acreditan permisos de producción ni concurrencia real.

## Preparación de Etapa 04

La futura confirmación partirá de una versión aceptada e inmutable. Debe validar contexto, titularidad, fase comercial, unidad y saldo libre bajo el mismo bloqueo de producto que ventas externas, correcciones y fases. En una sola transacción debe insertar pedido y detalle, garantizar una conversión por acuerdo, descontar del saldo libre lo reservado, registrar el compromiso y emitir el recibo. Definir la política de cancelación y expiración, la restitución o liberación idempotente y el manejo separado de entregas, pérdidas y destino orgánico mientras existan cantidades comprometidas. Exponer a entregas solo pedidos confirmados y datos autorizados mediante el contrato futuro.

La captura histórica registra `precio_unitario_congelado`, `subtotal` y `monto_total` como `numeric(10,2)`. El precio pactado admite cuatro decimales. Falta preservar esa escala en el detalle, además de congelar la unidad acordada, verificar las claves ajenas, asociar un acuerdo único y auditar las ACL y políticas vigentes de `pedidos` y `detalles_pedido`. Las ventas externas siguen fuera de los pedidos verificados por Agro+.

## Archivos

- Migración de endurecimiento, matriz SQL de integración y su ejecución en `test/inventory_base_pglite.cjs`.
- `direct_purchase.dart`, `direct_purchase_service.dart`, `direct_purchase_viewmodel.dart` y `products_viewmodel.dart` identifican el contrato persistido y separan consulta de recibo y reintento.
- `direct_purchase_view.dart` y `commercial_chat_panel.dart` identifican el flujo legado de solo lectura. `product_direct_purchase_test.dart` cubre recuperación legada y V2.
- Se actualizan los contratos y el plan de validación.

## Resultados locales

- `flutter analyze --no-pub`: sin incidencias.
- `flutter test --no-pub --no-test-assets --reporter expanded`: 346 pruebas aprobadas, incluidas tres nuevas de recuperación. Una primera corrida dejó inconcluso el archivo de eliminación. Después pasaron 37 pruebas aisladas de eliminación y compra directa y se repitió con éxito la suite completa.
- PGlite 0.3.15: aprobadas las matrices de inventario, fases, historial, recibos, ventas externas, negociación, compra directa, condiciones V2 e integración híbrida. Esta evidencia incluye la reversión de los fixtures y el rechazo de las escrituras legadas.
- Se verificaron UTF-8 y enlaces locales. No se prepararon activos, no se instalaron migraciones en Supabase y no se habilitaron las banderas.
