import assert from 'node:assert/strict';
import {readFile,writeFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import {resolve} from 'node:path';
const {PGlite}=await import(pathToFileURL(resolve(process.argv[2])).href);
const db=new PGlite();
try{
 await db.exec(`
 CREATE TABLE public.solicitudes_contacto(id_solicitud uuid PRIMARY KEY,id_destinatario uuid,created_at timestamptz);
 CREATE TABLE public.productos_favoritos(id_usuario uuid,id_producto uuid,PRIMARY KEY(id_usuario,id_producto));
 ALTER TABLE public.solicitudes_contacto ENABLE ROW LEVEL SECURITY;
 CREATE POLICY fixture_select ON public.solicitudes_contacto FOR SELECT USING (true);
 INSERT INTO public.solicitudes_contacto SELECT md5(n::text)::uuid,md5((n%500)::text)::uuid,'2026-01-01'::timestamptz+n*interval '1 second' FROM generate_series(1,20000) n;
 INSERT INTO public.productos_favoritos SELECT md5(n::text)::uuid,md5((n%1000)::text)::uuid FROM generate_series(1,20000) n;
 ANALYZE public.solicitudes_contacto; ANALYZE public.productos_favoritos;
 `);
 const queries=[
  ["destinatario","SELECT id_solicitud FROM public.solicitudes_contacto WHERE id_destinatario=md5('42')::uuid ORDER BY created_at DESC LIMIT 24",'solicitudes_destinatario_reciente_idx'],
  ["favoritos_por_producto","SELECT id_usuario FROM public.productos_favoritos WHERE id_producto=md5('42')::uuid",'favoritos_producto_idx'],
 ];
 const plans=async()=>Promise.all(queries.map(async([name,sql])=>({name,plan:(await db.query('EXPLAIN (ANALYZE,BUFFERS,FORMAT JSON) '+sql)).rows[0]['QUERY PLAN'][0]})));
 const fingerprint=async()=>(await db.query("SELECT 'solicitudes' AS table_name,count(*) AS rows,md5(string_agg(t::text,'' ORDER BY id_solicitud)) AS hash FROM public.solicitudes_contacto t UNION ALL SELECT 'favoritos',count(*),md5(string_agg(t::text,'' ORDER BY id_usuario,id_producto)) FROM public.productos_favoritos t")).rows;
 const policy=async()=>(await db.query('SELECT * FROM pg_policies ORDER BY tablename,policyname')).rows;
 const before=await plans(),data=await fingerprint(),policies=await policy();
 const migration=await readFile(new URL('../supabase/migrations/20261210035127_indices_consultas_frecuentes.sql',import.meta.url),'utf8');
 assert.equal((migration.match(/CREATE INDEX/g)||[]).length,2);
 assert.ok(!/\b(DROP|DELETE|TRUNCATE|UPDATE|ALTER)\s/i.test(migration));
 await db.exec(migration);
 const after=await plans();assert.deepEqual(await fingerprint(),data);assert.deepEqual(await policy(),policies);
 const indices=(await db.query("SELECT indexname FROM pg_indexes WHERE schemaname='public'")).rows.map(x=>x.indexname);
 for(const index of ['solicitudes_contacto_pkey','productos_favoritos_pkey',...queries.map(q=>q[2])])assert.ok(indices.includes(index));
 const nodes=(plan)=>[plan,...(plan.Plans??[]).flatMap(nodes)];
 const report={scope:'Prueba local PGlite, datos sinteticos. No mide produccion.',fixture_rows_per_table:20000,migration_applied_to_local_fixture:true,records_and_policies_unchanged:true,
  queries:queries.map(([name,,index],i)=>{
   assert.ok(nodes(after[i].plan.Plan).some(n=>n['Index Name']===index));
   return {name,before:nodes(before[i].plan.Plan).map(n=>n['Node Type']),after:nodes(after[i].plan.Plan).map(n=>n['Node Type']),used_index:index};
  })};
 if(process.argv[3])await writeFile(resolve(process.argv[3]),JSON.stringify(report,null,2)+'\n');
 console.log(JSON.stringify(report));
} catch(e){console.error(e.code??'',e.message);process.exitCode=1;}finally{await db.close();}
