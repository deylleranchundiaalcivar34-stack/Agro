import assert from 'node:assert/strict';
import { readFile, readdir } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const root = new URL('../', import.meta.url);
const read = p => readFile(new URL(p, root), 'utf8');
const hash = s => createHash('sha256').update(s.replace(/\r\n/g,'\n')).digest('hex');
const manifest = JSON.parse(await read('supabase/conciliacion/historial_migraciones.json'));
const snapshot = JSON.parse(await read('supabase/conciliacion/inventario_estado_vigente.json'));
const inventory = (await read('supabase/conciliacion/inventario_estado_vigente.sql')).replace(/\r\n/g,'\n');
assert.equal(hash(inventory), snapshot.sha256);
for (const f of snapshot.functions) {
  const start = '-- INICIO FUNCION ' + f.schema + '.' + f.name + '\n';
  const end = '-- FIN FUNCION ' + f.schema + '.' + f.name;
  const ddl = inventory.split(start)[1]?.split(end)[0];
  assert.ok(ddl, 'Definicion ausente: ' + f.name);
  assert.equal(hash(ddl), f.sha256, 'Definicion alterada: ' + f.name);
}
for (const f of manifest.historical) {
  const path = f.file ?? f.archived_path;
  assert.equal(hash(await read(path)), f.sha256);
}
for (const f of manifest.recovered) {
  assert.equal(hash(await read(f.file)), f.sha256);
  assert.equal(f.original_sql_available, false);
}
const active = (await readdir(new URL('supabase/migrations/', root))).filter(f => f.endsWith('.sql'));
const versions = active.map(f => f.split('_')[0]);
assert.ok(versions.every(v => /^\d{14}$/.test(v)));
assert.equal(new Set(versions).size, versions.length, 'Versiones duplicadas');
assert.equal(active.length, manifest.remote_versions.length + manifest.pending.length);
assert.ok(manifest.remote_versions.every(m => versions.includes(m.version)));
for (const p of manifest.pending) assert.ok(active.includes(p.file.split('/').at(-1)));
const registered = new Set(manifest.remote_versions.map(m => m.version));
assert.ok(manifest.recovered.every(m => registered.has(m.version)), 'Un marcador no debe quedar pendiente');
assert.deepEqual(active.filter(f => !registered.has(f.split('_')[0])).sort(), manifest.pending.map(p => p.file.split('/').at(-1)).sort());
console.log(`OK conciliacion: ${manifest.remote_versions.length} versiones remotas, 13 archivos historicos intactos, ${manifest.recovered.length} marcadores explicitos y ${manifest.pending.length} pendientes.`);

if (process.argv.includes('--manifest-only')) process.exit(0);

const { PGlite } = await import(pathToFileURL(resolve(process.argv[2])).href);
const db = new PGlite();
const fixture = JSON.parse(await read('test/fixtures/permisos_roles_produccion.json'));
const tables = ['alternativas_aprovechamiento','chats_lecturas','fotografias_producto','perfiles_contacto_privados','productos_favoritos'];
const uid = n => '00000000-0000-0000-0000-' + String(n).padStart(12,'0');
const quote = s => '"' + s.replaceAll('"','""') + '"';
const migration = await read('supabase/migrations/20261210000100_revocar_truncate_roles_aplicacion.sql');
async function as(role, user, action) {
  await db.exec('BEGIN; SET LOCAL ROLE ' + role + "; SELECT set_config('request.jwt.claim.sub','" + (user ? uid(user) : '') + "',true);");
  try { return await action(); } finally { await db.exec('ROLLBACK'); }
}
async function rows(sql) { return (await db.query(sql)).rows; }
async function denied(sql) {
  await assert.rejects(() => db.exec(sql), e => e.code === '42501');
}
try {
  await db.exec(`
    CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
    CREATE SCHEMA auth; CREATE SCHEMA private;
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
      $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    CREATE TABLE public.tipos_usuario(id_tipo_usuario integer, nombre_tipo text);
    CREATE TABLE public.usuarios(id_usuario uuid, id_tipo_usuario integer);
    INSERT INTO public.tipos_usuario VALUES (1,'productor'),(2,'comprador'),(3,'administrador');
    INSERT INTO public.usuarios VALUES ('${uid(1)}',1),('${uid(2)}',2),('${uid(3)}',3);
    CREATE TABLE public.productos(id_producto uuid, id_productor uuid, estado_publicacion boolean);
    INSERT INTO public.productos VALUES ('${uid(11)}','${uid(1)}',true),('${uid(12)}','${uid(1)}',false);
    CREATE TABLE public.conversaciones_privadas(id_conversacion uuid,usuario_menor uuid,usuario_mayor uuid,habilitada_en timestamptz);
    CREATE TABLE public.conversaciones_chats_historicos(id_chat uuid,id_conversacion uuid);
    INSERT INTO public.conversaciones_privadas VALUES ('${uid(21)}','${uid(1)}','${uid(2)}',now());
    INSERT INTO public.conversaciones_chats_historicos VALUES ('${uid(22)}','${uid(21)}');
    CREATE TABLE public.alternativas_aprovechamiento(id integer, nombre text);
    CREATE TABLE public.fotografias_producto(id integer,id_producto uuid,nombre text);
    CREATE TABLE public.productos_favoritos(id_usuario uuid,id_producto uuid);
    CREATE TABLE public.chats_lecturas(id_chat uuid,id_usuario uuid,valor integer);
    CREATE TABLE public.perfiles_contacto_privados(id_usuario uuid,valor text);
    INSERT INTO public.alternativas_aprovechamiento VALUES (1,'Prueba local');
    INSERT INTO public.fotografias_producto VALUES (1,'${uid(11)}','Visible'),(2,'${uid(12)}','Privada');
    INSERT INTO public.productos_favoritos VALUES ('${uid(2)}','${uid(11)}');
    INSERT INTO public.chats_lecturas VALUES ('${uid(22)}','${uid(1)}',1),('${uid(22)}','${uid(2)}',2);
    INSERT INTO public.perfiles_contacto_privados VALUES ('${uid(1)}','Local 1'),('${uid(2)}','Local 2'),('${uid(3)}','Local 3');
    GRANT USAGE ON SCHEMA public,auth,private TO anon,authenticated,service_role;
    GRANT SELECT ON public.productos TO anon,authenticated;
  `);
  await db.exec('SET check_function_bodies = false;');
  for (const h of fixture.helpers) await db.exec(h.ddl);
  await db.exec('SET check_function_bodies = true;');
  for (const t of tables) {
    await db.exec('ALTER TABLE public.' + t + ' ENABLE ROW LEVEL SECURITY; GRANT ALL ON TABLE public.' + t + ' TO anon,authenticated,service_role;');
  }
  for (const p of fixture.policies) {
    await db.exec('CREATE POLICY ' + quote(p.policyname) + ' ON public.' + quote(p.tablename) +
      ' AS ' + p.permissive + ' FOR ' + p.cmd + ' TO ' + p.roles.map(quote).join(',') +
      (p.qual ? ' USING (' + p.qual + ')' : '') + (p.with_check ? ' WITH CHECK (' + p.with_check + ')' : ''));
  }
  // Explicit query parameters to compare the complete non-TRUNCATE ACL.
  const aclQuery = () => db.query("SELECT table_name,grantee,privilege_type FROM information_schema.role_table_grants WHERE table_schema='public' AND table_name=ANY($1) AND privilege_type <> 'TRUNCATE' ORDER BY 1,2,3",[tables]).then(r=>r.rows);
  const policies = () => rows("SELECT * FROM pg_policies WHERE schemaname='public' ORDER BY tablename,policyname");
  const data = async () => {
    const out = {};
    for (const t of tables) out[t] = await rows('SELECT * FROM public.' + t + ' ORDER BY 1,2');
    return out;
  };
  const beforeAcl = await aclQuery(), beforePolicies = await policies(), beforeData = await data();
  async function behavior() {
    const result = {};
    for (const [name,role,user] of [['anon','anon',0],['productor','authenticated',1],['comprador','authenticated',2],['administrador','authenticated',3]]) {
      result[name] = await as(role,user,async()=> {
        const r = {};
        for (const t of tables) r[t] = await rows('SELECT * FROM public.' + t + ' ORDER BY 1,2');
        return r;
      });
    }
    assert.equal(result.anon.fotografias_producto.length,0);
    assert.equal(result.productor.fotografias_producto.length,2);
    assert.equal(result.comprador.fotografias_producto.length,1);
    assert.equal(result.administrador.fotografias_producto.length,1);
    assert.equal(result.administrador.chats_lecturas.length,0);
    assert.equal(result.productor.chats_lecturas.length,2);
    for (const role of ['productor','comprador','administrador']) assert.equal(result[role].perfiles_contacto_privados.length,1);
    await as('authenticated',1,async()=>{
      await db.exec("INSERT INTO public.fotografias_producto VALUES (3,'"+uid(11)+"','Propia'); UPDATE public.fotografias_producto SET nombre='Editada' WHERE id=3; DELETE FROM public.fotografias_producto WHERE id=3;");
      await db.exec("UPDATE public.chats_lecturas SET valor=9 WHERE id_usuario='"+uid(1)+"'; UPDATE public.perfiles_contacto_privados SET valor='Propio' WHERE id_usuario='"+uid(1)+"';");
    });
    await as('authenticated',2,async()=>{
      await db.exec("INSERT INTO public.productos_favoritos VALUES ('"+uid(2)+"','"+uid(11)+"'); DELETE FROM public.productos_favoritos WHERE id_usuario='"+uid(2)+"';");
    });
    await as('authenticated',2,()=>denied("INSERT INTO public.fotografias_producto VALUES (4,'"+uid(11)+"','Ajena')"));
    await as('authenticated',1,()=>denied("INSERT INTO public.productos_favoritos VALUES ('"+uid(1)+"','"+uid(11)+"')"));
    await as('authenticated',3,()=>denied("INSERT INTO public.chats_lecturas VALUES ('"+uid(22)+"','"+uid(3)+"',1)"));
    await as('anon',0,()=>denied("INSERT INTO public.perfiles_contacto_privados VALUES ('"+uid(4)+"','Anonimo')"));
    return result;
  }
  const baseline = await behavior();
  await db.exec(migration);
  await db.exec(migration); // Idempotencia.
  assert.deepEqual(await aclQuery(),beforeAcl);
  assert.deepEqual(await policies(),beforePolicies);
  assert.deepEqual(await data(),beforeData);
  assert.deepEqual(await behavior(),baseline);
  for (const role of ['anon','authenticated']) for (const table of tables) {
    const privilege = await db.query('SELECT has_table_privilege($1,$2,\'TRUNCATE\') AS allowed',[role,'public.'+table]);
    assert.equal(privilege.rows[0].allowed,false);
    await as(role,role==='anon'?0:1,()=>denied('TRUNCATE TABLE public.'+table));
  }
  assert.deepEqual(await data(),beforeData);
  // Si existe TRUNCATE heredado, la migracion falla y se revierte por completo.
  await db.exec('GRANT TRUNCATE ON public.productos_favoritos TO PUBLIC; GRANT TRUNCATE ON public.fotografias_producto TO authenticated;');
  await assert.rejects(()=>db.exec(migration),/TRUNCATE heredado/);
  await db.exec('ROLLBACK;');
  assert.equal((await db.query("SELECT has_table_privilege('authenticated','public.fotografias_producto','TRUNCATE') AS allowed")).rows[0].allowed,true);
  await db.exec('REVOKE TRUNCATE ON public.productos_favoritos FROM PUBLIC; REVOKE TRUNCATE ON public.fotografias_producto FROM authenticated;');
  assert.deepEqual(await aclQuery(),beforeAcl);
  await db.exec('ALTER TABLE public.productos_favoritos DISABLE ROW LEVEL SECURITY;');
  await assert.rejects(()=>db.exec(migration),/sin RLS/);
  await db.exec('ROLLBACK; ALTER TABLE public.productos_favoritos ENABLE ROW LEVEL SECURITY;');
  assert.deepEqual(await policies(),beforePolicies);
  // Ningun marcador puede hacerse pasar por una instalacion desde cero.
  for (const f of manifest.recovered) {
    const marker = await read(f.file);
    await assert.rejects(()=>db.exec(marker),/Falta el historial original/);
  }
  await db.exec('CREATE SCHEMA supabase_migrations; CREATE TABLE supabase_migrations.schema_migrations(version text PRIMARY KEY); CREATE TABLE public.movimientos_inventario(id integer);');
  for (const m of manifest.remote_versions) await db.query('INSERT INTO supabase_migrations.schema_migrations VALUES ($1)',[m.version]);
  const objectsBefore = await rows("SELECT oid,relname,relkind FROM pg_class ORDER BY oid");
  for (const f of manifest.recovered) await db.exec(await read(f.file));
  assert.deepEqual(await rows("SELECT oid,relname,relkind FROM pg_class ORDER BY oid"),objectsBefore);
  assert.deepEqual(await data(),beforeData);
  console.log('OK marcadores: registrados, fuera de la cola pendiente y sin reinstalar objetos.');
  console.log('OK permisos: anon, productor, comprador y administrador; 10 TRUNCATE denegados; CRUD/RLS/datos intactos; idempotencia y rollback.');
} finally { await db.close(); }
