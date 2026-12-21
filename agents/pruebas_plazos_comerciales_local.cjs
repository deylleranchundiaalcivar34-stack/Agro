// --static no ejecuta SQL. El modo PostgreSQL usa solo el clúster desechable del arnés existente.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const path = 'supabase/migrations/20261222000002_plazos_comerciales_por_publicacion.sql';
const ddl = readFileSync(path, 'utf8').replace(/\r\n/g, '\n');
const original = readFileSync('supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql', 'utf8').replace(/\r\n/g, '\n');
const definition = (source, name) => source.match(new RegExp(
  'CREATE (?:OR REPLACE )?FUNCTION private\\.' + name + '\\([\\s\\S]*?\\n' +
  (name === 'fase073_evaluar_legado' ? '\\$legado\\$;' : '\\$\\$;')))[0];
const normalize = source => source.replace('CREATE OR REPLACE FUNCTION', 'CREATE FUNCTION').replace(/\s/g, '');
for (const [name, selection] of [
  ['fase073_reloj', /  FROM base b\n[\s\S]*?(?=\n\$\$;)/],
  ['fase073_evaluar_legado', /    LEFT JOIN (?:LATERAL \(\n      SELECT v\.\* FROM private\.fase021_reglas v[\s\S]*?\) r ON true|private\.comercial_plazos_publicacion[\s\S]*?AND l\.fase <> 'preventa')/],
]) {
  assert.equal(normalize(definition(ddl, name).replace(selection, 'SELECCION_FIJADA')),
    normalize(definition(original, name).replace(selection, 'SELECCION_FIJADA')),
    'Conservar reloj y bloqueos fuera de la selección de reglas: ' + name);
}
assert(ddl.indexOf('INSERT INTO private.comercial_plazos_publicacion') < ddl.indexOf('INSERT INTO private.fase021_reglas'));
assert(ddl.includes('ON DELETE RESTRICT'));
assert(ddl.includes('BEFORE UPDATE OR DELETE ON private.fase021_reglas'));
assert(ddl.includes('15, 22'));
assert(ddl.includes('ON CONFLICT (id_categoria,vigente_desde) DO NOTHING'));
assert(ddl.includes('ENABLE ROW LEVEL SECURITY'));
assert(!/UPDATE public\.|DELETE FROM public\.|cron\.schedule|CREATE POLICY|agro_pasar_a_/.test(ddl));
if (process.argv.includes('--static')) {
  console.log('Estático OK: corte previo a 15/7, reglas inmutables, reloj/bloqueos conservados y sin cron/transiciones. PostgreSQL pendiente.');
} else {
  const { sql, archivo, actor, u, p, falla } = require('./pruebas_chat03_local.cjs');
  const { prepararEntorno } = require('./pruebas_fase0753_a_local.cjs');
  prepararEntorno();
  archivo('supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql');
  sql('UPDATE private.fase073_control SET habilitada=true;');
  const hoy = "(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date";
  const read = (account, query) => JSON.parse(sql(actor(account) + query));
  const period = n => read(2, `SELECT public.agro_consultar_periodo_publicacion('${p(n)}');`);
  const before = period(30);
  const historical = sql('SELECT jsonb_agg(to_jsonb(r) ORDER BY id_regla) FROM private.fase021_reglas r;');
  archivo(path);
  assert.equal(period(30).duracion, 120);
  assert.equal(period(14).duracion, 60);
  assert.equal(period(30).id_regla, before.id_regla);
  assert.equal(sql(`SELECT jsonb_agg(to_jsonb(r) ORDER BY id_regla) FROM private.fase021_reglas r WHERE vigente_desde<${hoy};`), historical);
  const preview = `SELECT public.agro_previsualizar_plazo_comercial(1,NULL);`;
  assert.equal(read(2, preview).dias_venta_directa, 15);
  assert.equal(read(2, preview).dias_canales_alternativos, 7);
  falla('SET ROLE anon;' + preview, '42501');
  falla(actor(3) + preview, '42501');
  falla(actor(2) + 'SELECT * FROM private.comercial_plazos_publicacion;', '42501');
  falla(actor(2) + 'SELECT public.agro_previsualizar_plazo_comercial(2,1);', '23514');
  const insert = n => `INSERT INTO public.productos
    (id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,
     estado_publicacion,precio_unitario,id_categoria,fecha_estimada_cosecha)
    VALUES ('${p(n)}','${u(2)}',3,'Mora nueva','kg',5,true,4,1,${hoy});`;
  sql(insert(81));
  const fixed = n => JSON.parse(sql(`SELECT to_jsonb(x) FROM private.comercial_plazos_publicacion x WHERE producto='${p(n)}';`));
  assert.equal(fixed(81).dias_directa, 15);
  assert.equal(fixed(81).dias_alternativos, 7);
  const rule = fixed(81).regla;
  falla(`UPDATE private.fase021_reglas SET dias_alternativos=1 WHERE id_regla=${rule};`, '55000');
  falla(`DELETE FROM private.fase021_reglas WHERE id_regla=${rule};`, '55000');
  read(5, `SELECT public.agro_admin_configurar_periodos('${u(9701)}',${hoy}+1,30,10,NULL,1,NULL,false);`);
  assert.equal(fixed(81).dias_directa, 15);
  assert.equal(period(30).duracion, 120);
  // La nueva vigencia todavía no es aplicable hoy.
  sql(insert(82));
  assert.equal(fixed(82).dias_directa, 15);
  for (const n of [6,8]) assert(period(n).bloqueos.length > 0);
  // Reclasificar no acorta retroactivamente una política ya asignada.
  read(5, `SELECT public.agro_admin_agrupar_referencia('${u(9702)}',1,1,true,0);`);
  read(5, `SELECT public.agro_admin_configurar_periodos_tipo('${u(9703)}',1,${hoy},3,2,NULL,false);`);
  read(2, `SELECT public.agro_clasificar_publicacion('${u(9704)}','${p(81)}',1,0);`);
  assert.equal(fixed(81).dias_directa, 15);
  assert.equal(read(2, 'SELECT public.agro_previsualizar_plazo_comercial(1,1);').dias_venta_directa, 3);
  // Una referencia inicial se fija en la misma transacción del alta.
  sql(insert(83).replace('fecha_estimada_cosecha)', 'fecha_estimada_cosecha,referencia_plazo_comercial)')
    .replace(`,${hoy});`, `,${hoy},1);`));
  assert.equal(fixed(83).dias_directa, 3);
  // Reloj y propuestas del plazo 15/7, con datos físicos sintéticos confirmados.
  sql(insert(84).replace(",3,'Mora nueva'", ",1,'Mora nueva'").replace(`,${hoy});`, ',NULL);'));
  sql(`INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
    SELECT '${p(84)}',1,(statement_timestamp() AT TIME ZONE 'UTC')
    WHERE NOT EXISTS (SELECT 1 FROM public.historial_fases_producto WHERE id_producto='${p(84)}');`);
  read(2, `SELECT public.agro_confirmar_cosecha('${p(84)}',${hoy},'${u(9705)}',0,NULL);`);
  const evaluated = offset => JSON.parse(sql(`SELECT jsonb_agg(to_jsonb(e))
    FROM private.fase021_evaluar(${hoy}+${offset},NULL,NULL,100) e;`)).find(x => x.id_producto === p(84));
  assert.equal(evaluated(14).es_candidato, false);
  assert.equal(evaluated(15).es_candidato, true);
  sql(`SELECT private.fase023_ejecutar_lote(${hoy}+15,100);`);
  const proposal = sql(`SELECT id_propuesta FROM private.fase023_propuestas WHERE id_producto='${p(84)}' AND estado='pendiente';`);
  assert(proposal);
  sql(`SELECT private.fase023_ejecutar_lote(${hoy}+15,100);`);
  assert.equal(sql(`SELECT count(*) FROM private.fase023_propuestas WHERE id_producto='${p(84)}' AND estado IN ('pendiente','pospuesta');`), '1');
  // El reloj de ensayo no habilita aceptar antes de la fecha real.
  const accept = confirmed => `SELECT public.agro_aceptar_propuesta_fase('${proposal}','${u(9706)}',5,4,'kg',${confirmed},NULL);`;
  falla(actor(2) + accept(true), '23514');
  sql(`UPDATE public.historial_fases_producto SET fecha_transicion=fecha_transicion-interval '15 days'
    WHERE id_producto='${p(84)}'; SELECT private.fase023_ejecutar_lote(${hoy},100);`);
  falla(actor(2) + accept(false), '22023');
  const accepted = read(2, accept(true));
  assert.equal(accepted.propuesta.estado, 'aceptada');
  assert.deepEqual(read(2, accept(true)), accepted);
  assert.equal(period(84).duracion, 7);
  assert.equal(period(84).dias_en_fase, 0);
  sql('UPDATE private.fase073_control SET habilitada=false;');
  const legacy = read(2, 'SELECT public.agro_evaluar_mis_fases();').find(x => x.id_producto === p(30));
  assert.equal(legacy.id_regla, before.id_regla);
  console.log('PostgreSQL OK: históricos, 15/7, permisos, vigencias, tipo/categoría y políticas inmutables.');
}
