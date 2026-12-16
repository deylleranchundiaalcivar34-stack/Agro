# Agro+ · Etapa 03.3.1 · Historial de inventario V2 en Flutter

Trabajo local en `feature/products-crud`, HEAD `e3330f3`, con los cambios preexistentes y RF-ADM06.3.1 conservados. Referencias: [historial 02.3](implementacion_inventario_etapa_02_3.md), [recuperación 02.4](implementacion_inventario_etapa_02_4.md), [modelo híbrido](diseno_inventario_hibrido_etapa_03_2_1.md), [ventas externas](implementacion_ventas_externas_etapa_03_2_2.md), [compra directa](implementacion_compra_directa_etapa_03_2_3.md) y [SQL de V2](../supabase/migrations/20261205000001_ventas_externas.sql). La validación de esta etapa es local y no abarca el estado desplegado.

## Contrato y comportamiento

**Mis publicaciones → Detalle → Inventario → Historial** usa `agro_listar_movimientos_inventario_v2` con `p_producto`, `p_tipos` opcional, intervalo de registro `p_desde` inclusivo y `p_hasta` exclusivo en UTC, y `p_antes_de` exclusivo. Se conserva el tamaño de página por defecto del servidor. Se mantiene la consulta independiente de saldo vía `agro_consultar_inventario`. La UI no deduce saldos ni acumulados de una página, conserva filtros y actualización manual, y descarta respuestas atrasadas. Al perder autorización en la sesión, descarta el modelo de la pantalla. Para volver a consultar hay que abrir el historial desde la cuenta titular.

Se reconocen `apertura`, `entrada`, `ajuste_positivo`, `ajuste_negativo`, `perdida`, `regularizacion_cosecha`, `destino_organico`, `venta_externa` y `correccion_venta_externa`. Los dos últimos tienen filtros y etiquetas propias. Se muestran cantidad descontada o restituida, saldo posterior, fecha de registro y, al expandir, saldos, motivo y metadatos informados. Los IDs bigint, incluida la referencia original y el cursor, se conservan como texto. `precio_unitario` e `importe` conservan precisión decimal sin conversión a punto flotante. Un importe cero se muestra explícitamente y un importe nulo aparece como «Importe no informado». La fecha efectiva se trata como día de calendario sin conversión de zona. La corrección puede mostrar cantidad, importe revertido y referencia original; el payload no indica si agotó el saldo pendiente de corregir, por lo que la tarjeta no infiere si la corrección es parcial o completa.

Un tipo futuro con campos comunes válidos conserva identificación, cantidad sin signo inferido, fecha, motivo y saldos. La UI indica que requiere una versión compatible y muestra el código registrado al expandir. Los metadatos externos se interpretan únicamente para los tipos V2 conocidos. El acceso conserva bandera, rol productor, titularidad y RPC autorizada. No se presentan metadatos en catálogo ni a administradores por su rol.

## Compatibilidad y despliegue

El cliente solicita V2 sin retroceder automáticamente a V1. `PGRST202` o `42883` indican V2 no disponible en el servidor. `0A000` se traduce en actualización de Agro+, y las excepciones de autorización y transporte tienen avisos separados. El error permanece visible y no se presenta como historial vacío. En el servidor, V1 conserva la respuesta legada para productos sin asientos externos y rechaza explícitamente los productos que los tienen. Antes de activar escrituras externas, desplegar V2 de forma coordinada y comprobar que los clientes afectados consuman V2. Revisar concurrencia, JWT, PostgREST y Android según el [plan de validación](plan_validacion_inventario_etapa_02_5.md).

`AGRO_INVENTORY_ENABLED` sigue desactivada por defecto y la pantalla no inicia consultas con la bandera apagada. No se agregan formularios o llamadas de escritura. Para 03.3.2 se puede reutilizar la visualización de metadatos y el contrato de identificadores al integrar el registro y la recuperación de ventas externas. La preparación del diario y las escrituras quedan para esa etapa.

## Archivos

- `product_inventory_history.dart` incorpora tipos, filtros y metadatos V2.
- `product_inventory_service.dart` llama V2 y traduce errores de la consulta.
- `product_inventory_history_viewmodel.dart` evita iniciar una carga tras el descarte del modelo.
- `product_inventory_history_view.dart` mantiene la vista y amplía las tarjetas y el control de sesión.
- `product_inventory_history_test.dart` verifica el contrato RPC, precisión, nuevos filtros, mensajes de error, cambio de cuenta y presentación estrecha. El repositorio existente sigue delegando la consulta al mismo servicio.

## Resultados

- `flutter analyze --no-pub`: sin incidencias.
- `flutter test --no-pub --no-test-assets --reporter expanded`: 318 pruebas aprobadas, incluidas seis pruebas nuevas de historial. La suite no prepara activos.
- El esquema y las firmas se contrastaron con el SQL local. Ninguna prueba llama a Supabase, verifica JWT reales ni instala migraciones. Quedan pendientes la comprobación de V2 alojado y la revisión en Android.
