// HAB-06.2 · Solo PostgreSQL local desechable. No instala migraciones ni usa datos reales.
const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const { join } = require('node:path');
const [psql, puerto] = process.argv.slice(2);
assert(psql && /^\d+$/.test(puerto), 'Uso: node agents/pruebas_hab062_local.cjs RUTA_PSQL PUERTO');
const env = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^PG/i.test(k)));
env.PGCLIENTENCODING = 'UTF8';
env.PGPASSFILE = process.platform === 'win32' ? 'NUL' : '/dev/null';
const conexion = ['-X', '-w', '-h', '127.0.0.1', '-p', puerto, '-U', 'postgres',
  '-d', 'postgres', '-qAt', '-v', 'ON_ERROR_STOP=1'];
const generar = (...args) => execFileSync(process.execPath, [join(__dirname, 'hab062.cjs'), ...args],
  { encoding: 'utf8' });
const lectura = generar('verificar');
assert.match(lectura, /^BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;[\s\S]+ROLLBACK;\s*$/);
assert.equal(Buffer.from(generar('verificar', '--base64'), 'base64').toString(), lectura);

// Huella de las 59 versiones base previas + las 5 migraciones formales de FASE-02 (total 64).
const historial = lectura.match(/FROM \((WITH esperado\(version,nombre,grupo\)[\s\S]+?r.version=e.version)\) v_h/)[1];
const criterio = lectura.match(/\((v_h.total=[^\n]+?)\) IS TRUE AS historial_conforme/)[1];
const filas = [...historial.matchAll(/\('(\d{14})','(\w+)','(\w+)'\)/g)];
assert.equal(filas.length, 64);
assert.equal(createHash('sha256').update(filas.filter(f => f[3] !== 'fase02').map(f => f[1]).sort().join(',')).digest('hex'),
  '1601471abf2452f72549488c51e62cd71ef1383771aa6969558c3a406f0ebdc6');
assert.deepEqual(['base','mapas','hab','reconocimiento','fase02'].map(g => filas.filter(f => f[3] === g).length),
  [46,8,3,2,5]);
const version = '20261216170405';
assert(historial.includes(`('${version}','limitar_reconocimiento_producto','reconocimiento')`));
const gemini = '20261216175927';
assert(historial.includes(`('${gemini}','validar_fotos_y_presupuesto_gemini','reconocimiento')`));
assert(historial.includes("('20261216220439','preservar_precision_incorporacion_visitas','mapas')"));
assert(historial.includes("('20261216221007','conservar_coordenadas_visitas_al_guardar','mapas')"));
for (const [vF, nF] of [
  ['20261218000001','fase021_motor_evaluacion'],
  ['20261218000002','fase022_cosecha_periodos'],
  ['20261218000003','fase023_propuestas_asistidas'],
  ['20261218000004','fase024_programacion_control'],
  ['20261218000005','fase025_notificaciones_avisos'],
]) assert(historial.includes(`('${vF}','${nF}','fase02')`));

// Usar tablas temporales y sustituir solo las lecturas de esquema y permisos por resultados sintéticos.
const operaciones = ['inventario','ventas_externas','confirmar_pedidos'];
const preparar = `CREATE TEMP TABLE registro(version text PRIMARY KEY, name text);
INSERT INTO registro VALUES ${filas.map(([,v,n]) => `('${v}','${n}')`).join(',')};
CREATE TEMP TABLE controles(operacion text PRIMARY KEY, habilitada boolean);
INSERT INTO controles VALUES ('inventario',true),('ventas_externas',true),('confirmar_pedidos',false);`;
const local = sql => sql.replaceAll('private.agro_operaciones_comerciales', 'pg_temp.controles')
  .replaceAll('supabase_migrations.schema_migrations', 'pg_temp.registro');
const activar = generar('activar','confirmar_pedidos');
assert(activar.includes(historial) && activar.includes(criterio));
const bloque = local(activar.replace(/SELECT \* INTO STRICT v_e FROM \([\s\S]+?(?=  IF \(v_e.instaladas)/,
  `SELECT 18 instaladas, 1 tablas, NULL::text errores INTO STRICT v_e;
   SELECT true corte, true rls_control, true resumen_instalado, true ejecucion_correcta,
     false algun_acceso_control, jsonb_object_agg(operacion,habilitada) controles
     INTO STRICT v_c FROM pg_temp.controles;
`));
const leerEstado = `SELECT string_agg(habilitada::int::text,'' ORDER BY operacion DESC)
  FROM pg_temp.controles;`;
let aprobadas = 0;
function probar(caso, sql, resultado, error) {
  const r = spawnSync(psql, conexion, { input: preparar + '\n' + sql, encoding:'utf8', env });
  assert.equal(r.status, error ? 3 : 0, caso + ' ' + r.stderr);
  if (error) assert.match(r.stderr, error, caso);
  assert.equal(r.stdout.trim().replaceAll('\r',''), resultado, caso);
  aprobadas++;
}

// La lectura y la apertura deben coincidir incluso si se sustituye una fila y se conserva el total.
const revisar = local(`SELECT (${criterio}) IS TRUE FROM (${historial}) v_h;`);
const rechazo = /Verificar registro, esquema, permisos y orden de activación/;
probar('64 exactas y apertura de pedidos', revisar + bloque + leerEstado, 't\n111');
probar('64 con name NULL en fase02 (migration repair)',
  "UPDATE registro SET name=NULL WHERE version LIKE '20261218%';\n" + revisar + bloque + leerEstado, 't\n111');
for (const [caso, cambio] of [
  ['falta FASE-02.1', "DELETE FROM registro WHERE version='20261218000001'"],
  ['falta FASE-02.5', "DELETE FROM registro WHERE version='20261218000005'"],
  ['FASE-02.4 sustituida', "UPDATE registro SET version='20261218000009' WHERE version='20261218000004'"],
  ['FASE-02.4 renombrada', "UPDATE registro SET name='otra' WHERE version='20261218000004'"],
  ['falta Gemini', `DELETE FROM registro WHERE version='${gemini}'`],
  ['Gemini sin nombre', `UPDATE registro SET name=NULL WHERE version='${gemini}'`],
  ['Gemini renombrada', `UPDATE registro SET name='otra' WHERE version='${gemini}'`],
  ['Gemini sustituida', `UPDATE registro SET version='20261216175928' WHERE version='${gemini}'`],
  ['corte de 57', "DELETE FROM registro WHERE version IN ('20261216220439','20261216221007')"],
  ['falta precisión', "DELETE FROM registro WHERE version='20261216220439'"],
  ['faltan coordenadas', "DELETE FROM registro WHERE version='20261216221007'"],
  ['precisión sin nombre', "UPDATE registro SET name=NULL WHERE version='20261216220439'"],
  ['coordenadas renombrada', "UPDATE registro SET name='otra' WHERE version='20261216221007'"],
  ['visita sustituida', "UPDATE registro SET version='20261216221008' WHERE version='20261216221007'"],
  ['falta reconocimiento', `DELETE FROM registro WHERE version='${version}'`],
  ['nombre nulo', `UPDATE registro SET name=NULL WHERE version='${version}'`],
  ['nombre distinto', `UPDATE registro SET name='otra' WHERE version='${version}'`],
  ['versión sustituida', `UPDATE registro SET version='20261216170406' WHERE version='${version}'`],
  ['versión adicional', "INSERT INTO registro VALUES ('20261216170406','otra')"],
  ['falta HAB', "DELETE FROM registro WHERE version='20261215000000'"],
  ['mapa cambiado', "UPDATE registro SET name='otro' WHERE version='20261212221824'"],
]) probar(caso, cambio + ';\n' + revisar + bloque, 'f', rechazo);
probar('ventas apagadas', "UPDATE controles SET habilitada=false WHERE operacion='ventas_externas';" + bloque,
  '', rechazo);
probar('sin permiso', bloque.replace('true ejecucion_correcta','false ejecucion_correcta'), '', rechazo);
probar('esquema parcial', bloque.replace('18 instaladas','17 instaladas'), '', rechazo);

// Una pausa debe funcionar sin consultar el historial y cambiar únicamente la fila indicada.
for (const op of operaciones) {
  const pausa = generar('pausar',op);
  assert.doesNotMatch(pausa, /schema_migrations/);
  assert.match(pausa, /LOCK TABLE private.agro_operaciones_comerciales IN SHARE ROW EXCLUSIVE MODE/);
  const iniciar = 'DROP TABLE pg_temp.registro; UPDATE pg_temp.controles SET habilitada=true;';
  probar('pausa ' + op, iniciar + local(pausa) + leerEstado,
    ['ventas_externas','inventario','confirmar_pedidos'].map(n => n === op ? '0' : '1').join(''));
}
probar('pausa repetida', local(generar('pausar','confirmar_pedidos')), '', /ya en el estado solicitado/);
console.log(`HAB-06.2 · ${aprobadas} casos aprobados en PostgreSQL local.`);
