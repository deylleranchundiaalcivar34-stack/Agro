# Consolidación de consultas, índices y caché

Trabajo local sobre main; sin migraciones aplicadas ni cambios de datos remotos.

- Catálogo público: páginas de 24 filas, más una fila de continuidad; orden estable por creación e identificador. Nombre/categoría y exclusión del productor se aplican antes de paginar. Búsqueda agrupada a 400 ms, con literales escapados.
- Inicio reutiliza la primera página; el estado de exploración no sustituye sus resultados. Cada cuenta mantiene su ámbito y se descartan respuestas antiguas. La lista privada conserva su consulta completa para no falsificar sus totales.
- Categorías: caché de referencia de cinco minutos, solicitudes concurrentes compartidas y error independiente de las publicaciones. Las escrituras administrativas invalidan las referencias y sugerencias locales.
- Datos comerciales: snapshots en memoria de 30 segundos, invalidación tras escrituras confirmadas, actualización explícita y al volver a cada módulo. La comprobación periódica solo opera en el módulo visible y con la aplicación en primer plano. No se incorporó caché a pedidos, recibos ni detalles de producto; los RPC siguen validando precios, stock y acuerdos.
- Administración: peticiones simultáneas idénticas se comparten; otra consulta deliberada vuelve al servidor. Elegir nuevamente el mismo período del dashboard no consulta otra vez; actualizar explícitamente sí lo hace.
- Provider: Inicio observa únicamente el rol, identidad/nombre y datos públicos necesarios; Catálogo selecciona categorías y lista privada, mientras su paginación tiene estado propio.

## Evidencia y límites

Las pruebas controladas comprobaron tres páginas de 24/24/13 filas para 61 productos, sin duplicados. Dos cargas concurrentes equivalentes generan una consulta; categorías se comparten y el resumen fresco no se vuelve a consultar. Las pruebas incluyen errores independientes, cambio de cuenta, invalidación y respuestas fuera de orden.

La comparación de planes usa 20 000 filas sintéticas por tabla en PGlite: solicitudes pasa de Limit/Sort/Seq Scan a Limit/Index Scan, y favoritos de Seq Scan a Bitmap Index Scan. No se midió una mejora de latencia ni del consumo real de producción. Informe: validacion_indices_local.json.

No existe consistencia instantánea de tarjetas entre dispositivos: las publicaciones no están habilitadas en Realtime actualmente. La actualización de 30 segundos depende de red y visibilidad. La paginación por desplazamiento puede reflejar altas/bajas concurrentes; deduplica identificadores y un refresco reinicia el snapshot. La siguiente compra o consulta de detalle relee el servidor; no autoriza operaciones con la caché. En un fallo de consulta se muestra error, sin inventar stock.

## Revisión focalizada de las 15 relaciones

Se reutilizó la evidencia de la auditoría. El listado estricto de 18 candidatas incluye tres casos que no requieren un nuevo índice: mensajes tiene un índice parcial para conversaciones no nulas; recorrido_paradas tiene uno parcial para puntos no nulos; y negociaciones tiene una PK única por id_negociacion que evita un barrido para su FK compuesta. Las otras 15 se clasifican así:

| Tabla | Columnas | Decisión |
| --- | --- | --- |
| private.agro_inventario_piloto | id_producto | DIFERIR: cinco filas y consultas principales por actor ya cubiertas. |
| private.eventos_negociacion | id_negociacion | DIFERIR: accesos de operacion usan la PK actor/clave; sin evidencia para otra estructura. |
| private.negociaciones_comerciales | id_comprador | DIFERIR: solo dos filas; solicitud y compras por conversacion ya tienen indices especificos. |
| private.negociaciones_comerciales | id_conversacion | DIFERIR: solo dos filas; solicitud y compras por conversacion ya tienen indices especificos. |
| private.negociaciones_comerciales | id_producto | DIFERIR: solo dos filas; solicitud y compras por conversacion ya tienen indices especificos. |
| private.negociaciones_comerciales | id_productor | DIFERIR: solo dos filas; solicitud y compras por conversacion ya tienen indices especificos. |
| private.propuestas_comerciales | id_autor | DIFERIR: autor/respuesta sin carga demostrada; el vinculo anterior dispone de indices con prefijo id_negociacion. |
| private.propuestas_comerciales | id_negociacion,id_anterior,version_anterior | DIFERIR: autor/respuesta sin carga demostrada; el vinculo anterior dispone de indices con prefijo id_negociacion. |
| private.propuestas_comerciales | id_responde | DIFERIR: autor/respuesta sin carga demostrada; el vinculo anterior dispone de indices con prefijo id_negociacion. |
| public.chat04_lecturas | id_usuario | DIFERIR: consultas actuales por conversacion/usuario usan la PK. |
| public.chats_lecturas | id_usuario | DIFERIR: consultas por chat/usuario cubiertas; falta medir barridos exclusivos por usuario. |
| public.movimientos_inventario | id_responsable | DIFERIR: historial por producto ya cubierto; no hay evidencia de consultas por responsable. |
| public.productos_favoritos | id_producto | PROPUESTO: busqueda inversa por producto y comprobacion/cascada de su FK; la PK comienza por usuario. |
| public.recorrido_paradas | id_recorrido,id_productor | CONSERVAR: modulo futuro; indice (id_recorrido,orden) ya reduce por recorrido. Sin filas que justifiquen duplicarlo. |
| public.solicitudes_contacto | id_destinatario | PROPUESTO: filtro del destinatario y orden temporal; columna usada en aislamiento/lecturas de solicitudes. |

Los 13 índices con contador de uso cero se conservan; no hay DROP ni sustituciones. La migración 20261210035127_indices_consultas_frecuentes.sql contiene solo los dos índices propuestos, con límites de espera. Se verificó contra el esquema e índices de producción antes de aplicarla: ambos índices quedaron válidos y listos; las dos tablas conservaron 12 y 9 registros. No se midió mejora de latencia con estas tablas pequeñas. La reversión deliberada consiste en eliminar exclusivamente `solicitudes_destinatario_reciente_idx` y `favoritos_producto_idx` con `DROP INDEX`, sin tocar datos ni otros índices.

## Validación

- 41 pruebas focalizadas aprobadas de Catálogo, Inicio, Mapa, Administración, filtros y vista previa.
- Compatibilidad de edición, unidades, fases, eliminación y compras validada mediante las pruebas existentes.
- SQL local: ambos índices utilizados por el planificador; registros, índices previos y políticas preservados.
- Análisis de archivos afectados: sin errores ni advertencias; permanecen seis avisos informativos anteriores por importaciones Material con Flutter 3.50.1. No se cambia el sistema de UI en esta tarea.
- El comando interrumpido anteriormente no había sido ejecutado: se recuperaron sus cambios pendientes de forma local. No se incluyeron pubspec.lock, archivos generados, compilaciones ni documentos ajenos.

Ocho pruebas adicionales con Chat unificado, COMP-01 y NEG-01 activados también aprobaron. La prueba de categoría lenta confirma que no retrasa el resultado de publicaciones.
