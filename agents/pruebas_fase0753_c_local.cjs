// Pruebas locales adaptadas para FASE-07.5.3.C (migración formal ORG-04 20261219000003 integrada con FASE-07.3 y ORG-03).
// Uso tras autorizar ejecución en PostgreSQL 17: node agents/pruebas_fase0753_c_local.cjs RUTA_PSQL PUERTO ROL_INSTALADOR
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, p, u, s, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, hoy } = require('./pruebas_fase021_local.cjs');

const migFase073 = 'supabase/migrations/20261219000001_fase073_tipos_agricolas_relojes.sql';
const migOrg03 = 'supabase/migrations/20261219000002_org03_ofertas_aprovechamiento_organico.sql';
const migOrg04 = 'supabase/migrations/20261219000003_org04_chat_consultas_organicas.sql';

const claims = (n) => actor(n) + `SET request.jwt.claims='{"sub":"${u(n)}"}';\n`;
const leer = (n, q) => JSON.parse(sql(actor(n) + q));
const consultarOrganico = (id, prod, cant, msg = 'Solicito este lote orgánico') =>
  `SELECT public.agro_consultar_oferta_organica('${s(id)}','${p(prod)}',${cant},'${msg}');`;
const consultarComercial = (id, prod, cant, msg = 'Consulta comercial') =>
  `SELECT public.chat03_enviar_solicitud('${s(id)}','${p(prod)}',${cant},'${msg}');`;
const responder = (id, aceptar) => `SELECT public.chat03_responder_solicitud('${s(id)}',${aceptar});`;
const contexto = (id) => `SELECT public.agro_contexto_consulta('${s(id)}');`;
const ofrecer = (n, k, r, activar = true) =>
  `SELECT public.agro_${activar ? 'ofrecer_organico' : 'retirar_oferta_organica'}('${p(n)}','${u(k)}',${r});`;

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
      ]
        .map((t) => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`)
        .join(',') +
      ');',
  );

async function retiroConcurrenteConConsulta(prodNum, cycleRevision) {
  const a = sesion('org04_f_retiro');
  const b = sesion('org04_f_consulta');
  try {
    const primera = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + ofrecer(prodNum, 950, cycleRevision, false) + '\n');
    const retiroRes = JSON.parse(await primera);
    assert.equal(retiroRes.activa, false);

    const segunda = b.linea();
    segunda.catch(() => {});
    b.enviar(
      actor(3) +
        'BEGIN;\n' +
        `DO $$ BEGIN PERFORM public.agro_consultar_oferta_organica('${s(951)}','${p(prodNum)}',1,'Carrera retiro');
          RAISE EXCEPTION 'Debió fallar'; EXCEPTION WHEN insufficient_privilege THEN NULL; END $$;
          SELECT 'bloqueada_por_retiro';\n`,
    );

    let bloqueada = false;
    for (let i = 0; i < 30 && !bloqueada; i++) {
      bloqueada =
        sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='org04_f_consulta' AND cardinality(pg_blocking_pids(pid))>0);") === 't';
      if (!bloqueada) await esperar(50);
    }
    assert(bloqueada, 'La consulta orgánica concurrente debe bloquearse sobre el producto');

    a.enviar('COMMIT;\n');
    a.cerrar();
    const resB = await segunda;
    b.enviar('COMMIT;\n');
    b.cerrar();
    await Promise.all([a.confirmar(), b.confirmar()]);
    assert.equal(resB, 'bloqueada_por_retiro');
    assert.equal(sql(`SELECT count(*) FROM public.solicitudes_contacto WHERE id_solicitud='${s(951)}';`), '0');
  } finally {
    a.terminar();
    b.terminar();
  }
}

// D.5.A puede registrar la línea base antes de instalar las tres migraciones.
function prepararEntorno(antesDeMigrar = () => {}) {
  prepararFases();
  for (const nombre of ['2_fase022_cosecha_periodos', '3_fase023_propuestas_asistidas', '4_fase024_programacion_control']) {
    archivo('supabase/migrations/2026121800000' + nombre + '.sql');
  }
  sql(`
    CREATE SCHEMA IF NOT EXISTS realtime;
    CREATE TABLE IF NOT EXISTS realtime.messages(extension text, event text, payload jsonb);
    CREATE FUNCTION realtime.topic() RETURNS text LANGUAGE sql AS $$ SELECT '' $$;
    ALTER TABLE public.alertas_notificaciones ADD COLUMN IF NOT EXISTS leida boolean DEFAULT false NOT NULL;
    ALTER TABLE public.productos DROP COLUMN oferta_organica_activa;
    CREATE TABLE public.fotografias_producto(id_fotografia int PRIMARY KEY, id_producto uuid, url_fotografia text);
    CREATE TABLE public.ubicaciones_productores_publicas(id_productor uuid PRIMARY KEY, canton text, provincia text, latitud numeric);
    INSERT INTO public.ubicaciones_productores_publicas VALUES('${u(2)}','Ambato','Tungurahua',-1.25);
    INSERT INTO public.fotografias_producto VALUES
      (1,'${p(14)}','https://example.org/secreto?token=privado'),
      (2,'${p(14)}','https://res.cloudinary.com/demo/image/upload/v123/fruta.jpg');
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
      VALUES('${p(41)}','${u(2)}',2,'Histórico sin libro','lb',5,false,3.75);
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
  archivo('supabase/migrations/20261208000003_chat_lecturas_y_escritura.sql');
  archivo('supabase/migrations/20261208000004_chat_realtime_y_push.sql');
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

  // Sembrar una solicitud comercial histórica previa antes de instalar ORG-04.
  const convHistorica = sql(actor(1) + consultarComercial(699, 1, 1, 'Solicitud comercial previa'));
  assert(convHistorica.length > 10);
  assert.equal(sql(actor(2) + responder(699, true)), convHistorica);

  antesDeMigrar(convHistorica);
  archivo(migFase073);
  archivo(migOrg03);
  archivo(migOrg04);
  // Conservar el ID previo a la migración para comprobar que la consulta mixta reutiliza la sala.
  return convHistorica;
}

async function main() {
  const convHistorica = prepararEntorno();

  // 1. Instalación con ORG-03 y FASE-07.3 desactivados, permisos, vista y conservación histórica.
  assert.equal(sql('SELECT habilitada FROM private.org03_control WHERE id IS TRUE;'), 'f');
  assert.equal(sql('SELECT habilitada FROM private.fase073_control WHERE id IS TRUE;'), 'f');
  assert.equal(sql(`SELECT contexto || '|' || coalesce(ciclo_organico::text,'NULL') FROM public.solicitudes_contacto WHERE id_solicitud='${s(699)}';`), 'comercial|NULL');
  assert.equal(
    sql(`SELECT 'security_invoker=true' = ANY (coalesce(reloptions, ARRAY[]::text[])) FROM pg_class WHERE oid='public.chat03_tarjetas_solicitud'::regclass;`),
    't',
  );
  // APK anterior: SELECT por las 13 columnas previas sigue funcionando sin contexto explícito.
  assert.equal(
    sql(actor(1) + `SELECT count(*) FROM (SELECT id_solicitud,id_conversacion,id_producto,id_comprador,id_destinatario,producto_nombre_contacto,unidad_contacto,cantidad_solicitada,mensaje_inicial,estado_solicitud,created_at,responded_at,id_chat_historico FROM public.chat03_tarjetas_solicitud WHERE id_solicitud='${s(699)}') q;`),
    '1',
  );

  for (const rol of ['anon', 'authenticated', 'service_role']) {
    assert.equal(sql(`SELECT has_function_privilege('${rol}','private.org04_enviar(uuid,uuid,numeric,text,text)','EXECUTE');`), 'f');
    assert.equal(sql(`SELECT has_function_privilege('${rol}','private.org04_ciclo(public.productos)','EXECUTE');`), 'f');
    assert.equal(sql(`SELECT has_function_privilege('${rol}','private.neg01_contexto(uuid)','EXECUTE');`), 'f');
  }
  assert.equal(sql("SELECT has_function_privilege('anon','public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)','EXECUTE');"), 'f');
  assert.equal(sql("SELECT has_function_privilege('authenticated','public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)','EXECUTE');"), 't');
  assert.equal(sql("SELECT has_function_privilege('authenticated','public.agro_contexto_consulta(uuid)','EXECUTE');"), 't');
  assert.equal(sql("SELECT has_function_privilege('authenticated','private.chat03_enviar_solicitud(uuid,uuid,numeric,text)','EXECUTE');"), 't');

  // Con ORG-03 desactivado: consultas orgánicas nuevas fallan (55000); chat comercial sigue operativo; FASE-07.3 sigue apagada.
  falla(actor(3) + consultarOrganico(700, 14, 1), '55000');
  const convComOffline = sql(actor(3) + consultarComercial(720, 1, 1, 'Consulta comercial con ORG-03 apagado'));
  assert.equal(sql(actor(2) + responder(720, true)), convComOffline);
  const negComOffline = leer(3, `SELECT public.neg01_operar('crear','${s(720)}','${u(970)}',NULL,NULL,NULL,1,'unidad',3.125,'venta directa','Activa');`);
  assert.equal(negComOffline.estado, 'pendiente');
  console.log('1. Instalación pasiva, solicitudes históricas, compatibilidad APK y chat comercial activo OK.');

  // 2. Activar ORG-03 (FASE-07.3 permanece desactivada: independencia total).
  sql(`UPDATE private.org03_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  assert.equal(sql('SELECT habilitada FROM private.fase073_control WHERE id IS TRUE;'), 'f');
  falla(actor(2) + `SELECT public.agro_consultar_periodo_publicacion('${p(14)}');`, '55000');

  leer(5, `SELECT public.agro_admin_configurar_periodos('${u(900)}',${hoy},3,4,NULL,1,NULL,false);`);
  leer(2, `SELECT public.agro_confirmar_cosecha('${p(14)}',${hoy}-7,'${u(901)}',0,NULL);`);
  leer(2, 'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const [prop14] = leer(2, `SELECT public.agro_listar_mis_propuestas_fase('activas','${p(14)}');`);
  leer(2, `SELECT public.agro_aceptar_propuesta_fase('${prop14.id_propuesta}','${u(902)}',NULL,NULL,NULL,true,NULL);`);
  leer(2, `SELECT public.agro_ofrecer_organico('${p(14)}','${u(910)}',0);`);

  sql(`
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
      VALUES('${p(42)}','${u(2)}',2,'Histórico cero','kg',5,false,1.5);
    INSERT INTO private.org03_lotes(id_producto,titular,unidad,registrada,historico)
      VALUES('${p(42)}','${u(2)}','kg',5,true);
  `);
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(42)}','${u(911)}',0,0);`);
  const snapshotInicial = fotoComercial();

  // 3. Permisos por rol, idempotencia y conversaciones mixtas (u(1) ya tiene solicitud comercial s(699) con u(2)).
  falla('SET ROLE anon;' + consultarOrganico(700, 14, 1), '42501');
  falla('SET ROLE authenticated;' + consultarOrganico(700, 14, 1), '42501');
  falla(actor(5) + consultarOrganico(700, 14, 1), '42501');
  falla(actor(2) + consultarOrganico(700, 14, 1), '42501');
  falla(actor(3) + consultarOrganico(700, 12, 1), '42501');
  falla(actor(3) + consultarOrganico(700, 42, 1), '42501');
  falla(actor(3) + consultarComercial(700, 14, 1), '42501');
  falla(actor(3) + consultarOrganico(700, 14, 6), '23514');
  falla(actor(3) + consultarOrganico(700, 14, 1.5), '23514');

  const convBuyer = sql(actor(3) + consultarOrganico(701, 14, 2));
  assert.equal(sql(actor(3) + consultarOrganico(701, 14, 2)), convBuyer);
  falla(actor(3) + consultarComercial(701, 14, 2, 'Solicito este lote orgánico'), '22023');
  falla(actor(3) + consultarOrganico(701, 14, 3), '22023');
  falla(actor(3) + consultarOrganico(702, 14, 1), '23505');

  // Conversación mixta: u(1) consulta oferta orgánica de u(2) reutilizando la misma sala de s(699).
  const convMixta = sql(actor(1) + consultarOrganico(703, 14, 3));
  assert.equal(convMixta, convHistorica);
  assert.equal(
    sql(actor(1) + `SELECT count(*) FILTER (WHERE contexto='comercial') || '|' || count(*) FILTER (WHERE contexto='organico') FROM public.chat03_tarjetas_solicitud WHERE id_conversacion='${convMixta}';`),
    '1|1',
  );
  console.log('2. Consultas orgánicas, roles, idempotencia y conversaciones mixtas OK.');

  // 4. Notificaciones, privacidad, bloqueo comercial y lectura persistente.
  assert.equal(sql(`SELECT count(*) || ':' || max(titulo) FROM public.alertas_notificaciones WHERE referencia_id='${s(701)}';`), '1:Nueva consulta orgánica');
  const pushReq = JSON.parse(sql(`SET ROLE service_role; SELECT public.chat05_reclamar_push('${u(3)}','contact_request','${s(701)}');`));
  assert.equal(pushReq.receptor, u(2));
  assert.equal(sql(actor(4) + `SELECT count(*) FROM public.chat03_tarjetas_solicitud WHERE id_solicitud='${s(701)}';`), '0');
  falla(actor(4) + contexto(701), '42501');
  assert.equal(sql(actor(2) + responder(701, true)), convBuyer);

  const ctxAntes = leer(3, contexto(701));
  assert.equal(ctxAntes.contexto, 'organico');
  assert.equal(ctxAntes.oferta_disponible, true);
  assert.equal(ctxAntes.puede_escribir, true);
  assert.equal(ctxAntes.permite_operaciones_comerciales, false);
  assert.equal(ctxAntes.permite_entrega_organica, true);
  assert.equal(ctxAntes.precio_unitario, undefined);
  assert.equal(ctxAntes.latitud, undefined);

  falla(actor(3) + `SELECT public.neg01_operar('crear','${s(701)}',gen_random_uuid(),NULL,NULL,NULL,1,'unidad',2,'venta directa','Oferta');`, '42501');
  falla(actor(3) + `SELECT public.neg01_consultar('${s(701)}');`, '42501');
  falla(actor(3) + `SELECT public.comp01_operar('crear','${p(14)}',gen_random_uuid(),1,'unidad',1);`, '23514');
  falla(actor(2) + `SELECT public.agro_registrar_venta_externa('${p(14)}',1,'unidad','feria',gen_random_uuid());`, '23514');
  falla(actor(2) + `SELECT public.agro_ajustar_inventario_libre('${p(14)}',4,'Ajuste',gen_random_uuid());`, '23514');
  falla(actor(2) + `SELECT public.agro_confirmar_pedido('${u(999)}','${u(998)}',1,gen_random_uuid());`, '42501');

  sql(actor(3) + `INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido) VALUES('${convBuyer}','${u(3)}','¿Coordinamos?');`);
  sql(actor(2) + `SELECT public.chat04_marcar_lectura('${convBuyer}', now() + interval '1 second');`);
  console.log('3. Notificaciones, push, privacidad y bloqueo comercial en servidor OK.');

  // 5. Desactivación de ORG-03 con conversación aceptada (s701) y pendiente (s703):
  //    impide nuevas consultas/aceptaciones (55000), conserva mensajería e historial, marca oferta_disponible=false
  //    y mantiene bloqueado neg01_contexto.
  sql(`UPDATE private.org03_control SET habilitada = false, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  falla(actor(1) + consultarOrganico(704, 14, 1), '55000');
  falla(actor(2) + responder(703, true), '55000');
  const ctxOffline = leer(3, contexto(701));
  assert.equal(ctxOffline.oferta_disponible, false);
  assert.equal(ctxOffline.disponible_organico, null);
  assert.equal(ctxOffline.puede_escribir, true);
  assert.equal(ctxOffline.permite_operaciones_comerciales, false);
  assert.equal(ctxOffline.permite_entrega_organica, false);
  falla(actor(3) + `SELECT public.neg01_operar('crear','${s(701)}',gen_random_uuid(),NULL,NULL,NULL,1,'unidad',2,'venta directa','Oferta');`, '42501');
  sql(actor(2) + `INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido) VALUES('${convBuyer}','${u(2)}','Seguimos conversando con control apagado.');`);

  // Reactivar ORG-03, retirar concurrentemente y reofrecer en nuevo ciclo (ciclo 0 histórico no recupera elegibilidad).
  sql(`UPDATE private.org03_control SET habilitada = true, actualizado_en = statement_timestamp() WHERE id IS TRUE;`);
  await retiroConcurrenteConConsulta(14, 1);
  falla(actor(2) + responder(703, true), '42501');
  assert.equal(sql(actor(2) + responder(703, false)), convMixta);

  leer(2, ofrecer(14, 952, 2, true));
  // s(701) pertenecía al ciclo 0 -> tras retirar y reactivar NO recupera elegibilidad (oferta_disponible=false).
  assert.equal(leer(3, contexto(701)).ciclo_organico, 0);
  assert.equal(leer(3, contexto(701)).oferta_disponible, false);
  // Nueva consulta s(705) nace en ciclo 2 y reutiliza la conversación existente.
  assert.equal(sql(actor(3) + consultarOrganico(705, 14, 1)), convBuyer);
  assert.equal(leer(3, contexto(705)).ciclo_organico, 2);
  assert.equal(leer(3, contexto(705)).oferta_disponible, true);
  assert.equal(fotoComercial(), snapshotInicial);
  console.log('4. Desactivación/reactivación ORG-03, ciclos posteriores y conservación de historial OK.');

  // 6. Transición comercial p(5) -> orgánico y conservación de independencia frente a FASE-07.3.
  const convP5 = sql(actor(1) + consultarComercial(710, 5, 2, 'Consulta comercial previa p5'));
  assert.equal(sql(actor(2) + responder(710, true)), convP5);
  const negP5 = leer(1, `SELECT public.neg01_operar('crear','${s(710)}','${u(960)}',NULL,NULL,NULL,2,'unidad',3.125,'venta directa','Negociación previa');`);
  sql(claims(2) + `SELECT public.agro_pasar_a_canales_alternativos('${p(5)}',20,3.125,'unidad',1,true);
    SELECT public.agro_pasar_a_aprovechamiento_organico('${p(5)}',4,true);`);
  assert.equal(leer(1, contexto(710)).contexto, 'comercial');
  falla(actor(2) + `SELECT public.neg01_operar('aceptar','${s(710)}','${u(961)}','${negP5.id_negociacion}','${negP5.id_propuesta}',1,2,'unidad',3.125,'venta directa',NULL);`, 'P0001');
  falla(actor(1) + `SELECT public.comp01_operar('crear','${p(5)}','${u(962)}',1,'unidad',3.125);`, '23514');
  assert.equal(sql('SELECT habilitada FROM private.fase073_control WHERE id IS TRUE;'), 'f');
  console.log('5. Transición comercial->orgánico e independencia FASE-07.3 OK.');
}

// Compartir el montaje sin ejecutar los grupos de C al importar la suite.
module.exports = { prepararEntorno, claims, leer, consultarOrganico, responder, contexto, ofrecer, fotoComercial };
if (require.main === module) main().catch((e) => {
  console.error(e.stack || e.message);
  process.exitCode = 1;
});
