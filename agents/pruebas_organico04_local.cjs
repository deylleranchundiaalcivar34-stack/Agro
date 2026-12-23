// PostgreSQL 17 desechable. El arnés compartido fuerza 127.0.0.1 y crea otra base.
const assert = require('node:assert/strict');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, p, u, s, sesion } = require('./pruebas_chat03_local.cjs');
const { prepararFases, hoy } = require('./pruebas_fase021_local.cjs');

const claims = n => actor(n) + `SET request.jwt.claims='{"sub":"${u(n)}"}';\n`;
const leer = (n, q) => JSON.parse(sql(actor(n) + q));
const consultarOrganico = (id, prod, cant, msg = 'Solicito este lote orgánico') =>
  `SELECT public.agro_consultar_oferta_organica('${s(id)}','${p(prod)}',${cant},'${msg}');`;
const consultarComercial = (id, prod, cant, msg = 'Consulta comercial') =>
  `SELECT public.chat03_enviar_solicitud('${s(id)}','${p(prod)}',${cant},'${msg}');`;
const responder = (id, aceptar) =>
  `SELECT public.chat03_responder_solicitud('${s(id)}',${aceptar});`;
const contexto = id =>
  `SELECT public.agro_contexto_consulta('${s(id)}');`;
const ofrecer = (n, k, r, activar = true) =>
  `SELECT public.agro_${activar ? 'ofrecer_organico' : 'retirar_oferta_organica'}('${p(n)}','${u(k)}',${r});`;

// Instantánea completa comercial para comprobar 0 mutaciones desde operaciones orgánicas.
const fotoComercial = () => sql('SELECT jsonb_build_array(' + [
  'public.productos', 'public.movimientos_inventario', 'public.historial_fases_producto',
  'private.reservas_pedido', 'public.pedidos', 'public.detalles_pedido', 'private.ventas_externas',
  'private.fase023_propuestas', 'private.agro_operaciones_comerciales',
].map(t => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ');');

async function retiroConcurrenteConConsulta(prodNum, cycleRevision) {
  const a = sesion('org04_retiro');
  const b = sesion('org04_consulta');
  try {
    const primera = a.linea();
    a.enviar(actor(2) + 'BEGIN;\n' + ofrecer(prodNum, 950, cycleRevision, false) + '\n');
    const retiroRes = JSON.parse(await primera);
    assert.equal(retiroRes.activa, false);

    const segunda = b.linea();
    segunda.catch(() => {});
    b.enviar(
      actor(3) + 'BEGIN;\n' +
      `DO $$ BEGIN PERFORM public.agro_consultar_oferta_organica('${s(951)}','${p(prodNum)}',1,'Carrera retiro');
        RAISE EXCEPTION 'Debió fallar'; EXCEPTION WHEN insufficient_privilege THEN NULL; END $$;
        SELECT 'bloqueada_por_retiro';\n`
    );

    let bloqueada = false;
    for (let i = 0; i < 30 && !bloqueada; i++) {
      bloqueada = sql(
        "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='org04_consulta' AND cardinality(pg_blocking_pids(pid))>0);"
      ) === 't';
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

async function main() {
  // 1. Base completa con PED-01, NEG-01, COMP-01, HAB-02.1/02.2, FASE-02.1..02.3, CHAT-03/04/05 y ORG-03.
  prepararFases();
  archivo('agents/fase022_cosecha_periodos_local.sql');
  archivo('agents/fase023_propuestas_local.sql');
  sql(`
    CREATE SCHEMA IF NOT EXISTS realtime;
    CREATE TABLE IF NOT EXISTS realtime.messages(extension text, event text, payload jsonb);
    CREATE FUNCTION realtime.topic() RETURNS text LANGUAGE sql AS $$ SELECT '' $$;
    ALTER TABLE public.productos DROP COLUMN oferta_organica_activa;
    CREATE TABLE public.fotografias_producto(id_fotografia int PRIMARY KEY,id_producto uuid,url_fotografia text);
    CREATE TABLE public.ubicaciones_productores_publicas(id_productor uuid PRIMARY KEY,canton text,provincia text,latitud numeric);
    INSERT INTO public.ubicaciones_productores_publicas VALUES('${u(2)}','Ambato','Tungurahua',-1.25);
    INSERT INTO public.fotografias_producto VALUES
      (1,'${p(14)}','https://example.org/secreto?token=privado'),
      (2,'${p(14)}','https://res.cloudinary.com/demo/image/upload/v123/fruta.jpg');
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
      VALUES('${p(41)}','${u(2)}',2,'Histórico sin libro','lb',5,false,3.75);
  `);
  archivo('supabase/migrations/20261208000003_chat_lecturas_y_escritura.sql');
  archivo('supabase/migrations/20261208000004_chat_realtime_y_push.sql');
  archivo('agents/organico03_ofertas_local.sql');
  archivo('agents/organico04_chat_local.sql');

  // Verificar permisos efectivos sobre los nuevos objetos ORG-04.
  for (const rol of ['anon', 'authenticated']) {
    assert.equal(sql(`SELECT has_function_privilege('${rol}','private.org04_enviar(uuid,uuid,numeric,text,text)','EXECUTE');`), 'f');
    assert.equal(sql(`SELECT has_function_privilege('${rol}','private.org04_ciclo(public.productos)','EXECUTE');`), 'f');
  }
  assert.equal(sql(`SELECT has_function_privilege('anon','public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)','EXECUTE');`), 'f');
  assert.equal(sql(`SELECT has_function_privilege('anon','public.agro_contexto_consulta(uuid)','EXECUTE');`), 'f');
  assert.equal(sql(`SELECT has_function_privilege('authenticated','public.agro_consultar_oferta_organica(uuid,uuid,numeric,text)','EXECUTE');`), 't');
  assert.equal(sql(`SELECT has_function_privilege('authenticated','public.agro_contexto_consulta(uuid)','EXECUTE');`), 't');

  // Preparar p(14) en Aprovechamiento orgánico vía transición asistida + activar oferta ORG-03.
  leer(5, `SELECT public.agro_admin_configurar_periodos('${u(900)}',${hoy},3,4,NULL,1,NULL,false);`);
  leer(2, `SELECT public.agro_confirmar_cosecha('${p(14)}',${hoy}-7,'${u(901)}',0,NULL);`);
  leer(2, 'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const [prop14] = leer(2, `SELECT public.agro_listar_mis_propuestas_fase('activas','${p(14)}');`);
  leer(2, `SELECT public.agro_aceptar_propuesta_fase('${prop14.id_propuesta}','${u(902)}',NULL,NULL,NULL,true,NULL);`);
  leer(2, `SELECT public.agro_ofrecer_organico('${p(14)}','${u(910)}',0);`);

  // Lote p(42) conciliado con cero disponibilidad para validar rechazo de disponibilidad 0.
  sql(`INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    VALUES('${p(42)}','${u(2)}',2,'Histórico cero','kg',5,false,1.5);
    INSERT INTO private.org03_lotes(id_producto,titular,unidad,registrada,historico)
    VALUES('${p(42)}','${u(2)}','kg',5,true);`);
  leer(2, `SELECT public.agro_conciliar_organico_historico('${p(42)}','${u(911)}',0,0);`);

  // Lote p(12) orgánico sin ofrecer (privado).
  const snapshotInicial = fotoComercial();

  // 2. Comprador (u3) y otro productor (u1) inician consulta orgánica; rechazar anónimo, admin (u5) y propietario (u2).
  falla('SET ROLE anon;' + consultarOrganico(700, 14, 1), '42501');
  falla('SET ROLE authenticated;' + consultarOrganico(700, 14, 1), '42501');
  falla(actor(5) + consultarOrganico(700, 14, 1), '42501');
  falla(actor(2) + consultarOrganico(700, 14, 1), '42501');
  falla(actor(3) + consultarOrganico(700, 12, 1), '42501'); // no ofrecido
  falla(actor(3) + consultarOrganico(700, 42, 1), '42501'); // disponibilidad 0
  falla(actor(3) + consultarOrganico(700, 1, 1), '42501');  // comercial no elegible para RPC orgánica
  falla(actor(3) + consultarComercial(700, 14, 1), '42501'); // comercial rechazado sobre orgánico privado
  falla(actor(3) + consultarOrganico(700, 14, 6), '23514'); // excede stock orgánico (5)
  falla(actor(3) + consultarOrganico(700, 14, 1.5), '23514'); // fracción inválida para unidad

  const convBuyer = sql(actor(3) + consultarOrganico(701, 14, 2));
  assert(convBuyer.length > 10);
  // Idempotencia ante reintentos iguales; rechazo si se reutiliza UUID con otro contexto o parámetros.
  assert.equal(sql(actor(3) + consultarOrganico(701, 14, 2)), convBuyer);
  falla(actor(3) + consultarComercial(701, 14, 2, 'Solicito este lote orgánico'), '22023');
  falla(actor(3) + consultarOrganico(701, 14, 3), '22023');
  // Otro UUID en el mismo ciclo debe fallar por unicidad (sin duplicar consulta).
  falla(actor(3) + consultarOrganico(702, 14, 1), '23505');

  // Otro productor u(1) también puede consultar oferta orgánica ajena.
  const convProducer = sql(actor(1) + consultarOrganico(703, 14, 3));
  assert.notEqual(convProducer, convBuyer);
  assert.equal(sql(`SELECT estado_publicacion FROM public.productos WHERE id_producto='${p(14)}';`), 'f');
  console.log('ORG-04 Grupo 1: Alta de consultas orgánicas, roles, disponibilidad, ciclo e idempotencia OK.');

  // 3. Notificaciones, privacidad e imposibilidad de operaciones comerciales desde consulta orgánica.
  assert.equal(sql(`SELECT count(*) || ':' || max(titulo) FROM public.alertas_notificaciones WHERE referencia_id='${s(701)}';`), '1:Nueva consulta orgánica');
  const pushReq = JSON.parse(sql(`SET ROLE service_role; SELECT public.chat05_reclamar_push('${u(3)}','contact_request','${s(701)}');`));
  assert.equal(pushReq.receptor, u(2));
  assert.equal(pushReq.chat_id, convBuyer);
  assert.equal(JSON.parse(sql(`SET ROLE service_role; SELECT public.chat05_reclamar_push('${u(3)}','contact_request','${s(701)}');`)).duplicado, true);

  // Tercero u(4) no accede a conversación, tarjetas, mensajes ni productos privados; comprador tampoco ve precios ni coords.
  assert.equal(sql(actor(4) + `SELECT count(*) FROM public.chat03_tarjetas_solicitud WHERE id_solicitud='${s(701)}';`), '0');
  falla(actor(4) + contexto(701), '42501');
  falla(actor(4) + `INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido) VALUES('${convBuyer}','${u(4)}','Intruso');`, '42501');
  assert.equal(sql(actor(3) + `SELECT count(*) FROM public.productos WHERE id_producto='${p(14)}';`), '0');
  assert.equal(sql(actor(4) + `SELECT count(*) FROM public.productos WHERE id_producto='${p(14)}';`), '0');

  // Productor acepta consulta orgánica -> notificación + chat05 + lectura persistente + contexto orgánico.
  assert.equal(sql(actor(2) + responder(701, true)), convBuyer);
  assert.equal(sql(`SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id='${s(701)}';`), '2');
  const pushResp = JSON.parse(sql(`SET ROLE service_role; SELECT public.chat05_reclamar_push('${u(2)}','contact_response','${s(701)}');`));
  assert.equal(pushResp.receptor, u(3));

  const ctxAntes = leer(3, contexto(701));
  assert.equal(ctxAntes.contexto, 'organico');
  assert.equal(ctxAntes.oferta_disponible, true);
  assert.equal(ctxAntes.puede_escribir, true);
  assert.equal(ctxAntes.permite_operaciones_comerciales, false);
  assert.equal(ctxAntes.permite_entrega_organica, true);
  assert.equal(ctxAntes.disponible_organico, 5);
  assert.equal(ctxAntes.precio_unitario, undefined);
  assert.equal(ctxAntes.latitud, undefined);

  // Bloqueo servidor total de negociación, compra directa, ventas externas, inventario libre y confirmación de pedidos.
  falla(actor(3) + `SELECT public.neg01_operar('crear','${s(701)}',gen_random_uuid(),NULL,NULL,NULL,1,'unidad',2,'venta directa','Oferta');`, '42501');
  falla(actor(3) + `SELECT public.neg01_consultar('${s(701)}');`, '42501');
  falla(actor(3) + `SELECT public.comp01_operar('crear','${p(14)}',gen_random_uuid(),1,'unidad',1);`, '23514');
  falla(actor(2) + `SELECT public.agro_registrar_venta_externa('${p(14)}',1,'unidad','feria',gen_random_uuid());`, '23514');
  falla(actor(2) + `SELECT public.agro_ajustar_inventario_libre('${p(14)}',4,'Ajuste',gen_random_uuid());`, '23514');
  falla(actor(2) + `SELECT public.agro_confirmar_pedido('${u(999)}','${u(998)}',1,gen_random_uuid());`, '42501');

  // Mensajería + lectura persistente chat04_lecturas.
  const msgId = sql(actor(3) + `INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido) VALUES('${convBuyer}','${u(3)}','¿Dónde coordinamos la entrega orgánica?') RETURNING id_mensaje;`);
  assert.equal(sql(`SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id='${convBuyer}';`), '1');
  const pushMsg = JSON.parse(sql(`SET ROLE service_role; SELECT public.chat05_reclamar_push('${u(3)}','message','${msgId}');`));
  assert.equal(pushMsg.receptor, u(2));
  sql(actor(2) + `SELECT public.chat04_marcar_lectura('${convBuyer}', now() + interval '1 second');`);
  assert.equal(sql(actor(2) + `SELECT count(*) FROM public.chat04_lecturas WHERE id_conversacion='${convBuyer}' AND id_usuario='${u(2)}';`), '1');
  console.log('ORG-04 Grupo 2: Privacidad, notificaciones, push, lectura y bloqueo comercial en servidor OK.');

  // 4. Retiro concurrente vs nueva consulta orgánica, y conservación de conversaciones existentes.
  await retiroConcurrenteConConsulta(14, 1);

  // Después del retiro: u(1) tampoco puede abrir nueva consulta ni productor aceptar una solicitud pendiente del ciclo retirado.
  falla(actor(1) + consultarOrganico(704, 14, 1), '42501');
  falla(actor(2) + responder(703, true), '42501'); // s(703) quedó pendiente antes del retiro -> no se puede aceptar ya retirada
  assert.equal(sql(actor(2) + responder(703, false)), convProducer); // sí se puede rechazar para limpiar bandeja

  // Conversación ya aceptada (s(701)) sigue permitiendo escribir e informa oferta_disponible = false.
  const ctxRetirada = leer(3, contexto(701));
  assert.equal(ctxRetirada.oferta_disponible, false);
  assert.equal(ctxRetirada.puede_escribir, true);
  assert.equal(ctxRetirada.permite_entrega_organica, false);
  sql(actor(2) + `INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido) VALUES('${convBuyer}','${u(2)}','La oferta fue retirada pero seguimos conversando.');`);
  assert.equal(sql(actor(3) + `SELECT count(*) FROM public.mensajes WHERE id_conversacion='${convBuyer}';`), '2');

  // Al volver a ofrecer, el ciclo cambia a 2 y se permite una nueva consulta independiente sin conflicto con s(701).
  leer(2, ofrecer(14, 952, 2, true));
  assert.equal(sql(actor(3) + consultarOrganico(705, 14, 1)), convBuyer);
  assert.equal(leer(3, contexto(705)).ciclo_organico, 2);
  assert.equal(fotoComercial(), snapshotInicial);
  console.log('ORG-04 Grupo 3: Retiro concurrente, conservación de chats, snapshot comercial intacto y ciclos tras reofrecer OK.');

  // 5. Producto comercial p(5) pasa a Aprovechamiento orgánico: conserva chat/negociación comercial y bloquea nuevas operaciones incompatibles.
  const convComercialP5 = sql(actor(1) + consultarComercial(710, 5, 2, 'Consulta comercial previa'));
  assert.equal(sql(actor(2) + responder(710, true)), convComercialP5);
  const negComP5 = leer(1, `SELECT public.neg01_operar('crear','${s(710)}','${u(960)}',NULL,NULL,NULL,2,'unidad',3.125,'venta directa','Negociación previa');`);
  assert.equal(negComP5.estado, 'pendiente');

  // Pasar p(5) a Canales alternativos y luego a Aprovechamiento orgánico.
  sql(claims(2) + `SELECT public.agro_pasar_a_canales_alternativos('${p(5)}',20,3.125,'unidad',1,true);
    SELECT public.agro_pasar_a_aprovechamiento_organico('${p(5)}',4,true);`);

  // Contexto histórico sigue siendo 'comercial' (no se convierte silenciosamente en 'organico'), mensajes siguen legibles.
  const ctxHist = leer(1, contexto(710));
  assert.equal(ctxHist.contexto, 'comercial');
  assert.equal(ctxHist.permite_operaciones_comerciales, true); // la tarjeta preserva su etiqueta histórica
  assert.equal(leer(1, `SELECT public.neg01_consultar('${s(710)}');`).puede_ofertar, false);
  // Intentar aceptar negociación o confirmar compra comercial ahora falla en servidor.
  falla(actor(2) + `SELECT public.neg01_operar('aceptar','${s(710)}','${u(961)}','${negComP5.id_negociacion}','${negComP5.id_propuesta}',1,2,'unidad',3.125,'venta directa',NULL);`, 'P0001');
  falla(actor(2) + `SELECT public.neg01_operar('aceptar','${s(710)}','${u(963)}','${negComP5.id_negociacion}','${negComP5.id_propuesta}',1,2,'unidad',3.125,'aprovechamiento orgánico',NULL);`, '23514');
  falla(actor(1) + `SELECT public.comp01_operar('crear','${p(5)}','${u(962)}',1,'unidad',3.125);`, '23514');
  falla(`UPDATE public.solicitudes_contacto SET contexto='organico', ciclo_organico=0 WHERE id_solicitud='${s(710)}';`, '23514');

  // 6. Regresión de chat comercial activo (p(1)) y verificación de integridad comercial de p(14)/snapshot inicial.
  const convComActive = sql(actor(3) + consultarComercial(720, 1, 1, 'Consulta comercial activa'));
  assert.equal(sql(actor(2) + responder(720, true)), convComActive);
  const negActiva = leer(3, `SELECT public.neg01_operar('crear','${s(720)}','${u(970)}',NULL,NULL,NULL,1,'unidad',3.125,'venta directa','Activa');`);
  assert.equal(negActiva.estado, 'pendiente');

  // Comprobar que el lote comercial intacto p(14) en snapshot vs post-orgánico no cambió reservas/ventas/propuestas/movimientos por culpa de ORG-04:
  assert.equal(sql(`SELECT count(*) FROM public.movimientos_inventario WHERE id_producto='${p(14)}';`), '2'); // solo apertura + destino_organico de fase
  assert.equal(sql(`SELECT count(*) FROM private.reservas_pedido WHERE id_producto='${p(14)}';`), '0');
  assert.equal(sql(`SELECT count(*) FROM private.ventas_externas v JOIN public.movimientos_inventario m USING (id_movimiento) WHERE m.id_producto='${p(14)}';`), '0');
  assert.equal(snapshotInicial === fotoComercial(), false); // porque transicionamos p(5) y abrimos su inventario en el paso 5
  console.log('ORG-04 Grupo 4: Transición comercial->orgánico conservando historial + regresión chat comercial OK.');
  console.log('ORG-04 COMPLETADO: 4/4 grupos aprobados.');
}

main().catch(e => { console.error(e.stack || e.message); process.exitCode = 1; });
