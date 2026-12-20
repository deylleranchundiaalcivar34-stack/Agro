# FASE-07.5.4.A · Preparación previa al despliegue

19 de diciembre de 2026 · feature/products-crud · d6019a41919ffee36e8db7706a193f69ba5991c0

**Instalación pendiente de autorización.** Esta entrega completa la recuperación del trabajo interrumpido de `FASE-07.5.4.A`, valida localmente los archivos y procedimientos, y deja todo listo para las verificaciones manuales remotas. No hubo acceso a producción, arranque de PostgreSQL, repetición de suites ni cambios en controles, flags, migraciones o código funcional.

## Conciliación del trabajo interrumpido

| Actividad | Estado encontrado | Evidencia | Trabajo restante |
|---|---|---|---|
| Rama, `HEAD`, estado Git y SHA-256 de 3 migraciones | Completa | `feature/products-crud`, `d6019a41919ffee36e8db7706a193f69ba5991c0`, 34 modificados y 157 sin seguimiento; 3 hashes intactos verificados en disco | Ninguno local |
| Respaldo local recuperable (`Agro-respaldo-FASE0754A-20261219-d6019a4`) | Incompleta (interrumpida tras crear solo `Recuperar.ps1`) | Solo existía `Recuperar.ps1` (2087 bytes); faltaban `Agro.zip`, `manifiesto.json`, `SHA256.txt`, documentación independiente y ensayo de recuperación | Generar paquete, manifiesto, hashes, guía y validar recuperación aislada (completado en esta entrega) |
| Procedimiento de respaldo de Supabase (sin ejecutar) | Completa en documento | Pasos de panel/PITR, ensayo aislado, Storage/Edge y `pg_dump` + `pg_restore` con certificado verificado en `fase0754_a_preparacion_despliegue.md` | Ejecución manual y comprobación de recuperación por la responsable |
| Inspección remota mínima READ ONLY (`fase0754_a_previa.sql`) | Completa en SQL | 189 líneas, `REPEATABLE READ READ ONLY`, `statement_timeout = '30s'`, `lock_timeout = '3s'`, `ROLLBACK`, 6 secciones CSV sin secretos ni RPC mutables | Ejecución manual en Supabase y entrega del CSV de 6 filas |
| Requisitos de autorización, comandos PowerShell y continuidad | Parcial (faltaba inventario de recuperación, dictamen y bloqueos explícitos) | Checklist, tabla de 6 bloques y comandos en `fase0754_a_preparacion_despliegue.md`, `ESTADO_ACTUAL.md` y `HANDOFF.md` | Consolidar inventario, validar hashes reales y actualizar continuidad (completado en esta entrega) |

## Recuperación local

Carpeta hermana de `Agro` en `C:\Users\saqui\Desktop\Proyecto_agro+\Agro-respaldo-FASE0754A-20261219-d6019a4`. Conservar juntos `Agro.zip`, `manifiesto.json`, `SHA256.txt`, `Recuperar.ps1` y `README_RECUPERACION.md`. El manifiesto distingue archivos modificados (`modified`) y nuevos pertinentes (`untracked`), e incluye ruta relativa, categoría, tamaño y SHA-256 por archivo, rama, `HEAD`, fecha y listado de rutas excluidas. Los hashes externos de `Agro.zip` y `manifiesto.json` se registran en `SHA256.txt` y `README_RECUPERACION.md` (fuera del ZIP para evitar autorreferencia).

La copia recoge exactamente **178 archivos**: las **34** modificaciones rastreadas y **144** archivos sin seguimiento pertinentes (**101** en `agents`, **23** en `lib`, **12** en `supabase` —incluidas migraciones `20261218*`, `20261219*`, `functions/send-push/*.ts` y `reversion/send-push_v16`— y **8** en `test`), junto con las dos capturas de FASE-07.5.2 (`resultados_fase0752.csv` y `resultados_fase0752_d.csv`). Se excluyeron estrictamente `.env*`, credenciales/claves (`*.jks`, `*.keystore`, `*.p12`, `*.pem`, `*service-account*`), archivos y carpetas ocultas (`.git`, `.dart_tool`, `.agents`, `agents/.agents`), cachés y artefactos generados (`build`), más 13 rutas excluidas explícitamente: `.agents/*`, `agents/.agents/*`, `agents/respaldo_*.zip`, capturas CSV previas/duplicadas, `agents/titularidad-chat.json` y `agents/fase052_preparar_secretos.ps1`. El registro de exclusiones solo contiene rutas. Los ejemplos sintéticos de autenticación de las pruebas no son credenciales operativas. Mantener la copia bajo acceso restringido.

Las tres migraciones definitivas siguen sin seguimiento. Sus SHA-256 deben coincidir con el [cierre D.6](fase0753_d6_cierre_validacion_local.md). Para verificar e hidratar los archivos en una carpeta nueva independiente desde PowerShell, ejecutar:

```powershell
$b = 'C:\Users\saqui\Desktop\Proyecto_agro+\Agro-respaldo-FASE0754A-20261219-d6019a4'
Get-Content -LiteralPath "$b\SHA256.txt"
Get-FileHash -LiteralPath "$b\Agro.zip","$b\manifiesto.json" -Algorithm SHA256
$destino = Join-Path (Split-Path $b -Parent) ('Agro-recuperado-' + [guid]::NewGuid().ToString('N'))
& "$b\Recuperar.ps1" -Destino $destino
```

La restauración exige un ruta absoluta inexistente fuera de `Agro`, valida `SHA256.txt`, comprueba las entradas de `Agro.zip` contra `manifiesto.json` y verifica el SHA-256 de cada archivo extraído. Se probó satisfactoriamente mediante `Recuperar.ps1` en una carpeta temporal aislada fuera de `Agro`, verificando los 178 archivos extraídos antes de limpiar esa carpeta de ensayo. Es una copia de respaldo de cambios y nuevas incorporaciones sobre `d6019a4`, sin historial `.git`, `.env`, SDK ni binarios de compilación. Para reconstruir un árbol compilable completo, partir de un clon limpio del commit `d6019a4`, superponer los archivos extraídos, verificar el manifiesto y reponer la configuración privada por su canal autorizado. Conservar una segunda copia cifrada en un medio independiente.

## Respaldo de Supabase pendiente

[HAB-06.2 inventario](hab062_activacion_inventario.md) y [ventas y pedidos](hab062_ventas_pedidos.md) exigieron confirmación de la responsable, contacto de recuperación, coordinación y ventana controlada. Esa evidencia histórica no confirma la cobertura actual. No se consultaron plan, permisos, copias ni PITR del proyecto compartido.

1. Solicitar a la responsable la referencia del proyecto correcto y verificar en **Database → Backups** el último respaldo completo o la ventana recuperable de PITR, según disponibilidad. Registrar fecha UTC, retención, responsable, tiempo estimado de recuperación, pérdida máxima aceptada y permisos de restauración. No pulsar Restore sobre producción para ensayar.
2. Confirmar que existe recuperación comprobada en un destino aislado autorizado, o acordar ese ensayo antes de instalar. Verificar roles, propietarios, ACL, RLS, funciones, triggers, migraciones, productos, libro, pedidos, reservas, conversaciones y trabajos. Impedir salida de red, Cron y push en el ensayo. No crear otro proyecto ni restaurar sobre el compartido en esta etapa.
3. Respaldar por separado los objetos de Storage y la versión desplegada de las funciones Edge. Inventariar la configuración y los mecanismos de recuperación segura de claves y contraseñas de roles sin copiarlas al repositorio. Consultar la [guía oficial de respaldos](https://supabase.com/docs/guides/platform/backups).

### Exportación lógica complementaria, solo con autorización

Se localizaron los clientes 17.12 en Windows. Verificar que el servidor sigue siendo compatible. Usar una conexión directa o pooler de sesión del panel Connect, con usuario autorizado y certificado raíz verificado. Guardar fuera del repositorio en almacenamiento cifrado y restringido. Los datos exportados son sensibles. No pasar contraseñas en argumentos, historial o archivos de proyecto.

```powershell
# Preparar variables locales para una sesión manual autorizada.
$bin = 'C:\Program Files\PostgreSQL\17\bin'
$hostBD = Read-Host 'Host verificado del proyecto'
$puertoBD = Read-Host 'Puerto de conexión directa o de sesión'
$usuarioBD = Read-Host 'Usuario autorizado'
$carpeta = Read-Host 'Directorio cifrado existente fuera del repositorio'
$env:PGSSLMODE = 'verify-full'
$env:PGSSLROOTCERT = Read-Host 'Ruta absoluta del certificado raíz verificado'
$conexion = @('-h',$hostBD,'-p',$puertoBD,'-U',$usuarioBD,'-d','postgres','-W')
$archivo = Join-Path $carpeta ('agro-' + [guid]::NewGuid().ToString('N') + '.dump')
# Exportar los esquemas de aplicación y el historial sin poner la contraseña en la orden.
& "$bin\pg_dump.exe" @conexion -Fc -n public -n private -n supabase_migrations --lock-wait-timeout=8s -f $archivo
if ($LASTEXITCODE -ne 0) { throw 'Exportación incompleta. No instalar.' }
Get-FileHash -LiteralPath $archivo -Algorithm SHA256
# Validar el índice y la lectura del archivo sin conectarse a una base de destino.
& "$bin\pg_restore.exe" --list $archivo | Set-Content -Encoding UTF8 "$archivo.toc"
if ($LASTEXITCODE -ne 0) { throw 'Índice ilegible' }
& "$bin\pg_restore.exe" --exit-on-error --file=NUL $archivo
if ($LASTEXITCODE -ne 0) { throw 'Contenido ilegible' }
```

Revisar el índice y verificar el hash tras trasladarlo. Este volcado parcial requiere dependencias externas como auth, extensiones y roles. No cubre todo Supabase. La lectura del archivo no demuestra restaurabilidad. La prueba de restauración debe contar con destino, aislamiento, permisos y plan propios. Si falla o no hay referencia recuperable suficiente, detenerse.

## Inspección remota mínima pendiente

[Consulta preparada](fase0754_a_previa.sql) para una cuenta con visibilidad completa. Una transacción REPEATABLE READ READ ONLY con ROLLBACK, sin llamadas a RPC de negocio. Se reutilizaron las huellas y definiciones de resultados_fase0752.csv y resultados_fase0752_d.csv y el cálculo de saldo de reserva de ped01_comprometido. Revisar el archivo antes de ejecutarlo. Elegir un solo método cuando se autorice la lectura.

```powershell
# Desde Agro, copiar al editor SQL del proyecto verificado y exportar el resultado.
Get-Content -LiteralPath '.\agents\fase0754_a_previa.sql' -Raw -Encoding UTF8 | Set-Clipboard

# Alternativa con las variables de conexión anteriores, sin necesidad de ejecutar pg_dump.
$salida = Join-Path $carpeta ('previa-' + [guid]::NewGuid().ToString('N') + '.csv')
& "$bin\psql.exe" @conexion -X -q --csv -v ON_ERROR_STOP=1 -f '.\agents\fase0754_a_previa.sql' -o $salida
if ($LASTEXITCODE -ne 0 -or @(Import-Csv $salida).Count -ne 6) { throw 'Inspección incompleta' }
```

| Bloque | Comparación imprescindible |
|---|---|
| 01 | Base de 64 versiones, última 20261218000005, MD5 versión/nombre 91ed275c37adf1b6e1d72e0c5d36daf1. Revisar altas, bajas y renombres. Las tres versiones deben estar libres, objetos previos nulos y dependencias presentes. |
| 02 | Ocho funciones. Comparar firmas, propietarios, permisos, modo de seguridad y SHA-256. El evaluador se contrasta con el cuerpo local 20261218000001 y las demás referencias con cuerpo o DDL remoto anterior. Investigar diferencias de formato o contenido. |
| 03 | 14 triggers previos en las tres tablas, sin diferencias, y definición de vista coincidente. Confirmar cualquier deriva antes de avanzar. |
| 04 | Contrastar existencias por fase y unidad, último saldo, negativos y lotes sin libro. Separar preventa y orgánicos históricos. No corregir cantidades automáticamente. |
| 05 | Los tres controles comerciales activos. Referencia anterior de cinco reservas, una abierta, cero anomalías y pedidos 3 cancelados, 1 entregado y 1 confirmado. Conciliar cambios legítimos y capturar una nueva línea base antes de instalar. |
| 06 | Una tarea activa por nombre y función, con horarios UTC 0 5,11,17,23 * * * y */2 * * * *. Revisar última ejecución y errores o duplicados. Sin evidencia visible, solicitar verificación a la responsable. |

El historial no identifica al autor ni acredita cambios manuales fuera de los objetos comparados. Contrastar la actividad del proyecto y los cambios del equipo desde la captura, incluidas modificaciones sin nueva versión. Los agregados no sustituyen una conciliación por lote y reserva en el entorno protegido. Un error de permisos, un bloque ausente o una diferencia sin explicar impiden autorizar.

## Requisitos para solicitar autorización de instalación

- [ ] Responsable, equipo y ventana confirmados. Acordar pausa ante escrituras ajenas y evitar solapamientos con Cron sin alterar trabajos existentes.
- [ ] Copia local verificada y segunda copia segura. Punto de recuperación remoto vigente, evidencia de restauración, responsables y procedimiento de conciliación de operaciones posteriores.
- [ ] Revisar las seis secciones, cambios del equipo y versiones reservadas. Revalidar los tres hashes y el registro individual de versiones con el responsable.
- [ ] Capturar la línea base por lote, movimientos, reservas y pedidos. Preservar los controles comerciales, solicitudes previas y lecturas.
- [ ] Aprobar el [plan](fase0752_e_plan_migraciones.md) de instalación A → B → C con transacciones independientes, límites de 8 y 30 segundos y comprobaciones tras cada confirmación. Detenerse ante anomalías. Un rollback no revierte pasos ya confirmados. No borrar históricos ni reaplicar a ciegas.
- [ ] Mantener tipos y ofertas apagados en servidor y cliente. Acordar validación posterior de permisos, APK anteriores, Android, Cron y FCM. Activación independiente solo con autorización posterior.
- [ ] Obtener autorización explícita para instalar. Esta preparación no habilita instalación, activación ni ORG-07.

## Dictamen y cierre de FASE-07.5.4.A

- **Dictamen:** **LISTA EN LOCAL · BLOQUEADA PARA INSTALACIÓN REMOTA** hasta completar respaldo verificable de Supabase, inspección remota READ ONLY y autorización explícita de `FASE-07.5.4.B`.
- **Bloqueos pendientes antes de `FASE-07.5.4.B`:**
  1. Falta confirmación y verificación de respaldo/PITR vigente en Supabase (y respaldo separado de Storage + versión desplegada de `send-push`), así como evidencia de restaurabilidad en entorno aislado.
  2. `agents/fase0754_a_previa.sql` sigue pendiente de ejecución manual en el proyecto remoto para obtener los 6 bloques CSV (`01_historial`..`06_cron`) y conciliar posibles cambios del equipo posteriores a `20261218000005`.
  3. No existe autorización explícita ni ventana de mantenimiento acordada para ejecutar `20261219000001` → `20261219000002` → `20261219000003`.
- **Acciones manuales ordenadas del usuario antes de autorizar `FASE-07.5.4.B`:**
  1. Resguardar una copia cifrada fuera del equipo de `C:\Users\saqui\Desktop\Proyecto_agro+\Agro-respaldo-FASE0754A-20261219-d6019a4`.
  2. Verificar respaldo/PITR en Supabase Dashboard (y opcionalmente ejecutar el `pg_dump` + `pg_restore` autorizado) más respaldo de Storage y `send-push`.
  3. Copiar y ejecutar manualmente `agents/fase0754_a_previa.sql` en modo solo lectura (`Set-Clipboard` o `psql` arriba indicados) y entregar el CSV de 6 filas para conciliarlo.
  4. Revisar con la responsable la ventana y autorizar formalmente `FASE-07.5.4.B` sin activar todavía controles de servidor ni feature flags.
