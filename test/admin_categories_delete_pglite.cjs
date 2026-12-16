// Ejecuta las migraciones y el guion reversible con PostgreSQL local en memoria.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { PGlite } = require(process.argv[2] || '@electric-sql/pglite');

const root = path.resolve(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8').replace(/\r\n/g, '\n');
const migration = 'supabase/migrations/20261202000001_admin_eliminar_categoria.sql';
const installed = read('agents/pruebas_admin_etapa_04_4.sql');
const integrated = read('agents/pruebas_admin_etapa_04_4_reversible.sql');
const photo = read('agents/verificacion_estado_admin_etapa_04_4.sql');
const simulatedOnly = {
  bloqueo_productos: 'Reservada para datos simulados en PGlite',
  bloqueo_recomendaciones: 'Reservada para datos simulados en PGlite',
};

// Comprueba que el guion integrado copie el cuerpo completo y conserve un único rollback.
function verifyScripts() {
  const start = '-- Inicio del cuerpo de la migración 04.4\n';
  const end = '-- Fin del cuerpo de la migración 04.4\n\n';
  const [preamble, sections] = integrated.split(start);
  const [body, tests] = sections.split(end);
  assert.equal(body, read(migration).replace(/^BEGIN;\n|COMMIT;\n$/g, ''));
  assert.equal(tests, installed.slice(installed.indexOf('-- Comprueba permisos')));
  const transaction = preamble.slice(preamble.indexOf('BEGIN;\n'));
  assert.equal(transaction, installed.slice(installed.indexOf('BEGIN;\n'), installed.indexOf('-- Comprueba permisos')));
  for (const script of [integrated, installed]) {
    assert.deepEqual(script.match(/^(?:BEGIN|COMMIT|ROLLBACK);$/gm), ['BEGIN;', 'ROLLBACK;']);
    assert.match(script, /BEGIN;\nSET TRANSACTION ISOLATION LEVEL REPEATABLE READ;/);
    assert.ok(script.endsWith('ROLLBACK;\n'));
  }
}

async function main() {
  verifyScripts();
  const db = new PGlite();
  try {
    await db.exec(`
      CREATE ROLE anon;
      CREATE ROLE authenticated;
      CREATE ROLE service_role;
      CREATE SCHEMA auth;
      CREATE SCHEMA private;
      CREATE TABLE public.tipos_usuario (
        id_tipo_usuario integer PRIMARY KEY, nombre_tipo text NOT NULL
      );
      CREATE TABLE public.usuarios (
        id_usuario uuid PRIMARY KEY, id_tipo_usuario integer NOT NULL
      );
      INSERT INTO public.tipos_usuario VALUES (1, 'admin'), (2, 'buyer'), (3, 'producer');
      INSERT INTO public.usuarios
      SELECT gen_random_uuid(), id_tipo_usuario FROM public.tipos_usuario;
      CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS
      $$ SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
      CREATE FUNCTION private.has_role(tipo text) RETURNS boolean
      LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS
      $$ SELECT EXISTS (
        SELECT 1 FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
        WHERE u.id_usuario = auth.uid() AND t.nombre_tipo = tipo
      ) $$;
      GRANT USAGE ON SCHEMA auth, private TO authenticated;
      CREATE TABLE public.categorias_agricolas (
        id_categoria serial PRIMARY KEY, nombre_categoria varchar(100) UNIQUE NOT NULL
      );
      ALTER TABLE public.categorias_agricolas ENABLE ROW LEVEL SECURITY;
      GRANT SELECT ON public.categorias_agricolas TO authenticated;
      CREATE POLICY categorias_select_authenticated ON public.categorias_agricolas
        FOR SELECT TO authenticated USING (true);
      CREATE TABLE public.productos (
        id_categoria integer NOT NULL REFERENCES public.categorias_agricolas,
        estado_publicacion boolean NOT NULL, fase integer NOT NULL
      );
      CREATE TABLE public.alternativas_aprovechamiento (
        id_categoria integer REFERENCES public.categorias_agricolas
      );
      CREATE TABLE public.referencia_adicional (
        id_categoria integer REFERENCES public.categorias_agricolas
      );
    `);
    for (const migration of [
      '20261127000000_admin_listar_categorias.sql',
      '20261202000000_admin_gestionar_categorias.sql',
    ]) {
      await db.exec(read(`supabase/migrations/${migration}`));
    }
    await db.exec(`
      INSERT INTO public.categorias_agricolas (id_categoria, nombre_categoria)
      VALUES (100, 'Categoría existente');
    `);

    // Toma la fotografía fuera del guion, antes de ejecutarlo y tras confirmar el rollback.
    async function snapshot() {
      const { rows } = await db.query(photo);
      assert.equal(rows.length, 1);
      assert.match(rows[0].huella_estado, /^[a-f0-9]{32}$/);
      return rows[0];
    }

    async function checkRollback(label, script, before, approved, omissions) {
      const notices = [];
      const results = await db.exec(script, { onNotice: (notice) => notices.push(notice.message) });
      const omitted = Object.keys(omissions).length;
      const expected = {
        aprobadas: approved,
        omitidas: omitted,
        registradas: 9,
        motivos_omision: omissions,
      };
      assert.equal(approved + omitted, expected.registradas);
      const summary = results.find((result) => result.fields.some((field) => field.name === 'registradas'));
      assert.deepEqual(summary.rows, [expected]);
      assert.equal(notices.filter((message) => message.startsWith('APROBADA:')).length, approved);
      assert.equal(notices.filter((message) => message.startsWith('OMITIDA:')).length, omitted);
      assert.deepEqual(await snapshot(), before);
      process.stdout.write(`${label}: ${JSON.stringify(expected)}, huella ${before.huella_estado} restaurada.\n`);
    }

    const before = await snapshot();
    assert.equal(before.fotografia.rpc.eliminar.existe, false);
    assert.equal(before.fotografia.claves_foraneas.length, 3);
    assert.equal(before.fotografia.estado_secuencia.is_called, false);
    await checkRollback('Integrado con esquema auditado', integrated, before, 7, simulatedOnly);

    await db.exec(`
      CREATE FUNCTION private.trigger_sin_auditar() RETURNS trigger LANGUAGE plpgsql AS
      $$ BEGIN RAISE EXCEPTION 'Se ejecutó un trigger sin auditar'; END; $$;
      CREATE TRIGGER trigger_sin_auditar BEFORE INSERT ON public.categorias_agricolas
        FOR EACH ROW EXECUTE FUNCTION private.trigger_sin_auditar();
    `);
    const withTrigger = await snapshot();
    assert.ok(withTrigger.fotografia.triggers.some((trigger) => trigger.nombre === 'trigger_sin_auditar'));
    await checkRollback('Integrado con trigger sin auditar', integrated, withTrigger, 5, {
      ...simulatedOnly,
      eliminacion_y_contadores: 'Efectos sin auditar: trigger trigger_sin_auditar',
      categoria_inexistente: 'Requiere la fila de prueba eliminada',
    });
    await db.exec('DROP TRIGGER trigger_sin_auditar ON public.categorias_agricolas');

    await db.exec(read(migration));
    const afterInstall = await snapshot();
    const rpc = afterInstall.fotografia.rpc.eliminar;
    assert.equal(rpc.existe, true);
    assert.match(rpc.definicion, /FOR UPDATE/);
    assert.equal(rpc.propietario, 'postgres');
    assert.ok(rpc.acl.length > 0);
    assert.equal(rpc.execute_efectivo.authenticated, true);
    assert.equal(rpc.execute_efectivo.anon, false);
    assert.equal(rpc.execute_efectivo.service_role, false);
    await checkRollback('Posinstalación con esquema auditado', installed, afterInstall, 7, simulatedOnly);

    await db.exec(`
      CREATE RULE regla_sin_auditar AS ON INSERT TO public.categorias_agricolas DO INSTEAD NOTHING;
    `);
    const withRule = await snapshot();
    assert.ok(withRule.fotografia.reglas.some((rule) => rule.nombre === 'regla_sin_auditar'));
    await checkRollback('Posinstalación con regla sin auditar', installed, withRule, 5, {
      ...simulatedOnly,
      eliminacion_y_contadores: 'Efectos sin auditar: regla regla_sin_auditar',
      categoria_inexistente: 'Requiere la fila de prueba eliminada',
    });
    await db.exec('DROP RULE regla_sin_auditar ON public.categorias_agricolas');

    // Crea dependencias simuladas y comprueba tanto la validación como el respaldo de una FK.
    await db.exec(`
      BEGIN;
      INSERT INTO public.categorias_agricolas VALUES (-20, 'Productos'),
        (-21, 'Recomendaciones'), (-22, 'FK adicional');
      INSERT INTO public.productos VALUES (-20, false, 3);
      INSERT INTO public.alternativas_aprovechamiento VALUES (-21);
      INSERT INTO public.referencia_adicional VALUES (-22);
      SELECT set_config('request.jwt.claim.sub',
        (SELECT id_usuario::text FROM public.usuarios WHERE id_tipo_usuario = 1), true);
      SET LOCAL ROLE authenticated;
      DO $casos$
      DECLARE
        id integer;
        mensaje text;
      BEGIN
        FOREACH id IN ARRAY ARRAY[-20, -21, -22] LOOP
          BEGIN
            PERFORM public.agro_admin_eliminar_categoria(id);
            RAISE EXCEPTION 'La RPC aceptó una categoría con dependencias';
          EXCEPTION WHEN foreign_key_violation THEN
            GET STACKED DIAGNOSTICS mensaje = MESSAGE_TEXT;
            IF mensaje <> 'No se puede eliminar la categoría porque tiene dependencias' THEN
              RAISE;
            END IF;
          END;
          IF NOT EXISTS (SELECT 1 FROM public.categorias_agricolas WHERE id_categoria = id) THEN
            RAISE EXCEPTION 'Desapareció una categoría protegida';
          END IF;
        END LOOP;
      END;
      $casos$;
      ROLLBACK;
    `);
    assert.deepEqual(await snapshot(), afterInstall);
    process.stdout.write(
      'Dependencias simuladas (producto no publicado, recomendación y FK adicional): ' +
      '{"aprobadas":3,"omitidas":0,"registradas":3,"motivos_omision":{}}.\n'
    );

    // Retira identidades solo del esquema simulado para medir las omisiones por falta de datos.
    await db.exec('DELETE FROM public.usuarios WHERE id_tipo_usuario IN (1, 3)');
    await checkRollback('Posinstalación sin admin ni productor', installed, afterInstall, 4, {
      ...simulatedOnly,
      producer: 'SIN DATOS: identidad de producer',
      eliminacion_y_contadores: 'SIN DATOS: identidad de admin',
      categoria_inexistente: 'Requiere la fila de prueba eliminada',
    });
  } finally {
    await db.close();
  }
}

main().catch((error) => {
  process.stderr.write(`${error.stack}\n`);
  process.exitCode = 1;
});
