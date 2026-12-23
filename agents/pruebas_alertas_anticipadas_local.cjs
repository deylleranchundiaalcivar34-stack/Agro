// Verificación estática: no sustituye la ejecución en PostgreSQL.
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const sql=readFileSync('supabase/migrations/20261222000003_alertas_revision_comercial.sql','utf8');
assert(sql.includes('PRIMARY KEY (producto,historial,fecha_revision,anticipacion)'));
assert(sql.includes('ON CONFLICT DO NOTHING RETURNING producto'));
assert(sql.includes('revision.restantes NOT IN (3,1)'));
assert(sql.includes('revision.duracion<=revision.restantes'));
assert(sql.includes('END AS fecha_objetivo'));
assert(sql.includes('estado_publicacion IS NOT TRUE'));
assert(sql.includes('FOR UPDATE OF p SKIP LOCKED'));
assert(sql.includes("lower(btrim(f.nombre_fase)) IN ('preventa','venta directa','canales alternativos')"));
assert(sql.includes('id_productor=auth.uid()'));
assert(sql.includes("private.has_role('producer')"));
assert(sql.includes('ENABLE ROW LEVEL SECURITY'));
assert(sql.includes('fase023_sincronizar_sin_anticipados(p_fecha,p_productor,p_despues,p_limite,p_generado_por)'));
assert(sql.includes('RETURN resultado;'));
assert(sql.includes('CREATE OR REPLACE FUNCTION private.fase023_sincronizar_propuestas('));
assert(sql.includes('original := pg_get_functiondef('));
assert(sql.includes('FROM PUBLIC, anon, authenticated, authenticator, service_role, agro_direct_sale_executor'));
assert(!/UPDATE public\.(productos|pedidos)|INSERT INTO public\.movimientos|cron\.schedule|agro_pasar_a_|CREATE POLICY/.test(sql));
console.log('Estático OK: anticipación 3/1, plazo suficiente, deduplicación, permisos, motor conservado y solo avisos internos. PostgreSQL pendiente.');
if(process.argv.length>2 && !process.argv.includes('--static')) {
  const {sql:query,archivo,actor,u,p,falla}=require('./pruebas_chat03_local.cjs');
  const {prepararEntorno}=require('./pruebas_fase0753_a_local.cjs');
  prepararEntorno();
  archivo('supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql');
  query('UPDATE private.fase073_control SET habilitada=true;');
  archivo('supabase/migrations/20261222000001_preventa_disponibilidad_asistida.sql');
  archivo('supabase/migrations/20261222000002_plazos_comerciales_por_publicacion.sql');
  const oid=query("SELECT 'private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text)'::regprocedure::oid;");
  archivo('supabase/migrations/20261222000003_alertas_revision_comercial.sql');
  assert.equal(query("SELECT 'private.fase023_sincronizar_propuestas(date,uuid,uuid,integer,text)'::regprocedure::oid;"),oid);
  const today="(statement_timestamp() AT TIME ZONE 'America/Guayaquil')::date";
  const insert=(n,days,visible=true)=>query(`INSERT INTO public.productos
    (id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,
     estado_publicacion,precio_unitario,id_categoria,fecha_estimada_cosecha)
    VALUES('${p(n)}','${u(2)}',3,'Mora','kg',5,${visible},2,1,${today}+${days});
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
    SELECT '${p(n)}',3,(statement_timestamp() AT TIME ZONE 'UTC')
    WHERE NOT EXISTS(SELECT FROM public.historial_fases_producto WHERE id_producto='${p(n)}');`);
  const run=offset=>query(`SELECT private.fase023_sincronizar_propuestas(${today}+${offset},'${u(2)}',NULL,100,'ensayo');`);
  const count=n=>query(`SELECT count(*) FROM private.comercial_avisos_anticipados WHERE producto='${p(n)}';`);
  insert(91,4);insert(92,4,false);insert(93,1);insert(94,3);
  run(0);assert.equal(count(93),'0');assert.equal(count(94),'0');
  run(1);run(1);assert.equal(count(91),'1');assert.equal(count(92),'0');
  run(2);assert.equal(count(94),'1');
  run(3);run(3);assert.equal(count(91),'2');
  query(`UPDATE public.productos SET fecha_estimada_cosecha=${today}+7 WHERE id_producto='${p(91)}';`);
  run(4);assert.equal(count(91),'3');
  const rpc=`SELECT public.agro_contexto_revision_comercial('${p(91)}');`;
  falla('SET ROLE anon;'+rpc,'42501');falla(actor(3)+rpc,'42501');falla(actor(1)+rpc,'42501');
  falla(actor(2)+'SELECT * FROM private.comercial_avisos_anticipados;','42501');
  const context=JSON.parse(query(actor(2)+rpc));assert.equal(context.dias_restantes,7);
  assert(!('precio' in context));assert(!('inventario' in context));
  assert.equal(query(`SELECT count(*) FROM public.alertas_notificaciones
    WHERE referencia_tipo='revision_comercial' AND referencia_id='${p(91)}';`),'3');
  console.log('PostgreSQL OK: permisos, 3/1, plazos cortos, ocultos, reprogramación, deduplicación y OID conservado.');
}
