# FASE-07.5.3.D.1 — Entorno y estrategia de validación local en PostgreSQL 17

**Fecha:** 19 de diciembre de 2026  
**Rama:** `feature/products-crud` · **HEAD:** `d6019a41919ffee36e8db7706a193f69ba5991c0`  
**Script auxiliar creado:** [ejecutar_validacion_pg17_local.ps1](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/ejecutar_validacion_pg17_local.ps1) (`psErrors=0`, comentado en español).

---

## 1. Diagnóstico del entorno verificado (sin iniciar PostgreSQL)

| Componente | Estado / Versión | Ruta exacta verificada |
|---|---|---|
| PostgreSQL 17 | **Disponible (`17.12`)** | `C:\Program Files\PostgreSQL\17\bin\{psql,initdb,pg_ctl,pg_isready}.exe` |
| Node.js | **Disponible (`v24.15.0`)** | `C:\Program Files\nodejs\node.exe` |
| Flutter | Restringido dentro del sandbox (`Acceso denegado` en `Get-Command`) | Usar desde PowerShell del host si se requieren pruebas Flutter fuera de PG 17 (las validaciones D.2–D.5 solo requieren PG 17 + Node.js) |
| Puertos TCP locales | `57480`–`57499` **libres** | Usar **`57492`** (o siguiente libre `>= 57492`). **Prohibido tocar el puerto `5432`** (instancia habitual activa confirmada en host) |

---

## 2. Causa del bloqueo previo en `57491` y prevención garantizada

- **Por qué se bloqueó `57491`:** al lanzar `pg_ctl.exe start` directamente dentro de una sesión de comando con captura de `stdout`/`stderr`, los procesos hijos de `postgres.exe` pueden heredar los *handles* abiertos del flujo estándar en Windows, impidiendo que PowerShell dé por terminada la espera aun después de que `pg_ctl` arranque, o dejando una sesión colgada si falla la limpieza.
- **Cómo lo resuelve [ejecutar_validacion_pg17_local.ps1](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/ejecutar_validacion_pg17_local.ps1):**
  1. Rechaza explícitamente `-Puerto 5432` y verifica disponibilidad previa del puerto mediante `Get-NetTCPConnection -State Listen`.
  2. Inicializa un directorio único en `$env:TEMP\agro_pg17_tmp_<fecha>_<id>` con `wal_level = logical` y `listen_addresses = '127.0.0.1'`.
  3. Ejecuta `initdb`, `pg_ctl start`, `pg_ctl stop` y cada suite `node` mediante `Start-Process` con `-WindowStyle Hidden` y `-RedirectStandardOutput`/`-RedirectStandardError` hacia `$env:TEMP\agro_pg17_logs_<fecha>_<id>\`, evitando herencia de pipes.
  4. Impone **tiempo límite estricto** con `WaitForExit($TimeoutSeg * 1000)` y terminación de árbol (`taskkill.exe /T /F /PID ...`) si algún proceso supera su cuota (`45s` `initdb`, `25s` `pg_ctl start`, `120s` por suite por defecto).
  5. Comprueba la disponibilidad real mediante `pg_isready.exe -h 127.0.0.1 -p <puerto> -U <rol> -t 2` (máx. `10` intentos).
  6. En bloque `finally`, detiene la instancia con `pg_ctl -m immediate -t 10 stop` y elimina **únicamente** la carpeta `$pgData` creada por la ejecución (conservando logs en `$logDir` y sin tocar `5432` ni temporales ajenos).

---

## 3. Verificación de arneses y cobertura de migraciones definitivas

1. **Requisitos heredados de los arneses (`pruebas_chat03_local.cjs` / `pruebas_fase021_local.cjs`):**
   - Cada ejecución crea su propia base desechable `chat03_<timestamp>` sobre `template0` (`PGCLIENTENCODING=UTF8`, `PGOPTIONS=-c statement_timeout=12000 -c lock_timeout=9000`) y los roles `anon`, `authenticated`, `service_role`, `authenticator`, `agro_direct_sale_executor`.
   - Requiere `wal_level = logical` por `CREATE PUBLICATION supabase_realtime` y usuario con permisos de creación de BD y funciones `SECURITY DEFINER`.
2. **Migraciones definitivas probadas (`supabase/migrations/`, no solo prototipos):**
   - [pruebas_fase0753_a_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_a_local.cjs) instala y prueba **`supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql`**. *(Nota: su fixture carga `agents/organico03_ofertas_local.sql` únicamente como entorno previo aislado mientras `000001` corre en solitario; `B` y `C` ya prueban la secuencia formal completa).*
   - [pruebas_fase0753_b_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_b_local.cjs) instala y prueba **`20261219000001` → `20261219000002_org03_ofertas_aprovechamiento_organico.sql`**.
   - [pruebas_fase0753_c_local.cjs](file:///c:/Users/saqui/Desktop/Proyecto_agro+/Agro/agents/pruebas_fase0753_c_local.cjs) instala y prueba la secuencia integral **`20261219000001` → `20261219000002` → `20261219000003_org04_chat_consultas_organicas.sql`**.
3. **Paridad con estructuras remotas confirmadas (sin conectarse a producción):**
   - `public.agro_impedir_venta_organica()` + trigger `BEFORE INSERT OR UPDATE ON public.productos` reproducidos exactamente según `resultados_fase0752_d.csv` en las suites `B` y `C`.
   - Ausencia de columna `public.productos.oferta_organica_activa` (`DROP COLUMN`), `historial_fases_producto.fecha_transicion` en UTC sin zona, `fotografias_producto` (URLs Cloudinary estrictas y URLs no válidas para verificar filtrado), `ubicaciones_productores_publicas` (incluyendo `latitud` privada para confirmar no exposición), `realtime.messages`/`realtime.topic()`, `productos_referencia`/`alias_producto_referencia` y reservas abiertas `PED-01`.
   - Las `10` migraciones exclusivamente remotas (`20261210203228`–`20261212221824` y `20261216170405`–`20261216221007`) corresponden a recorridos/visitas y límites Gemini, sin dependencias hacia estas tres migraciones.

---

## 4. Matriz de pruebas para D.2, D.3, D.4 y D.5

| Subetapa | Suite / Regresión a ejecutar | Enfoque verificado |
|---|---|---|
| **D.2** | `agents/pruebas_fase0753_a_local.cjs` | Instalación pasiva de `20261219000001` (`fase073_control.habilitada=false`), evaluador legado `FASE-02.1` idéntico, `6` RPC nuevas en `55000`/`42501`, protección de `fase073_control`, activación autorizada, contadores independientes `120/60`, concurrencia, reserva abierta protegida (`p(6)`/`p(7)`), compatibilidad APK previa y desactivación segura (`true → false`). |
| **D.3** | `agents/pruebas_fase0753_b_local.cjs` | Instalación pasiva de `20261219000002` tras `000001` (`org03_control.habilitada=false`, independencia de `fase073_control`), lote histórico `5 lb` (`confirmada=NULL`, `activa=false`), bloqueo `55000`/`42501` de `5` RPC, convivencia con `agro_impedir_venta_organica()`, activación, conciliación explícita (`3.25 lb` y `0`), carreras concurrentes y desactivación/reactivación segura. |
| **D.4** | `agents/pruebas_fase0753_c_local.cjs` | Instalación conjunta `000001 → 000002 → 000003`, solicitudes históricas comerciales, `chat03_tarjetas_solicitud` con `security_invoker=true` y `13` columnas retrocompatibles, consultas orgánicas con `ORG-03` apagado/encendido, retiro concurrente, separación de ciclos (`0 → 2`), conversaciones aceptadas y mixtas, bloqueo `neg01_contexto`/`comp01_operar`/inventario, e independencia respecto a `FASE-07.3`. |
| **D.5** | Regresiones base existentes:<br>• `agents/pruebas_hab021_local.cjs`<br>• `agents/pruebas_fase021_local.cjs`<br>• `agents/pruebas_fase023_local.cjs`<br>• `agents/pruebas_fase024_local.cjs`<br>• `agents/pruebas_fase025_local.cjs` | No regresión en `HAB-02.1`, motor base, propuestas/aplazamientos, programación simulada y bandeja/push de `FASE-02.5` (y verificación final conjunta de estado comercial intacto). |

---

## 5. Comandos PowerShell listos para ejecución manual en el host

Ejecutar desde `c:\Users\saqui\Desktop\Proyecto_agro+`:

- **Validación D.2 + D.3 + D.4 (las tres migraciones definitivas en una única instancia temporal en puerto `57492`):**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File 'Agro\agents\ejecutar_validacion_pg17_local.ps1' -Puerto 57492
```

- **Ejecución individual por subetapa (si prefieres correr una a una):**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File 'Agro\agents\ejecutar_validacion_pg17_local.ps1' -Puerto 57492 -Suites 'agents/pruebas_fase0753_a_local.cjs'
powershell -NoProfile -ExecutionPolicy Bypass -File 'Agro\agents\ejecutar_validacion_pg17_local.ps1' -Puerto 57492 -Suites 'agents/pruebas_fase0753_b_local.cjs'
powershell -NoProfile -ExecutionPolicy Bypass -File 'Agro\agents\ejecutar_validacion_pg17_local.ps1' -Puerto 57492 -Suites 'agents/pruebas_fase0753_c_local.cjs'
```

- **Validación D.5 (regresiones base en instancia temporal separada):**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File 'Agro\agents\ejecutar_validacion_pg17_local.ps1' -Puerto 57493 -Suites 'agents/pruebas_hab021_local.cjs','agents/pruebas_fase021_local.cjs','agents/pruebas_fase023_local.cjs','agents/pruebas_fase024_local.cjs','agents/pruebas_fase025_local.cjs'
```
