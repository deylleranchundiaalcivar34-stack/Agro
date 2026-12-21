# FASE-07.5.3.D.5.A · Regresión conjunta en PostgreSQL 17

19 de diciembre de 2026 · Agro · feature/products-crud · d6019a41919ffee36e8db7706a193f69ba5991c0

## Alcance y método

D.2–D.4 aportaban 13/13 grupos previos. C ya instalaba A, B y C en orden pero dejaba FASE-07.3 apagada. Ahora exporta su preparación con una captura opcional anterior al DDL. La ejecución directa de C conserva todas las aserciones. La suite nueva usa una única base para la línea base, las tres instalaciones consecutivas y todas las combinaciones. Las otras suites reconstruyen cada una su propio esquema histórico.

El auxiliar ejecutar_validacion_pg17_local.ps1 empleó 127.0.0.1, puerto 57493 comprobado antes de cada ejecución, límite de 180 s por suite y registros independientes. Datos sintéticos, roles y políticas locales. El entorno reutiliza las tablas mínimas de HAB, el motor inicial de agents/fase021_motor_local.sql, el catálogo sin semillas masivas y el soporte local de Realtime de C. No acredita el estado remoto ni el funcionamiento en teléfono.

## Resultados

Los nombres corresponden a agents/pruebas_<nombre>_local.cjs. Cuando el script solo imprime un resultado global se cuenta un bloque, sin estimar el número de aserciones. El auxiliar interrumpe el lote ante cualquier código distinto de cero.

| Suite | Esquema y alcance | Grupos OK | Fallos | Salida |
|---|---|---:|---:|---:|
| hab021 | Histórico, inventario automático y transiciones | 1/1 | 0 | 0 |
| fase021 | Histórico, motor y compromisos | 8/8 | 0 | 0 |
| fase023 | Histórico, propuestas y concurrencia | 10/10 | 0 | 0 |
| fase024 | Histórico, programación y Cron simulado | 6/6 | 0 | 0 |
| fase025 | Histórico, avisos y cola simulada | 5/5 | 0 | 0 |
| chat03 | Histórico, mensajería y acceso | 1/1 | 0 | 0 |
| ped01 | Histórico, dos orígenes y reservas | 1/1 | 0 | 0 |
| ped013 | Histórico, resolución e incidencias | 1/1 | 0 | 0 |
| ped014 | Histórico, lectura y recibos | 1/1 | 0 | 0 |
| ped015 | Histórico, listados y aislamiento | 1/1 | 0 | 0 |
| hab022 | Histórico, HAB-06.2 y HAB-02.2 | 2/2 | 0 | 0 |
| fase0753_d5a inicial | Ampliado, fallo en grupo 5 | 4/5 | 1 | 1 |
| fase0753_d5a reintento 1 | Ampliado, matriz y contratos | 5/5 | 0 | 0 |

prepararPedidos ejecutó también pruebas_neg01_local.sql y pruebas_comp01_local.sql antes de instalar PED. Su salida forma parte del proceso anfitrión. Tras A+B+C se ejercitaron directamente las RPC anteriores en escenarios seleccionados. La concurrencia completa, los filtros y todas las resoluciones históricas no se repitieron sobre el esquema ampliado.

El primer intento exigía mediante INNER JOIN una fila en private.org03_lotes al completar la transición. ORG-03 calcula el saldo del movimiento destino_organico y devuelve activa y visible falsas antes de crear la fila de gestión (migración 000002, líneas 276–295 y 366–369). La prueba ahora exige fase 2, publicación falsa y, mediante agro_consultar_mi_disponibilidad_organica, oferta inactiva e invisible, origen correcto, cinco unidades y revisión cero en ambos caminos. También se incorporó un ajuste de inventario repetido y la comprobación de las firmas de cola.

## Evidencia posterior a la instalación

| fase073_control | org03_control | Resultado observado |
|---|---|---|
| 0 | 0 | Evaluación idéntica a la previa, umbral acumulado de 180 días, periodo, catálogo orgánico y nueva consulta bloqueados con 55000. |
| 1 | 0 | Regla de categoría 120/60. Venta directa con 5 días y 115 restantes, alternativos con 1 y 59. Ofertas y consultas bloqueadas. |
| 0 | 1 | Evaluación previa intacta. Conciliación repetida de 3,25 lb, oferta visible a terceros, consulta repetida en la sala comercial y aceptación. |
| 1 | 1 | Relojes independientes y catálogo disponibles. Tras volver a 0/0 se conserva la escritura y al regresar a 1/1 se recupera disponibilidad sin duplicar la alerta. |

La secuencia 00 → 10 → 01 → 11 → 00 → 11 dejó cinco cambios auditados de FASE y tres de ORG. Se verificaron RLS y denegación de lectura directa de controles, aislamiento de un tercero, contexto comercial conservado y bloqueo de negociación orgánica. Se compararon mensajes, lecturas, alertas, negociaciones y configuración periódica antes y después del DDL.

## Integridad comercial confirmada en los casos locales

Los tres controles comerciales permanecieron activos durante la matriz. Las capturas de productos, movimientos, historial, reservas, pedidos, detalles, ventas, propuestas y controles coincidieron tras la instalación y las operaciones de oferta y chat. La reserva parcial anterior permaneció idéntica hasta el final. Con ambos controles activos, un ajuste repetido de −1 y una venta de 1 generaron dos movimientos en total. La negociación y la compra directa confirmadas con reintentos produjeron una reserva de dos unidades por producto y permitieron preparar los pedidos. Se comprobó lectura por participantes y exclusión de terceros. El evaluador bloqueó esos productos.

Dos barridos con regla por tipo de 5/1 días dejaron una propuesta activa y un aviso para el lote 14. La aceptación y la transición manual del lote 30 terminaron en orgánico privado y rechazaron compra con 23514.

## Cron y límites

Se verificó la expresión UTC `0 5,11,17,23 * * *`, la omisión sin pg_cron, el contrato programado deshabilitado y el lote real local. Para push se verificaron las firmas de cola y se inspeccionaron estáticamente el comando de FASE-05.2, `*/2 * * * *` y la ausencia de programación o llamadas HTTP en las tres migraciones. Sin trabajos reales, servicios externos, envío push, SQL remoto ni Flutter.

## Integridad y registros

SHA-256 antes y después en supabase/migrations, en orden de aplicación.

| Migración | SHA-256 |
|---|---|
| 20261219000001_fase073_tipos_agricolas_relojes.sql | 48531F4BADD678C03ABA4992860E5A899F8B51FED3E38EE4AD444CCA394B4D8F |
| 20261219000002_org03_ofertas_aprovechamiento_organico.sql | B31CAE7DC7F642BD2BDD35F42C63C0BB0A00870924B911CC8576158953F289B7 |
| 20261219000003_org04_chat_consultas_organicas.sql | 93522F6ABAFE0B3351ACF55B0688654895F1C7194AB5432C2D09C164BE4CD799 |

Carpetas bajo %TEMP% con stdout, stderr y pg_ctl_stop_stdout.log.

- Históricas en agro_pg17_logs_20261219_012812_0e6c8a.
- Integración inicial en agro_pg17_logs_20261219_013445_586c24.
- Primer reintento en agro_pg17_logs_20261219_013610_1f396d.

Los tres registros confirman server stopped. Se verificaron la eliminación de los tres directorios temporales de datos y el puerto 57493 libre. node --check aprobó C y D.5.A. D.5.B requiere autorización.
