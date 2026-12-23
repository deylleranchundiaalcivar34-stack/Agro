# FASE-02.1 · Motor local de evaluación comercial

17 de diciembre de 2026 · `feature/products-crud` · base `d6019a4`

## Alcance comprobado

**Actualización FASE-02.2.** La [inspección posterior](fase022_cosecha_periodos.md) confirmó que el historial remoto usa `fecha_transicion timestamp without time zone` en UTC. El motor y la prueba local ya reproducen ese contrato. La descripción del ensayo original queda como antecedente.

- [Motor SQL](fase021_motor_local.sql) con dos tablas privadas nuevas, un evaluador por lotes y una RPC de lectura para el titular. Se instala una sola vez en la base de ensayo. Queda fuera de `supabase/migrations` para conservar las 49 versiones locales que coteja HAB-06.2. No se registra como migración desplegada.
- [Pruebas locales](pruebas_fase021_local.cjs) con PostgreSQL 17 y datos sintéticos. No se necesita Flutter para ejecutar el motor. No se cambió la aplicación ni se añadió una tarea programada.
- Revisamos el [análisis inicial](analisis_automatizacion_fases_etapa_01_3.md) y la [conciliación FASE-01.3.2](conciliacion_automatizacion_fases_etapa_01_3_2.md). Siguen vigentes la confirmación humana, las transiciones de un paso y la separación entre cosecha prevista y real. La salida es una evaluación al instante. Persistir propuestas, descartes, avisos o confirmaciones corresponde a etapas posteriores.
- `products_repository.dart` usa `id_categoria`, `fecha_estimada_cosecha`, fase y cantidad. No se encontró un contrato equivalente de cosecha real en las RPC de transición. El arnés HAB se completa únicamente en la base sintética con categoría entera, fecha estimada de tipo `date` e historial inicial. Usa `fecha_cambio timestamptz` e `id_historial uuid`. Los tipos y el escritor del historial de producción quedan por cotejar.
- El último estado comunicado por la responsable fue de 59 migraciones remotas, 9 productos comerciales, 28 movimientos y ninguna reserva abierta. Inventario y ventas externas activos, confirmación de pedidos apagada y pruebas finales de pedidos pendientes. No consultamos Supabase en esta etapa.

## Configuración local

`private.fase021_reglas` recibe **un** identificador de producto o de categoría, `vigente_desde`, `dias_alternativos` y `dias_revision_organica`. La versión más reciente ya vigente por producto prevalece sobre la de categoría. Se rechazan empates de fecha en el mismo ámbito. Una versión futura no anula la anterior. Ambos umbrales se cuentan desde la cosecha real y cumplen `0 ≤ alternativos ≤ revisión` y `revisión > 0`. No hay periodos predeterminados. Las cifras del ensayo solo prueban límites.

`private.fase021_cosechas` contiene una fecha física por producto junto con el titular que la confirmó y el instante de confirmación. El instalador carga los datos sintéticos y la lectura solo acepta evidencia del propietario actual. La previsión puede diferir en cualquier sentido. La fecha real no se infiere de la publicación, una apertura ni un cambio manual. Las tablas tienen RLS y carecen de acceso directo de clientes. Falta implementar la captura autenticada y su auditoría de correcciones antes de admitir datos reales.

| Fase actual | Cuándo se propone el siguiente paso | Interpretación |
| --- | --- | --- |
| Preventa | Estimación alcanzada o vencida, sin bloqueos | Revisar la cosecha para Venta directa. `cantidad_estimada` es una previsión y `stock_disponible` es nulo. |
| Venta directa | Días desde la cosecha real ≥ umbral de alternativos | Revisar el paso a Canales alternativos aunque también haya vencido el segundo plazo. |
| Canales alternativos | Días desde la cosecha real ≥ umbral de revisión | Pedir revisión humana de Aprovechamiento orgánico. La fecha no acredita deterioro. |
| Aprovechamiento orgánico | Fuera del lote | No se publica ni activa la oferta orgánica. |

## Contrato de lectura

`public.agro_evaluar_mis_fases(p_despues uuid DEFAULT NULL, p_limite integer DEFAULT 100)` exige `auth.uid()` y `private.has_role('producer')`. Solo acepta cursor y tamaño. Devuelve un arreglo JSON ordenado por UUID. La fecha civil se calcula en `America/Guayaquil`. Solo se devuelven productos del actor, incluidos los bloqueados y los que aún no vencen.

Cada fila contiene producto, productor, fase actual, fase sugerida, `es_candidato`, motivo, fecha de evaluación, saldo libre, cantidad estimada, unidad, reservado, bloqueos, ambas fechas, regla, umbral, historial y último movimiento. Únicamente `es_candidato=true` tiene destino. `antes_del_umbral` significa que falta tiempo. `bloqueado` conserva la lista completa de restricciones. El saldo no conciliado se comunica como nulo para distinguirlo de un agotamiento.

- El historial más reciente debe ser único, estar fechado y coincidir con la fase. Una transición manual sustituye el ciclo anterior en la próxima consulta. Si falta el historial inicial, no se fabrica.
- Bloquean la publicación oculta, el titular inválido, la falta de fecha o regla aplicable, una fecha inconsistente, cantidad cero, unidad o cantidad inválidas, libro incoherente y una Preventa con libro comercial.
- Se usan `private.agro_motivo_inventario` de HAB-02.2 y `private.ped01_comprometido` de PED-01. Se comprueban la continuidad del libro, los detalles de pedido, los cierres por reserva y los pedidos legados sin cierre seguro. El libre ya refleja las reservas. Cualquier reserva abierta bloquea incluso con saldo libre. La pausa de una capacidad no liquida compromisos.
- Como precaución de FASE-01, una negociación pendiente o aceptada sin pedido impide sugerir la transición. Una vez convertida, mandan el pedido y su reserva. Un chat por sí solo no bloquea.

## Lotes y preparación de Cron

El núcleo `private.fase021_evaluar(fecha, productor, despues, limite)` es `STABLE SECURITY INVOKER`. Solo el instalador dispone actualmente del acceso necesario al lote global. La RPC del titular usa `SECURITY DEFINER` con ruta de búsqueda vacía y no permite indicar una identidad ni una fecha. No se dan permisos a un planificador en esta etapa.

Ejemplo para la base local de ensayo, con el instalador y sin JWT.

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
-- Examinar todas las filas de la página, incluidos los bloqueos.
SELECT * FROM private.fase021_evaluar(
  (transaction_timestamp() AT TIME ZONE 'America/Guayaquil')::date,
  NULL, NULL, 100
) ORDER BY id_producto;
ROLLBACK;
```

Mantener el día de referencia durante todo el recorrido. Pasar el último UUID leído como tercer argumento hasta recibir una página de menos de 100 filas. Aplicar el filtro `es_candidato` después de avanzar el cursor. Una llamada admite de 1 a 100 productos. La fecha inyectada permite simular umbrales sobre el estado actual, sin reconstruir un inventario pasado.

La misma entrada y la misma instantánea producen la misma respuesta. Cada consulta lee fase e inventario juntos. Entre páginas separadas puede haber cambios. En un barrido completo usar una sola transacción de lectura repetible o volver a recorrer desde el inicio en la ejecución siguiente. Antes de una futura aprobación hay que bloquear el producto y revalidar el ciclo, el titular, el saldo, la fecha, la regla y los compromisos. La respuesta de hoy no concede permiso de escritura.

## Reproducción de las pruebas

Desde la raíz de Agro, con un clúster **desechable y aislado** de PostgreSQL 17 ya iniciado en `127.0.0.1:45462`, usuario local de instalación `postgres` y permiso para crear bases y roles, ejecutar en PowerShell lo siguiente.

```powershell
node --check .\agents\pruebas_fase021_local.cjs
node .\agents\pruebas_fase021_local.cjs "C:\Program Files\PostgreSQL\17\bin\psql.exe" 45462 postgres
```

El arnés de CHAT-03 fuerza la conexión a loopback y crea una base propia. Reutiliza PED-01 y HAB-02.1, los cuerpos históricos de las RPC manuales y las tres migraciones HAB. Prepara operaciones con pilotos sintéticos antes del corte. Los controles generales del ensayo permanecen apagados. Las escrituras de preparación y transición pertenecen al arnés. Las consultas del motor se ejecutan dentro de transacciones de solo lectura. Una huella compara once tablas antes y después, incluidas reglas y cosechas.

## Resultados locales

`node --check` aprobado. PostgreSQL 17 temporal en loopback, **8 grupos aprobados, 0 omitidos y 0 fallidos** en la ejecución final. El servidor temporal se detuvo. Durante la preparación inicial HAB rechazó correctamente un alta comercial sin apertura. Se corrigió el orden del escenario para incorporar los productos al corte previo, sin desactivar ninguna guarda.

| Grupo | Evidencia sintética comprobada |
| --- | --- |
| 1. Configuración | Rechazo de ámbito doble o vacío, valores inválidos, fechas duplicadas y cosecha futura. Sin regla ni fecha real no hay sugerencia comercial. |
| 2. Permisos | Dos productores aislados, titular sin productos, comprador, administrador, anónimo, sesión ausente, permisos privados denegados, límites inválidos y fase terminal excluida. |
| 3. Reglas | Tres destinos de un paso, precedencia por producto, umbral exacto y cero, previsión distinta de la cosecha, propietario de evidencia incorrecto, oculto e historial ausente o discordante. |
| 4. Compromisos | De 20 unidades con 4 reservadas quedan 16 libres. Con reserva total quedan 0. Una venta externa de 3 deja 17 libres y el acuerdo sin convertir no reserva. El pedido legado pendiente bloquea aun sin reserva. |
| 5. Repetición | Mismo resultado, huella idéntica, paginación sin omisiones ni duplicados, versión futura, ejecución atrasada sin saltos de fase. |
| 6. Cambio manual | Las tres RPC históricas cambian el diagnóstico. La apertura de 6 no sustituye la fecha real. La salida a orgánico retira la fila. |
| 7. Ciclo PED | Preparación y despacho bloquean. Tras recepción se concilia la reserva a cero y vuelve a evaluarse el lote. Ningún control general activado. |
| 8. Calendario | Preventa futura, en fecha, vencida e infinita. Empate en historial y cambio futuro bloqueados. La sesión en otra zona horaria conserva el día de Ecuador. |

## Pendientes para FASE-02.2

1. Verificar por separado en Supabase los tipos, la cobertura del historial inicial, los permisos efectivos y la concordancia de los catálogos. Medir consultas por lote e índices con datos representativos. Las pruebas locales no demuestran el estado de producción.
2. Acordar los periodos agrícolas con la responsable y definir quién publica o retira versiones. Confirmar si un producto equivale siempre a un lote. Si se reutiliza para nuevas cosechas, vincular la evidencia al ciclo del lote antes de emplearla.
3. Preparar la captura de cosecha real por el titular y su trazabilidad, incluida la creación directa en venta. Revisar la política de acuerdos pendientes y los pedidos legados. Completar por separado las pruebas finales de pedidos.
4. Antes de programar Cron, definir el ejecutor de privilegio mínimo, la protección frente a ejecuciones solapadas y el destino de las evaluaciones. Si se persisten propuestas, exigir unicidad por ciclo, transición y versión y revalidar antes de confirmar. No programar ni habilitar nada durante esta etapa.
