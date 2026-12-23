<#
.SYNOPSIS
Ejecuta suites locales de Agro+ contra una instancia temporal aislada de PostgreSQL 17.
Diseñado para Windows PowerShell 5.1 sin tocar la instancia habitual del puerto 5432.
#>
[CmdletBinding()]
param(
  [ValidateRange(1025, 65535)]
  [int]$Puerto = 57492,

  [ValidatePattern('^[a-z_][a-z_0-9]*$')]
  [string]$Rol = 'agro_local_val',

  [string]$PgBin = 'C:\Program Files\PostgreSQL\17\bin',

  [string[]]$Suites = @(
    'agents/pruebas_fase0753_a_local.cjs',
    'agents/pruebas_fase0753_b_local.cjs',
    'agents/pruebas_fase0753_c_local.cjs'
  ),

  [ValidateRange(15, 600)]
  [int]$TimeoutSegundosPorSuite = 120
)

$ErrorActionPreference = 'Stop'

# Protección estricta: jamás operar sobre el puerto habitual 5432.
if ($Puerto -eq 5432) {
  throw 'El puerto 5432 pertenece a la instancia habitual y está prohibido en este script.'
}

# Verificar ejecutables requeridos de PostgreSQL 17 y Node.js.
$initdb = Join-Path $PgBin 'initdb.exe'
$pgctl = Join-Path $PgBin 'pg_ctl.exe'
$pgisready = Join-Path $PgBin 'pg_isready.exe'
$psql = Join-Path $PgBin 'psql.exe'
foreach ($bin in @($initdb, $pgctl, $pgisready, $psql)) {
  if (-not (Test-Path -LiteralPath $bin)) {
    throw "No se encontró el ejecutable requerido: $bin"
  }
}

$nodeCmd = Get-Command node -ErrorAction Stop
$nodeExe = $nodeCmd.Source

# Comprobar que el puerto elegido esté libre antes de iniciar el clúster temporal.
$enUso = Get-NetTCPConnection -State Listen -LocalPort $Puerto -ErrorAction SilentlyContinue
if ($enUso) {
  throw "El puerto $Puerto ya está en uso. Elige otro puerto libre (p. ej. 57493)."
}

# Localizar la raíz de Agro (carpeta padre de agents/).
$agroDir = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath (Join-Path $agroDir 'supabase\migrations'))) {
  throw "No se encontró Agro\supabase\migrations desde $agroDir"
}

$sello = Get-Date -Format 'yyyyMMdd_HHmmss'
$uidCorto = [guid]::NewGuid().ToString('N').Substring(0, 6)
$pgData = Join-Path $env:TEMP "agro_pg17_tmp_${sello}_${uidCorto}"
$logDir = Join-Path $env:TEMP "agro_pg17_logs_${sello}_${uidCorto}"
New-Item -ItemType Directory -Path $logDir -Force | Out-Null

$pgLog = Join-Path $logDir 'postgresql.log'
$ctlOut = Join-Path $logDir 'pg_ctl_stdout.log'
$ctlErr = Join-Path $logDir 'pg_ctl_stderr.log'
$iniciado = $false

function Format-ArgumentoWindows {
  param([string]$Valor)
  if ($null -eq $Valor -or $Valor -eq '') { return '""' }
  if ($Valor -notmatch '[\s"]') { return $Valor }
  $escapado = $Valor -replace '(\\*)"', '$1$1\"'
  $escapado = $escapado -replace '(\\+)$', '$1$1'
  return '"' + $escapado + '"'
}

function Invoke-ConLimite {
  param(
    [string]$ArchivoExe,
    [string[]]$Argumentos,
    [string]$DirectorioTrabajo,
    [int]$TimeoutSeg,
    [string]$RutaOut,
    [string]$RutaErr
  )
  # Se usa ProcessStartInfo directamente porque Start-Process -PassThru en PS 5.1 puede devolver ExitCode nulo.
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $ArchivoExe
  $psi.Arguments = (($Argumentos | ForEach-Object { Format-ArgumentoWindows $_ }) -join ' ')
  $psi.WorkingDirectory = $DirectorioTrabajo
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true

  $p = $null
  $fsOut = $null
  $fsErr = $null
  try {
    $p = [System.Diagnostics.Process]::Start($psi)
    # Cerrar stdin de inmediato evita bloqueos en procesos que esperen entrada estándar.
    $p.StandardInput.Close()
    $fsOut = [System.IO.File]::Create($RutaOut)
    $fsErr = [System.IO.File]::Create($RutaErr)
    $tOut = $p.StandardOutput.BaseStream.CopyToAsync($fsOut)
    $tErr = $p.StandardError.BaseStream.CopyToAsync($fsErr)

    $termino = $p.WaitForExit($TimeoutSeg * 1000)
    if (-not $termino) {
      # Termina todo el árbol hijo (p. ej. node + psql) si excede el tiempo límite.
      & taskkill.exe /T /F /PID $p.Id 2>$null | Out-Null
      throw "Tiempo límite agotado ($TimeoutSeg s) ejecutando: $ArchivoExe $($psi.Arguments)"
    }

    # Espera sin parámetros asegura que .NET consolide HasExited y ExitCode antes de leerlos.
    $p.WaitForExit()
    [System.Threading.Tasks.Task]::WaitAll(@($tOut, $tErr), 2000) | Out-Null

    if (-not $p.HasExited -or $null -eq $p.ExitCode) {
      throw "No se obtuvo un código de salida válido tras finalizar: $ArchivoExe"
    }
    return [int]$p.ExitCode
  }
  finally {
    if ($null -ne $fsOut) { $fsOut.Dispose() }
    if ($null -ne $fsErr) { $fsErr.Dispose() }
    if ($null -ne $p) { $p.Dispose() }
  }
}

try {
  Write-Host "[1/4] Inicializando clúster temporal PostgreSQL 17 en $pgData (puerto $Puerto)..."
  $initOut = Join-Path $logDir 'initdb_stdout.log'
  $initErr = Join-Path $logDir 'initdb_stderr.log'
  $rcInit = Invoke-ConLimite -ArchivoExe $initdb -Argumentos @('-D', $pgData, '-U', $Rol, '--encoding=UTF8', '--locale=C', '-A', 'trust') `
    -DirectorioTrabajo $agroDir -TimeoutSeg 45 -RutaOut $initOut -RutaErr $initErr
  if ($rcInit -ne 0) {
    throw "initdb falló con código $rcInit. Revisar $initErr"
  }

  # wal_level=logical es obligatorio para las publicaciones supabase_realtime en los arneses.
  $conf = @"

listen_addresses = '127.0.0.1'
port = $Puerto
wal_level = logical
max_connections = 40
"@
  Add-Content -LiteralPath (Join-Path $pgData 'postgresql.conf') -Value $conf -Encoding ASCII

  Write-Host "[2/4] Iniciando instancia temporal sin heredar descriptores de consola..."
  $rcStart = Invoke-ConLimite -ArchivoExe $pgctl `
    -Argumentos @('-D', $pgData, '-l', $pgLog, '-w', '-t', '15', '-o', "-p$Puerto", 'start') `
    -DirectorioTrabajo $agroDir -TimeoutSeg 25 -RutaOut $ctlOut -RutaErr $ctlErr
  if ($rcStart -ne 0) {
    throw "pg_ctl start falló con código $rcStart. Revisar $pgLog y $ctlErr"
  }
  $iniciado = $true

  # Verificación explícita de disponibilidad mediante pg_isready con límite de intentos.
  $listo = $false
  $readyOut = Join-Path $logDir 'pg_isready_stdout.log'
  $readyErr = Join-Path $logDir 'pg_isready_stderr.log'
  for ($i = 1; $i -le 10; $i++) {
    $rcReady = Invoke-ConLimite -ArchivoExe $pgisready `
      -Argumentos @('-h', '127.0.0.1', '-p', "$Puerto", '-U', $Rol, '-t', '2') `
      -DirectorioTrabajo $agroDir -TimeoutSeg 5 -RutaOut $readyOut -RutaErr $readyErr
    if ($rcReady -eq 0) {
      $listo = $true
      break
    }
    Start-Sleep -Milliseconds 300
  }
  if (-not $listo) {
    throw "La instancia temporal en puerto $Puerto no respondió a pg_isready tras 10 intentos."
  }

  Write-Host "[3/4] Ejecutando $($Suites.Count) suite(s) de validación con límite de ${TimeoutSegundosPorSuite}s c/u..."
  $indice = 0
  foreach ($suite in $Suites) {
    $indice++
    $rutaSuite = Join-Path $agroDir $suite
    if (-not (Test-Path -LiteralPath $rutaSuite)) {
      throw "No existe la suite solicitada: $rutaSuite"
    }
    $nombreBase = [System.IO.Path]::GetFileNameWithoutExtension($suite)
    $suiteOut = Join-Path $logDir "${indice}_${nombreBase}_stdout.log"
    $suiteErr = Join-Path $logDir "${indice}_${nombreBase}_stderr.log"

    Write-Host "  -> Ejecutando $suite..."
    $rc = Invoke-ConLimite -ArchivoExe $nodeExe -Argumentos @($suite, $psql, "$Puerto", $Rol) `
      -DirectorioTrabajo $agroDir -TimeoutSeg $TimeoutSegundosPorSuite -RutaOut $suiteOut -RutaErr $suiteErr
    if ((Test-Path -LiteralPath $suiteOut) -and ((Get-Item -LiteralPath $suiteOut).Length -gt 0)) {
      Get-Content -LiteralPath $suiteOut -Encoding UTF8 | ForEach-Object { Write-Host "     $_" }
    }
    if ($rc -ne 0) {
      $errTxt = if (Test-Path -LiteralPath $suiteErr) { Get-Content -Raw -LiteralPath $suiteErr -Encoding UTF8 } else { '' }
      throw "Falló $suite (código $rc). Detalle en $suiteErr`n$errTxt"
    }
  }

  Write-Host "[4/4] Todas las suites finalizaron con éxito. Registros en: $logDir"
}
finally {
  # Detención segura y limpieza exclusiva del directorio temporal propio. Nunca toca 5432 ni carpetas ajenas.
  if ($iniciado -and (Test-Path -LiteralPath $pgData)) {
    try {
      $stopOut = Join-Path $logDir 'pg_ctl_stop_stdout.log'
      $stopErr = Join-Path $logDir 'pg_ctl_stop_stderr.log'
      Invoke-ConLimite -ArchivoExe $pgctl -Argumentos @('-D', $pgData, '-m', 'immediate', '-t', '10', 'stop') `
        -DirectorioTrabajo $agroDir -TimeoutSeg 15 -RutaOut $stopOut -RutaErr $stopErr | Out-Null
    } catch {
      Write-Warning "Aviso al detener instancia temporal: $_"
    }
  }
  if (Test-Path -LiteralPath $pgData) {
    Remove-Item -LiteralPath $pgData -Recurse -Force -ErrorAction SilentlyContinue
  }
}
