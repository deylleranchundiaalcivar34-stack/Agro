# Agro+ · Etapa 03.3.5 · Matriz de integración híbrida

La evidencia local usa fixtures. Las comprobaciones en alojado, conexiones PostgreSQL independientes y Android conservan el estado pendiente.

| Caso | Evidencia local | Verificación pendiente |
| --- | --- | --- |
| HIB-01 · Stock y venta externa | PGlite. Venta externa consume 5 kg y deja 0. El acuerdo pendiente permanece y la aceptación por encima del saldo se rechaza. | Carrera real entre venta externa y aceptación. |
| HIB-02 · Corrección e historial | PGlite. Una devolución física de 2 kg produce asiento compensatorio. Historial V2 contiene apertura, venta y corrección. El saldo independiente devuelve 2 kg. | PostgREST y APK V2 en dispositivo. |
| HIB-03 · Compra directa, negociación y precio | PGlite. Un chat contiene negociaciones independientes. Se conservan precio público congelado y precio propuesto de cuatro decimales. Contraofertar conserva origen. Aceptar la versión nueva no cambia saldo. | Dos cuentas y dos conexiones. Medir conflicto concurrente de versión. |
| HIB-04 · Condiciones cambiadas | PGlite. La fase o unidad esperada distinta impide crear. El agotamiento y la ocultación inhabilitan la aceptación. El precio original se recupera aunque cambie el catálogo. | Carrera entre cambio de fase/unidad y escritura comercial. |
| HIB-05 · Firmas legadas | PGlite. Las seis firmas deniegan ejecución a `authenticated` y el auxiliar privado no es invocable. Se probó revocar grants de PUBLIC y de un rol asumible. El acceso autorizado a V2, listado y detalle sigue operativo. | JWT reales, caché y catálogo de firmas expuestas. Revisar integraciones externas. |
| HIB-06 · Recuperación de solo lectura | PGlite y Flutter. Recibo legado o V2 confirmado se consulta sin escribir. Clave incompatible devuelve conflicto. La ausencia no genera filas. | Cortar red antes y después del commit. Comprobar que un intento en tránsito se resuelve con el mismo UUID. |
| HIB-07 · Diario y compatibilidad | Flutter. Intento legado ausente o conflictivo queda intacto. V2 puede reintentarse explícitamente con los mismos datos tras consultar el recibo. Se conserva la regresión de diarios de inventario y ventas externas. | Cierre y reapertura reales, cambio de cuenta, copia/restauración y rutas de recuperación. |
| HIB-08 · Interfaz y banderas | Flutter. Se reutilizan formularios, panel y chat. La suite cubre banderas apagadas, vistas estrechas/teclado, estados de carga, actualización y mensajes de error previos. | Ensayo Android con ambas partes, APK anterior y actualizado. |
| HIB-09 · Ausencia de pedidos/reservas | PGlite. Cinco eventos comerciales frente a tres asientos físicos de inventario. Pedidos, detalles y la tabla de corte quedan vacíos. El lote se revierte y se comprueba el estado después. | Auditar rastros y efectos en QA aislada conforme al plan autorizado. |

Ver [informe de consolidación](implementacion_integracion_hibrida_etapa_03_3_5.md) y [matriz PGlite](pruebas_integracion_hibrida_etapa_03_3_5.sql).
