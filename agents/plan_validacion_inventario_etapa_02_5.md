# Agro+ · Etapas 02.5.1 y 02.5.2 · Plan de validación integral

## Estado al 5 de diciembre de 2026

Carpeta verificada: `C:\Users\saqui\Desktop\Proyecto_agro+\Agro`. Rama `feature/products-crud`, HEAD `e3330f3`. Comparación con referencias disponibles localmente, sin actualizar remotos.

| Referencia | Commit | Exclusivos de HEAD / de la referencia |
| --- | --- | --- |
| `origin/feature/products-crud` | `e3330f3` | 0 / 0 |
| `main` | `3f0638e` | 43 / 0 |
| `origin/main` | `297384c` | 9 / 2 |

Los dos commits exclusivos de `origin/main` son `f8fd0a9` (rutas y validación Flutter) y `297384c` (reparación de validación). Su ausencia como commits no implica que falten todos sus cambios: el árbol ya contiene avances locales de rutas y CI. No se realizó integración.

El árbol inicial tenía cambios rastreados y archivos sin seguimiento. Siguen pendientes de integrar las tres migraciones inéditas de inventario, modelos, servicios, pantallas, diario, reglas Android, pruebas e informes de las etapas 02.x, además de cambios preexistentes en productos, mapas, CI y RF-ADM06.3.1. Este último incluye la migración de protección de rol `20261203000000` sin seguimiento, el ajuste a `20261201000000` y cambios de perfil y autenticación. Se preserva ese conjunto y se excluye de cualquier instalación incidental de inventario.

Se reutiliza la evidencia de la [Etapa 02.4](implementacion_inventario_etapa_02_4.md): 312 pruebas Flutter aprobadas, analizador limpio y matrices PGlite de libro, fases, historial y recibos aprobadas según ese informe. La [conciliación](conciliacion_inventario_etapa_02_2_1.md) y los informes [02.2.4](implementacion_inventario_etapa_02_2_4.md) y [02.3](implementacion_inventario_etapa_02_3.md) documentan el corte, la compatibilidad y el historial. No se encontró el PDF de formalización en el espacio revisado. Las capturas históricas de PostgreSQL aportan referencias para comparar el esquema; el estado desplegado actual no se verificó en esta etapa.

## Reevaluación 02.5.2 · Proyecto compartido

La ruta más sencilla es conservar el proyecto compartido, ensayar en local y reservar Supabase para una instalación coordinada y comprobaciones de alcance acotado. La [matriz QA](pruebas_inventario_qa.md) sigue siendo el inventario de casos. Sus pasos de aprovisionamiento alojado quedan como alternativa si una prueba imprescindible exige aislamiento con Auth/PostgREST reales. La decisión de instalar en compartido sigue pendiente del esquema efectivo, los clientes y la recuperación.

| Migración | Efecto al instalar con el corte vacío | Decisión |
| --- | --- | --- |
| `20261204000000_base_inventario.sql` | Sustituye el CHECK positivo por un rango no negativo, mueve parte de la validación a un trigger y agrega triggers de alta, fase, saldo y solicitudes. Crea el libro, la secuencia, el corte, funciones y ACL nuevas, incluida una concesión al ejecutor de fases sobre el auxiliar nuevo. Conserva los cuerpos de las RPC comerciales existentes, pero su escritura dispara las guardias. El trigger de solicitud exige publicación visible y saldo positivo, toma `FOR SHARE` incluso para filas legadas, y verifica la cantidad pedida contra el saldo para filas incorporadas. El DDL toma bloqueos sobre tablas compartidas. | Tiene impacto inmediato potencial aunque la UI y las aperturas automáticas estén apagadas. Ensayar instalación y recuperación con esquema equivalente antes de decidir la ventana. |
| `20261204000001_historial_inventario.sql` | Añade una RPC de lectura para el productor titular. Ajusta EXECUTE de la función nueva y comprueba dueño y permisos efectivos del entorno. Sin cambios de CHECK, triggers o cuerpos existentes. | Aditiva para los recorridos anteriores si se cumplen sus precondiciones. Depende de la base y el dueño del libro. |
| `20261204000002_recibo_inventario.sql` | Añade una RPC de consulta de recibo, con verificación de actor y titular, ACL de la función nueva y comprobaciones de propietario y permisos efectivos. | Aditiva para los recorridos anteriores si se cumplen sus precondiciones. Depende de la base y la clave única del libro. Aplicar después de historial en el orden acordado. |

Historial y recibo no ofrecen un primer despliegue independiente sin el libro. Evitar dividir la base o reordenar los archivos solo para empezar antes. Mantener RF-ADM06.3.1 fuera del lote. Sus cambios de permisos de perfil tienen una compatibilidad propia.

### Aplicaciones de los compañeros

- **Comprador y chat.** Verificar catálogo, detalle e inicio de contacto. El INSERT de solicitudes pasa por el nuevo trigger antes de que el productor responda. Un rechazo o una espera de bloqueo puede afectar al APK anterior incluso si nunca llama a las RPC nuevas. Verificar por separado chats y solicitudes existentes, que conservan sus rutas.
- **Administración e integración.** Revisar listados, reportes y cualquier edición, importación o borrado de productos. Las filas incorporadas quedan protegidas contra cambios directos de saldo, unidad y titular, y contra borrado físico por la FK del libro. El saldo cero y la cantidad orgánica exigen distinguir disponibilidad comercial de cantidad histórica.
- **Mapas, entregas y asistente.** No se modifican sus módulos ni se crean pedidos. Revisar consumidores que consulten o cacheen productos, filtren por visibilidad o asuman cantidad positiva. Auth, rutas, clima y seguimiento no tienen cambios directos en estas tres migraciones.

Confirmar las revisiones y APK realmente usados con Mirian, Deyller, David y Jhonatan. Las referencias Git ayudan a localizar consumidores, pero no acreditan las versiones instaladas ni cubren scripts, Edge Functions, webhooks o reportes externos.

### Pruebas locales adicionales

- **PGlite.** Reutilizar las matrices aprobadas como punto de partida. Añadir únicamente diferencias frente a un esquema de referencia actualizado: comparación antes/después de altas, PATCH y solicitudes legadas con corte vacío, orden de triggers preexistentes, escenarios de ACL predeterminadas y fallo de la cadena sin objetos parciales. Las pruebas simuladas no cubren Auth alojado, caché de PostgREST ni concurrencia de servidor con conexiones independientes.
- **PostgreSQL nativo en Windows.** Si PGlite no cubre el riesgo, usar binarios o instalador de la versión mayor del proyecto, en loopback y con datos sintéticos. En esta revisión `postgres` y `psql` no aparecieron en PATH. Preparar una base descartable con DDL autorizado de solo esquema o reconstrucción revisada, roles y dependencias equivalentes. Ensayar el bloqueo de DDL frente a clientes activos, `lock_timeout`, carreras apertura/PATCH, transición/movimiento, pérdida/solicitud y UUID duplicado con dos conexiones y una lectura posterior independiente. Ensayar además instalación, reversión antes del commit y recuperación después del commit. La simulación de claims prueba el SQL local. JWT firmados por el Auth del proyecto y el gateway quedan para una comprobación alojada. [PostgreSQL para Windows](https://www.postgresql.org/download/windows/)

### Ventana compartida y recuperación

1. Una vez autorizado, hacer preflight de solo lectura en el compartido: versión y registro de migraciones, CHECK y datos compatibles, firmas y cuerpos, dueños, ACL efectivas, membresías, políticas, triggers y efectos externos. Comparar con el ensayo local y registrar huellas de los tres archivos. Acordar responsables, clientes de referencia, ventana, límites de espera y criterios de aborto.
2. Antes de cualquier instalación, confirmar un punto de recuperación disponible y su antigüedad, acordar pérdida de datos y tiempo de indisponibilidad tolerables, y preparar exportación de esquema, restricciones, funciones, triggers, grants, propietarios y metadatos de migración. Ensayar la recuperación en una base local descartable con datos sintéticos. Guardar respaldos de datos solo en almacenamiento autorizado. La copia de base no incluye los objetos de Storage; verificar su respaldo por separado si la recuperación puede afectarlos. [Respaldos y restauración de Supabase](https://supabase.com/docs/guides/platform/backups)
3. En una ventana autorizada, con escritores coordinados, corte vacío y bandera Flutter apagada, aplicar base → historial → recibo. Verificar cada transacción, el estado del registro de migraciones y los flujos legados antes de seguir. Si una migración posterior falla, una anterior ya confirmada permanece instalada. Detener ante bloqueo excesivo, desviación de ACL, divergencia del libro o regresión de un cliente anterior.
4. Ante un fallo previo al commit, cerrar la transacción y confirmar el estado desde otra conexión. Después del commit, suspender el piloto y aplicar la corrección ensayada. Si ya existe libro, conservar movimientos, recibos y proyección, reconciliar por UUID y preferir corrección hacia adelante. Quitar la bandera y mantener el corte vacío no revierte los triggers ni impide por sí solo invocar las RPC por API. Evitar volver al CHECK positivo mientras existan saldos cero. Reservar la restauración completa para un incidente que la justifique, porque afecta disponibilidad y cambios ajenos posteriores al punto elegido.

### Alcance de las pruebas alojadas

Una vez autorizadas, empezar con sesiones reales del productor propietario, otro productor, comprador y administrador sintéticos. Comprobar lectura, denegación, contrato HTTP y convivencia con APK anteriores. Crear productos sin exposición pública para las consultas y primeras comprobaciones. Para probar catálogo y contacto, usar la mínima ventana acordada con datos sintéticos identificables y confirmar antes quién verá la publicación y quién recibirá notificaciones. Las pruebas de escritura requieren autorización separada y apertura explícita solo de productos piloto conciliados. Mantener el corte global vacío. Revisar saldo, asientos y recibos tras cada operación; retirar la publicación piloto cuando proceda y conservar la trazabilidad.

Requieren una base aislada los ensayos de activación del corte global, carga o contención provocada, fallos forzados en triggers, cambios experimentales de ACL/RLS y restauraciones destructivas. También se requiere aislamiento si el proyecto compartido no puede contener la visibilidad o los efectos externos de una prueba. Usar PostgreSQL local para los riesgos de base de datos. Solo considerar un entorno Supabase aislado si se necesita reproducir ese riesgo con Auth/PostgREST, Storage o notificaciones reales y no se puede limitar en el compartido. Un producto sintético y un `ROLLBACK` no aíslan bloqueos, secuencias, efectos externos ni operaciones de otros clientes.

### Etapa 03 en paralelo

Es viable avanzar localmente, en una etapa posterior autorizada, con el diseño, prototipos y pruebas de solicitudes, contraofertas y tarjetas comerciales usando datos simulados. Reutilizar el contexto de solicitudes de contacto y la conversación existente según los [contratos de integración](contratos_integracion_inventario.md). Una propuesta o aceptación de negociación no debe reservar, descontar ni prometer stock. Mantener las reservas deshabilitadas y aplazar cualquier transición que comprometa inventario o publique el flujo nuevo hasta validar concurrencia, permisos y compatibilidad.

Cada caso se registra como PENDIENTE, APROBADO, FALLIDO u OMITIDO, con versión, entorno, rol, acción, código de respuesta y evidencia sin credenciales. Un caso omitido, sin datos o sin evidencia no cubre el criterio. Para avanzar se requiere autorización efectiva, conciliación de saldo y libro, idempotencia ante concurrencia, compatibilidad del cliente anterior y recuperación real en Android, incluida la exclusión en respaldos. Una desviación bloqueante se trata según el procedimiento de la matriz QA.

## Roadmap híbrido después de la revisión 03.2.1

La [Etapa 03.2](implementacion_negociacion_etapa_03_2.md) tiene base comercial local. La [Etapa 03.2.1](diseno_inventario_hibrido_etapa_03_2_1.md) añade el diseño para origen al precio publicado y ventas externas. Sus decisiones y la [matriz](matriz_operaciones_inventario_hibrido.md) se revisan antes de implementar.

| Etapa | Paso futuro y condición de avance |
| --- | --- |
| 03.2.2 | Base local de ventas externas, correcciones físicas, metadatos, recibo e historial V2. Depende del libro 02.4. |
| 03.2.3 | Compra directa local con origen y copia de precio público. Reutiliza negociación, contraoferta e idempotencia. |
| 03.3 | Integrar Flutter local después de fijar los contratos. Validar tarjetas, inicio por ambas modalidades, registro externo y recuperación sin compartir datos privados. Mantener los controles de activación apagados hasta QA. |
| 04 | Implementar confirmación común de pedidos y reservas tras comprobar stock, esquema efectivo, compatibilidad, precisión monetaria y recuperación. Proteger el reservado durante fases y escrituras concurrentes. |

La integración Flutter y el endurecimiento están preparados localmente. La [Etapa 03.4](validacion_integral_modelo_hibrido_etapa_03_4.md) cerró el ensayo atómico en PGlite y separó las [pruebas reales pendientes](matriz_validacion_modelo_hibrido_etapa_03_4.md). La [Etapa 04](preparacion_pedidos_reservas_etapa_04.md) queda en preparación. Siguen pendientes la autorización de instalación y los ensayos de PostgreSQL real, PostgREST y Android.

### Roadmap de pedidos y reservas

| Etapa | Entrega |
| --- | --- |
| 04.1 | [Diseño local](diseno_pedidos_reservas_etapa_04_1.md), estados y matriz de operaciones. |
| 04.2 | Modelo de datos y adecuación de tablas tras verificar la evidencia histórica en el esquema efectivo. |
| 04.3 | Confirmación explícita por productor, conversión única y reserva transaccional local. |
| 04.4 | Integración Flutter y chat con lectura por participante. |
| 04.5 | Historial ampliado y recuperación mediante recibos. |
| 04.6 | Validación integral y decisión de activación. Requiere resolución segura de entrega, cancelación y pérdida, APK compatibles y pruebas reales de concurrencia. |

### Control de despliegue comercial · 03.3.5

Antes de conceder acceso efectivo a las escrituras comerciales, ensayar en PostgreSQL nativo la instalación de las definiciones de negociación y compra directa junto con V2 y el endurecimiento `20261206000000` en una sola transacción. Conservar el orden cronológico y el registro de migraciones. Verificar que no queden concesiones legadas directas ni heredadas y que PostgREST exponga V2 y las consultas autorizadas. Mantener las banderas apagadas hasta verificar APK, JWT reales y recuperación. La condición de historial V2 para habilitar ventas externas se comprueba aparte. [Consolidación 03.3.5](implementacion_integracion_hibrida_etapa_03_3_5.md)
