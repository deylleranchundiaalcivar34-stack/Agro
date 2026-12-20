# QA.3 usa exclusivamente PostgreSQL local y datos ficticios.
param([switch]$ValidarPreparacion,[switch]$ReanudarN01,[switch]$DiagnosticarBloqueos,[switch]$DiagnosticarErrorB1)
$ErrorActionPreference = 'Stop'
$nl = [Environment]::NewLine
$utf8 = New-Object Text.UTF8Encoding($false,$true)
$utf8Lectura = New-Object Text.UTF8Encoding($false,$false)
$windows1252 = [Text.Encoding]::GetEncoding(1252)
$bin = 'C:\Program Files\PostgreSQL\17\bin'
$base = 'agro_qa'
$conexion = '-h localhost -p 5432 -U postgres -w'
$dueno = 'SET SESSION AUTHORIZATION qa03_instalador; SET search_path = public, pg_catalog;'
$procesos = New-Object 'System.Collections.Generic.List[System.Diagnostics.Process]'
$grupos = [ordered]@{}
@('Destino y catálogo vacío','Esquema y dependencias','N-01 DDL, cierre y rollback',
'N-02 Apertura y escritura legada','N-03 Movimientos, venta externa y fase','N-04 Solicitud y agotamiento',
'N-05 UUID de inventario y recibo','N-06 Revisión comercial y venta','N-07 Control de roles',
'TRUNCATE','Respaldo y restauración') | ForEach-Object { $grupos[$_] = 'OMITIDA' }

# La variable de libpq existe solo en el entorno de cada proceso PostgreSQL.
function Iniciar($programa,$argumentos,[string]$etiqueta='') {
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = Join-Path $bin "$programa.exe"
    $info.Arguments = $argumentos
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    # Los marcadores de stdout requieren un lector de líneas. stderr se recoge como bytes.
    $info.StandardOutputEncoding = $utf8Lectura
    $info.StandardErrorEncoding = $utf8Lectura
    if ($null -ne $info.PSObject.Properties['StandardInputEncoding']) {
        $info.StandardInputEncoding = $utf8
    }
    foreach ($n in @($info.EnvironmentVariables.Keys)) {
        if ($n -like 'PG*') { $info.EnvironmentVariables.Remove($n) }
    }
    $info.EnvironmentVariables['PGCLIENTENCODING'] = 'UTF8'
    $info.EnvironmentVariables['PGCONNECT_TIMEOUT'] = '5'
    $info.EnvironmentVariables['PGPASSFILE'] = 'NUL'
    if ($etiqueta) { $info.EnvironmentVariables['PGAPPNAME'] = $etiqueta }
    $info.EnvironmentVariables['PGOPTIONS'] = '-c statement_timeout=25000 -c lock_timeout=12000 -c idle_in_transaction_session_timeout=30000'
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secreto)
    try {
        $info.EnvironmentVariables['PGPASSWORD'] = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
        $p = [Diagnostics.Process]::Start($info)
        $procesos.Add($p)
    } finally {
        $info.EnvironmentVariables.Remove('PGPASSWORD')
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    }
    $p
}
# La escritura puede quedar pendiente mientras psql espera un bloqueo SQL.
function Iniciar-Envio($p,[string]$sql) {
    $bytes = $utf8.GetBytes($sql + $nl)
    return ,($p.StandardInput.BaseStream.WriteAsync($bytes,0,$bytes.Length))
}
function Completar-Envio($p,$envio,[switch]$Cerrar,[switch]$Vaciado) {
    try {
        if (!$envio.Wait(30000)) {
            if (!$p.HasExited) { $p.Kill(); $p.WaitForExit() }
            throw 'La entrada de psql superó 30 segundos.'
        }
        # WriteAsync puede terminar con bytes todavía en el búfer de FileStream.
        if (!$Vaciado -and !$p.StandardInput.BaseStream.FlushAsync().Wait(10000)) {
            if (!$p.HasExited) { $p.Kill(); $p.WaitForExit() }
            throw 'El vaciado de la entrada de psql superó 10 segundos.'
        }
        if ($Cerrar) { $p.StandardInput.BaseStream.Close() }
        return ''
    } catch {
        if ($Cerrar) { $p.StandardInput.BaseStream.Dispose() }
        return $_.Exception.GetBaseException().Message
    }
}
# Lee en paralelo sin decodificar durante el drenaje de la canalización.
function Leer-Bytes($lector) {
    $buffer = New-Object IO.MemoryStream
    [pscustomobject]@{ Buffer=$buffer; Tarea=$lector.BaseStream.CopyToAsync($buffer); Texto=$null }
}
function Obtener-Texto($captura,[string]$canal) {
    if ($captura -is [Threading.Tasks.Task]) { return $captura.GetAwaiter().GetResult() }
    if ($null -ne $captura.Texto) { return $captura.Texto }
    $null = $captura.Tarea.GetAwaiter().GetResult()
    $bytes = $captura.Buffer.ToArray()
    $captura.Buffer.Dispose()
    try { $captura.Texto = $utf8.GetString($bytes) }
    catch [Text.DecoderFallbackException] {
        Write-Host "  ${canal}: bytes incompatibles con UTF-8; lectura alternativa Windows-1252."
        $captura.Texto = $windows1252.GetString($bytes)
    }
    return $captura.Texto
}
function Recoger($p,$o,$e,[string]$codigo='', [string]$sesion='SQL', [string]$errorEntrada='') {
    $agotado = !$p.WaitForExit(35000)
    if ($agotado) { $p.Kill(); $p.WaitForExit() }
    $errorPg = Obtener-Texto $e "$sesion stderr"
    $salidaPg = Obtener-Texto $o "$sesion stdout"
    $codigoPg = [regex]::Match($errorPg, '(?m)(?:ERROR|FATAL):\s+([0-9A-Z]{5}):').Groups[1].Value
    $detalle = "$sesion (PID $($p.Id), salida $($p.ExitCode), SQLSTATE $codigoPg). stdout: $salidaPg stderr: $errorPg entrada: $errorEntrada"
    if ($agotado) { throw "Tiempo de proceso agotado. $detalle" }
    if ($codigo) {
        if ($p.ExitCode -ne 3 -or $codigoPg -ne $codigo) {
            throw "Se esperaba SQLSTATE $codigo. $detalle"
        }
        Write-Host "  $sesion (PID $($p.Id)): salida $($p.ExitCode), SQLSTATE $codigoPg. $($errorPg.Trim())"
    } elseif ($p.ExitCode -ne 0 -or $errorEntrada) { throw $detalle }
    $salidaPg
}
function Sesion([string]$db=$base,[string]$etiqueta='') {
    if ($db -ne $base -and $db -notmatch '\Aagro_qa_restore_[a-f0-9]{12}\z') { throw 'Base fuera de alcance.' }
    Iniciar psql "$conexion -d $db -X -qAt -v ON_ERROR_STOP=1 -f -" $etiqueta
}
$guardia = @'
DO $qa$ BEGIN
 IF current_database()<>'__BASE__' OR session_user<>'postgres'
 OR inet_server_addr() IS NULL OR inet_server_addr() NOT IN ('127.0.0.1'::inet,'::1'::inet)
 OR inet_server_port() IS DISTINCT FROM 5432
 OR current_setting('server_version_num')::int/10000<>17
 OR current_setting('server_encoding')<>'UTF8' OR current_setting('client_encoding')<>'UTF8'
 OR NOT EXISTS(SELECT FROM pg_roles WHERE rolname=session_user AND rolsuper)
 THEN RAISE EXCEPTION 'Destino, versión, codificación o instalador incompatibles'; END IF;
END $qa$;
'@
function SQL([string]$texto,[string]$codigo='',[string]$db=$base) {
    $p = Sesion $db
    $o = Leer-Bytes $p.StandardOutput
    $e = Leer-Bytes $p.StandardError
    $envio = Iniciar-Envio $p ('\set VERBOSITY verbose' + $nl + $guardia.Replace('__BASE__',$db) + $nl + $texto)
    $entrada = Completar-Envio $p $envio -Cerrar
    Recoger $p $o $e $codigo 'SQL' $entrada
}
function Afirmar($condicion,$mensaje) {
    $null = SQL ('DO $qa$ BEGIN IF ('+$condicion+") IS DISTINCT FROM true THEN RAISE EXCEPTION '$mensaje'; END IF; END "+'$qa$;')
}
function Probar($nombre,[scriptblock]$accion,[switch]$Requisito) {
    Write-Host "Ejecutando $nombre"
    try { & $accion; $grupos[$nombre]='APROBADA' }
    catch {
        $grupos[$nombre]='FALLIDA'
        Write-Host $_.Exception.Message
        if ($Requisito) { throw }
    }
}

# Recupera el fixture y las tres funciones históricas desde el arnés sin cargar PGlite.
function Preparar-Lotes {
    $adaptador = @'
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const local = require('node:module').createRequire(path.resolve('test/inventory_base_pglite.cjs'));
const fixture = {exports:{}};
const ruta = path.resolve('test/inventory_base_pglite.cjs');
vm.runInNewContext(fs.readFileSync(ruta,'utf8')+'\nmodule.exports.fases=testCommercialPhases;',
 {module:fixture, require:n=>n==='@electric-sql/pglite'?{}:local(n),__dirname:path.dirname(ruta),process:{argv:[]}});
const {generarLote,seccionesLote,cierreB1,cierreC,tablasTruncate}=require('./agents/lotes_despliegue_qa_03.cjs');
(async()=>{
 const dependencias=[], fases=[];
 await fixture.exports.prepareNegotiationFixture({exec:s=>dependencias.push(s)});
 const fin=Symbol();
 try {
   await fixture.exports.fases({exec:s=>{if(s.includes('Fases superadas')) throw fin; fases.push(s);}});
   throw Error('Cambio inesperado del arnes de fases');
 } catch(e){if(e!==fin) throw e;}
 const origen=fs.readFileSync('supabase/migrations/20261112_product_organic_utilization.sql','utf8');
 const guardia=origen.match(/CREATE FUNCTION public\.agro_impedir_venta_organica\(\)[\s\S]+?FOR EACH ROW EXECUTE FUNCTION public\.agro_impedir_venta_organica\(\);/);
 if(!guardia) throw Error('No se encontro la guardia organica historica');
 fases.push(guardia[0]);
 const partes=seccionesLote('c').secciones;
 const indice=partes.findIndex(s=>s.includes('Hay una sobrecarga comercial sin revisar.'));
 if(indice<0) throw Error('C5 ausente');
 const fallo=[...partes];
 fallo.splice(indice,0,'CREATE FUNCTION public.agro_aceptar_propuesta(uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT NULL::jsonb $$;');
 const datos={esquema:fixture.exports.esquema,dependencias,fases,cierreB1,cierreC,tablasTruncate,
  cSinLimites:partes.join('\n'), falloC:['BEGIN;','SET LOCAL search_path=pg_catalog, pg_temp;',...fallo,'COMMIT;'].join('\n')};
 for(const n of ['b1','b2','b3','c','truncate']) datos[n]=generarLote(n,true);
 process.stdout.write(JSON.stringify(datos).replace(/[\u007f-\uffff]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
})().catch(e=>{console.error(e);process.exitCode=1;});
'@
    $json = $adaptador | & node -
    if ($LASTEXITCODE -ne 0) { throw 'Falló la preparación de los lotes.' }
    ConvertFrom-Json -InputObject ($json -join $nl)
}
$vacio = @'
SELECT pg_advisory_xact_lock(836301732);
DO $qa$ BEGIN
 IF EXISTS(SELECT FROM pg_namespace WHERE nspname NOT IN ('public','pg_catalog','information_schema','pg_toast'))
 OR EXISTS(SELECT FROM pg_depend WHERE refclassid='pg_namespace'::regclass AND refobjid='public'::regnamespace)
 OR EXISTS(SELECT FROM pg_extension WHERE extname<>'plpgsql') OR EXISTS(SELECT FROM pg_event_trigger)
 OR EXISTS(SELECT FROM pg_publication) OR EXISTS(SELECT FROM pg_foreign_server)
 OR EXISTS(SELECT FROM pg_largeobject_metadata) OR EXISTS(SELECT FROM pg_default_acl)
 OR EXISTS(SELECT FROM pg_subscription WHERE subdbid=(SELECT oid FROM pg_database WHERE datname=current_database()))
 OR EXISTS(SELECT FROM pg_roles WHERE rolname IN ('anon','authenticated','authenticator','service_role',
 'supabase_auth_admin','agro_direct_sale_executor','qa03_instalador','qa03_delegado'))
 THEN RAISE EXCEPTION 'Catálogo ocupado o colisión de roles globales'; END IF;
END $qa$;
'@
# Solo se reanuda el fixture confirmado antes de B1. Un estado parcial requiere revisión.
$reanudar = @'
BEGIN READ ONLY;
SELECT 'Esquemas',string_agg(nspname,', ' ORDER BY nspname) FROM pg_namespace
 WHERE nspname NOT IN ('pg_catalog','information_schema','pg_toast');
SELECT 'Tablas',string_agg(schemaname||'.'||tablename,', ' ORDER BY schemaname,tablename)
 FROM pg_tables WHERE schemaname IN ('public','private','auth','agro_direct_sale_private');
SELECT 'Roles',string_agg(rolname,', ' ORDER BY rolname) FROM pg_roles
 WHERE rolname IN ('anon','authenticated','service_role','agro_direct_sale_executor','qa03_instalador','qa03_delegado');
SELECT 'Otras sesiones',pid,application_name,state,xact_start FROM pg_stat_activity
 WHERE datname=current_database() AND pid<>pg_backend_pid();
SELECT 'Transacciones preparadas',gid,owner FROM pg_prepared_xacts WHERE database=current_database();
DO $qa$
BEGIN
 IF EXISTS(SELECT FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid())
 OR EXISTS(SELECT FROM pg_prepared_xacts WHERE database=current_database())
 THEN RAISE EXCEPTION 'Hay sesiones ajenas o transacciones preparadas en agro_qa'; END IF;
 IF (SELECT count(*) FROM pg_roles WHERE rolname IN ('anon','authenticated','service_role',
     'agro_direct_sale_executor','qa03_instalador','qa03_delegado') AND NOT (rolsuper OR rolcanlogin OR rolbypassrls))<>6
 OR NOT pg_has_role('qa03_instalador','authenticated','SET')
 OR pg_has_role('qa03_instalador','agro_direct_sale_executor','SET')
 OR pg_has_role('qa03_instalador','agro_direct_sale_executor','USAGE')
 OR EXISTS(SELECT FROM pg_auth_members WHERE roleid='qa03_delegado'::regrole)
 OR EXISTS(SELECT FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) a WHERE a.grantee='qa03_delegado'::regrole)
 THEN RAISE EXCEPTION 'Roles o permisos globales distintos del fixture'; END IF;
 IF EXISTS(SELECT FROM pg_namespace WHERE nspname NOT IN
   ('pg_catalog','information_schema','pg_toast','public','private','auth','agro_direct_sale_private'))
 OR EXISTS(SELECT FROM pg_event_trigger) OR EXISTS(SELECT FROM pg_publication)
 OR EXISTS(SELECT FROM pg_extension WHERE extname<>'plpgsql')
 OR EXISTS(SELECT FROM pg_subscription WHERE subdbid=(SELECT oid FROM pg_database WHERE datname=current_database()))
 THEN RAISE EXCEPTION 'Se encontraron esquemas o integraciones ajenas al fixture'; END IF;
 IF to_regclass('public.movimientos_inventario') IS NOT NULL
 OR to_regclass('private.agro_inventario_corte') IS NOT NULL
 OR to_regclass('private.ventas_externas') IS NOT NULL
 OR to_regclass('private.negociaciones_comerciales') IS NOT NULL
 OR EXISTS(SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname IN ('public','private','agro_direct_sale_private')
      AND (p.proname LIKE 'agro%inventario%' OR p.proname LIKE 'agro%negociacion%' OR p.proname LIKE 'agro%venta_externa%'))
 OR EXISTS(SELECT FROM pg_trigger WHERE tgrelid IN ('public.productos'::regclass,'public.solicitudes_contacto'::regclass)
       AND tgname LIKE 'agro_inventario_%')
 THEN RAISE EXCEPTION 'Hay objetos persistentes de B o C; se requiere revisar el catálogo antes de reintentar'; END IF;
 IF NOT EXISTS(SELECT FROM pg_constraint
    WHERE conrelid='public.productos'::regclass AND conname='productos_cantidad_disponible_positiva' AND convalidated)
 OR (SELECT count(*) FROM pg_class WHERE oid IN ('public.productos'::regclass,'public.solicitudes_contacto'::regclass,
    'public.chats_negociacion'::regclass) AND relowner='qa03_instalador'::regrole AND relrowsecurity)<>3
 OR (SELECT count(*) FROM pg_proc WHERE proname LIKE 'agro_pasar_a_%'
     AND proowner='agro_direct_sale_executor'::regrole)<>3
 OR NOT EXISTS(SELECT FROM pg_trigger WHERE tgrelid='public.solicitudes_contacto'::regclass AND tgname='qa03_aviso')
 OR NOT EXISTS(SELECT FROM pg_trigger WHERE tgrelid='public.productos'::regclass AND tgname='agro_impedir_venta_organica')
 OR (SELECT count(*) FROM public.fases_comercializacion)<>4
 OR (SELECT count(*) FROM public.usuarios)<>5
 OR EXISTS(SELECT FROM public.productos) OR EXISTS(SELECT FROM public.solicitudes_contacto)
 OR EXISTS(SELECT FROM public.chats_negociacion)
 THEN RAISE EXCEPTION 'El catálogo o los datos difieren del fixture anterior a B1'; END IF;
END $qa$;
SELECT 'Fixture previo a B1, sin cambios persistentes de B/C ni sesiones ajenas';
ROLLBACK;
'@
$extra = @'
CREATE ROLE qa03_instalador NOLOGIN NOSUPERUSER;
CREATE ROLE qa03_delegado NOLOGIN NOSUPERUSER;
GRANT authenticated,anon TO qa03_instalador WITH SET TRUE, INHERIT FALSE;
GRANT USAGE ON SCHEMA auth TO qa03_instalador;
GRANT USAGE,CREATE ON SCHEMA public,private,agro_direct_sale_private TO qa03_instalador;
GRANT EXECUTE ON FUNCTION
 public.agro_pasar_a_venta_directa(text,numeric,numeric,text,bigint,boolean),
 public.agro_pasar_a_canales_alternativos(text,numeric,numeric,text,bigint,boolean),
 public.agro_pasar_a_aprovechamiento_organico(text,bigint,boolean) TO qa03_instalador;
GRANT SELECT,REFERENCES ON public.usuarios TO qa03_instalador;
GRANT SELECT ON public.pedidos,public.detalles_pedido TO qa03_instalador;
ALTER TABLE public.solicitudes_contacto ADD COLUMN id_solicitud uuid DEFAULT gen_random_uuid() PRIMARY KEY,
 ADD FOREIGN KEY(id_producto) REFERENCES public.productos, ADD COLUMN id_comprador uuid REFERENCES public.usuarios,
 ALTER COLUMN id_producto SET NOT NULL, ALTER COLUMN cantidad_solicitada SET NOT NULL,
 ADD CHECK(cantidad_solicitada>0);
ALTER TABLE public.solicitudes_contacto ENABLE ROW LEVEL SECURITY;
GRANT INSERT ON public.solicitudes_contacto TO authenticated;
CREATE POLICY qa_solicitud_propia ON public.solicitudes_contacto FOR INSERT TO authenticated
 WITH CHECK (id_comprador=auth.uid() AND private.has_role('buyer'));
ALTER TABLE public.chats_negociacion ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.chats_negociacion TO authenticated;
CREATE POLICY qa_chat_participantes ON public.chats_negociacion FOR SELECT TO authenticated
 USING (id_comprador=auth.uid() OR EXISTS(SELECT FROM public.productos p
 WHERE p.id_producto=chats_negociacion.id_producto AND p.id_productor=auth.uid()));
CREATE TABLE private.qa03_avisos(id_solicitud uuid PRIMARY KEY REFERENCES public.solicitudes_contacto);
CREATE FUNCTION private.qa03_aviso() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$ BEGIN INSERT INTO private.qa03_avisos VALUES(NEW.id_solicitud); RETURN NEW; END $fn$;
REVOKE ALL ON FUNCTION private.qa03_aviso() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER qa03_aviso AFTER INSERT ON public.solicitudes_contacto
 FOR EACH ROW EXECUTE FUNCTION private.qa03_aviso();
ALTER TABLE public.historial_fases_producto ADD PRIMARY KEY(id_historial),
 ADD FOREIGN KEY(id_producto) REFERENCES public.productos,
 ADD FOREIGN KEY(id_fase_nueva) REFERENCES public.fases_comercializacion;
ALTER DEFAULT PRIVILEGES FOR ROLE qa03_instalador IN SCHEMA public
 GRANT ALL ON TABLES TO anon,authenticated,service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE qa03_instalador IN SCHEMA public
 GRANT EXECUTE ON FUNCTIONS TO anon,authenticated,service_role;
'@
$actor='10000000-0000-0000-0000-000000000001'
$vecino='10000000-0000-0000-0000-000000000002'
$comprador='10000000-0000-0000-0000-000000000004'
$tercero='10000000-0000-0000-0000-000000000005'
function Clave { [guid]::NewGuid().ToString() }
function Actor($id) { "SET request.jwt.claim.sub='$id';" }
function Producto([switch]$SinAbrir) {
    $id=Clave
    $abrir=if (!$SinAbrir) { "SELECT private.agro_inventario_abrir('$id','$actor','QA.3',gen_random_uuid());" }
    $null=SQL "$dueno BEGIN; INSERT INTO public.productos
     (id_producto,id_productor,id_fase_actual,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
     VALUES('$id','$actor',1,'kg',5,true,2); $abrir COMMIT;"
    $id
}
function Venta($id,$cantidad) {
    "$(Actor $actor) SELECT public.agro_registrar_venta_externa('$id',$cantidad,'kg','feria',gen_random_uuid());"
}
function Mover($id,$tipo,$cantidad,$clave=(Clave)) {
    "$(Actor $actor) SELECT private.agro_inventario_mover('$id','$tipo',$cantidad,'QA.3','$clave');"
}
function Saldo($id,$cantidad,$movs) {
    Afirmar "(SELECT cantidad_disponible=$cantidad FROM public.productos WHERE id_producto='$id')
     AND (SELECT count(*)=$movs FROM public.movimientos_inventario WHERE id_producto='$id')
     AND (SELECT saldo_posterior=$cantidad FROM public.movimientos_inventario WHERE id_producto='$id' ORDER BY id_movimiento DESC LIMIT 1)" 'Saldo y libro no concilian'
    Write-Host "  V comprobó saldo $cantidad y $movs movimientos."
}

# Espera estados observables del servidor con un límite, sin usar stdout como barrera de DDL.
function Esperar-Estado($p,[string]$consulta,[int]$milisegundos) {
    $reloj=[Diagnostics.Stopwatch]::StartNew()
    do {
        $estado=(SQL $consulta).Trim()
        if ($estado) { return $estado }
        if ($p.HasExited) { break }
        Start-Sleep -Milliseconds 80
    } while ($reloj.ElapsedMilliseconds -lt $milisegundos)
    return ''
}

function Mostrar-SesionFallida($p,$salida,$errores,[string]$etiqueta,[string]$parcial='') {
    if ($null -eq $p) { return }
    $estado=if ($p.HasExited) { "terminado, código $($p.ExitCode)" } else { 'en ejecución' }
    Write-Host "  $etiqueta, PID psql $($p.Id), proceso $estado."
    try {
        $actividad=(SQL "SELECT pid,state,wait_event_type,wait_event,xact_start,left(query,180)
          FROM pg_stat_activity WHERE datname=current_database() AND application_name='$etiqueta';").Trim()
        if (!$actividad) { $actividad='sin conexión registrada con esta etiqueta' }
        Write-Host "  PostgreSQL (PID|estado|tipo de espera|evento|transacción|sentencia): $actividad"
    } catch { Write-Host "  No se pudo consultar pg_stat_activity: $($_.Exception.Message)" }
    if (!$p.HasExited) { $p.Kill(); $p.WaitForExit() }
    Write-Host "  Código al recoger el proceso: $($p.ExitCode)."
    if ($parcial) { Write-Host "  stdout parcial: $parcial" }
    if ($null -ne $salida) { Write-Host "  stdout: $(Obtener-Texto $salida "$etiqueta stdout")" }
    if ($null -ne $errores) { Write-Host "  stderr: $(Obtener-Texto $errores "$etiqueta stderr")" }
}

# Las sesiones A y B tienen conexiones distintas. V observa bloqueos antes de liberar A.
function Carrera($nombre,$a,$b,[string]$codigo='', [switch]$RevertirA,[switch]$TimeoutB,[switch]$MismaRespuesta,[switch]$BloqueoB1,[switch]$SoloBloqueos) {
    Write-Host "  $nombre"
    $inicio='\set VERBOSITY verbose'+$nl+$guardia.Replace('__BASE__',$base)+$nl
    $tag=[guid]::NewGuid().ToString('N')
    $tagA="qa03_a_$tag"
    $tagB="qa03_b_$tag"
    $pa=Sesion $base $tagA
    $ea=Leer-Bytes $pa.StandardError
    $pb=$null
    $oa=$null
    $ob=$null
    $eb=$null
    $lectura=$null
    $respuestaA = New-Object 'System.Collections.Generic.List[string]'
    $bloqueoTabla=$BloqueoB1 -or $SoloBloqueos
    try {
        $marcador=if ($bloqueoTabla) { $oa=Leer-Bytes $pa.StandardOutput; '' } else { "SELECT 'QA_LISTA';" }
        $entradaA=Completar-Envio $pa (Iniciar-Envio $pa ($inicio+"$dueno BEGIN; $a"+$nl+$marcador))
        if ($entradaA) { throw "Entrada de A: $entradaA" }
        if ($bloqueoTabla) {
            $listo=Esperar-Estado $pa "SELECT a.pid,l.mode,l.granted FROM pg_stat_activity a
             JOIN pg_locks l ON l.pid=a.pid WHERE a.datname=current_database() AND a.application_name='$tagA'
             AND a.state='idle in transaction' AND l.relation='public.productos'::regclass
             AND l.mode='AccessShareLock' AND l.granted;" 8000
            if (!$listo) { throw 'V no observó a A con AccessShareLock concedido sobre public.productos.' }
            Write-Host "  V observó A (PID PostgreSQL|modo|concedido): $listo"
        } else {
            do {
                $lectura=$pa.StandardOutput.ReadLineAsync()
                if (!$lectura.Wait(10000)) { throw 'A no alcanzó la barrera.' }
                $linea=$lectura.Result
                if ($null -eq $linea) { throw 'A terminó antes de la barrera.' }
                if ($linea -ne 'QA_LISTA') { $respuestaA.Add($linea) }
            } until ($linea -eq 'QA_LISTA')
            $oa=$pa.StandardOutput.ReadToEndAsync()
        }
        $pb=Sesion $base $tagB
        $ob=Leer-Bytes $pb.StandardOutput
        $eb=Leer-Bytes $pb.StandardError
        $espera=if ($TimeoutB) { "SET LOCAL lock_timeout='5s';" }
        $cierreB=if ($TimeoutB) { 'ROLLBACK;' } elseif (!$SoloBloqueos) { 'COMMIT;' }
        $ajustesB=if ($BloqueoB1) {
            "SELECT 'B1 lock_timeout='||current_setting('lock_timeout')||'; statement_timeout='||current_setting('statement_timeout');"
        } else { '' }
        $inicioB=[Diagnostics.Stopwatch]::StartNew()
        $envioB=Iniciar-Envio $pb ($inicio+"$dueno BEGIN; $espera $ajustesB $b $cierreB")
        if (!$BloqueoB1) {
            $entradaB=Completar-Envio $pb $envioB
            if ($entradaB) { throw "Entrada de B: $entradaB" }
        }
        $filtro=if ($bloqueoTabla) {
            "AND l.relation='public.productos'::regclass AND l.mode='AccessExclusiveLock'
             AND EXISTS(SELECT FROM pg_locks x WHERE x.pid=a.pid AND x.relation=l.relation
                         AND x.granted AND x.mode='AccessShareLock')"
        } else { '' }
        $reloj=[Diagnostics.Stopwatch]::StartNew()
        $vaciadoB=$null
        do {
            if ($BloqueoB1 -and $envioB.IsCompleted -and !$envioB.IsFaulted -and $null -eq $vaciadoB) {
                $vaciadoB=$pb.StandardInput.BaseStream.FlushAsync()
            }
            $bloqueo=(SQL "SELECT a.pid,b.pid,b.wait_event_type,b.wait_event,l.locktype,l.mode,l.relation::regclass
              FROM pg_stat_activity a JOIN pg_stat_activity b ON a.pid=ANY(pg_blocking_pids(b.pid))
              JOIN pg_locks l ON l.pid=b.pid AND NOT l.granted
              WHERE a.application_name='$tagA' AND b.application_name='$tagB'
                AND a.datname=current_database() AND b.datname=current_database()
                AND b.wait_event_type='Lock' $filtro;").Trim()
            if ($bloqueo -or $pb.HasExited) { break }
            Start-Sleep -Milliseconds 40
        } while ($reloj.ElapsedMilliseconds -lt 4000)
        if (!$bloqueo) {
            if ($pb.HasExited) {
                if ($null -ne $vaciadoB) { $envioB=$vaciadoB }
                $entradaB=Completar-Envio $pb $envioB -Cerrar -Vaciado
                $null=Recoger $pb $ob $eb $codigo 'B antes de observar el bloqueo' $entradaB
            }
            throw 'V no observó que A bloqueara a B en la operación esperada.'
        }
        Write-Host "  V observó el bloqueo a los $($reloj.ElapsedMilliseconds) ms (A|B|tipo de espera|evento|tipo de bloqueo|modo|relación): $bloqueo"
        $bloqueoObservado=$inicioB.ElapsedMilliseconds
        if ($TimeoutB) {
            if ($null -ne $vaciadoB) { $envioB=$vaciadoB }
            $entradaB=Completar-Envio $pb $envioB -Cerrar -Vaciado:($null -ne $vaciadoB)
            $salidaB=Recoger $pb $ob $eb $codigo 'B' $entradaB
            if ($BloqueoB1) { Write-Host "  B finalizó a los $($inicioB.ElapsedMilliseconds) ms desde el envío. $salidaB" }
        }
        $limite=if ($RevertirA) { 'ROLLBACK;' } else { 'COMMIT;' }
        $entradaA=Completar-Envio $pa (Iniciar-Envio $pa $limite) -Cerrar
        if ($BloqueoB1) {
            Write-Host "  Envío de $limite a A completado $($inicioB.ElapsedMilliseconds - $bloqueoObservado) ms después de observar el bloqueo."
        }
        $null=Recoger $pa $oa $ea '' 'A al cerrar' $entradaA
        if ($SoloBloqueos) {
            $concedido=Esperar-Estado $pb "SELECT b.pid,l.mode,l.granted FROM pg_stat_activity b
              JOIN pg_locks l ON l.pid=b.pid WHERE b.datname=current_database() AND b.application_name='$tagB'
              AND b.state='idle in transaction' AND l.relation='public.productos'::regclass
              AND l.mode='AccessExclusiveLock' AND l.granted AND cardinality(pg_blocking_pids(b.pid))=0;" 8000
            if (!$concedido) { throw 'V no observó la concesión del bloqueo exclusivo a B después del ROLLBACK de A.' }
            Write-Host "  V observó B después del ROLLBACK de A (PID PostgreSQL|modo|concedido): $concedido"
            $entradaB=Completar-Envio $pb (Iniciar-Envio $pb 'ROLLBACK;') -Cerrar
            $null=Recoger $pb $ob $eb '' 'B al cerrar' $entradaB
        } elseif (!$TimeoutB) {
            $entradaB=Completar-Envio $pb $envioB -Cerrar -Vaciado
            $respuestaB=Recoger $pb $ob $eb $codigo 'B' $entradaB
            if ($MismaRespuesta -and (($respuestaA -join $nl) -cne $respuestaB.Trim())) {
                throw 'El reintento devolvió un recibo distinto.'
            }
        }
        $fin=if ($codigo) { "SQLSTATE $codigo" } elseif ($SoloBloqueos) { 'ROLLBACK' } else { 'COMMIT' }
        Write-Host "  A $limite B $fin."
    } catch {
        $fallo=$_
        Mostrar-SesionFallida $pa $oa $ea $tagA ($respuestaA -join $nl)
        if ($null -eq $oa) {
            if ($null -ne $lectura -and $lectura.Status -eq 'RanToCompletion' -and $null -ne $lectura.Result) {
                Write-Host "  Última línea de A: $($lectura.Result)"
            }
            Write-Host "  Resto de stdout de A: $($pa.StandardOutput.ReadToEnd())"
        }
        Mostrar-SesionFallida $pb $ob $eb $tagB
        throw $fallo
    } finally {
        foreach ($p in @($pa,$pb)) {
            if ($null -ne $p -and !$p.HasExited) { $p.Kill(); $p.WaitForExit() }
        }
        $finLimpieza=[Diagnostics.Stopwatch]::StartNew()
        do {
            $pendientes=(SQL "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database()
                AND application_name IN ('$tagA','$tagB');").Trim()
            if ($pendientes -eq '0') { break }
            Start-Sleep -Milliseconds 100
        } while ($finLimpieza.ElapsedMilliseconds -lt 3000)
        if ($pendientes -ne '0') { throw "Quedan $pendientes sesiones de la carrera $tag." }
    }
}
$foto=@'
SELECT md5(jsonb_build_array(
 (SELECT jsonb_agg(jsonb_build_array(n.nspname,c.relname,c.relacl,c.relowner,c.relrowsecurity) ORDER BY n.nspname,c.relname)
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private','agro_direct_sale_private')),
 (SELECT jsonb_agg(jsonb_build_array(pg_get_functiondef(p.oid),p.proacl,p.proowner) ORDER BY n.nspname,p.proname,pg_get_function_identity_arguments(p.oid))
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','private','agro_direct_sale_private')),
 (SELECT jsonb_agg(pg_get_constraintdef(oid) ORDER BY oid) FROM pg_constraint WHERE connamespace IN ('public'::regnamespace,'private'::regnamespace)),
 (SELECT count(*) FROM public.movimientos_inventario))::text);
'@

# Los grants transitorios para regresiones nunca se confirman.
function Regresiones($lotes) {
    $archivos=[ordered]@{
      'pruebas_inventario_etapa_02_2_2.sql'='superadas'
      'pruebas_inventario_etapa_02_3.sql'='Historial superado'
      'pruebas_inventario_etapa_02_4.sql'='Recibos superados'
      'pruebas_inventario_etapa_02_2_4.sql'='Fases superadas'
      'pruebas_integracion_hibrida_etapa_03_3_5.sql'='superada'
    }
    foreach ($archivo in $archivos.Keys) {
        $texto=[IO.File]::ReadAllText((Join-Path $PSScriptRoot $archivo),$utf8)
        if ($texto.TrimEnd() -notmatch 'ROLLBACK;\z') { throw "Regresión sin ROLLBACK: $archivo" }
        $grants='GRANT EXECUTE ON FUNCTION '+($lotes.cierreB1 -join ', ')+' TO authenticated;'
        if ($archivo -eq 'pruebas_inventario_etapa_02_3.sql') {
            # Esta matriz crea temporalmente el comprador que ya trae el fixture comercial.
            $grants+=" DELETE FROM public.usuarios WHERE id_usuario='$comprador';"
        }
        if ($archivo -like '*integracion*') {
            $grants+=' GRANT EXECUTE ON FUNCTION '+($lotes.cierreC -join ', ')+' TO authenticated;'
        }
        $patron=if ($archivo -like '*02_2_4*') { '(?m)^SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;' }
            else { '(?m)^BEGIN(?: ISOLATION LEVEL REPEATABLE READ)?;' }
        if ($texto -notmatch $patron) { throw "Sin transacción reconocida: $archivo" }
        $texto=[regex]::Replace($texto,$patron,'$0'+$nl+$grants)
        if (!(SQL ($dueno+$nl+$texto)).Contains($archivos[$archivo])) { throw "Sin resultado esperado: $archivo" }
        Write-Host "  $archivo completado con ROLLBACK."
    }
}
$piloto=@'
CREATE TABLE private.qa03_piloto(
 actor uuid REFERENCES public.usuarios, producto uuid REFERENCES public.productos,
 operacion text CHECK(operacion='perdida'), vence timestamptz NOT NULL,
 PRIMARY KEY(actor,producto,operacion));
ALTER TABLE private.qa03_piloto ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION public.qa03_piloto_perdida(uuid,numeric,uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE identidad uuid:=auth.uid();
BEGIN
 PERFORM FROM public.productos p WHERE p.id_producto=$1 AND p.id_productor=identidad FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Producto fuera del piloto' USING ERRCODE='42501'; END IF;
 PERFORM FROM private.qa03_piloto a WHERE a.actor=identidad AND a.producto=$1
 AND a.operacion='perdida' AND a.vence>clock_timestamp() FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Operación fuera del piloto' USING ERRCODE='42501'; END IF;
 RETURN (private.agro_inventario_mover($1,'perdida',$2,'Piloto QA.3',$3)).id_movimiento;
END
$fn$;
REVOKE ALL ON TABLE private.qa03_piloto FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.qa03_piloto_perdida(uuid,numeric,uuid) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.qa03_piloto_perdida(uuid,numeric,uuid) TO authenticated;
'@
function Utilidad($programa,$argsPg) {
    $p=Iniciar $programa $argsPg
    $p.StandardInput.BaseStream.Close()
    Recoger $p (Leer-Bytes $p.StandardOutput) (Leer-Bytes $p.StandardError)
}
function Restaurar {
    $db='agro_qa_restore_'+[guid]::NewGuid().ToString('N').Substring(0,12)
    $archivo=Join-Path ([IO.Path]::GetTempPath()) "$db.dump"
    $roles="SELECT rolname,rolsuper,rolcanlogin,rolbypassrls FROM pg_roles WHERE rolname IN
     ('anon','authenticated','service_role','agro_direct_sale_executor','qa03_instalador','qa03_delegado') ORDER BY rolname;
     SELECT pg_has_role('qa03_instalador','authenticated','SET'),pg_has_role('qa03_instalador','agro_direct_sale_executor','SET');"
    $antes=SQL $roles
    if ($antes.Trim().Split([char]10).Count -ne 7) { throw 'Inventario global incompleto.' }
    $null=Utilidad pg_dump "$conexion -d $base -Fc -f ""$archivo"""
    if ((Utilidad pg_restore "--list ""$archivo""") -notmatch 'TABLE DATA public movimientos_inventario') { throw 'No se encontró el libro en el respaldo.' }
    if ($ReanudarN01) {
        Write-Host "  Respaldo de agro_qa generado y listado: $archivo. Restauración omitida por el alcance de la reanudación."
        return
    }
    $null=SQL "CREATE DATABASE $db WITH TEMPLATE template0 ENCODING 'UTF8';"
    $null=SQL 'SELECT 1;' '' $db
    $null=Utilidad pg_restore "$conexion -d $db --exit-on-error --single-transaction ""$archivo"""
    $origen=Utilidad pg_dump "$conexion -d $base --quote-all-identifiers"
    $copia=Utilidad pg_dump "$conexion -d $db --quote-all-identifiers"
    $marcas='(?m)^\\(?:un)?restrict [^\r\n]*\r?\n'
    if ($antes -cne (SQL $roles '' $db) -or ($origen -creplace $marcas,'') -cne ($copia -creplace $marcas,'')) {
        throw "Catálogo o datos distintos en $db. Respaldo: $archivo"
    }
    Write-Host "  Base restaurada $db. Archivo local $archivo."
}

Push-Location (Split-Path $PSScriptRoot -Parent)
$secreto=$null
$detenida=$false
try {
    if ($DiagnosticarBloqueos) {
        $secreto=Read-Host 'Contraseña local de postgres para agro_qa' -AsSecureString
        # Solo catálogos y bloqueos transaccionales. No prepara ni ejecuta migraciones.
        $null=SQL $reanudar
        $compartido='LOCK TABLE public.productos IN ACCESS SHARE MODE;'
        $exclusivo='LOCK TABLE public.productos IN ACCESS EXCLUSIVE MODE;'
        Carrera 'Diagnóstico mínimo de bloqueo sobre public.productos' $compartido $exclusivo -RevertirA -SoloBloqueos
        Write-Host 'APROBADA: prueba mínima de sincronización y limpieza de sesiones.'
        return
    }
    $lotes=Preparar-Lotes
    if ($ValidarPreparacion) { Write-Host 'Lotes preparados sin conexión.'; return }
    $secreto=Read-Host 'Contraseña local de postgres para agro_qa' -AsSecureString
    if ($DiagnosticarErrorB1) {
        $null=SQL $reanudar
        try {
            $prueba=@'
BEGIN READ ONLY;
DO $qa$ BEGIN
 RAISE EXCEPTION 'Diagnóstico QA.3: verificación de codificación, Ñ y Ó' USING ERRCODE='P0001';
END $qa$;
ROLLBACK;
'@
            $null=SQL $prueba 'P0001'
            $b1=$lotes.b1 -replace '(?m)^BEGIN;\r?\n','' -replace '(?ms)^COMMIT;.*\z',''
            Carrera 'Diagnóstico del error original de B1 bajo bloqueo' 'LOCK TABLE public.productos IN ACCESS SHARE MODE;' $b1 '55P03' -TimeoutB -RevertirA -BloqueoB1
        } finally {
            # Revisa el catálogo aun si B devuelve un SQLSTATE inesperado.
            Write-Host ((SQL $reanudar).Trim())
        }
        Write-Host 'Diagnóstico de captura completado. N-01 completo queda pendiente.'
        return
    }
    if ($ReanudarN01) {
        Write-Host 'Inspección de reanudación en agro_qa'
        Write-Host ((SQL $reanudar).Trim())
        $grupos['Destino y catálogo vacío']='APROBADA (ejecución anterior)'
        $grupos['Esquema y dependencias']='APROBADA (ejecución anterior)'
    } else {
        Probar 'Destino y catálogo vacío' {
            Write-Host ((SQL "BEGIN READ ONLY; $vacio SELECT current_database(),inet_server_addr(),inet_server_port(),version(); ROLLBACK;").Trim())
        } -Requisito
        Probar 'Esquema y dependencias' {
            $existentes=@('productos','usuarios','fases_comercializacion','solicitudes_contacto','historial_fases_producto',
             'chats_negociacion','mensajes','pedidos','detalles_pedido') | ForEach-Object { "public.$_" }
            $restantes=foreach ($tabla in $lotes.tablasTruncate) {
                if ($tabla -notin $existentes) { "CREATE TABLE $tabla(id uuid PRIMARY KEY);" }
            }
            $propiedad=foreach ($tabla in $lotes.tablasTruncate) { "ALTER TABLE $tabla OWNER TO qa03_instalador;" }
            $tablas=$lotes.tablasTruncate -join ','
            $fixture=@($lotes.esquema)+$lotes.dependencias+$lotes.fases+@($extra)+$restantes+$propiedad
            $null=SQL ("BEGIN; $vacio"+($fixture -join $nl)+" GRANT SELECT,TRUNCATE ON $tablas TO anon,authenticated,service_role; COMMIT;")
            Afirmar "(SELECT count(*)=4 FROM public.fases_comercializacion) AND
             (SELECT count(*)=3 FROM pg_proc WHERE proname LIKE 'agro_pasar_a_%' AND proowner='agro_direct_sale_executor'::regrole)" 'Fixture incompleto'
            Write-Host '  Auth y avisos simulados. Las tablas periféricas de TRUNCATE son mínimas.'
        } -Requisito
    }
    Probar 'N-01 DDL, cierre y rollback' {
        $b1=$lotes.b1 -replace '(?m)^BEGIN;\r?\n','' -replace '(?ms)^COMMIT;.*\z',''
        Carrera 'B1 espera un bloqueo de productos' 'LOCK TABLE public.productos IN ACCESS SHARE MODE;' $b1 '55P03' -TimeoutB -RevertirA -BloqueoB1
        $null=SQL $reanudar
        $grantIndirecto=@'
GRANT qa03_delegado TO authenticated WITH SET TRUE, INHERIT TRUE;
ALTER DEFAULT PRIVILEGES FOR ROLE qa03_instalador IN SCHEMA public
 GRANT EXECUTE ON FUNCTIONS TO qa03_delegado;
'@
        $null=SQL $grantIndirecto
        try {
            $null=SQL ($dueno+$nl+$lotes.b1) '42501'
            Afirmar "to_regclass('public.movimientos_inventario') IS NULL" 'B1 dejó objetos tras el rechazo de ACL'
        } finally {
            $null=SQL 'ALTER DEFAULT PRIVILEGES FOR ROLE qa03_instalador IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM qa03_delegado; REVOKE qa03_delegado FROM authenticated;'
        }
        foreach ($n in @('b1','b2','b3')) { $null=SQL ($dueno+$nl+$lotes.$n); Write-Host "  $n confirmado." }
        $antes=SQL $foto
        $null=SQL ($dueno+$nl+$lotes.falloC) '42501'
        if ($antes -cne (SQL $foto)) { throw 'El fallo de C alteró el catálogo.' }
        # V inspecciona el catálogo mientras A mantiene C sin confirmar.
        $p=Sesion
        try {
            $err=Leer-Bytes $p.StandardError
            $entrada=Completar-Envio $p (Iniciar-Envio $p ('\set VERBOSITY verbose'+$nl+$guardia.Replace('__BASE__',$base)+$nl+$dueno+$nl+'BEGIN; SET LOCAL search_path=pg_catalog,pg_temp;'+$nl+$lotes.cSinLimites+$nl+"SELECT 'QA_CERRADO';"))
            if ($entrada) { $null=Recoger $p ($p.StandardOutput.ReadToEndAsync()) $err '' 'C antes de la barrera' $entrada }
            $linea=$p.StandardOutput.ReadLineAsync()
            if (!$linea.Wait(30000) -or $linea.Result -ne 'QA_CERRADO') {
                if ($linea.IsCompleted -and $null -eq $linea.Result) { $null=Recoger $p ($p.StandardOutput.ReadToEndAsync()) $err '' 'C antes de la barrera' }
                throw 'C no llegó al cierre en A.'
            }
            if ($antes -cne (SQL $foto)) { throw 'V vio cambios de C sin COMMIT.' }
            $out=$p.StandardOutput.ReadToEndAsync()
            $entrada=Completar-Envio $p (Iniciar-Envio $p 'COMMIT;') -Cerrar
            $null=Recoger $p $out $err '' 'C al cerrar' $entrada
        } finally { if (!$p.HasExited) { $p.Kill(); $p.WaitForExit() } }
        Afirmar "to_regclass('private.eventos_negociacion') IS NOT NULL" 'C no quedó confirmado'
        Regresiones $lotes
    } -Requisito
    Probar 'N-02 Apertura y escritura legada' {
        foreach ($orden in @('apertura','patch','snapshot')) {
            $id=Producto -SinAbrir
            $apertura="SELECT private.agro_inventario_abrir('$id','$actor','QA.3',gen_random_uuid());"
            $patch="$(Actor $actor) SET LOCAL ROLE authenticated; UPDATE public.productos SET cantidad_disponible=4 WHERE id_producto='$id';"
            switch ($orden) {
                apertura { Carrera 'A abre; B intenta PATCH de 5 a 4' $apertura $patch '23514'; Saldo $id 5 1 }
                patch { Carrera 'A cambia de 5 a 4; B abre' $patch $apertura; Saldo $id 4 1 }
                snapshot {
                    $b="SET TRANSACTION ISOLATION LEVEL REPEATABLE READ; SELECT cantidad_disponible FROM public.productos WHERE id_producto='$id'; $patch"
                    Carrera 'A abre; B intenta PATCH con instantánea anterior al COMMIT' $apertura $b '40001'
                    Saldo $id 5 1
                }
            }
        }
    }
    Probar 'N-03 Movimientos, venta externa y fase' {
        foreach ($tipo in @('venta','ajuste','perdida','fase','correccion','timeout','rollback')) {
            $id=Producto
            $a=Venta $id 4
            switch ($tipo) {
                venta { Carrera 'Dos ventas de 4 sobre 5' $a (Venta $id 4) '23514'; Saldo $id 1 2 }
                ajuste { Carrera 'Venta de 4 y ajuste negativo de 2 sobre 5' $a (Mover $id 'ajuste_negativo' 2) '23514'; Saldo $id 1 2 }
                perdida { Carrera 'Pérdida de 2 y venta de 4 sobre 5' (Mover $id 'perdida' 2) $a '23514'; Saldo $id 3 2 }
                fase {
                    $f="$(Actor $actor) SET LOCAL ROLE authenticated; SELECT public.agro_pasar_a_aprovechamiento_organico('$id',1,true);"
                    Carrera 'Paso a orgánico y venta sobre 5' $f $a '23514'
                    Afirmar "(SELECT cantidad_disponible=5 AND id_fase_actual=4 AND NOT estado_publicacion FROM public.productos WHERE id_producto='$id')
                     AND (SELECT count(*)=2 FROM public.movimientos_inventario WHERE id_producto='$id')
                     AND (SELECT tipo='destino_organico' AND cantidad=5 AND saldo_posterior=0
                       FROM public.movimientos_inventario WHERE id_producto='$id' ORDER BY id_movimiento DESC LIMIT 1)" 'El saldo orgánico no concilia'
                    Write-Host '  V comprobó cantidad orgánica 5 y saldo comercial 0.'
                }
                correccion {
                    $venta=(SQL "$dueno $(Venta $id 4)").Trim() | ConvertFrom-Json
                    $original=[long]$venta.id_movimiento
                    if ($original -le 0) { throw 'Venta original sin movimiento.' }
                    $corregir="$(Actor $actor) SELECT public.agro_corregir_venta_externa('$id',$original,3,'Retorno físico',true,gen_random_uuid());"
                    Carrera 'Dos correcciones de 3 sobre una venta de 4' $corregir $corregir '23514'
                    Saldo $id 4 3
                }
                timeout { Carrera 'Timeout con venta sin confirmar' $a (Venta $id 1) '55P03' -TimeoutB -RevertirA; Saldo $id 5 1 }
                rollback { Carrera 'A revierte; B vende 4 sobre 5' $a (Venta $id 4) -RevertirA; Saldo $id 1 2 }
            }
        }
    }
    Probar 'N-04 Solicitud y agotamiento' {
        foreach ($primera in @('venta','solicitud')) {
            $id=Producto
            $s="$(Actor $comprador) SET LOCAL ROLE authenticated; INSERT INTO public.solicitudes_contacto(id_producto,cantidad_solicitada,id_comprador) VALUES('$id',1,'$comprador');"
            if ($primera -eq 'venta') { Carrera 'A agota 5; B solicita 1' (Venta $id 5) $s '23514'; $avisos=0 }
            else { Carrera 'A solicita 1; B agota 5' $s (Venta $id 5); $avisos=1 }
            Afirmar "(SELECT count(*)=$avisos FROM private.qa03_avisos JOIN public.solicitudes_contacto USING(id_solicitud) WHERE id_producto='$id')" 'Avisos incompatibles'
            Saldo $id 0 2
        }
    }
    Probar 'N-05 UUID de inventario y recibo' {
        $id=Producto
        $k=Clave
        $m=Mover $id perdida 1 $k
        Carrera 'Dos pérdidas de 1 sobre 5 con el mismo UUID' $m $m -MismaRespuesta
        $null=SQL "$dueno $(Mover $id perdida 2 $k)" '23505'
        $r="public.agro_verificar_movimiento_inventario('$id','$k','perdida',1,'QA.3')"
        $propio=SQL "$(Actor $actor) SET ROLE authenticated; SELECT $r->>'estado';"
        if ($propio.Trim() -ne 'confirmado') { throw 'Recibo propio ausente.' }
        $null=SQL "$(Actor $vecino) SET ROLE authenticated; SELECT $r;" '42501'
        Saldo $id 4 2
    }
    Probar 'N-06 Revisión comercial y venta' {
        foreach ($caso in @('duplicada','agotamiento','compraPrimero','revision')) {
            $id=Producto
            $chat=Clave
            $k=Clave
            $null=SQL "$dueno INSERT INTO public.chats_negociacion VALUES('$chat','$id','$comprador');"
            $d="$(Actor $comprador) SELECT public.agro_operar_negociacion_v2('crear_directa','$id','$chat','$k','kg','venta directa',p_cantidad=>2,p_precio=>2);"
            switch ($caso) {
                duplicada {
                    Carrera 'Dos compras directas con el mismo UUID y saldo 5' $d $d -MismaRespuesta
                    $null=SQL "$dueno $($d -replace 'p_cantidad=>2','p_cantidad=>1')" '23505'
                    Afirmar "(SELECT count(*)=1 FROM private.eventos_negociacion WHERE clave_operacion='$k')" 'UUID comercial duplicado'
                    Saldo $id 5 1
                }
                agotamiento { Carrera 'Venta de 5 contra compra directa de 2' (Venta $id 5) $d '23514'; Saldo $id 0 2 }
                compraPrimero {
                    Carrera 'Compra directa de 2 y luego venta de 5' $d (Venta $id 5)
                    Afirmar "(SELECT count(*)=1 FROM private.eventos_negociacion WHERE clave_operacion='$k')" 'Se perdió la compra anterior al descuento'
                    Saldo $id 0 2
                }
                revision {
                    $r=(SQL "$dueno $d").Trim() | ConvertFrom-Json
                    $neg=([guid]$r.id_negociacion).ToString()
                    $prop=([guid]$r.id_propuesta).ToString()
                    $contra="$(Actor $actor) SELECT public.agro_operar_negociacion_v2('contraofertar','$id','$chat',gen_random_uuid(),'kg','venta directa','$neg','$prop',1,1,2);"
                    $acepta="$(Actor $actor) SELECT public.agro_operar_negociacion_v2('aceptar','$id','$chat',gen_random_uuid(),'kg','venta directa','$neg','$prop',1);"
                    Carrera 'Contraoferta y aceptación de la revisión anterior' $contra $acepta 'P0001'
                    Afirmar "(SELECT p.version=2 FROM private.negociaciones_comerciales n
                     JOIN private.propuestas_comerciales p ON p.id_propuesta=n.id_propuesta_actual WHERE n.id_negociacion='$neg')" 'La revisión vigente no es la esperada'
                    Saldo $id 5 1
                }
            }
        }
        Afirmar 'NOT EXISTS(SELECT FROM public.pedidos)' 'La negociación creó un pedido'
    }
    Probar 'N-07 Control de roles' {
        $id=Producto
        $otro=Producto
        $null=SQL "$dueno BEGIN; $piloto INSERT INTO private.qa03_piloto VALUES('$actor','$id','perdida',now()+interval '1 hour'); COMMIT;"
        $llamada="SELECT public.qa03_piloto_perdida('$id',1,gen_random_uuid());"
        foreach ($persona in @($vecino,$comprador,$tercero)) {
            $null=SQL "$(Actor $persona) SET ROLE authenticated; $llamada" '42501'
        }
        $null=SQL "$(Actor $actor) SET ROLE authenticated; $($llamada.Replace($id,$otro))" '42501'
        $null=SQL "$(Actor $actor) SET ROLE authenticated; $llamada"
        $null=SQL "$dueno DELETE FROM private.qa03_piloto WHERE producto='$id';"
        $null=SQL "$(Actor $actor) SET ROLE authenticated; $llamada" '42501'
        $null=SQL "SET ROLE anon; $llamada" '42501'
        $null=SQL "SET ROLE authenticated; SELECT * FROM public.movimientos_inventario;" '42501'
        $null=SQL "$(Actor $actor) SET ROLE authenticated; UPDATE public.productos SET cantidad_disponible=3 WHERE id_producto='$id';" '23514'
        $chat=Clave
        $null=SQL "$dueno INSERT INTO public.chats_negociacion VALUES('$chat','$id','$comprador');"
        foreach ($persona in @($actor,$comprador,$tercero,$vecino)) {
            $permitido=if ($persona -in @($actor,$comprador)) { '1' } else { '0' }
            $acceso=SQL "$(Actor $persona) SET ROLE authenticated; SELECT count(*) FROM public.chats_negociacion WHERE id_chat='$chat';"
            if ($acceso.Trim() -ne $permitido) { throw 'RLS de chat no aisló a los participantes.' }
        }
        $firmas=(@($lotes.cierreB1)+$lotes.cierreC | ForEach-Object { "'$_'::regprocedure" }) -join ','
        Afirmar "NOT EXISTS(SELECT FROM unnest(ARRAY[$firmas]) f(oid) CROSS JOIN pg_roles c CROSS JOIN pg_roles r
         WHERE c.rolname IN ('anon','authenticated','service_role','agro_direct_sale_executor') AND pg_has_role(c.oid,r.oid,'SET') AND has_function_privilege(r.oid,f.oid,'EXECUTE'))" 'Escritores abiertos por ACL o SET ROLE'
        Saldo $id 4 2
        Saldo $otro 5 1
    }
    Probar 'TRUNCATE' {
        $tabla=$lotes.tablasTruncate[-1]
        $null=SQL "GRANT qa03_delegado TO anon WITH SET TRUE, INHERIT FALSE; GRANT TRUNCATE ON $tabla TO qa03_delegado;"
        try {
            $null=SQL ($dueno+$nl+$lotes.truncate) '42501'
            Afirmar "has_table_privilege('anon','$($lotes.tablasTruncate[0])','TRUNCATE')" 'El fallo dejó ACL alteradas'
        } finally { $null=SQL "REVOKE TRUNCATE ON $tabla FROM qa03_delegado; REVOKE qa03_delegado FROM anon;" }
        $null=SQL ($dueno+$nl+$lotes.truncate)
        $t=($lotes.tablasTruncate | ForEach-Object { "'$_'::regclass" }) -join ','
        Afirmar "NOT EXISTS(SELECT FROM unnest(ARRAY[$t]) t(oid) WHERE has_table_privilege('anon',oid,'TRUNCATE')
         OR has_table_privilege('authenticated',oid,'TRUNCATE') OR NOT has_table_privilege('service_role',oid,'TRUNCATE')
         OR NOT has_table_privilege('anon',oid,'SELECT'))" 'ACL finales de TRUNCATE incompatibles'
    }
    Probar 'Respaldo y restauración' { Restaurar }
    if ($ReanudarN01 -and $grupos['Respaldo y restauración'] -eq 'APROBADA') {
        $grupos['Respaldo y restauración']='OMITIDA (respaldo generado, restauración pendiente)'
    }
} catch {
    $detenida=$true
    Write-Host ('Ejecución detenida. '+$_.Exception.Message)
} finally {
    foreach ($p in $procesos) {
        if (!$p.HasExited) { $p.Kill(); $p.WaitForExit() }
        $p.Dispose()
    }
    if ($null -ne $secreto) { $secreto.Dispose() }
    Pop-Location
    if (!$ValidarPreparacion -and !$DiagnosticarBloqueos -and !$DiagnosticarErrorB1) {
        Write-Host 'Resultados de los 11 grupos de QA.3'
        foreach ($g in $grupos.Keys) { Write-Host "$($grupos[$g]) $g" }
        foreach ($e in @('APROBADA','FALLIDA','OMITIDA')) {
            Write-Host "$e $(@($grupos.Values | Where-Object { $_ -eq $e -or $_ -like "$e (*)" }).Count)"
        }
    }
}
if ($detenida -or $grupos.Values -contains 'FALLIDA') { exit 1 }

