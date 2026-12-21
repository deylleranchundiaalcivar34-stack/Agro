# FASE-07.3 · Tipos agrícolas y periodos independientes

**Alcance local A y B** · 18 de diciembre de 2026 · Agro · feature/products-crud · HEAD `d6019a41919ffee36e8db7706a193f69ba5991c0`.

El SQL de instalación única está en [fase073_modelo_motor_local.sql](fase073_modelo_motor_local.sql) y la suite en [pruebas_fase073_local.cjs](pruebas_fase073_local.cjs). El archivo SQL sustituye el evaluador dentro de la base de ensayo. No pertenece a las migraciones aplicadas. Flutter queda para el grupo C. Se revisaron [el diseño](fase071_analisis.md), [la inspección](fase071_inspeccion.sql) y [ORG-03](organico03_ofertas.md). No se localizó el PDF de formalización en el proyecto.

## Diagnóstico y alcance de la evidencia

FASE-07.2, según los resultados proporcionados, encontró 87 referencias aprobadas, 36 alias, 13 productos y 22 eventos de fase. Hay tres preventas, nueve lotes en directa y uno orgánico. Ninguno tiene cosecha real confirmada. Existe una regla de categoría de 120 días de directa y 60 de alternativos desde 2026-12-01, 31 movimientos, una reserva abierta y cero notificaciones de fases. Se informaron controles comerciales, evaluación y despacho activos sin fallos. No se volvió a consultar producción ni se importaron sus datos.

Con el nuevo cálculo, los nueve lotes en directa podrían mostrar tiempo en fase si su historial es coherente. Para mostrar revisión y restantes también necesitan una regla aplicable. **Sin cosecha real seguirán bloqueados para propuestas comerciales asistidas.** Una preventa puede pedir confirmación al alcanzar la estimada. El orgánico sigue fuera del motor. Los totales de la inspección no permiten certificar los nueve historiales ni asignar automáticamente un tipo.

## Modelo y decisiones implementadas

- `supabase/migrations/20261205223622_catalogo_agricola_referencia.sql:24-59,143-165` distingue referencia, variedad y alias. La variedad describe un registro del catálogo. El tipo es una agrupación comercial explícita. En `private.fase073_mapa` una referencia canónica apunta a su propio bigint y las variedades apuntan a ese mismo ID. Se impiden cadenas, cambios de grupo silenciosos y cruces de categoría. Se puede inhabilitar una variedad o el grupo. Las asignaciones existentes conservan sus reglas. El nombre y los alias siguen en el catálogo original.
- Ejemplo de ensayo: Mora es canónica. Mora castilla y Mora sin espinas mantienen sus propios identificadores y comparten el plazo de Mora. Andina es un alias de la primera variedad. No se han inferido equivalencias de las 87 referencias. Donde falte una canónica hay que elegirla o crearla mediante el catálogo editorial antes de vincular variedades.
- `private.fase073_clasificacion` vincula un producto con una referencia y mantiene una revisión. La ausencia de fila equivale a revisión cero y producto sin clasificar. La asignación exige sesión, productor titular, categoría coincidente y referencia y canónica aprobadas y habilitadas. Se bloquean las filas durante la validación. El producto no recibe columnas ni cambia su contrato de alta. Una edición heredada de categoría o titular limpia la asociación incompatible e incrementa la revisión con auditoría. Las demás ediciones la conservan. Un cambio de categoría de referencia ya agrupada exige revisión y se bloquea.
- `private.fase021_reglas` conserva las filas, los identificadores y la codificación acumulada de FASE-02.2. Se amplía a exactamente un ámbito entre producto, tipo y categoría con unicidad por ámbito y vigencia. Para leer directa se toma dias_alternativos. Para alternativos se calcula dias_revision_organica menos dias_alternativos. Así, 120 y 180 almacenados siguen representando 120 y 60. Se selecciona la versión más reciente aplicable dentro de la prioridad **publicación → tipo → categoría → sin regla**. La vigencia futura no adelanta efectos. Retirar una versión vuelve a exponer la anterior disponible o el ámbito inferior.
- `private.fase073_historia` guarda las reglas de partida y registra modificaciones, bajas y asociaciones anteriores, incluso al reemplazar reglas por las RPC antiguas. Conserva el vínculo de propuesta cuando una FK pone id_regla a nulo. No reconstruye versiones desaparecidas antes del corte. Se mantienen los recibos anteriores de FASE-02.2.
- `private.fase073_recibos` guarda actor, clave, argumentos, resultado y fecha de las tres nuevas escrituras. El servidor serializa la clave y bloquea el ámbito. El mismo intento devuelve el recibo original. Un comando nuevo con una revisión antigua falla. Las tablas tienen RLS y permisos directos revocados. Las funciones públicas fijan search_path vacío y verifican auth.uid(), private.has_role y, cuando corresponde, propiedad. Los auxiliares nuevos no son invocables directamente por clientes.

## Calendario y propuestas

`private.fase073_reloj` centraliza origen, regla, fecha y duración. El reemplazo de `private.fase021_evaluar(date,uuid,uuid,integer)` conserva firma, cursor y controles de `supabase/migrations/20261218000001_fase021_motor_evaluacion.sql:63-212`. Se reutiliza `private.fase023_evaluar_producto` para el detalle. El día de ingreso vale cero. Se convierte el timestamp sin zona desde UTC y el timestamptz como instante, siempre al día civil de America/Guayaquil. La suite comprueba el cambio entre 04:59 y 05:00 UTC.

| Fase | Criterio |
|---|---|
| Preventa | La estimada alcanzada permite solicitar confirmación. Una cosecha real válida ya confirmada permite revisión anticipada. La aceptación mantiene los requisitos físicos y la confirmación explícita de FASE-02.3. |
| Venta directa | Hoy menos ingreso efectivo a directa. Se cumple al alcanzar los días de directa. |
| Canales alternativos | Hoy menos ingreso efectivo a alternativos. Un ingreso tardío conserva todo su periodo, independientemente de la edad de cosecha. |
| Aprovechamiento orgánico | Origen no_aplica, sin duración, restantes ni revisión comercial. Puede consultarse la antigüedad del evento de fase. No genera propuesta. |

Contadores y antigüedad de cosecha son independientes. Cambiar la regla, la clasificación o corregir la cosecha no altera el ingreso. Cero días habilita revisión en el día inicial cuando se cumplen los demás requisitos. La duración combinada debe ser positiva. No se interpreta un plazo como aptitud alimentaria. Un desbordamiento de la fecha de revisión devuelve fecha nula.

**Históricos.** Se usa el último evento global y se revisa la secuencia disponible. Se acepta un evento inicial único coherente, incluso de alta directa. No se presupone el momento de creación. Sin evento se informa historial_ausente. Empates, fechas nulas, no finitas o futuras, repetición de fase, saltos incompatibles o destino distinto del actual devuelven historial_inconsistente. El criterio es conservador incluso si el problema está en un evento anterior. No se sustituye la fecha con hoy, cosecha, publicación, apertura ni vigencia.

**Regularización propuesta, sin escritura automática.** Revisar el historial y contrastar el evento con evidencia de alta o transición. Exigir solicitud del titular y revisión autorizada con evidencia fechada. Registrar en tabla privada inmutable el producto, fase, ciclo, fuente, instante confirmado, motivo, responsable, revisión, clave y fecha de decisión. Invalidar la corrección al cambiar de ciclo. Para ausencia completa se deberá diseñar una identidad de ciclo compatible con id_historial_origen de FASE-02.3 antes de permitir propuestas. Hasta entonces mantener el bloqueo. No insertar eventos ficticios ni modificar stock para regularizar.

**Reevaluación.** Guardar o clasificar no ejecuta transiciones ni dispara barridos masivos. El detalle calcula de inmediato. La sincronización del productor o el siguiente lote reevalúa la propuesta con la regla actual. La aceptación vuelve a comprobarla bajo bloqueo aunque todavía no se haya sincronizado. Si el ID de regla cambia o deja de ser elegible, FASE-02.3 conserva la propuesta como obsoleta. Cuando una pospuesta queda obsoleta, `fase073_espera` impide insertar una sustituta antes de la fecha acordada para el mismo titular, producto, historial y destino. Al cumplirse la espera se vuelve a evaluar y solo se genera si corresponde. Una propuesta obsoleta deja de figurar en activas, aunque su espera sigue protegida. Los avisos dependen del INSERT efectivo y se mantienen las restricciones existentes de unicidad. No se cambian las frecuencias de evaluación ni despacho.

## Contratos para Flutter del grupo C

Usar nombres de parámetros exactos en Supabase RPC. Fechas civiles en YYYY-MM-DD, UUID como texto e identificadores bigint sin convertir a coma flotante. Todas las RPC nuevas devuelven JSONB. Guardar operación y argumentos por cuenta antes de enviar. Tras incertidumbre recuperar el mismo recibo con la misma clave y recargar el estado. Evitar reintentos automáticos al iniciar sesión.

| RPC nueva | Parámetros | Rol y respuesta |
|---|---|---|
| agro_listar_tipos_agricolas | p_categoria integer | Productor ve asignables. Administrador ve también referencias sin agrupar e inactivas. Lista con referencia, nombre, variedad, tipo, nombre_tipo, habilitada, revision, asignable y alias. En una fila sin agrupar tipo y habilitada pueden ser nulos. |
| agro_admin_agrupar_referencia | p_clave uuid, p_referencia bigint, p_tipo bigint, p_habilitada boolean, p_revision bigint | Administrador. Crear primero la canónica con ambos IDs iguales. Alta con revisión 0. Devuelve referencia, tipo, habilitada y revision. Reutilizar para desactivar y reactivar. |
| agro_clasificar_publicacion | p_clave uuid, p_producto uuid, p_referencia bigint nullable, p_revision bigint | Productor titular. NULL retira la clasificación. Devuelve producto, referencia y revision. En un alta, guardar primero el producto y después clasificar. Si la segunda operación falla conservar el producto creado y permitir reintento sin duplicar el alta. |
| agro_admin_configurar_periodos_tipo | p_clave uuid, p_tipo bigint, p_desde date, p_dias_venta_directa integer, p_dias_canales_alternativos integer, p_regla_esperada bigint = NULL, p_retirar boolean = false | Administrador. Nueva versión con esperada nula. Sustitución con ID observado. Retiro con ID y ambas duraciones nulas. Devuelve fila almacenada con id_regla y umbrales internos o retirada con el ID. Recargar el listado para duraciones independientes. |
| agro_admin_listar_periodos_tipo | p_tipo bigint | Administrador. Lista descendente por vigencia con id_regla, id_tipo, vigente_desde, dias_venta_directa y dias_canales_alternativos. |
| agro_consultar_periodo_publicacion | p_producto uuid | Productor titular o administrador. Devuelve el calendario efectivo, incluidos lotes sin clasificar. |

**Detalle.** id_producto, fase, hoy, id_historial, ingreso, error_historial, referencia, tipo y revision de clasificación. id_regla, origen (publicacion, tipo, categoria, sin_regla o no_aplica), vigente_desde y duracion. fecha_estimada_cosecha, fecha_real_cosecha, revision_cosecha, dias_desde_cosecha, dias_en_fase, dias_restantes, fecha_revision, bloqueos y es_candidato. Mostrar “Cosecha no confirmada” si falta la real. Un nulo no equivale a cero. Un plazo agotado puede tener bloqueos. La propuesta vigente y sus acciones se consultan por FASE-02.3, no se deducen solo de es_candidato.

**Contratos conservados.** Para publicación y categoría usar agro_admin_configurar_periodos con p_clave, p_desde, ambas duraciones, p_producto o p_categoria, p_regla_esperada y p_retirar. Leer con agro_admin_listar_periodos. Cosecha mediante agro_consultar_cosecha y agro_confirmar_cosecha(p_producto, p_fecha_real, p_clave, p_revision_esperada, p_motivo). Una corrección exige motivo. Reutilizar agro_evaluar_mis_fases, agro_sincronizar_mis_propuestas_fase, agro_listar_mis_propuestas_fase y las RPC existentes de consulta, aplazamiento, rechazo y aceptación. dias_umbral en alternativos pasa a representar únicamente su duración. Usar el nuevo detalle como fuente del origen efectivo.

**Errores.** 42501 deniega rol o titularidad. 22023 indica parámetros o clave incompatibles. 23514 indica referencia o condición no aplicable. 40001 requiere releer la revisión y confirmar la intención. Ante error de transporte conservar la clave. No reutilizar una clave con argumentos distintos.

## Verificación local

PostgreSQL 17 temporal en 127.0.0.1. El arnés compartido crea una base ficticia por suite. Requiere un clúster desechable con permisos de instalación, wal_level logical y extensiones unaccent y pg_trgm. Ejemplo desde Agro con un servidor local de ensayo iniciado:

```powershell
$psql = 'C:\Program Files\PostgreSQL\17\bin\psql.exe'
foreach ($etapa in '021','022','023','024','025','073') {
  node "agents/pruebas_fase${etapa}_local.cjs" $psql 57483 org03
  if ($LASTEXITCODE -ne 0) { throw "Falló FASE-$etapa" }
}
```

Las cinco suites originales se ejecutaron sin cambios en sus propias bases para comprobar la línea anterior. Todas terminaron con código 0. La suite 073 prueba la integración modificada sobre prepararFases, las migraciones locales de 02.2–02.5, ORG-03 y la definición de catálogo y búsqueda anterior a sus semillas. Se completaron tablas y permisos mínimos de ensayo, incluido SELECT de categorías requerido por la búsqueda. No se concedieron permisos en producción. Los controles quedaron en el estado inicial del arnés. La prueba de 120/60 utiliza fecha fija 2026-12-01 y requiere que el día local de ejecución sea posterior o igual.

| Suite | Resultado | Cobertura |
|---|---|---|
| FASE-02.1 | Aprobada | Evaluación, compromisos, historial y fechas |
| FASE-02.2 | Aprobada | Periodos, revisión y correcciones de cosecha |
| FASE-02.3 | Aprobada | Propuestas, transiciones, concurrencia y aceptación |
| FASE-02.4 | Aprobada | Programación y recuperación con Cron simulado |
| FASE-02.5 | Aprobada | Notificaciones y cola de envío simulada |
| FASE-07.3 | 5 de 5 grupos aprobados | Relojes y bloqueos, autorización y concurrencia, prioridades y cosecha, aplazamiento y reclasificación, integridad de catálogo y comercio |

La suite nueva observó bloqueo entre dos conexiones y un solo cambio de revisión. Verificó ausencia, empate y destino incorrecto de historial, ingreso tardío, regla futura, corrección de cosecha, reserva y negociación. Una aceptación desactualizada falló tras reclasificar. La sincronización conservó la obsoleta y no duplicó avisos al repetir el lote. Una oferta de ORG-03 conciliada y activa siguió visible. Se compararon filas completas de productos, movimientos, historial, ventas externas, pedidos, detalles, reservas, negociaciones, controles, configuración, estado y recibos de ofertas, referencias y alias. Sin diferencias.

La búsqueda real del catálogo por el alias ficticio Andina devolvió la misma referencia antes y después. No se localizó un clasificador de imágenes ejecutable en el árbol revisado. Se verificó la compatibilidad de datos y búsqueda, no la inferencia de imágenes. No se probaron JWT reales, teléfono, tareas Cron reales, Edge Functions ni recepción push.

## Migración formal y recuperación sin pérdida

1. Con autorización posterior, comparar definiciones, propietarios, permisos y restricciones del servidor con el SQL local. Verificar zona de fecha_transicion, cobertura real de las altas directas, historial anómalo y cardinalidad de cada referencia. Revisar la regla 120/60, sus recibos y las propuestas en espera. Respaldar definiciones de funciones y permisos y validar restauración en un entorno aislado.
2. Preparar una migración nueva. Aplicar primero las tablas privadas, auditoría y ampliación del ámbito. El prototipo exige identificar un único CHECK anterior. Si difiere el esquema, detenerse y revisar. No vincular las 87 referencias ni clasificar los 13 productos en bloque. Mantener las versiones existentes y los datos de ORG-03.
3. Publicar el cálculo nuevo en paralelo para comparar candidatos sin escribir propuestas. Revisar rendimiento del historial y la espera por ciclo, permisos de todos los roles y compatibilidad de los textos acumulados de clientes anteriores. Coordinar el cambio de lector con Flutter antes de permitir reglas de tipo. Para el corte usar una única versión del evaluador y el bloqueo compartido de lote, sin reprogramar tareas.
4. Si aparecen diferencias indebidas, suspender nuevas configuraciones de tipo y restaurar la definición anterior del evaluador y sus ACL desde la copia verificada. Mantener tablas, reglas, asociaciones, auditoría y recibos. El lector antiguo ignorará los tipos. Revisar y suspender las sugerencias afectadas antes de volver al cálculo acumulado. Conservar las esperas y reconciliar avisos sin reenviar los ya entregados. Nunca revertir una transición confirmada ni modificar inventario por una regresión del reloj.

**Decisiones pendientes.** Validar qué referencias serán canónicas, quién aprueba regularizaciones y qué evidencia acredita altas históricas. Acordar una actualización mínima del cliente para evitar textos comerciales antiguos y verificar el proveedor real de reconocimiento de imágenes. El traslado de una referencia entre grupos existentes requiere un procedimiento auditado independiente.
