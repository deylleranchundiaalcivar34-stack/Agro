import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import {resolve} from 'node:path';
const {PGlite}=await import(pathToFileURL(resolve(process.argv[2])).href);
const db=new PGlite();
const user=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
try {
 await db.exec(`CREATE ROLE anon;CREATE ROLE authenticated;CREATE ROLE service_role;
 CREATE SCHEMA private;CREATE SCHEMA auth;CREATE TABLE auth.users(id uuid PRIMARY KEY);
 INSERT INTO auth.users VALUES ('${user(1)}'),('${user(2)}'),('${user(3)}');
 GRANT USAGE ON SCHEMA public TO anon,authenticated,service_role;`);
 await db.exec(await readFile(new URL('../supabase/migrations/20261210002458_limitar_consultas_openrouteservice.sql',import.meta.url),'utf8'));
 const reserve=async(id)=>(await db.query('SELECT public.ors01_reservar_consulta($1) AS quota',[id])).rows[0].quota;
 const requests=await Promise.all(Array.from({length:20},()=>reserve(user(1))));
 assert.equal(requests.filter(x=>x.allowed).length,10);
 assert.ok(requests.filter(x=>!x.allowed).every(x=>x.retry_after_seconds>0 && x.retry_after_seconds<=60));
 assert.equal((await reserve(user(2))).allowed,true,'Aislamiento por usuario');
 await db.exec(`UPDATE private.ors01_consumo_usuario SET inicio_minuto=clock_timestamp()-interval '61 seconds' WHERE id_usuario='${user(1)}'`);
 assert.equal((await reserve(user(1))).allowed,true);
 await db.exec(`UPDATE private.ors01_consumo_usuario SET solicitudes_dia=100,solicitudes_minuto=0 WHERE id_usuario='${user(1)}'`);
 const day=await reserve(user(1));assert.equal(day.allowed,false);assert.ok(day.retry_after_seconds>0 && day.retry_after_seconds<=86400);
 await db.exec(`UPDATE private.ors01_consumo_usuario SET dia_utc=((clock_timestamp() AT TIME ZONE 'UTC')::date-1) WHERE id_usuario='${user(1)}'`);
 assert.equal((await reserve(user(1))).allowed,true);
 await assert.rejects(()=>reserve(null),e=>e.code==='22023');
 for(const role of ['anon','authenticated']) {
  await db.exec('SET ROLE '+role);
  await assert.rejects(()=>reserve(user(1)),e=>e.code==='42501');
  await db.exec('RESET ROLE');
 }
 await db.exec('SET ROLE service_role');
 assert.equal((await reserve(user(3))).allowed,true);
 await assert.rejects(()=>db.query('SELECT * FROM private.ors01_consumo_usuario'),e=>e.code==='42501');
 await db.exec('RESET ROLE');
 const before=(await db.query('SELECT * FROM private.ors01_consumo_usuario ORDER BY id_usuario')).rows;
 await db.exec(await readFile(new URL('../supabase/reversion/deshabilitar_cuota_ors.sql',import.meta.url),'utf8'));
 assert.deepEqual((await db.query('SELECT * FROM private.ors01_consumo_usuario ORDER BY id_usuario')).rows,before);
 assert.equal((await db.query("SELECT has_function_privilege('service_role','public.ors01_reservar_consulta(uuid)','EXECUTE') AS allowed")).rows[0].allowed,false);
 console.log('PASS cuota ORS: 10/minuto, 100/dia, aislamiento, reinicio, permisos privados y reversion sin borrado.');
} catch(e){console.error(e.code??'',e.message);process.exitCode=1;} finally {await db.close();}
