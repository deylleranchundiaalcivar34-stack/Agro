// --static no requiere PostgreSQL. Sin esa opción usa el arnés desechable existente.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const migration = 'supabase/migrations/20261222000001_preventa_disponibilidad_asistida.sql';
const ddl = readFileSync(migration, 'utf8');
const base = readFileSync('supabase/migrations/20261218000003_fase023_propuestas_asistidas.sql', 'utf8');
const body = text => text.match(/CREATE (?:OR REPLACE )?FUNCTION public\.agro_posponer_propuesta_fase\([\s\S]*?\$rpc\$;/)[0];
const normalize = text => text.replace('CREATE OR REPLACE', 'CREATE').replace(/--[^\n]*/g, '').replace(/\s/g, '');
const withoutNewBranch = body(ddl).replace(/\n  IF prop\.fase_origen = 'preventa' THEN[\s\S]*?\n  END IF;\n/, '\n');
assert.equal(normalize(withoutNewBranch), normalize(body(base)), 'Conservar contrato y lógica previa fuera de Preventa');
assert(ddl.includes('ENABLE ROW LEVEL SECURITY'));
assert(ddl.includes('REVOKE ALL ON private.preventa_configuracion FROM PUBLIC, anon, authenticated'));
assert(ddl.includes("AT TIME ZONE 'America/Guayaquil'"));
assert(!/UPDATE public\.(?:pedidos|detalles_pedido|movimientos_inventario)|CREATE POLICY|cron\.schedule/i.test(ddl));
if (process.argv.includes('--static')) {
  console.log('Estático OK: contrato anterior conservado, RLS/configuración privada, sin cambios PED-01 ni cron. PostgreSQL pendiente.');
} else {
  const { sql, archivo, actor, p, u, falla } = require('./pruebas_chat03_local.cjs');
  const { prepararFases, hoy } = require('./pruebas_fase021_local.cjs');
  prepararFases();
  archivo('agents/fase022_cosecha_periodos_local.sql');
  archivo('agents/fase023_propuestas_local.sql');
  archivo(migration);
  const read = (account, query) => JSON.parse(sql(actor(account) + query));
  const insert = (n, phase, date) => `INSERT INTO public.productos
    (id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,
     estado_publicacion,precio_unitario,id_categoria,fecha_estimada_cosecha)
    VALUES ('${p(n)}','${u(2)}',${phase},'Lote Preventa','unidad',5,true,4,1,${date});`;
  for (const date of ['NULL', `${hoy}-1`, `${hoy}+16`]) falla(insert(81, 3, date), '22023');
  sql(insert(81, 3, `${hoy}+15`));
  sql(insert(82, 1, 'NULL')); // Venta directa no exige fecha.
  assert.equal(read(2, 'SELECT public.agro_plazo_preventa();'), 15);
  falla(actor(3) + 'SELECT public.agro_plazo_preventa();', '42501');
  falla(actor(2) + 'UPDATE private.preventa_configuracion SET max_dias=365;', '42501');
  sql('UPDATE private.preventa_configuracion SET max_dias=5;');
  falla(insert(83, 3, `${hoy}+6`), '22023');
  // Registros anteriores fuera del nuevo plazo siguen editables sin alterar su fecha.
  sql(`UPDATE public.productos SET nombre_producto='Sin cambiar fecha' WHERE id_producto='${p(81)}';`);
  const fingerprint = () => sql(`SELECT jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(x)) FROM public.movimientos_inventario x),
    (SELECT jsonb_agg(to_jsonb(x)) FROM public.pedidos x),
    (SELECT jsonb_agg(to_jsonb(x)) FROM private.reservas_pedido x))::text;`);
  const before = fingerprint();
  sql(`SELECT private.fase023_ejecutar_lote(${hoy},100);`);
  const list = () => read(2, `SELECT public.agro_listar_mis_propuestas_fase('activas','${p(11)}');`);
  const proposal = list()[0];
  assert(proposal, 'La fecha alcanzada propone confirmar cosecha');
  const postpone = days => `SELECT public.agro_posponer_propuesta_fase('${proposal.id_propuesta}',
    '${u(9901)}',${hoy}+${days},'Cosecha todavía no disponible');`;
  falla(actor(1) + postpone(3), '42501');
  falla(actor(2) + postpone(6), '22023');
  const result = read(2, postpone(3));
  assert.equal(result.estado, 'pospuesta');
  assert.equal(sql(`SELECT fecha_estimada_cosecha=(${hoy}+3) FROM public.productos WHERE id_producto='${p(11)}';`), 't');
  assert.deepEqual(read(2, postpone(3)), result); // No reprograma otra vez al repetir la clave.
  falla(actor(2) + postpone(4), '22023');
  const accept = id => `SELECT public.agro_aceptar_propuesta_fase('${id}','${u(9902)}',6,4,'unidad',true,${hoy});`;
  falla(actor(2) + accept(proposal.id_propuesta), '23514'); // No aceptar la fecha antigua.
  sql(`SELECT private.fase023_ejecutar_lote(${hoy}+2,100);`);
  assert.equal(sql(`SELECT count(*) FROM private.fase023_propuestas WHERE id_producto='${p(11)}' AND estado='pendiente';`), '0');
  sql(`SELECT private.fase023_ejecutar_lote(${hoy}+3,100);`);
  const latest = list();
  assert.equal(latest.filter(x => x.estado === 'pendiente').length, 1);
  const events = sql(`SELECT count(*) FROM private.fase023_eventos_aviso WHERE id_producto='${p(11)}';`);
  sql(`SELECT private.fase023_ejecutar_lote(${hoy}+3,100);`);
  assert.equal(sql(`SELECT count(*) FROM private.fase023_eventos_aviso WHERE id_producto='${p(11)}';`), events);
  assert.equal(fingerprint(), before, 'Evaluar y reprogramar no cambian stock, pedidos ni reservas');
  // El reloj de ensayo no afirma cosecha: sigue en Preventa incluso tras evaluar una fecha futura.
  assert.equal(sql(`SELECT id_fase_actual FROM public.productos WHERE id_producto='${p(11)}';`), '3');
  // Simular el vencimiento con una fecha ya alcanzada; solo la confirmación física abre stock.
  sql(`UPDATE public.productos SET fecha_estimada_cosecha=${hoy} WHERE id_producto='${p(11)}';
    SELECT private.fase023_ejecutar_lote(${hoy},100);`);
  const current = list().find(x => x.estado === 'pendiente');
  assert(current);
  const accepted = read(2, accept(current.id_propuesta));
  assert.equal(accepted.propuesta.estado, 'aceptada');
  assert.deepEqual(read(2, accept(current.id_propuesta)), accepted);
  assert.equal(sql(`SELECT count(*) FROM public.movimientos_inventario WHERE id_producto='${p(11)}' AND tipo='apertura';`), '1');
  console.log('PostgreSQL OK: fechas/configuración, permisos, reprogramación, avisos, confirmación e idempotencia sin doble apertura.');
}
