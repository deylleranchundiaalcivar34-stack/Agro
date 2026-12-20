# AGRO+ · Inspección de metadatos del inventario y pedidos

## Alcance

Guion único: [inspeccion_inventario_pedidos_etapa_01.sql](inspeccion_inventario_pedidos_etapa_01.sql). Revisión local en `feature/products-crud`, HEAD `7dd87d349a19c6c143c8b36a5a5f1ee5b77a386c`. El árbol ya contenía cambios de otras etapas, incluida RF-ADM06.3.1.

El guion contiene una transacción `REPEATABLE READ READ ONLY`, una consulta con CTE de catálogos de PostgreSQL y un `ROLLBACK` final. No lee filas de las tablas listadas, incluidas conversaciones y ubicaciones. No consulta Auth, credenciales, tokens ni parámetros de sesión sensibles. No ejecuta RPC, triggers, expresiones de índices, CHECK, defaults ni políticas. Las funciones de catálogo consultan permisos o reconstruyen definiciones; la reconstrucción de una rutina se utiliza únicamente para calcular su huella. Las definiciones de CHECK, índices y predicados RLS son metadatos técnicos y se deben mantener dentro del equipo. Revisar la exportación antes de compartirla si alguna definición instalada pudiera contener literales sensibles. [Funciones de catálogo de PostgreSQL 17](https://www.postgresql.org/docs/17/functions-info.html)

## Ejecución manual

1. Abrir el proyecto compartido correcto en el Dashboard de Supabase y entrar en **SQL Editor**. Crear una consulta nueva sin compartirla como snippet.
2. Pegar el archivo SQL completo en una sola ejecución, desde `BEGIN` hasta `ROLLBACK;`. Ejecutar sin seleccionar solo un fragmento. Mantener la misma sesión y no agregar consultas de datos ni operaciones de escritura.
3. Comprobar que la ejecución completa terminó sin error. En el resultado del SELECT debe haber una fila con la columna `inspeccion_inventario_pedidos`. Verificar `entorno.solo_lectura = "on"`, `entorno.aislamiento = "repeatable read"` y `version_formato = 2`. La celda se genera antes de `ROLLBACK`; además hay que verificar la finalización del lote en el cliente.
4. Exportar el resultado a CSV desde la cuadrícula o copiar la celda completa a un archivo JSON UTF-8. Nombre sugerido: `inspeccion_inventario_pedidos_resultados.csv` o `.json`. En CSV se duplican las comillas internas: usar un lector CSV antes de interpretar la celda como JSON. Verificar que el documento se pueda parsear y que contenga `entorno` y `metadatos`.
5. Si el editor solo muestra el resultado del último comando y oculta la cuadrícula previa, no quitar el `ROLLBACK` ni ejecutar solo el SELECT. Usar un cliente autorizado que conserve los resultados intermedios y el estado final. Si el lote devuelve error, conservar el mensaje técnico sin datos sensibles y confirmar el cierre de la transacción antes de reintentar el archivo completo. [SQL Editor de Supabase](https://supabase.com/features/sql-editor) · [Exportación CSV de Supabase](https://supabase.com/database)

## Qué permite decidir para la Etapa 02.2

- Confirmar el tipo, la precisión y la nulabilidad del saldo y la unidad, CHECK de cero y de unidades, PK/FK y reglas de borrado, índices, estados definidos como enum, dominio o CHECK, y si existe una estructura de catálogo de fases.
- Identificar permisos efectivos de tabla/columna para los roles listados, uso de esquema, RLS, firmas y EXECUTE de rutinas, triggers y reglas. Una ACL afirmativa no demuestra acceso a una fila y una firma ejecutable no demuestra autorización por participante.
- Comparar huellas con una referencia compatible y detectar objetos faltantes mediante `existe=false`. Las rutinas detectadas por nombre, dependencia catalogada o vínculo con trigger forman un inventario dirigido; PostgreSQL puede carecer de dependencias registradas para referencias dentro de cuerpos de funciones. Una huella tampoco explica los efectos de la rutina.
- El CSV no contiene filas de catálogos comerciales. Si los estados son texto libre o referencias a filas de una tabla de fases, el guion revela su estructura, pero no los valores instalados. Tampoco revela casos legados, por ejemplo saldos que ya descuentan pedidos pendientes. Esos puntos condicionan la estrategia de incorporación.

Con esta salida se puede concretar el diseño de columnas, restricciones, índices y relaciones de la Etapa 02.2, siempre que se resuelvan las diferencias observadas. El resultado no autoriza migraciones ni el corte de clientes anteriores.

## Validaciones excluidas y reservadas para QA

En un QA independiente y autorizado se deben ensayar DDL, cambios de privilegios, incorporación de datos sintéticos, saldo cero, bloqueo y reintentos simultáneos, reserva, cancelación, liberación, recepción, fases, rollback de escrituras y compatibilidad Android. También corresponde probar RLS con sesiones reales de participantes y terceros, comportamiento de RPC/PostgREST y efectos externos como push. Auditar el cuerpo de las rutinas y sus dependencias antes de ejecutarlas. No simular roles ni transacciones comerciales en el proyecto compartido con este guion.

La verificación local se hizo en PGlite con un catálogo sintético: se obtuvo una sola celda JSON, se comprobaron ausencias, tipos enum/dominio, FK, RLS, ACL por columna, trigger, huella, Realtime y cierre de la transacción. Esta prueba no valida la configuración desplegada ni la presentación de resultados del Dashboard conectado al proyecto.
