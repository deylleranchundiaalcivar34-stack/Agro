// Pruebas con escritura en una base PGlite efímera y cuentas sintéticas.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { PGlite } = require(process.argv[2] || '@electric-sql/pglite');

const root = path.resolve(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const migration = read('supabase/historico_no_ejecutar/int-04.1/20261203000000_proteger_rol_perfil.sql');
const verification = read('agents/verificacion_admin_etapa_06_3_1.sql');
const reversible = read('agents/pruebas_admin_etapa_06_3_1.sql');
const id = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;

const fixture = `
  CREATE ROLE anon;
  CREATE ROLE authenticated;
  CREATE ROLE service_role;
  CREATE SCHEMA auth;
  CREATE SCHEMA private;
  CREATE TABLE auth.users(id uuid PRIMARY KEY);
  INSERT INTO auth.users VALUES ('${id(1)}'), ('${id(2)}'), ('${id(3)}'),
    ('${id(4)}'), ('${id(5)}'), ('${id(6)}');
  CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
    SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
  $$;
  CREATE TABLE public.tipos_usuario(id_tipo_usuario integer PRIMARY KEY, nombre_tipo text UNIQUE);
  INSERT INTO public.tipos_usuario VALUES (1, 'producer'), (2, 'buyer'), (3, 'admin');
  CREATE TABLE public.usuarios(
    id_usuario uuid PRIMARY KEY REFERENCES auth.users ON DELETE CASCADE,
    id_tipo_usuario integer NOT NULL REFERENCES public.tipos_usuario,
    nombres text, apellidos text, nombre_empresa text, correo_electronico text,
    updated_at timestamptz DEFAULT now()
  );
  INSERT INTO public.usuarios(id_usuario, id_tipo_usuario, nombres)
    VALUES ('${id(1)}', 2, 'Comprador'), ('${id(2)}', 1, 'Productor'),
           ('${id(3)}', 3, 'Admin A'), ('${id(4)}', 3, 'Admin B');
  CREATE FUNCTION private.is_assignable_role(integer)
  RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
    SELECT EXISTS (SELECT 1 FROM public.tipos_usuario
      WHERE id_tipo_usuario = $1 AND nombre_tipo IN ('buyer', 'producer'));
  $$;
  CREATE FUNCTION private.has_role(text)
  RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
    SELECT EXISTS (SELECT 1 FROM public.usuarios u JOIN public.tipos_usuario t USING (id_tipo_usuario)
      WHERE u.id_usuario = auth.uid() AND t.nombre_tipo = $1);
  $$;
  -- Modelo del trigger observado. Su cuerpo remoto no se ejecuta en PGlite.
  CREATE FUNCTION private.set_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
  BEGIN
    NEW.updated_at := now();
    RETURN NEW;
  END;
  $$;
  CREATE TRIGGER usuarios_set_updated_at BEFORE UPDATE ON usuarios
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();
  GRANT USAGE ON SCHEMA auth, private TO authenticated, anon;
  GRANT SELECT ON tipos_usuario TO authenticated;
  GRANT ALL ON usuarios TO anon;
  GRANT SELECT ON usuarios TO authenticated;
  GRANT UPDATE (nombres, apellidos, nombre_empresa, id_tipo_usuario) ON usuarios TO authenticated;
  ALTER TABLE usuarios ENABLE ROW LEVEL SECURITY;
  CREATE POLICY usuarios_select_self ON usuarios FOR SELECT TO authenticated USING (id_usuario = auth.uid());
  CREATE POLICY usuarios_update_self ON usuarios FOR UPDATE TO authenticated
    USING (id_usuario = auth.uid())
    WITH CHECK (id_usuario = auth.uid() AND private.is_assignable_role(id_tipo_usuario));
  -- Modelo de registro para comprobar que is_assignable_role sigue excluyendo admin.
  -- El trigger remoto de alta de Auth no forma parte de este esquema simulado.
  GRANT INSERT (id_usuario, id_tipo_usuario) ON usuarios TO authenticated;
  CREATE POLICY alta_simulada ON usuarios FOR INSERT TO authenticated
    WITH CHECK (id_usuario = auth.uid() AND private.is_assignable_role(id_tipo_usuario));
`;

async function main() {
  const db = new PGlite();
  let passed = 0;
  async function as(role, n, run) {
    await db.exec(`SET ROLE ${role}`);
    try {
      await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [n ? id(n) : '']);
      return await run();
    } finally {
      await db.exec('RESET ROLE');
    }
  }
  async function check(label, run) {
    await run();
    passed++;
    console.log(`APROBADA — ${label}`);
  }
  const query = (sql, params) => db.query(sql, params);
  const change = (type) => query('SELECT public.agro_cambiar_tipo_propio($1) AS perfil', [type]);
  const denied = (run, code = '42501') => assert.rejects(run, { code });
  async function edit(n, target, expected, name = 'Editado') {
    const r = await as('authenticated', n, () => query(
      'UPDATE usuarios SET nombres=$1 WHERE id_usuario=$2 RETURNING id_tipo_usuario',
      [name, id(target)],
    ));
    assert.deepEqual(r.rows, expected ? [{ id_tipo_usuario: expected }] : []);
  }

  try {
    await db.exec(fixture);
    await db.exec(verification);
    await check('La política anterior bloquea el guardado administrativo en la simulación',
      () => denied(() => edit(3, 3, 3)));
    await check('La política anterior admite degradación en la simulación', async () => {
      const result = await as('authenticated', 3, () => query(
        'UPDATE usuarios SET id_tipo_usuario=2 WHERE id_usuario=$1 RETURNING id_tipo_usuario', [id(3)],
      ));
      assert.deepEqual(result.rows, [{ id_tipo_usuario: 2 }]);
      await query('UPDATE usuarios SET id_tipo_usuario=3 WHERE id_usuario=$1', [id(3)]);
    });
    await check('La migración aborta ante UPDATE heredado y restaura el estado anterior', async () => {
      await db.exec('CREATE ROLE perfil_heredado; GRANT perfil_heredado TO authenticated; GRANT UPDATE ON usuarios TO perfil_heredado');
      await denied(() => db.exec(migration), 'P0001');
      await db.exec('ROLLBACK');
      assert.equal((await query("SELECT to_regprocedure('public.agro_cambiar_tipo_propio(text)') AS rpc")).rows[0].rpc, null);
      await db.exec('REVOKE perfil_heredado FROM authenticated');
    });
    await check('La migración aborta ante EXECUTE concedido por ACL predeterminada', async () => {
      await db.exec('CREATE ROLE rpc_por_defecto; ALTER DEFAULT PRIVILEGES GRANT EXECUTE ON FUNCTIONS TO rpc_por_defecto');
      await denied(() => db.exec(migration), 'P0001');
      await db.exec('ROLLBACK');
      assert.equal((await query("SELECT to_regprocedure('public.agro_cambiar_tipo_propio(text)') AS rpc")).rows[0].rpc, null);
      await db.exec('ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM rpc_por_defecto');
    });
    await db.exec(migration);
    await db.exec(verification);
    await check('Guion reversible ejecuta sus comprobaciones y restaura los tipos', async () => {
      const configured = ['comprador', 'productor', 'admin_a', 'admin_b'].reduce(
        (script, name, index) => script.replace(
          `-- SET LOCAL agro.prueba_${name} = '<uuid QA>';`,
          `SET LOCAL agro.prueba_${name} = '${id(index + 1)}';`,
        ),
        reversible,
      );
      const evidence = await db.exec(configured);
      assert.deepEqual(evidence.flatMap((result) => result.rows).map((row) => row.resultado),
        ['APROBADA', 'APROBADA', 'APROBADA']);
      const result = await query('SELECT id_tipo_usuario FROM usuarios ORDER BY id_usuario');
      assert.deepEqual(result.rows.map((row) => row.id_tipo_usuario), [2, 1, 3, 3]);

      const statuses = (results) => results.flatMap((result) => result.rows)
        .map((row) => row.resultado.split(':')[0]);
      assert.deepEqual(statuses(await db.exec(reversible)), ['OMITIDA', 'OMITIDA', 'OMITIDA']);
      await db.exec('REVOKE UPDATE (nombre_empresa) ON usuarios FROM authenticated');
      assert.deepEqual(statuses(await db.exec(configured)), ['APROBADA', 'FALLIDA', 'APROBADA']);
      await db.exec('GRANT UPDATE (nombre_empresa) ON usuarios TO authenticated');
    });
    await check('Comprador guarda datos propios', () => edit(1, 1, 2));
    await check('Productor guarda datos propios', () => edit(2, 2, 1));
    await check('Administrador guarda datos propios y conserva su permiso administrativo', async () => {
      await edit(3, 3, 3);
      const result = await as('authenticated', 3, () => query("SELECT private.has_role('admin') AS admin"));
      assert.equal(result.rows[0].admin, true);
    });
    await check('Comprador no escribe datos ajenos', () => edit(1, 2, null));
    for (const actor of [1, 2]) {
      await check(`Cuenta comercial ${actor} no puede obtener admin`,
        () => as('authenticated', actor, () => denied(() => change('admin'), '22023')));
    }
    for (const target of ['buyer', 'producer']) {
      await check(`Administrador no puede degradarse a ${target}`,
        () => as('authenticated', 3, () => denied(() => change(target))));
    }
    await check('Ningún tipo autenticado tiene UPDATE directo del rol', async () => {
      for (const actor of [1, 2, 3, 4]) {
        await as('authenticated', actor, () => denied(() => query('UPDATE usuarios SET id_tipo_usuario=1')));
      }
    });
    await check('Cambios comprador ↔ productor y reintento del mismo tipo', async () => {
      await as('authenticated', 1, async () => {
        for (const type of ['producer', 'producer', 'buyer']) {
          const result = await change(type);
          assert.equal(result.rows[0].perfil.id_usuario, id(1));
          assert.equal(result.rows[0].perfil.tipos_usuario.nombre_tipo, type);
          assert.equal(result.rows[0].perfil.nombres, 'Editado');
        }
      });
      await edit(1, 1, 2);
    });
    await check('Anónimo no edita ni ejecuta RPC y authenticated sin UID es rechazado', async () => {
      await as('anon', 0, async () => {
        await denied(() => query("UPDATE usuarios SET nombres='Anónimo'"));
        await denied(() => change('buyer'));
      });
      await as('authenticated', 0, () => denied(() => change('buyer')));
    });
    await check('Dos administradores editan su propia cuenta y no la del otro', async () => {
      await edit(3, 4, null);
      await edit(4, 3, null);
      await edit(4, 4, 3);
    });
    await check('Alta simulada conserva la lista de tipos autoasignables', async () => {
      await as('authenticated', 5, async () => {
        await denied(() => query('INSERT INTO usuarios(id_usuario,id_tipo_usuario) VALUES ($1,3)', [id(5)]));
        await denied(() => query('INSERT INTO usuarios(id_usuario,id_tipo_usuario) VALUES ($1,99)', [id(5)]));
        await query('INSERT INTO usuarios(id_usuario,id_tipo_usuario) VALUES ($1,2)', [id(5)]);
      });
      await as('authenticated', 6, () =>
        query('INSERT INTO usuarios(id_usuario,id_tipo_usuario) VALUES ($1,1)', [id(6)]));
    });
    await check('Rechaza tipos inválidos y argumentos de identidad o rol previo', async () => {
      await as('authenticated', 1, async () => {
        for (const value of [null, '', '3', 'PRODUCER', "buyer'; --"]) {
          await denied(() => change(value), '22023');
        }
        await denied(() => query('SELECT public.agro_cambiar_tipo_propio($1, $2::uuid)', ['buyer', id(3)]), '42883');
      });
    });
    await check('Identificador y correo están protegidos', async () => {
      await as('authenticated', 1, async () => {
        await denied(() => query('UPDATE usuarios SET id_usuario=$1', [id(6)]));
        await denied(() => query("UPDATE usuarios SET correo_electronico='modificado'"));
        await denied(() => query('UPDATE usuarios SET updated_at=now()'));
      });
    });
    await check('Un cambio interno previo a admin excluye la transición y conserva el perfil', async () => {
      await query('UPDATE usuarios SET id_tipo_usuario=3 WHERE id_usuario=$1', [id(2)]);
      await as('authenticated', 2, () => denied(() => change('buyer')));
      await edit(2, 2, 3);
    });
    console.log(`${passed} comprobaciones PGlite aprobadas`);
  } finally {
    await db.close();
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
