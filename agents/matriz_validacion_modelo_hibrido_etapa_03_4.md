# Agro+ · Matriz de cierre local del modelo híbrido

**Ejecutado** indica una prueba corrida en 03.4. **Reutilizado** indica evidencia de una etapa anterior contrastada con el código actual. **Pendiente** indica que falta una ejecución en el entorno indicado.

| Caso | Resultado local | Evidencia y alcance |
| --- | --- | --- |
| H04-01 · Compra directa | Reutilizado y regresión SQL aprobada | Formulario, cantidad decimal/entera, contacto pendiente, confirmación del precio esperado, solicitudes independientes, rechazo y conservación de condiciones congeladas. [Compra directa Flutter](implementacion_compra_directa_flutter_etapa_03_3_3.md) · [Pruebas SQL](pruebas_compra_directa_etapa_03_2_3.sql) |
| H04-02 · Compra negociada | Reutilizado y regresión SQL aprobada | Autor y destinatario autorizados, sucesión de versiones, conflicto de revisión, aceptar/rechazar/cancelar, precio de cuatro decimales y origen. [Negociación Flutter](implementacion_negociacion_flutter_etapa_03_3_4.md) · [Matriz de estados](matriz_estados_negociacion.md) |
| H04-03 · Venta externa | Reutilizado y regresión SQL aprobada | Con y sin precio, cero frente a nulo, descuento del saldo libre, saldo independiente, historial V2, corrección parcial/completa, límite acumulado y recibo. [Matriz de ventas externas](pruebas_ventas_externas_etapa_03_2_2.sql) |
| H04-04 · Cruces híbridos | Ejecutado y aprobado en PGlite | Venta durante negociación, agotamiento, corrección y ocultación. Los asientos físicos corresponden a apertura/venta/corrección y los acuerdos conservan precio y saldo. Agotamiento posterior al acuerdo también cubierto en la matriz 03.2.3. [Integración híbrida](pruebas_integracion_hibrida_etapa_03_3_5.sql) |
| H04-05 · Unidad, fase y precio | Ejecutado y aprobado en PGlite | Rechazo secuencial de condiciones cambiadas y recibo anterior recuperable. No acredita concurrencia. [Condiciones V2](pruebas_negociacion_condiciones_etapa_03_3_4.sql) |
| H04-06 · Diario y recuperación | Reutilizado y regresión SQL aprobada | Aislamiento por cuenta y producto/chat, reintento explícito, confirmación recuperada sin escribir, ausencia legada conservada y UUID original. El reinicio local reconstruye el modelo; falta terminar el proceso en Android. [Recuperación 03.3.5](implementacion_integracion_hibrida_etapa_03_3_5.md) |
| H04-07 · Lote atómico y ACL | Ejecutado y aprobado en PGlite | Fallo tardío inducido con `42501`, comparativa posterior al rollback, estado final con seis firmas denegadas, escritor seguro y recibo legado. El ensayo verifica un solo commit en una sesión simulada. [Ensayo](ensayo_bloque_comercial_etapa_03_4.cjs) |
| H04-08 · Catálogo y Mis publicaciones | Reutilizado y revisión estática | La suite Flutter 03.3.5 aprobó ambos recorridos. La revisión confirmó que las banderas apagadas evitan montar o consultar los flujos inéditos. |
| H04-09 · Chat existente | Reutilizado y revisión estática | Texto, consulta y compositor cubiertos por la regresión previa. Modelo/lector de imágenes intactos y panel comercial desmontado por bandera. La prueba de abrir y enviar adjuntos reales queda pendiente. |
| H04-10 · Pedido y stock | Ejecutado y aprobado en PGlite | Aceptar no inserta pedidos, detalles ni movimientos. Corte automático vacío. Conversión/reserva se difieren a 04. |

| Pendiente | Criterio para aprobar |
| --- | --- |
| PostgreSQL con conexiones independientes | Competir entre compra/aceptación y venta, corrección o cambio de fase/unidad. Repetir con orden invertido, UUID simultáneos y una instantánea previa. Confirmar recibo, último saldo y única mutación desde otra conexión. |
| JWT reales | Productor titular, otro productor, comprador, administrador en ambos modos y sesión anónima. Verificar identidad, alcance y denegaciones de lecturas/escrituras. |
| PostgREST | Confirmar caché, firmas V2 y de recibo, ausencia de acceso efectivo a los escritores legados, precisión decimal y cursor bigint. |
| Instalación transaccional | Ensayar en PostgreSQL nativo y después en el procedimiento autorizado de instalación. Observar desde otra conexión que las firmas legadas nunca estén disponibles en estado confirmado. Forzar un fallo tardío y cotejar el antes/después y el registro de migraciones. |
| Android físico | Ejecutar formulario estrecho, teclado, imágenes normales del chat, historial y correcciones. Probar desconexión antes y después del commit, cierre forzado y recuperación tras reiniciar con UUID y argumentos originales. |
| Respaldos | Comprobar en dispositivo la exclusión de `inventory_pending/` para copia, restauración y transferencia. La regla XML se revisó localmente. |
| Clientes compartidos | Inventariar APK y consumidores reales, comprobar catálogo/contacto/chat con banderas apagadas y confirmar que todos los clientes afectados adoptan V2 antes de permitir ventas externas. |

El detalle del cierre y del caso de fallo esperado está en el [informe 03.4](validacion_integral_modelo_hibrido_etapa_03_4.md). Las pruebas pendientes requieren el procedimiento de autorización del [plan 02.5](plan_validacion_inventario_etapa_02_5.md).
