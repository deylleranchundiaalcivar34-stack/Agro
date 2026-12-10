# Agro+ · Etapa 03.4 · Cierre de la validación local del modelo híbrido

Rama `feature/products-crud`, HEAD `e3330f3`. Se verificó el árbol previo y se conservaron RF-ADM06.3.1 y los cambios existentes. No se encontró el PDF de formalización en el espacio revisado. La etapa cierra la revisión local y deja la activación en el proyecto compartido pendiente de validación real.

## Cobertura consolidada

Se contrastó el flujo Flutter con el SQL y se reutilizó la evidencia de la [consolidación 03.3.5](implementacion_integracion_hibrida_etapa_03_3_5.md), la [matriz de integración](matriz_integracion_modelo_hibrido.md) y el [diseño de operaciones](matriz_operaciones_inventario_hibrido.md). La [matriz 03.4](matriz_validacion_modelo_hibrido_etapa_03_4.md) separa ejecución actual, evidencia reutilizada y pendientes.

- La compra directa exige contacto autorizado, valida cantidad y precio esperado y congela una versión. La evidencia previa cubre cambios de precio antes y después de solicitar, contrapartes, reconfirmación y recuperación con la clave original.
- La compra negociada conserva versiones, autor, precio de cuatro decimales y origen. Se verificaron localmente contraofertas sucesivas, revisión vigente, aceptación, rechazo y cancelación. La tarjeta muestra «Acuerdo alcanzado · pedido sin confirmar».
- La venta externa registra cantidad y dinero opcional, descuenta saldo libre y puede corregirse en partes hasta lo recuperado físicamente. La RPC de historial V2 muestra los asientos y la consulta de saldo es independiente.
- Las pruebas SQL de compra directa e integración reproducen venta externa durante una negociación, agotamiento posterior al acuerdo, corrección, producto oculto y varias negociaciones sobre el mismo producto. Precio y cantidades de las versiones pactadas permanecen intactos. Los eventos comerciales no crean filas en pedidos, detalles ni movimientos de inventario. El código aún carece de una operación de reserva.

### Compatibilidad con banderas apagadas

Se revisaron las tres constantes `AGRO_INVENTORY_ENABLED`, `AGRO_EXTERNAL_SALES_ENABLED` y `AGRO_COMMERCIAL_NEGOTIATION_ENABLED`. Por defecto son falsas. El detalle no inicia consultas de inventario desde su recorrido con la bandera apagada. Las escrituras de venta externa requieren inventario, bandera externa y V2 disponible. El botón de compra y el panel comercial salen antes de consultar si la bandera comercial está apagada. El chat mantiene su modelo de texto e imagen, repositorio y suscripción de mensajes. Se reutilizó la prueba de chat legado para texto y modo de consulta. La ruta de imágenes se comprobó por código y con los tipos sintéticos existentes; adjuntar y abrir una imagen real queda para Android. Las banderas no cambian permisos en PostgreSQL ni habilitan aperturas. El corte automático quedó vacío en el ensayo.

El historial V2 debe estar disponible y adoptado por los clientes afectados antes de activar las escrituras externas. V1 mantiene su error explícito cuando un producto ya tiene asientos externos. La negociación puede avanzar de forma independiente de las banderas de inventario.

## Ensayo transaccional ejecutado

Se ejecutó el [ensayo PGlite](ensayo_bloque_comercial_etapa_03_4.cjs) sobre un esquema sintético con la base `20261204000000`, historial `20261204000001` y recibo `20261204000002` ya aplicados al fixture. El ensayo conserva los cuerpos de los archivos en orden y reemplaza solo sus límites exteriores por un `BEGIN` y un `COMMIT`.

| Orden | Contenido |
| --- | --- |
| 1 | `20261205000000_negociacion_comercial.sql` |
| 2 | `20261205000001_ventas_externas.sql` |
| 3 | `20261205000002_compra_directa.sql` |
| 4 | `20261205000003_negociacion_condiciones.sql` |
| 5 | `20261206000000_endurecer_firmas_comerciales.sql` |

**Aprobado.** Se provocó una sobrecarga inesperada justo antes del endurecimiento. El último archivo abortó con `42501`. Tras el `ROLLBACK` se comparó con la base previa y coincidieron tablas, firmas, restricciones del libro, definición de historial V1, datos y corte. Luego se aplicó el lote válido. Se comprobó que las seis firmas legadas seguían definidas y con EXECUTE denegado a los cuatro roles cliente inspeccionados. V2 ejecutó una propuesta por su dependencia privada y el recibo legado sembrado antes del endurecimiento se leyó después sin reejecutar la escritura. El producto conservó su saldo.

**Alcance de la atomicidad.** El lote ensayado contiene una sola frontera de commit. Así, los grants intermedios existen dentro de la transacción y el primer estado confirmado contiene las revocaciones. PGlite no observó el intervalo con una segunda conexión ni reproduce el instalador de Supabase. No se halló una sentencia que impidiera el bloque conjunto en el motor ensayado. Para desplegar, probar el mismo lote en PostgreSQL nativo con conexiones independientes, comprobar el catálogo final y reconciliar el registro de migraciones en el mecanismo real. Si ese mecanismo confirma archivos por separado, detener el despliegue comercial hasta disponer de una variante transaccional revisada o de una forma verificable de mantener inaccesible la API durante todo el cambio. La bandera visual no impide ejecutar una RPC concedida.

## Resultados de esta etapa

- **Ejecutado:** ensayo atómico y regresión completa de `test/inventory_base_pglite.cjs`, ambos aprobados con PGlite. Se repitió el arnés SQL para verificar que la extracción del fixture compartido no alteró sus matrices.
- **Reutilizado:** 346 pruebas Flutter y análisis sin incidencias de 03.3.5. La etapa no cambió archivos Flutter y no repitió esa suite.
- **Fallo deliberado esperado:** sobrecarga de prueba con `42501`, revertida integralmente. No se observó un fallo inesperado en las ejecuciones de 03.4.
- **Pendiente:** PostgreSQL con sesiones independientes, instalación transaccional real, JWT y ACL de PostgREST, compatibilidad de otros clientes, Android físico y recuperación/respaldos. No se hallaron binarios nativos de PostgreSQL en PATH ni en las carpetas estándar revisadas.

En esta entrega se añadió el ensayo CJS bajo `agents`, se reutilizó el fixture en `test/inventory_base_pglite.cjs`, se documentó la validación y se actualizaron el plan y los contratos. No se modificaron Flutter ni las migraciones. La [preparación de la Etapa 04](preparacion_pedidos_reservas_etapa_04.md) queda como diseño, con el esquema efectivo de pedidos y la validación alojada como requisitos pendientes.
