// PostgreSQL 17 local, DOS conexiones reales. Nunca acepta host ni URL remotos.
// node test/ped01_acceptance_postgres.cjs RUTA_PSQL PUERTO_LOCAL
const assert = require('node:assert/strict');
const { execFileSync, spawn } = require('node:child_process');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { setTimeout: wait } = require('node:timers/promises');
const { fixture, protectedTriggers, snapshot } = require('./ped01_atomic_fixture.cjs');
const migration = fs.readFileSync(path.join(__dirname, '../supabase/migrations/20261219185053_aceptacion_reserva_ped01_atomica.sql'), 'utf8');
const [psql, port] = process.argv.slice(2);
assert(psql && /^\d{1,5}$/.test(port || ''), 'Indica psql y puerto PostgreSQL LOCAL. No instala herramientas.');
const database = 'ped01_atomic_' + randomUUID().replaceAll('-', '');
const env = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^PG/i.test(k)));
Object.assign(env, { PGPASSFILE: process.platform === 'win32' ? 'NUL' : '/dev/null',
  PGCLIENTENCODING: 'UTF8', PGOPTIONS: '-c statement_timeout=15000 -c lock_timeout=8000' });
const args = db => ['-X','-w','-h','127.0.0.1','-p',port,'-U','postgres','-d',db,'-qAt','-v','ON_ERROR_STOP=1','-v','VERBOSITY=verbose'];
const run = (sql, db = database) => execFileSync(psql, args(db), { input: sql, env, encoding: 'utf8', stdio: ['pipe','pipe','pipe'] }).trim();
const uid = n => '10000000-0000-0000-0000-' + String(n).padStart(12,'0');
const pid = n => '20000000-0000-0000-0000-' + String(n).padStart(12,'0');
const actor = n => `SET LOCAL ROLE authenticated; SET LOCAL request.jwt.claim.sub='${uid(n)}';`;
const call = (n, expression) => JSON.parse(run(`BEGIN; ${actor(n)} SELECT ${expression}; COMMIT;`));
const failure = (n, expression, code) => assert.throws(() => call(n, expression), e => String(e.stderr).includes(code));
const stock = n => Number(run(`SELECT cantidad_disponible FROM public.productos WHERE id_producto='${pid(n)}';`));
const accepted = deal => run(`SELECT estado FROM private.negociaciones_comerciales WHERE id_negociacion='${deal.id_negociacion}';`);
const create = (n, quantity, buyer = 2) => call(buyer,
  `public.comp01_operar('crear','${pid(n)}','${randomUUID()}',${quantity},'kg',2)`);
const acceptExpr = (deal, key = randomUUID()) => `public.comp01_operar('aceptar','${deal.id_negociacion}','${key}')`;
const order = deal => run(`SELECT id_pedido FROM public.pedidos WHERE id_negociacion='${deal.id_negociacion}';`);
const operate = (id, action, rev, key = randomUUID(), extra = '') =>
  `public.agro_operar_pedido('${id}','${action}',${rev},'${key}'${extra})`;
const nReservations = () => Number(run('SELECT count(*) FROM private.reservas_pedido;'));
function concurrent(sql, onOutput = () => {}) {
  const child = spawn(psql, args(database), { env, stdio: ['pipe','pipe','pipe'] });
  let out = '', error = '';
  child.stdout.on('data', x => { out += x; onOutput(out); });
  child.stderr.on('data', x => error += x);
  const done = new Promise((resolve, reject) => {
    child.on('error', reject);
    child.on('close', code => resolve({ code, out: out.trim(), error }));
  });
  child.stdin.end(sql);
  return done;
}
async function main() {
  assert.match(run('SHOW server_version;', 'postgres'), /^17\./);
  run(`DO $$ BEGIN
    IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated; END IF;
    IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon; END IF;
    IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role; END IF;
    IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='agro_direct_sale_executor') THEN CREATE ROLE agro_direct_sale_executor; END IF;
  END $$; CREATE DATABASE ${database};`, 'postgres');
  try {
    run(fixture());
    // Datos exclusivamente sintéticos; se siembran antes de proteger altas ajenas a esta prueba.
    run(`INSERT INTO usuarios VALUES ('${uid(1)}','producer'),('${uid(2)}','buyer'),('${uid(3)}','buyer'),('${uid(4)}','buyer');
      INSERT INTO fases_comercializacion(id_fase,nombre_fase) VALUES (1,'Venta directa'),(2,'Preventa');
      INSERT INTO private.agro_operaciones_comerciales VALUES ('confirmar_pedidos',true);
      INSERT INTO productos(id_producto,id_productor,id_categoria,id_fase_actual,nombre_producto,cantidad_disponible,precio_unitario,unidad_medida,estado_publicacion)
      SELECT ('20000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,'${uid(1)}',1,1,'QA sintético',10,2,'kg',true FROM generate_series(1,12) n;
      SELECT private.agro_inventario_abrir(id_producto,'${uid(1)}','QA local',gen_random_uuid()) FROM productos;`);
    run(protectedTriggers());
    const legacy = create(12, 2), legacyKey = randomUUID();
    call(1, acceptExpr(legacy, legacyKey));
    run(migration); // Incluye control de deriva contra pg_get_functiondef recuperado.
    failure(1, acceptExpr(legacy, legacyKey), '55000');
    assert.equal(stock(12), 10);
    const first = create(1, 4), key = randomUUID();
    const receipt = call(1, acceptExpr(first, key));
    assert.equal(stock(1), 6);
    assert.deepEqual(call(1, acceptExpr(first, key)), receipt);
    failure(1, acceptExpr(first), 'P0001');
    assert.equal(nReservations(), 1);
    const confirmed = order(first);
    call(1, `public.agro_confirmar_pedido('${first.id_negociacion}','${first.id_propuesta}',1,'${randomUUID()}')`);
    assert.equal(nReservations(), 1);
    assert.equal(stock(1), 6);
    failure(4, acceptExpr(create(2, 1)), '42501');
    const another = create(1, 6, 3);
    call(1, acceptExpr(another));
    assert.equal(stock(1), 0);
    const failed = create(3, 7);
    const success = create(3, 7, 3);
    call(1, acceptExpr(success));
    failure(1, acceptExpr(failed), '23514');
    assert.equal(accepted(failed), 'pendiente');
    assert.equal(order(failed), '');

    // Dos aceptaciones se solapan bajo el mismo bloqueo de producto: solo cabe una.
    const a = create(4, 7), b = create(4, 7, 3);
    let ready;
    const locked = new Promise(resolve => ready = resolve);
    const left = concurrent(`BEGIN; SELECT 1 FROM productos WHERE id_producto='${pid(4)}' FOR UPDATE;
\\echo PED01_LOCKED
      SELECT pg_sleep(1); ${actor(1)} SELECT ${acceptExpr(a)}; COMMIT;`,
      out => { if (out.includes('PED01_LOCKED')) ready(); });
    await Promise.race([locked, left.then(() => assert.fail('La conexión terminó sin confirmar el bloqueo')),
      wait(5000).then(() => assert.fail('No se confirmó el bloqueo del producto'))]);
    const right = concurrent(`BEGIN; ${actor(1)} SELECT ${acceptExpr(b)}; COMMIT;`);
    const results = await Promise.all([left, right]);
    assert.deepEqual(results.map(r => r.code).sort(), [0, 3]);
    assert.match(results.find(r => r.code !== 0).error, /23514/);
    assert.equal(stock(4), 3);
    assert.equal(Number(run(`SELECT count(*) FROM pedidos WHERE id_negociacion IN ('${a.id_negociacion}','${b.id_negociacion}');`)), 1);

    // Contraoferta del productor aceptada por el comprador: usa la MISMA reserva PED-01.
    const room = randomUUID(), request = randomUUID();
    const pair = [uid(1),uid(2)].sort();
    run(`INSERT INTO conversaciones_privadas(id_conversacion,usuario_menor,usuario_mayor,habilitada_en)
      VALUES ('${room}','${pair[0]}','${pair[1]}',now()) ON CONFLICT(usuario_menor,usuario_mayor) DO NOTHING;`);
    const actualRoom = run(`SELECT id_conversacion FROM conversaciones_privadas WHERE usuario_menor='${pair[0]}' AND usuario_mayor='${pair[1]}';`);
    run(`UPDATE conversaciones_privadas SET habilitada_en=now() WHERE id_conversacion='${actualRoom}';
      INSERT INTO solicitudes_contacto(id_solicitud,id_producto,id_comprador,cantidad_solicitada,mensaje_inicial,estado_solicitud,id_conversacion,id_destinatario)
      VALUES('${request}','${pid(5)}','${uid(2)}',3,'QA','aceptada','${actualRoom}','${uid(1)}');`);
    const proposal = call(2, `public.neg01_operar('crear','${request}','${randomUUID()}',p_cantidad=>3,p_unidad=>'kg',p_precio=>2,p_fase=>'venta directa')`);
    const context = p => `p_negociacion=>'${p.id_negociacion}',p_propuesta=>'${p.id_propuesta}',p_version=>${p.version}`;
    const counter = call(1, `public.neg01_operar('contraofertar','${request}','${randomUUID()}',${context(proposal)},p_cantidad=>4,p_unidad=>'kg',p_precio=>1.5,p_fase=>'venta directa')`);
    const acceptCounter = `public.neg01_operar('aceptar','${request}','${randomUUID()}',${context(counter)},p_unidad=>'kg',p_fase=>'venta directa')`;
    const counterReceipt = call(2, acceptCounter);
    assert.deepEqual(call(2, acceptCounter), counterReceipt);
    assert.equal(stock(5), 6);
    assert.equal(run(`SELECT precio_unitario_congelado::text FROM detalles_pedido WHERE id_pedido='${order(counter)}';`), '1.5000');
    // Una contraoferta vigente tampoco puede aceptarse si otro pedido agotó su saldo.
    const request2 = randomUUID();
    run(`INSERT INTO solicitudes_contacto(id_solicitud,id_producto,id_comprador,cantidad_solicitada,mensaje_inicial,estado_solicitud,id_conversacion,id_destinatario)
      VALUES('${request2}','${pid(9)}','${uid(2)}',3,'QA','aceptada','${actualRoom}','${uid(1)}');`);
    const proposed = call(2, `public.neg01_operar('crear','${request2}','${randomUUID()}',p_cantidad=>3,p_unidad=>'kg',p_precio=>2,p_fase=>'venta directa')`);
    const offered = call(1, `public.neg01_operar('contraofertar','${request2}','${randomUUID()}',${context(proposed)},p_cantidad=>8,p_unidad=>'kg',p_precio=>1.5,p_fase=>'venta directa')`);
    call(1, acceptExpr(create(9, 6, 3)));
    failure(2, `public.neg01_operar('aceptar','${request2}','${randomUUID()}',${context(offered)},p_unidad=>'kg',p_fase=>'venta directa')`, '23514');
    assert.equal(accepted(offered), 'pendiente');
    assert.equal(order(offered), '');
    assert.equal(stock(9), 4);

    // PED-01 vigente, SIN modificar: recibir no descuenta otra vez; cancelar devuelve solo recuperado.
    call(1, operate(confirmed, 'preparar', 0));
    call(1, operate(confirmed, 'despachar', 1));
    const receive = operate(confirmed, 'confirmar_recepcion', 2);
    const received = call(2, receive);
    assert.deepEqual(call(2, receive), received);
    assert.equal(stock(1), 0);
    const cancel = order(counter);
    call(2, operate(cancel, 'solicitar_cancelacion', 0, randomUUID(), ",p_motivo=>'QA cancelación'"));
    const recover = operate(cancel, 'conciliar_cancelacion', 1, randomUUID(), ",p_motivo=>'QA recuperación',p_recuperada=>3,p_perdida=>1");
    const recovered = call(1, recover);
    assert.deepEqual(call(1, recover), recovered);
    assert.equal(stock(5), 9);

    // Una falla después de crear reserva debe deshacer también la aceptación y el libro.
    const rollback = create(6, 2);
    run(`CREATE FUNCTION private.qa_abort() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'QA rollback' USING ERRCODE='P9012'; END $$;
      CREATE TRIGGER qa_abort BEFORE INSERT ON private.recibos_pedido FOR EACH ROW EXECUTE FUNCTION private.qa_abort();`);
    failure(1, acceptExpr(rollback), 'P9012');
    assert.equal(accepted(rollback), 'pendiente');
    assert.equal(stock(6), 10);
    assert.equal(order(rollback), '');
    run('DROP TRIGGER qa_abort ON private.recibos_pedido;');
    call(1, acceptExpr(rollback));
    assert.equal(stock(6), 8);
    const paused = create(8, 2);
    run("UPDATE private.agro_operaciones_comerciales SET habilitada=false WHERE operacion='confirmar_pedidos';");
    failure(1, acceptExpr(paused), '42501');
    assert.equal(accepted(paused), 'pendiente');
    assert.equal(stock(8), 10);
    run("UPDATE private.agro_operaciones_comerciales SET habilitada=true WHERE operacion='confirmar_pedidos';");
    // Rechazos y cancelaciones pendientes no crean reservas.
    for (const action of ['rechazar','cancelar']) {
      const pending = create(7, 2), before = nReservations();
      call(action === 'rechazar' ? 1 : 2, `public.comp01_operar('${action}','${pending.id_negociacion}','${randomUUID()}')`);
      assert.equal(nReservations(), before);
      assert.equal(stock(7), 10);
    }
    // Comprador/tercero no pueden ejecutar helpers ni leer el inventario privado.
    failure(2, `private.agro_confirmar_pedido_interno('${counter.id_negociacion}','${counter.id_propuesta}',2,'${randomUUID()}',true)`, '42501');
    assert.equal(run(`BEGIN; ${actor(4)} SELECT count(*) FROM pedidos; COMMIT;`), '0');
    for (const name of ['private.agro_operar_pedido','public.agro_operar_pedido']) {
      const original = snapshot.definitionHashes.find(f => f.name === name);
      if (original) assert.equal(run(`SELECT md5(replace(pg_get_functiondef('public.agro_operar_pedido(uuid,text,bigint,uuid,text,text,numeric,numeric)'::regprocedure),E'\\r\\n',E'\\n'));`), original.definition_md5);
    }
    console.log('POSTGRES: aceptación, contraoferta, concurrencia, rollback, idempotencia, entrega, restitución y aislamiento aprobados.');
  } finally {
    // Nombre generado aquí, solo en localhost y tras finalizar ambas conexiones.
    run(`DROP DATABASE ${database};`, 'postgres');
  }
}
main().catch(e => { console.error(e.stderr || e); process.exitCode = 1; });
