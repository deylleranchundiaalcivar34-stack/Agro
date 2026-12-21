// Pruebas locales adaptadas para FASE-07.5.3.A (migración formal 20261219000001 con control de activación en servidor).
// Uso tras autorizar FASE-07.5.3.B: node agents/pruebas_fase0753_a_local.cjs RUTA_PSQL PUERTO ROL_INSTALADOR
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, actor, u, p, falla, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, hoy } = require('./pruebas_fase021_local.cjs');

const migracionFormal = 'supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql';
const leer = (n, q) => JSON.parse(sql(actor(n) + q));
const periodo = (n) => `SELECT public.agro_consultar_periodo_publicacion('${p(n)}');`;
const ver = (n) => leer(2, periodo(n));
const agrupar = (k, r, t, h = true, v = 0) =>
  `SELECT public.agro_admin_agrupar_referencia('${u(k)}',${r},${t},${h},${v});`;
const asignar = (k, n, r, v = 0) =>
  `SELECT public.agro_clasificar_publicacion('${u(k)}','${p(n)}',${r},${v});`;
const tipo = (k, d, a, id = 'NULL', fecha = hoy) =>
  `SELECT public.agro_admin_configurar_periodos_tipo('${u(k)}',1,${fecha},${d},${a},${id});`;
const cosecha = (n, k, d, v = 0) =>
  leer(2, `SELECT public.agro_confirmar_cosecha('${p(n)}',${hoy}-${d},'${u(k)}',${v},'Verificación física');`);
const lote = (dias = 0) => JSON.parse(sql(`SELECT private.fase023_ejecutar_lote(${hoy}+${dias},100);`));
const props = (n) => leer(2, `SELECT public.agro_listar_mis_propuestas_fase('activas','${p(n)}');`);
const avisos = (n) => Number(sql(`SELECT count(*) FROM private.fase025_notificaciones WHERE id_producto='${p(n)}';`));
const buscar = "SELECT jsonb_agg(r) FROM public.agro_buscar_productos_referencia('andina') r;";

const estadoComercial = () =>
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
        'private.agro_operaciones_comerciales',
        'private.negociaciones_comerciales',
        'private.org03_lotes',
        'private.org03_recibos',
        'public.productos_referencia',
        'public.alias_producto_referencia',
        'private.fase024_configuracion',
      ]
        .map((t) => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`)
        .join(',') +
      ');',
  );

function prepararEntorno() {
  prepararFases();
  for (const nombre of ['2_fase022_cosecha_periodos', '3_fase023_propuestas_asistidas', '4_fase024_programacion_control']) {
    archivo('supabase/migrations/2026121800000' + nombre + '.sql');
  }
  sql(`
    ALTER TABLE public.alertas_notificaciones ADD COLUMN IF NOT EXISTS leida boolean DEFAULT false NOT NULL;
    ALTER TABLE public.productos DROP COLUMN oferta_organica_activa;
    CREATE TABLE public.fotografias_producto(id_fotografia int, id_producto uuid, url_fotografia text);
    CREATE TABLE public.ubicaciones_productores_publicas(id_productor uuid, canton text, provincia text);
    ALTER TABLE public.categorias_agricolas ADD COLUMN nombre_categoria text DEFAULT 'Frutas';
    GRANT SELECT ON public.categorias_agricolas TO authenticated;
    CREATE SCHEMA IF NOT EXISTS extensions;
    GRANT USAGE ON SCHEMA extensions TO authenticated;
  `);
  archivo('supabase/migrations/20261218000005_fase025_notificaciones_avisos.sql');
  archivo('agents/organico03_ofertas_local.sql');
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(12)}','${u(590)}',0,1);`);
  leer(2, `SELECT public.agro_ofrecer_organico('${p(12)}','${u(591)}',1);`);

  const ddl = readFileSync('supabase/migrations/20261205223622_catalogo_agricola_referencia.sql', 'utf8');
  assert(ddl.includes('DO $categorias$'));
  sql(ddl.split('DO $categorias$')[0] + 'COMMIT;');

  sql(`
    INSERT INTO public.productos_referencia(nombre,id_categoria,variedad,fuente,estado) VALUES
      ('Mora',1,NULL,'local','aprobado'),
      ('Mora castilla',1,'Castilla','local','aprobado'),
      ('Mora sin espinas',1,'Sin espinas','local','aprobado'),
      ('Papa',2,NULL,'local','aprobado'),
      ('En revisión',1,NULL,'local','pendiente');
    INSERT INTO public.alias_producto_referencia(id_producto_referencia,nombre,fuente) VALUES (2,'Andina','local');
    UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-5)+time '05:00' WHERE id_producto='${p(30)}';
    UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-1)+time '05:00' WHERE id_producto='${p(14)}';
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      VALUES('${p(14)}',1,(${hoy}-40)+time '06:00');
    UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-2)+time '04:59' WHERE id_producto='${p(35)}';
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      SELECT id_producto,id_fase_nueva,fecha_transicion FROM public.historial_fases_producto WHERE id_producto='${p(36)}';
  `);
  leer(5, `SELECT public.agro_admin_configurar_periodos('${u(600)}','2026-12-01',120,60,NULL,1,NULL,false);`);
}

async function carreraClasificacion() {
  const a = sesion('fase0753_a');
  const b = sesion('fase0753_b');
  try {
    const q = asignar(615, 30, 2);
    const x = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + q + '\n');
    const uno = await x;
    const y = b.linea();
    b.enviar(actor(2) + q + '\n');
    let bloqueo = false;
    for (let i = 0; i < 25 && !bloqueo; i++) {
      bloqueo =
        sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='fase0753_b' AND cardinality(pg_blocking_pids(pid))>0);") === 't';
      if (!bloqueo) await esperar(60);
    }
    a.enviar('COMMIT;\n');
    a.cerrar();
    b.cerrar();
    assert.equal(await y, uno);
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert(bloqueo);
    assert.equal(ver(30).revision, 1);
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function main() {
  prepararEntorno();
  const antes = estadoComercial();
  const busquedaInicial = leer(2, buscar);
  assert.equal(busquedaInicial[0].nombre, 'Mora castilla');

  // 1. Instalación con control desactivado por defecto y conservación de firma/permisos/BASE.
  archivo(migracionFormal);
  assert.equal(sql('SELECT habilitada FROM private.fase073_control WHERE id IS TRUE;'), 'f');
  assert.equal(
    sql("SELECT prosecdef FROM pg_proc WHERE oid='private.fase021_evaluar(date,uuid,uuid,integer)'::regprocedure;"),
    'f',
  );
  assert.equal(estadoComercial(), antes);

  // 2. Evaluación anterior sin cambios mientras habilitada=false (Canales alternativos usa cosecha acumulada 180d).
  // Con cosecha real de 40 días en producto 14 (Canales alternativos), legado NO propone (40 < 180)
  // aunque el ingreso a Canales alternativos tenga 1 día o aunque se pruebe umbral con otra regla menor.
  const evalAntes = leer(2, 'SELECT public.agro_evaluar_mis_fases();');
  const legadoDirecto = JSON.parse(
    sql(`SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id_producto) FROM private.fase073_evaluar_legado(${hoy},'${u(2)}',NULL,100) x;`),
  );
  assert.deepEqual(evalAntes, legadoDirecto);
  const prod6Legado = evalAntes.find((r) => r.id_producto === p(6));
  assert(
    prod6Legado &&
      prod6Legado.bloqueos.includes('pedido_abierto') &&
      prod6Legado.bloqueos.includes('reserva_abierta') &&
      !prod6Legado.es_candidato,
  );
  console.log('1. Instalación pasiva y evaluador FASE-02.1 idéntico mientras control=false.');

  // 3. Seis RPC nuevas bloqueadas (55000) para actores autorizados y 42501 para no autorizados;
  //    RPC previas (APK anteriores) operativas normalmente.
  for (const q of [
    periodo(30),
    agrupar(601, 1, 1),
    asignar(602, 30, 2),
    tipo(603, 5, 3),
    'SELECT public.agro_listar_tipos_agricolas(1);',
    'SELECT public.agro_admin_listar_periodos_tipo(1);',
  ]) {
    falla('SET ROLE anon;' + q, '42501');
    falla(actor(3) + q, '42501');
  }
  falla(actor(2) + periodo(30), '55000');
  falla(actor(2) + asignar(602, 30, 2), '55000');
  falla(actor(2) + 'SELECT public.agro_listar_tipos_agricolas(1);', '55000');
  falla(actor(5) + agrupar(601, 1, 1), '55000');
  falla(actor(5) + tipo(603, 5, 3), '55000');
  falla(actor(5) + 'SELECT public.agro_admin_listar_periodos_tipo(1);', '55000');
  assert.equal(sql('SELECT count(*) FROM private.fase073_recibos;'), '0');
  assert.equal(leer(5, 'SELECT public.agro_admin_listar_periodos(NULL, 1);').length, 1);
  assert.equal(leer(2, `SELECT public.agro_consultar_cosecha('${p(30)}');`).revision, 0);
  console.log('2. Bloqueo de las 6 RPC nuevas (55000/42501) y compatibilidad con APK anteriores.');

  // 4. Intentos de activación/lectura directa del control por roles no autorizados.
  for (const roleStmt of [
    'SET ROLE anon;',
    'SET ROLE authenticated;',
    actor(1),
    actor(2),
    actor(5),
    'SET ROLE service_role;',
  ]) {
    falla(roleStmt + 'SELECT habilitada FROM private.fase073_control;', '42501');
    falla(roleStmt + 'UPDATE private.fase073_control SET habilitada = true;', '42501');
    falla(roleStmt + 'INSERT INTO private.fase073_control(id, habilitada) VALUES (false, true);', '42501');
    falla(roleStmt + 'SELECT private.fase073_requerir_activa();', '42501');
    falla(roleStmt + `SELECT * FROM private.fase073_evaluar_nuevo(${hoy}, NULL, NULL, 10);`, '42501');
  }
  console.log('3. Protección de private.fase073_control frente a roles no autorizados.');

  // 5. Activación autorizada por DBA/postgres y verificación de auditoría + reutilización de claves previas.
  sql(`UPDATE private.fase073_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  assert.equal(
    sql("SELECT count(*) FROM private.fase073_historia WHERE entidad='fase073_control' AND operacion='UPDATE';"),
    '1',
  );

  // 6. Evaluación completa con contadores independientes, reglas por tipo, concurrencia y reserva abierta protegida.
  const inicial = ver(30);
  assert.equal(inicial.origen, 'categoria');
  assert.equal(inicial.duracion, 120);
  assert.equal(inicial.dias_en_fase, 5);
  assert.equal(inicial.dias_restantes, 115);
  assert.equal(ver(14).duracion, 60);
  assert.equal(ver(14).dias_en_fase, 1);
  assert.equal(ver(35).dias_en_fase, 3);
  assert.equal(ver(32).origen, 'sin_regla');
  assert.equal(ver(34).error_historial, 'historial_ausente');
  for (const n of [33, 36]) {
    assert.equal(ver(n).error_historial, 'historial_inconsistente');
    assert.equal(ver(n).ingreso, null);
  }
  assert.equal(ver(12).duracion, null);
  assert.equal(ver(12).es_candidato, false);
  assert.equal(ver(11).es_candidato, true);
  assert(ver(6).bloqueos.includes('pedido_abierto'));
  assert(ver(8).bloqueos.includes('negociacion_pendiente'));

  for (const [r, t] of [
    [1, 1],
    [2, 1],
    [3, 1],
    [4, 4],
  ]) {
    leer(5, agrupar(605 + r, r, t));
  }
  assert.equal(leer(2, 'SELECT public.agro_listar_tipos_agricolas(1);').length, 3);
  await carreraClasificacion();
  leer(2, asignar(617, 14, 3));
  assert.equal(ver(14).tipo, 1);

  const reglaTipo = leer(5, tipo(620, 5, 3));
  assert.deepEqual(leer(5, tipo(620, 5, 3)), reglaTipo);
  assert.equal(ver(30).origen, 'tipo');
  cosecha(30, 622, 20);
  cosecha(14, 623, 40);
  assert.equal(ver(30).es_candidato, true);
  assert.equal(ver(14).es_candidato, false);
  assert.equal(ver(14).dias_restantes, 2);

  // Confirmar protección explícita de reserva abierta en ambos evaluadores (comprometido > 0 en p(6) y p(7)).
  for (const prodRes of [ver(6), ver(7)]) {
    assert(prodRes.bloqueos.includes('reserva_abierta'));
    assert(prodRes.bloqueos.includes('pedido_abierto'));
    assert.equal(prodRes.es_candidato, false);
  }

  lote();
  const [propTipo] = props(30);
  assert(propTipo && propTipo.id_regla === reglaTipo.id_regla);
  assert.equal(avisos(30), 1);
  console.log('4. Activación autorizada, motor FASE-07.3 completo y reservas abiertas protegidas.');

  // 7. Desactivación segura después de usar el nuevo motor:
  //    conserva datos/reglas/clasificaciones, vuelve a evaluador legado e invalida propuesta ligada a id_tipo al resincronizar.
  sql(`UPDATE private.fase073_control SET habilitada = false, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  falla(actor(2) + periodo(30), '55000');
  falla(actor(5) + tipo(699, 2, 2), '55000');
  assert.equal(sql('SELECT count(*) FROM private.fase073_mapa;'), '4');
  assert.equal(sql(`SELECT count(*) FROM private.fase021_reglas WHERE id_tipo = 1;`), '1');
  lote();
  assert.equal(props(30).length, 0);
  assert.equal(sql(`SELECT estado FROM private.fase023_propuestas WHERE id_propuesta='${propTipo.id_propuesta}';`), 'obsoleta');
  assert.equal(leer(5, 'SELECT public.agro_admin_listar_periodos(NULL, 1);').length, 1);
  assert.deepEqual(leer(2, buscar), busquedaInicial);
  assert.equal(leer(2, `SELECT public.agro_consultar_mi_disponibilidad_organica('${p(12)}');`).visible, true);
  assert.equal(estadoComercial(), antes);
  console.log('5. Desactivación segura posterior, conservación de datos e invalidación limpia en resincronización.');
}

module.exports = { prepararEntorno };
if (require.main === module) main().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
