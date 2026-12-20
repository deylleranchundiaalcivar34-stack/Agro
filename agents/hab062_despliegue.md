# HAB-06.2 · Registro del despliegue y controles comerciales

**Actualización del 16 de diciembre.** El generador exige 59 versiones para activar, incluidas Gemini y las dos correcciones de precisión de visitas. Las 52 y 55 de los pasos históricos corresponden a la instalación original. Inventario y ventas externas ya están activos según el equipo. Usar la función de la sección 2 y continuar en [conciliación y confirmación de pedidos](hab062_ventas_pedidos.md). No repetir instalación, registro ni aperturas anteriores.

**Corte de instalación confirmado por el equipo el 15 de diciembre de 2026.** Instalación mediante REGISTRADOS, 55 versiones registradas sin pendientes ni diferencias, 18 funciones, siete productos conciliados, 19 movimientos, cero sin libro y cero por revisar. Corte inicial conforme con los tres controles apagados. Se aprobó la regresión Android con usuarios reales (14/14). Posteriormente se habilitó exclusivamente inventario. Ver [evidencia consolidada](hab01_habilitacion_general.md) y [movimientos de Mora](hab062_activacion_inventario.md).

**No repetir los pasos 3 y 4.** Son el registro histórico del procedimiento. La base previa tenía 52 versiones, dos productos incorporados, cinco pendientes, 14 movimientos, tres pedidos canónicos y tres reservas cerradas. Se aceptaron las cantidades registradas de esos cinco productos de prueba, sin conteo físico. La incorporación automática permanece vigente. La sección 2 contiene la función de PowerShell reutilizable.

## 1. Contraste con GitHub

Comparación de [main en bcb09332](https://github.com/deylleranchundiaalcivar34-stack/Agro/commit/bcb093324874d9c06d3e2811db9e20201c7d0e74) con MERGE_HEAD `6af2677f`. Además de cuatro marcadores de PED-01, aparecen las siguientes seis migraciones que explican la diferencia comunicada. Se revisaron los archivos de ese commit sin incorporarlos al checkout. El lote comprueba las seis versiones y nombres contra el historial antes de modificar datos. El cotejo de GitHub no certifica equivalencia byte por byte con los cuerpos remotos.

| Archivo en GitHub | Efecto relevante |
| --- | --- |
| [20261210203228_ampliar_puntos_y_guardar_borradores_privados](https://github.com/deylleranchundiaalcivar34-stack/Agro/blob/bcb093324874d9c06d3e2811db9e20201c7d0e74/supabase/migrations/20261210203228_ampliar_puntos_y_guardar_borradores_privados.sql) | Amplía puntos frecuentes, ajusta la salida de recorridos y permite borradores. |
| [20261212150327_guardar_calculo_recorridos_privados](https://github.com/deylleranchundiaalcivar34-stack/Agro/blob/bcb093324874d9c06d3e2811db9e20201c7d0e74/supabase/migrations/20261212150327_guardar_calculo_recorridos_privados.sql) | Guarda el plan y el cálculo del recorrido. |
| [20261212171109_programar_recorridos_semanales_privados](https://github.com/deylleranchundiaalcivar34-stack/Agro/blob/bcb093324874d9c06d3e2811db9e20201c7d0e74/supabase/migrations/20261212171109_programar_recorridos_semanales_privados.sql) | Añade programaciones, ejecuciones, políticas y funciones REC03. |
| [20261212175710_ejecutar_recorridos_privados](https://github.com/deylleranchundiaalcivar34-stack/Agro/blob/bcb093324874d9c06d3e2811db9e20201c7d0e74/supabase/migrations/20261212175710_ejecutar_recorridos_privados.sql) | Gestiona la ejecución activa por productor y sus paradas. |
| [20261212194322_compartir_visitas_comerciales_privadas](https://github.com/deylleranchundiaalcivar34-stack/Agro/blob/bcb093324874d9c06d3e2811db9e20201c7d0e74/supabase/migrations/20261212194322_compartir_visitas_comerciales_privadas.sql) | Comparte visitas y posiciones con permisos y avisos de Realtime. |
| [20261212221824_solicitudes_visita_comercial](https://github.com/deylleranchundiaalcivar34-stack/Agro/blob/bcb093324874d9c06d3e2811db9e20201c7d0e74/supabase/migrations/20261212221824_solicitudes_visita_comercial.sql) | Crea solicitudes de visita y eventos. Ajusta el guardado de borradores y añade visit_request a chat05_reservar_dispositivo_v2. Conserva su ejecución para service_role. |

No se identificaron escrituras compartidas en productos, inventario, pedidos, reservas o controles HAB. REC y HAB consultan roles y usuarios. REC06 modifica la reserva de entregas push, separada de la reserva de stock. HAB no reemplaza esa función. Mantener los cuatro cuerpos PED-01 del checkout para preparar este lote. La futura integración deberá conciliar los marcadores y las seis versiones sin volver a aplicarlas.

## 2. Preparar PowerShell

Pegar el bloque siguiente una vez por sesión. [El generador](hab062.cjs) reutiliza las consultas 01–04 y los archivos originales 47–49. El generador antiguo de QA apunta a otros lotes y no reconoce el BEGIN especial de la 47. Este generador verifica los SHA-256 con finales LF, conserva el contenido interno de cada migración y retira únicamente sus límites de transacción. No necesita conexión ni credenciales.

```powershell
Set-Location -LiteralPath 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro'
function Copiar-Hab062 {
    param(
        [ValidateSet('instalar','verificar','activar','pausar')]
        [string]$Accion = 'verificar',
        [string]$Operacion
    )
    # Node solo genera texto. Base64 conserva el UTF-8 en Windows PowerShell.
    if ($Accion -eq 'instalar') {
        # Elegir el origen del saldo sin atribuir un conteo físico a los datos de prueba.
        $respuesta = Read-Host 'Copia el JSON de productos de 03. Escribe REGISTRADOS para los cinco productos de prueba o CONTADO para un conteo físico real'
        if ($respuesta -ceq 'REGISTRADOS') { $modalidad = '--saldos-registrados-prueba' }
        elseif ($respuesta -ceq 'CONTADO') { $modalidad = '--conteo-confirmado' }
        else { throw 'Instalación cancelada' }
        $json = Get-Clipboard -Raw
        $OutputEncoding = [Text.UTF8Encoding]::new($false)
        $codigo = $json | node .\agents\hab062.cjs instalar $modalidad --base64
    } elseif ($Accion -eq 'verificar') {
        $codigo = node .\agents\hab062.cjs verificar --base64
    } else {
        $codigo = node .\agents\hab062.cjs $Accion $Operacion --base64
    }
    if ($LASTEXITCODE -ne 0 -or !$codigo) { throw 'No se generó SQL. No pegues el contenido anterior.' }
    $sql = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($codigo))
    Set-Clipboard -Value $sql -ErrorAction Stop
    Write-Output "SQL copiado para $Accion $Operacion. Revisa el bloque completo antes de ejecutarlo."
}
```

Los comandos `Copiar-Hab062` solo preparan el portapapeles. Pegar cada resultado en una pestaña vacía de SQL Editor, comprobar el proyecto y ejecutar **todo el bloque sin seleccionar fragmentos**. El bloque de instalación es largo. Comprobar que empieza con `BEGIN ISOLATION LEVEL READ COMMITTED;` y termina con `$final$;` y `COMMIT;`. Si la generación falla, no ejecutar lo que hubiera en el portapapeles.

## 3. Histórico · Instalación completada

Usar el resultado existente de [03](hab061_03_productos.sql). Si ya no se conserva o cambiaron las existencias, recuperar la fila actual con este comando y ejecutarla en SQL Editor.

```powershell
Get-Content -LiteralPath .\agents\hab061_03_productos.sql -Raw -Encoding UTF8 | Set-Clipboard
```

Volver a cargar la función de la sección 2 si está abierta una sesión anterior. Ejecutar la línea siguiente y, cuando PowerShell lo solicite, copiar la celda completa `productos` como arreglo JSON de siete objetos, sin encabezado ni formato CSV. Para este despliegue escribir **`REGISTRADOS`**. El generador usa `--saldos-registrados-prueba` y deja constancia de la modalidad en un comentario del SQL generado. Conservar el bloque como evidencia.

La etiqueta `PENDIENTE CONTEO` de 03 identifica los cinco lotes sin libro. En ambas modalidades se cotejan los mismos IDs, unidades y cantidades con la base bajo bloqueo. Si difieren, detenerse y conciliar sin editar el JSON. Reservar `CONTADO` (`--conteo-confirmado`) para un conteo físico realmente efectuado.

```powershell
Copiar-Hab062 instalar
```

El lote bloquea primero los productos, después pedidos y detalles y finalmente las tablas de inventario y compromisos. Exige las 52 versiones sin HAB, 11 cuerpos previos coincidentes, ocho objetos por crear, corte apagado, la línea base informada y coincidencia de los cinco IDs, unidades y saldos bajo bloqueo. Instala en orden `20261214000000`, `20261214000001` y `20261215000000`. El corte automático se enciende al instalar. Los tres controles comerciales quedan apagados.

Antes del único COMMIT fuerza las restricciones diferidas y exige 18 cuerpos HAB, permisos de resumen, RLS y controles correctos, siete lotes conciliados, cinco aperturas nuevas, 19 movimientos, tres pedidos canónicos y tres reservas cerradas. Compara los movimientos anteriores, los datos comerciales de los lotes y las filas de pedidos, detalles, reservas, eventos, recibos, ventas y pilotos. Una excepción aborta el bloque. Un rollback puede dejar huecos en la secuencia de movimientos.

## 4. Histórico · Verificación y registro completados

En otra sesión de SQL Editor ejecutar la consulta de solo lectura que copia esta línea.

```powershell
Copiar-Hab062 verificar
```

Antes del registro exigir `corte_inicial_conforme=true`, `total=52`, `registradas=0`, las tres versiones HAB en `pendientes`, `diferencias` y `errores` nulos, `instaladas=18`, `tres_cerrados=true`, `algun_acceso_control=false` y `ejecucion_correcta=true`. Comparar también los totales conservados con 03. Un resultado incierto, un error o un registro parcial exige revisar [01](hab061_01_historial.sql) y [02](hab061_02_esquema.sql) antes de decidir. No reintentar el DDL a ciegas. Si falta la tabla de controles, la verificación conjunta puede fallar y 02 permite diagnosticarlo.

**Solo después de confirmar el COMMIT y autorizar el registro**, ejecutar estas líneas en PowerShell desde Agro. La [CLI de Supabase](https://supabase.com/docs/reference/cli/supabase-migration-repair) registra el historial sin volver a instalar el DDL. Se usa [npx](https://supabase.com/docs/guides/local-development/cli/getting-started) porque no se encontró un ejecutable global. Requiere la CLI v3, sesión autorizada y acceso al proyecto. Confirmar el destino cuando lo muestre la CLI. No poner contraseñas en el comando.

```powershell
# Verificar el destino y que falten exclusivamente las tres entradas HAB por registrar.
$proyecto = 'tatxjpawpldvlfsxozxd'
npx.cmd supabase@3 migration list --remote=$proyecto
```

```powershell
# Esta línea sí modifica el historial remoto. No ejecutarla si ya se registró alguna.
npx.cmd supabase@3 migration repair 20261214000000 20261214000001 20261215000000 --status applied --remote=$proyecto
if ($LASTEXITCODE -ne 0) { throw 'Revisar el historial antes de continuar' }
npx.cmd supabase@3 migration list --remote=$proyecto
Copiar-Hab062 verificar
```

Ejecutar en SQL Editor la consulta copiada. Exigir ahora 55 versiones remotas, tres registradas de HAB, pendientes y diferencias nulos y corte inicial conforme. Las seis de mapas seguirán presentes solo en el remoto frente a los 49 archivos locales. Si el registro queda incompleto, conservar los controles cerrados y registrar únicamente las versiones faltantes tras reconciliar. No alterar versiones ajenas.

## 5. Ventana exclusiva de inventario

Para la etapa posterior usar el [procedimiento de ventas y pedidos](hab062_ventas_pedidos.md) con la función de PowerShell de la sección 2. Los valores del corte inicial de esta sección son históricos.

**Inventario activo según la responsable.** Las secciones 5.1 y 5.2 documentan la apertura anterior. No repetirla. El informe conserva el alias `recibos` del generador para contar exclusivamente filas de `private.recibos_pedido`. Los recibos de inventario se verifican mediante la clave del movimiento y sus argumentos originales. Consultar la [identificación del candidato y revisión de pendientes](hab062_activacion_inventario.md).

Trabajar en el proyecto Agro `tatxjpawpldvlfsxozxd`. Cargar una vez la función de PowerShell de la sección 2. Cada llamada sustituye el portapapeles, sin enviar SQL a Supabase. Ejecutar una sola llamada cada vez. Pegar en una pestaña vacía del SQL Editor, comprobar el contenido completo y el proyecto. Si falla la generación, desechar el contenido anterior. No utilizar instalación, registro ni controles de ventas o pedidos.

### 5.1. Antes del cambio, únicamente lectura

Preparar primero la pausa del apartado 5.4 en una pestaña separada identificada como **PAUSA · NO EJECUTAR**. Dejar el bloque listo para el responsable autorizado. Inmediatamente antes de la posible apertura, preparar la consulta en otra pestaña identificada como **LECTURA**.

```powershell
Copiar-Hab062 verificar
```

El bloque debe empezar con `BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;` y terminar con `ROLLBACK;`. Ejecutarlo solo cuando se autorice la consulta remota. Guardar el resultado completo con hora y comparar:

| Campo | Requisito de paso |
| --- | --- |
| Historial en la apertura original | `total=55`, `registradas=3`, `pendientes` y `diferencias` nulos. Para pedidos se exigen ahora 59 y `historial_conforme=true`. |
| Funciones y tabla | `instaladas=18`, `tablas=1`, `previas=0`, `nuevas=0`, `errores` nulo. |
| Seguridad | `corte`, `rls_control`, `resumen_instalado` y `ejecucion_correcta` verdaderos. `algun_acceso_control=false`. Revisar privilegios por rol. |
| Controles | `tres_cerrados=true`. El objeto controles contiene exactamente inventario, ventas_externas y confirmar_pedidos en false. |
| Conciliación | `comerciales=7`, `movimientos=19`, `sin_libro=0`, `por_revisar=0`, `pedidos_canonicos=3`, `total_reservas=3`, `reservas_sin_cerrar=0`. |
| Referencia | `corte_inicial_conforme=true`. Conservar también históricos, detalles, eventos, recibos y ventas para la comparación posterior. |

Un indicador conforme por sí solo admite un registro parcial. Cualquier diferencia exige detenerse y aclarar el cambio. Si hubo actividad legítima, conciliar por lote y aprobar una referencia nueva antes de seguir. Nunca forzar el regreso a 19 movimientos. Si hay demoras, cambios de clientes o escrituras entre la consulta y la decisión, renovar la lectura. El generador de activación vuelve a validar el esquema, los permisos, el historial y los controles. No revalida los saldos ni los diarios en la misma transacción.

**Punto de parada.** Exigir permiso expreso para activar exclusivamente inventario, para las escrituras de prueba y para pausar ante un incidente. La apertura es global para productores titulares elegibles, incluso si solo hay un APK participante.

### 5.2. Generación y revisión de la activación futura

```powershell
Copiar-Hab062 activar inventario
```

La apertura original de inventario requería una única transacción, `lock_timeout` de 10 segundos, bloqueo de `private.agro_operaciones_comerciales`, validación de las 55 versiones de aquel corte y tres registros HAB, controles inicialmente cerrados y un único UPDATE. El fragmento que sigue es solo para cotejo. No ejecutarlo aislado.

```sql
UPDATE private.agro_operaciones_comerciales SET habilitada=true
    WHERE operacion='inventario' AND habilitada IS false;
```

El bloque debe abortar si no cambia la fila o si antes del único COMMIT el resultado no es exactamente `{"inventario":true,"ventas_externas":false,"confirmar_pedidos":false}`. No debe contener instalación de objetos, reparación de historial, actualización de productos ni otros cambios de controles. Si es correcto y ya se autorizó, ejecutar el bloque completo una sola vez sin texto seleccionado. Ante timeout o respuesta incierta pasar a la lectura independiente. No reenviar a ciegas.

### 5.3. Verificación inmediata y pruebas

Volver a ejecutar la consulta de **LECTURA** en una sesión independiente después del COMMIT. Exigir el objeto exacto anterior y `tres_cerrados=false`. Los demás valores de seguridad, historial, saldos y conteos deben conservarse. La apertura por sí sola agrega cero movimientos. Con el inventario activo se espera `corte_inicial_conforme=false`.

Solo tras verificar el estado, refrescar la sesión del titular y seguir [I01–I11](hab062_activacion_inventario.md). Comparar cada movimiento por producto, tipo, saldo y recibo. Actualizar el total esperado sumando únicamente asientos confirmados. No asignar un UUID nuevo para resolver un intento incierto.

### 5.4. Pausa ante un fallo

```powershell
Copiar-Hab062 pausar inventario
```

Revisar el bloque completo de **PAUSA**. Debe bloquear la tabla y cambiar únicamente la fila `inventario` de true a false. Exige una fila modificada y permite cerrar aunque haya discrepancias de historial o datos. No modifica las otras capacidades.

1. Ante cualquier fallo inesperado suspender las pruebas y avisar al equipo. Un rechazo previsto de una entrada inválida es un resultado esperado si no altera el libro. Ante duplicado, saldo incorrecto, fallo de permisos, diario perdido, otro cliente escribiendo o estado sin confirmar, no continuar con más movimientos.
2. Si inventario está activo y la pausa está autorizada, ejecutar **PAUSA** completa una sola vez. Si hay un resultado incierto del cambio anterior, consultar primero **LECTURA** y no repetir un cambio ya confirmado. Si falla la consulta o la pausa, mantener la ventana cerrada a escrituras y escalar al responsable sin dar el servidor por pausado.
3. Repetir **LECTURA** desde otra sesión. Exigir las tres filas en false y `tres_cerrados=true`. Si apareció otra capacidad activa, escalar de inmediato. La pausa de inventario no la corrige. Comprobar los totales contra la referencia más los movimientos legítimos. El indicador inicial puede seguir en false si ya cambió el libro.
4. Conservar el APK candidato y los datos locales. Consultar recibos de operaciones en tránsito, sin reenviar. Una escritura admitida antes de la pausa puede haber finalizado. Conciliar cada asiento y confirmar que el cliente actualizado no admite nuevas escrituras. No borrar movimientos ni desactivar la incorporación automática. Documentar el incidente y esperar nueva autorización antes de reabrir.

**Comprobación local de la preparación.** En esta revisión se inspeccionó el SQL generado sin ejecutarlo. La verificación contiene cero UPDATE y las dos transacciones de cambio contienen un UPDATE cada una, limitado a inventario. La prueba local de definiciones de Flutter comprobó que únicamente cambia el indicador de inventario. No se compiló ni instaló el APK candidato y no se consultó Supabase.

## Evidencia local de HAB-06.2

Se ensayó únicamente el lote nuevo en PostgreSQL 17 sintético. El escritor de ventas del esquema histórico de pruebas difería de la captura de conciliación. Para el ensayo se usó en la base desechable el cuerpo archivado, manteniendo el control de huella. Se simuló el historial de 52 a 55 entradas, sin usar la CLI remota. Se observaron 14 a 19 movimientos, tres reservas cerradas, las 18 huellas finales, activaciones por orden y pausas inversas. El ensayo sustituyó el COMMIT exterior por ROLLBACK y otra conexión confirmó 14 movimientos y ausencia de la tabla nueva. Se rechazaron saldo distinto, control encendido antes del cierre, activación sin registro y pedidos fuera de orden. Se verificó la conversión de PowerShell con datos sintéticos sin escribir en el portapapeles real. No se ejecutaron las regresiones previas, SQL remoto ni comandos de registro.
