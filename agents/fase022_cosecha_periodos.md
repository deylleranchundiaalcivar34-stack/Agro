# FASE-02.2 · Cosecha real y periodos comerciales

17 de diciembre de 2026 · `feature/products-crud` · base `d6019a4`

## Entrega y límites

El [SQL local](fase022_cosecha_periodos_local.sql) se instala una vez después del [motor FASE-02.1](fase021_motor_local.sql) en una base de ensayo con los contratos HAB y PED. No contiene datos iniciales. Los valores del [ensayo FASE-02.2](pruebas_fase022_local.cjs) son ficticios. Los archivos permanecen en `agents/`, fuera del historial de despliegue. Se mantienen las 49 migraciones locales y el generador HAB sin cambios de esta etapa.

El motor lee las mismas tablas privadas de FASE-02.1. Se añade una revisión a `private.fase021_cosechas` y se conservan los umbrales de `private.fase021_reglas`. La única tabla adicional, `private.fase022_operaciones`, reúne auditoría y recibos de reintentos. Un valor vigente por producto no basta para reconstruir una corrección ni recuperar una respuesta anterior.

## Inspección remota comprobada

Se ejecutaron los dos bloques de [inspeccion_fase022.sql](inspeccion_fase022.sql) en el editor de Agro, por separado, en `REPEATABLE READ READ ONLY` con `ROLLBACK`. No se instalaron objetos ni se consultaron datos individuales. El primer bloque identifica el esquema y el segundo verifica la columna temporal encontrada.

| Comprobación | Resultado |
| --- | --- |
| Migraciones | 59, última `20261216221007`, ninguna posterior. La huella MD5 de las parejas versión y nombre ordenadas coincide con la lista de HAB-06.2, `c2dbd58674d3a0f61f09d454c5f12a7a`. Esta comparación no verifica el cuerpo de cada migración. |
| Versiones recientes incluidas | `20261216170405` y `20261216175927` de reconocimiento y fotos, `20261216220439` y `20261216221007` de precisión de visitas. |
| Productos y referencias | Producto, productor y usuario UUID. Fase y categoría enteras. Estimación de tipo `date`, sin columna `productos.fecha_real_cosecha`. Movimiento `bigint`. |
| Dependencias | Se encontraron las siete firmas consultadas, incluidas las tres transiciones históricas, identidad, rol y dos funciones HAB/PED. Sin colisiones de nombres comprobadas ni columnas faltantes entre las consultadas de pedidos, reservas, negociación, usuarios y productos. |
| Historial | Nueve productos en Venta directa o Canales alternativos, todos con historial. Cero últimas entradas con fecha nula, futura bajo UTC, empate o fase discordante. |

**Diferencia corregida.** El ensayo original usaba `fecha_cambio timestamptz`. El esquema remoto tiene `fecha_transicion timestamp without time zone`, valor predeterminado `now()`, sesión UTC y ninguna configuración de zona detectada por base o rol. El motor ahora interpreta explícitamente el valor almacenado en UTC antes de calcular el día de Ecuador. [El arnés anterior](pruebas_fase021_local.cjs) reproduce esta columna y exporta la preparación compartida. Se añadió una nota al [informe de FASE-02.1](fase021_evaluacion_local.md). UTC es una interpretación respaldada por el contrato observado. Un valor histórico sin zona no permite demostrar la zona de cada escritor pasado.

## Contrato del productor

Las RPC públicas son `SECURITY DEFINER` con ruta vacía y permisos exclusivos para `authenticated` entre los roles de aplicación. La identidad proviene de `auth.uid()` y el rol de `private.has_role`. No se recibe un propietario desde el cliente.

1. `agro_consultar_cosecha(p_producto uuid)` exige rol productor y titularidad. Devuelve la ficha vigente o revisión cero si no existe una cosecha del titular. Una consulta ajena o de un producto inexistente responde `42501`.
2. `agro_confirmar_cosecha(p_producto uuid, p_fecha_real date, p_clave uuid, p_revision_esperada integer DEFAULT 0, p_motivo text DEFAULT NULL)` devuelve producto, fecha real, actor, instante y revisión. Para el primer registro usar revisión cero. La fecha es un día civil finito, como máximo hoy en `America/Guayaquil`. Puede diferir de la estimación, que permanece intacta.
3. Para corregir, consultar la revisión, usar otra fecha, una clave nueva y un motivo no vacío de hasta 500 caracteres. Queda registrado el estado anterior junto con los argumentos, actor, instante y resultado. Un conflicto de revisión da `40001`. Hay que leer la versión actual y pedir una nueva decisión antes de reemplazarla.
4. Antes de enviar, conservar el UUID y los argumentos. Tras una respuesta incierta, repetir los mismos datos con la misma clave. El servidor vuelve a validar identidad y titularidad y entrega el recibo original aunque haya correcciones o cambios posteriores de fase. Para conocer el estado actual, consultar la ficha. Reutilizar la clave con argumentos distintos produce `22023`. Una clave nueva con revisión cero tampoco duplica una cosecha existente.

**Actualización FASE-02.3.** Se habilitó el registro de cosecha real también desde `Preventa` en [el SQL de FASE-02.2](fase022_cosecha_periodos_local.sql) y en [el motor FASE-02.1](fase021_motor_local.sql), manteniendo la separación de libro hasta la transición manual o asistida a `Venta directa`.

**Decisión de fase.** Se admite el registro en Preventa, Venta directa y Canales alternativos, incluidas altas directas. En Preventa, confirmar cosecha real no abre el libro ni cambia de fase por sí solo; deja la evidencia física lista y habilita la propuesta hacia Venta directa incluso si la fecha estimada aún no vence. Aprovechamiento orgánico queda fuera de las nuevas escrituras.

## Contrato del administrador

- `agro_admin_listar_periodos(p_producto uuid DEFAULT NULL, p_categoria integer DEFAULT NULL)` devuelve el calendario del ámbito, más reciente primero, con identificador, vigencia y ambas duraciones.
- `agro_admin_configurar_periodos(p_clave uuid, p_desde date, p_dias_venta_directa integer, p_dias_canales_alternativos integer, p_producto uuid DEFAULT NULL, p_categoria integer DEFAULT NULL, p_regla_esperada bigint DEFAULT NULL, p_retirar boolean DEFAULT false)` exige rol `admin`. Indicar exactamente uno entre producto y categoría. Ningún productor administra reglas, ni siquiera las propias.
- Crear una versión con fecha finita y sin identificador esperado. Para sustituir la misma fecha se exige el identificador observado y se devuelve uno nuevo. Para retirar esa versión se exige su identificador, ambas duraciones nulas y `p_retirar=true`. La operación es atómica y audita el valor anterior. Al retirar vuelve a regir la anterior aplicable, después la categoría si corresponde. Revisar el calendario antes de retirar.
- La excepción por producto ya vigente prevalece sobre la categoría. Una versión futura espera a su fecha. Sin regla aplicable se conserva `sin_regla_vigente` para las fases que requieren plazos. Preventa depende de su estimación.
- Los días de Venta directa equivalen a `dias_alternativos`. La suma de ambos periodos equivale a `dias_revision_organica`. Se permiten duraciones no negativas con total positivo representable como entero, conforme a FASE-02.1. Ambos umbrales parten de la cosecha real. Un cambio manual tardío no reinicia el cómputo. El umbral orgánico solo solicita revisión humana. No determina caducidad ni condición sanitaria.

## Seguridad y consistencia

El bloqueo de fila serializa las operaciones del producto o categoría. Un bloqueo asesor transaccional protege la clave por actor y la clave primaria impide dos recibos. La auditoría y el cambio se confirman o revierten juntos. Las tablas privadas usan RLS y carecen de permisos directos de cliente. Los recibos son históricos, sin rutas de edición para clientes. La protección ante cambios del propietario de la base queda fuera de este mecanismo.

## Pruebas locales y reproducción

PostgreSQL 17 en dos clústeres temporales independientes, detenidos tras el ensayo. Se comprobó también la sintaxis de ambos archivos con `node --check`. Los roles y JWT del arnés son simulados. Las RPC de transición e inventario proceden de los contratos SQL que reutilizan los ensayos HAB y PED.

| Suite | Grupos aprobados | Omitidos | Fallidos |
| --- | ---: | ---: | ---: |
| FASE-02.1 con el historial corregido | 8 | 0 | 0 |
| FASE-02.2 | 7 | 0 | 0 |

Las siete comprobaciones nuevas cubren los siguientes grupos.

1. Privilegios, dos propietarios, comprador, administrador, roles sin sesión y acceso directo denegado.
2. Alta válida, previsión independiente, día de Ecuador, fecha nula, imposible, futura o infinita, fases y claves inválidas.
3. Corrección justificada, motivo insuficiente, duplicación, auditoría, lectura de la última revisión y rechazo de una versión obsoleta.
4. Ámbito, límites de las duraciones y suma, prioridades, falta de regla, vigencia futura, reemplazo y retiro.
5. Reserva parcial de 4 con 16 libres, reserva total, negociación sin convertir, venta externa y revisión orgánica. Una huella de nueve tablas confirmó la conservación de productos, fases, cantidades, movimientos, ventas, pedidos, detalles, reservas, controles y negociaciones.
6. Dos sesiones concurrentes con la misma clave, espera observada, recibo idéntico y una sola operación. Reversión de ficha y recibo en la misma transacción. Producto oculto bloqueado.
7. Las tres transiciones manuales, registro después de apertura, corrección en canales y lectura de recibo tras la salida a orgánico. Se compararon nuevamente las huellas inmediatamente antes y después de cada registro.

Para reproducir las suites desde la raíz de Agro se requieren clústeres locales desechables ya iniciados en los puertos indicados, con instalador local que pueda crear bases y roles. El arnés usa solo `127.0.0.1`. Cada prueba crea su propia base. Las migraciones del escenario y los datos sintéticos se cargan automáticamente.

```powershell
$psql = 'C:\Program Files\PostgreSQL\17\bin\psql.exe'
node --check .\agents\pruebas_fase021_local.cjs
node --check .\agents\pruebas_fase022_local.cjs
node .\agents\pruebas_fase021_local.cjs $psql 45462 postgres
node .\agents\pruebas_fase022_local.cjs $psql 45463 postgres
```

## Pendientes antes de desplegar

- Aprobar los periodos comerciales, sus ámbitos, la posibilidad de duraciones individuales cero, la zona de negocio y la política de sustitución de versiones. No se cargaron valores productivos.
- Confirmar que cada identificador de producto corresponde a un lote. Si se reutiliza para distintas cosechas, separar ciclos antes de admitir esa práctica. Acordar la conservación de la auditoría y la resolución de cambios de titular.
- Revisar el SQL como futura migración, incluidos el propietario de funciones, privilegios por defecto, RLS y planes de ejecución. La inspección de metadatos no certifica el comportamiento de escrituras con JWT reales. Requiere una etapa autorizada y pruebas específicas.
- Completar por separado la validación de pedidos. No se alteraron controles ni se activaron tareas. La futura interfaz deberá solicitar la fecha y mostrar la revisión vigente, conservar la clave ante fallos y pedir confirmación humana de cualquier transición.
