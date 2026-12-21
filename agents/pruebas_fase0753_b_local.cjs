// Pruebas locales adaptadas para FASE-07.5.3.B (migración formal ORG-03 20261219000002 con control de activación).
// Uso tras autorizar ejecución en PostgreSQL 17: node agents/pruebas_fase0753_b_local.cjs RUTA_PSQL PUERTO ROL_INSTALADOR
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, p, u, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, hoy } = require('./pruebas_fase021_local.cjs');

const migracionFase073 = 'supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql';
const migracionOrg03 = 'supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql';

const consulta = (n) => `SELECT public.agro_consultar_mi_disponibilidad_organica('${p(n)}');`;
const cambiar = (n, k, r, activar = true) =>
  `SELECT public.agro_${activar ? 'ofrecer_organico' : 'retirar_oferta_organica'}('${p(n)}','${u(k)}',${r});`;
const conciliar = (n, k, c, r = 0) =>
  `SELECT public.agro_conciliar_organico_historico('${p(n)}','${u(k)}',${r},${c});`;
const lista = "SELECT COALESCE(jsonb_agg(t),'[]') FROM public.agro_listar_ofertas_organicas() t;";
const leer = (a, q) => JSON.parse(sql(actor(a) + q));
const claims = (n) => actor(n) + `SET request.jwt.claims='{"sub":"${u(n)}"}';\n`;

const fotoComercial = () =>
  sql(
    'SELECT jsonb_build_array(' +
      [
        'public.productos',
        'public.movimientos_inventario',
        'public.historial_fases_producto',
        'private.reservas_pedido',
        'public.pedidos',
        'public.detalles_pedido',
        'private.ventas_externas',
        'private.fase023_propuestas',
        'private.agro_operaciones_comerciales',
        'public.fotografias_producto',
        'public.ubicaciones_productores_publicas',
      ]
        .map((t) => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`)
        .join(',') +
      ');',
  );

async function carrera(opuestas = false) {
  const a = sesion('org03_f_a');
  const b = sesion('org03_f_b');
  try {
    const q = opuestas ? cambiar(14, 814, 2) : cambiar(14, 810, 0);
    const primera = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + q + '\n');
    const recibo = JSON.parse(await primera);
    assert.equal(recibo.visible, true);
    const segunda = b.linea();
    const rival = opuestas
      ? `DO $$ BEGIN PERFORM public.agro_retirar_oferta_organica('${p(14)}','${u(815)}',2);
          RAISE EXCEPTION 'Se aceptó revisión vencida';
          EXCEPTION WHEN serialization_failure THEN NULL; END $$; SELECT 'conflicto';`
      : q;
    b.enviar(actor(2) + rival + '\n');
    let espera = false;
    for (let i = 0; i < 25 && !espera; i++) {
      espera =
        sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='org03_f_b' AND cardinality(pg_blocking_pids(pid))>0);") === 't';
      if (!espera) await esperar(50);
    }
    a.enviar('COMMIT;\n');
    a.cerrar();
    b.cerrar();
    if (opuestas) assert.equal(await segunda, 'conflicto');
    else assert.deepEqual(JSON.parse(await segunda), recibo);
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert(espera);
    assert.equal(sql(`SELECT count(*) FROM private.org03_recibos WHERE clave='${u(810)}';`), '1');
  } finally {
    a.terminar();
    b.terminar();
  }
}

function prepararEntorno() {
  prepararFases();
  for (const nombre of ['2_fase022_cosecha_periodos', '3_fase023_propuestas_asistidas', '4_fase024_programacion_control']) {
    archivo('supabase/migrations/2026121800000' + nombre + '.sql');
  }
  sql(`
    ALTER TABLE public.alertas_notificaciones ADD COLUMN IF NOT EXISTS leida boolean DEFAULT false NOT NULL;
    ALTER TABLE public.productos DROP COLUMN oferta_organica_activa;
    CREATE TABLE public.fotografias_producto(id_fotografia int PRIMARY KEY, id_producto uuid, url_fotografia text);
    CREATE TABLE public.ubicaciones_productores_publicas(id_productor uuid PRIMARY KEY, canton text, provincia text, latitud numeric);
    INSERT INTO public.ubicaciones_productores_publicas VALUES ('${u(2)}','Ambato','Tungurahua',-1.25);
    INSERT INTO public.fotografias_producto VALUES
      (1,'${p(14)}','https://example.org/secreto?token=privado'),
      (2,'${p(14)}','https://res.cloudinary.com/demo/image/upload/v123/fruta.jpg');
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
      VALUES ('${p(41)}','${u(2)}',2,'Histórico 5 lb','lb',5,false,3);
    -- Simular función trigger existente en remoto public.agro_impedir_venta_organica().
    -- El trigger usa los permisos del invocador. Reproducir solo la lectura de fases documentada.
    ALTER TABLE public.fases_comercializacion ENABLE ROW LEVEL SECURITY;
    GRANT SELECT (id_fase, nombre_fase) ON public.fases_comercializacion TO authenticated;
    CREATE POLICY fases_select_authenticated ON public.fases_comercializacion
      FOR SELECT TO authenticated USING (true);
    -- Conservar la lectura del ejecutor de transiciones al activar RLS en esta tabla de prueba.
    CREATE POLICY agro_rpc_fase_select ON public.fases_comercializacion
      FOR SELECT TO agro_direct_sale_executor USING (true);
    CREATE FUNCTION public.agro_impedir_venta_organica() RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $fn$
    DECLARE organica integer;
    BEGIN
      SELECT f.id_fase INTO STRICT organica FROM public.fases_comercializacion f
      WHERE lower(btrim(f.nombre_fase)) = 'aprovechamiento orgánico';
      IF NEW.id_fase_actual = organica AND NEW.estado_publicacion IS DISTINCT FROM false THEN
        RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'Una publicación orgánica no puede ser oferta de venta';
      END IF;
      IF TG_OP = 'UPDATE' AND OLD.id_fase_actual = organica
         AND (NEW.id_fase_actual IS DISTINCT FROM organica OR NEW.estado_publicacion IS DISTINCT FROM false) THEN
        RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'Una publicación orgánica no puede reactivarse';
      END IF;
      RETURN NEW;
    END $fn$;
    CREATE TRIGGER agro_impedir_venta_organica BEFORE INSERT OR UPDATE ON public.productos
      FOR EACH ROW EXECUTE FUNCTION public.agro_impedir_venta_organica();
  `);
  archivo('supabase/migrations/20261218000005_fase025_notificaciones_avisos.sql');

  // Igual que en el grupo A, preparar el catálogo antes de que su DDL instale unaccent y pg_trgm.
  sql(`
    ALTER TABLE public.categorias_agricolas ADD COLUMN nombre_categoria text DEFAULT 'Frutas';
    GRANT SELECT ON public.categorias_agricolas TO authenticated;
    CREATE SCHEMA IF NOT EXISTS extensions;
    GRANT USAGE ON SCHEMA extensions TO authenticated;
  `);
  const ddl = readFileSync('supabase/migrations/20261205223622_catalogo_agricola_referencia.sql', 'utf8');
  assert(ddl.includes('DO $categorias$'));
  sql(ddl.split('DO $categorias$')[0] + 'COMMIT;');

  archivo(migracionFase073);
}

async function main() {
  prepararEntorno();
  const inicial = fotoComercial();

  // 1. Instalación pasiva: control apagado, lote histórico de 5 lb privado sin disponibilidad acreditada e independiente de FASE-07.3.
  archivo(migracionOrg03);
  assert.equal(sql('SELECT habilitada FROM private.org03_control WHERE id IS TRUE;'), 'f');
  assert.equal(sql('SELECT habilitada FROM private.fase073_control WHERE id IS TRUE;'), 'f');
  assert.equal(
    sql(`SELECT coalesce(confirmada::text,'NULL') || '|' || activa::text || '|' || historico::text FROM private.org03_lotes WHERE id_producto='${p(41)}';`),
    'NULL|false|true',
  );
  assert.equal(sql("SELECT count(*) FROM private.org03_historia WHERE entidad='org03_lotes' AND operacion='BASE_HISTORICO';"), '2');
  assert.equal(fotoComercial(), inicial);

  // 2. Protección de las 5 RPC mientras control=false (42501 no autorizados; 55000 autorizados) y ACL privadas.
  for (const q of [lista, consulta(41), cambiar(41, 800, 0), conciliar(41, 800, 2), cambiar(41, 800, 0, false)]) {
    falla('SET ROLE anon;' + q, '42501');
    falla('SET ROLE authenticated;' + q, '42501');
  }
  for (const a of [1, 3, 5]) {
    for (const q of [consulta(41), cambiar(41, 800, 0), conciliar(41, 800, 2), cambiar(41, 800, 0, false)]) {
      falla(actor(a) + q, '42501');
    }
  }
  falla(actor(3) + lista, '55000');
  for (const q of [consulta(41), cambiar(41, 800, 0), conciliar(41, 800, 2), cambiar(41, 800, 0, false)]) {
    falla(actor(2) + q, '55000');
  }
  assert.equal(sql('SELECT count(*) FROM private.org03_recibos;'), '0');

  for (const r of ['SET ROLE anon;', actor(2), actor(5), 'SET ROLE service_role;']) {
    falla(r + 'SELECT * FROM private.org03_control;', '42501');
    falla(r + 'UPDATE private.org03_control SET habilitada = true;', '42501');
    falla(r + 'UPDATE private.org03_lotes SET activa = true;', '42501');
    falla(r + 'SELECT * FROM private.org03_recibos;', '42501');
    falla(r + 'SELECT private.org03_habilitada();', '42501');
    falla(r + 'SELECT private.org03_requerir_activa();', '42501');
    falla(r + `SELECT private.org03_libre('${p(6)}');`, '42501');
  }
  falla(actor(2) + `UPDATE public.productos SET estado_publicacion=true WHERE id_producto='${p(41)}';`, '23514');
  assert.equal(sql(`SELECT private.org03_libre('${p(6)}'),private.org03_libre('${p(9)}');`), 'f|f');
  console.log('1. Instalación pasiva, independencia de FASE-07.3, bloqueo de 5 RPC y ACL privadas.');

  // 3. Activación autorizada de ORG-03 sin tocar FASE-07.3 (sigue false).
  sql(`UPDATE private.org03_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  assert.equal(sql('SELECT habilitada FROM private.fase073_control WHERE id IS TRUE;'), 'f');
  assert.equal(sql("SELECT count(*) FROM private.org03_historia WHERE entidad='org03_control' AND operacion='UPDATE';"), '1');
  assert.deepEqual(leer(3, lista), []);

  // 4. Conciliación del histórico de 5 lb, rechazo de excesos/decimales y lote agotado.
  assert.equal(leer(2, consulta(41)).motivo, 'requiere_conciliacion');
  falla(actor(2) + cambiar(41, 801, 0), '23514');
  for (const c of ['-1', '5.01', '1.001', "'NaN'"]) falla(actor(2) + conciliar(41, 802, c), '23514');
  const fisico = leer(2, conciliar(41, 802, 3.25));
  assert.equal(fisico.disponible, 3.25);
  assert.equal(fisico.activa, false);
  assert.deepEqual(leer(2, conciliar(41, 802, 3.25)), fisico);
  assert.equal(leer(2, cambiar(41, 804, 1)).visible, true);
  assert.equal(leer(3, lista)[0].cantidad, 3.25);
  assert.equal(leer(2, cambiar(41, 805, 2, false)).activa, false);
  assert.equal(leer(2, conciliar(12, 806, 0)).motivo, 'agotado');
  falla(actor(2) + cambiar(12, 807, 1), '23514');
  assert.equal(fotoComercial(), inicial);
  console.log('2. Histórico de 5 lb conciliado explícitamente y estado comercial intacto.');

  // 5. Transiciones manual y asistida (con motor FASE-02.1 aún activo al estar fase073_control=false).
  sql(
    claims(2) +
      `SELECT public.agro_pasar_a_canales_alternativos('${p(30)}',5,4,'unidad',1,true);
       SELECT public.agro_pasar_a_aprovechamiento_organico('${p(30)}',4,true);`,
  );
  leer(5, `SELECT public.agro_admin_configurar_periodos('${u(900)}',${hoy},3,4,NULL,1,NULL,false);`);
  leer(2, `SELECT public.agro_confirmar_cosecha('${p(14)}',${hoy}-7,'${u(901)}',0,NULL);`);
  leer(2, 'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const [prop] = leer(2, `SELECT public.agro_listar_mis_propuestas_fase('activas','${p(14)}');`);
  assert.equal(prop.fase_destino, 'aprovechamiento orgánico');
  assert.equal(
    leer(2, `SELECT public.agro_aceptar_propuesta_fase('${prop.id_propuesta}','${u(902)}',NULL,NULL,NULL,true,NULL);`).propuesta.estado,
    'aceptada',
  );
  for (const n of [14, 30]) {
    const d = leer(2, consulta(n));
    assert.equal(d.activa, false);
    assert.equal(d.origen, 'destino_organico');
    assert.equal(d.disponible, 5);
    assert.equal(sql(`SELECT saldo_posterior=0 FROM public.movimientos_inventario WHERE id_producto='${p(n)}' AND tipo='destino_organico';`), 't');
  }

  // 6. Concurrencia, proyección pública sin coordenadas y desactivación/reactivación segura.
  const antesOferta = fotoComercial();
  await carrera();
  const filas = leer(3, lista);
  assert.deepEqual(filas, [
    {
      id_producto: p(14),
      nombre: 'Producto HAB',
      fotografia: 'https://res.cloudinary.com/demo/image/upload/v123/fruta.jpg',
      cantidad: 5,
      unidad: 'unidad',
      zona: 'Ambato, Tungurahua',
    },
  ]);
  assert.equal(sql(`SELECT estado_publicacion FROM public.productos WHERE id_producto='${p(14)}';`), 'f');

  // Desactivar ORG-03 conserva lotes activos, conciliaciones y recibos, pero bloquea las 5 RPC.
  sql(`UPDATE private.org03_control SET habilitada = false, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  falla(actor(3) + lista, '55000');
  falla(actor(2) + consulta(14), '55000');
  assert.equal(sql(`SELECT activa FROM private.org03_lotes WHERE id_producto='${p(14)}';`), 't');
  assert.equal(sql(`SELECT confirmada FROM private.org03_lotes WHERE id_producto='${p(41)}';`), '3.25');
  assert.equal(fotoComercial(), antesOferta);

  // Reactivar recupera la visibilidad sin perder datos; el retiro y las operaciones opuestas siguen funcionando.
  sql(`UPDATE private.org03_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  assert.equal(leer(3, lista).length, 1);
  assert.equal(leer(2, cambiar(14, 813, 1, false)).visible, false);
  await carrera(true);
  assert.equal(leer(2, consulta(14)).revision, 3);
  assert.equal(fotoComercial(), antesOferta);
  console.log('3. Concurrencia, desactivación/reactivación segura y preservación completa.');
}

main().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
