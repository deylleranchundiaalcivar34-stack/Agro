// D.5.A comparte la instalación A → B → C y conserva la misma base durante toda la matriz.
const assert = require('node:assert/strict');
const { sql, actor, p, u, s, falla, envio, respuesta } = require('./pruebas_chat03_local.cjs');
const { hoy, leer: evaluar, de, bloqueado } = require('./pruebas_fase021_local.cjs');
const { venta, compra, confirmar, saldo, verificarLecturaPedido } = require('./pruebas_ped01_local.cjs');
const { prepararEntorno, claims, leer, consultarOrganico, responder, contexto, ofrecer, fotoComercial } =
  require('./pruebas_fase0753_c_local.cjs');

// Conservar filas enteras, incluidas las lecturas y las alertas previas a ORG-04.
const fotoChat = () => sql('SELECT jsonb_build_array(' +
  ['public.mensajes','public.chat04_lecturas','public.alertas_notificaciones','private.negociaciones_comerciales',
    'private.fase024_configuracion']
    .map(t => `(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',') + ');');
const reserva = () => sql(`SELECT cantidad_disponible, (SELECT jsonb_agg(to_jsonb(r) ORDER BY to_jsonb(r))
  FROM private.reservas_pedido r WHERE r.id_producto='${p(6)}') FROM public.productos WHERE id_producto='${p(6)}';`);
const lista = "SELECT coalesce(jsonb_agg(t),'[]') FROM public.agro_listar_ofertas_organicas() t;";
const periodo = n => `SELECT public.agro_consultar_periodo_publicacion('${p(n)}');`;
let base, chat, anterior, abierta;
const sala = prepararEntorno(id => {
  // Reproducir la combinación comercial activa únicamente dentro del clúster desechable.
  sql(`UPDATE private.agro_operaciones_comerciales SET habilitada=true
       WHERE operacion IN ('inventario','ventas_externas','confirmar_pedidos') AND NOT habilitada;
    INSERT INTO public.productos_referencia(nombre,id_categoria,variedad,fuente,estado)
      VALUES ('Mora',1,NULL,'local','aprobado');
    UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-5)+time '05:00' WHERE id_producto='${p(30)}';
    UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-1)+time '05:00' WHERE id_producto='${p(14)}';
    INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
      VALUES('${p(14)}',1,(${hoy}-40)+time '06:00');`);
  leer(5, `SELECT public.agro_admin_configurar_periodos('${u(600)}',${hoy},120,60,NULL,1,NULL,false);`);
  leer(2, `SELECT public.agro_confirmar_cosecha('${p(14)}',${hoy}-40,'${u(901)}',0,NULL);`);
  sql(actor(1) + `INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido)
    VALUES('${id}','${u(1)}','Mensaje histórico');`);
  sql(actor(2) + `SELECT public.chat04_marcar_lectura('${id}',now()+interval '1 second');`);
  assert.equal(sql(`SELECT EXISTS(SELECT FROM public.chat04_lecturas WHERE id_conversacion='${id}');`),'t');
  anterior = evaluar();
  assert.equal(de(anterior,14).dias_umbral,180);
  base = fotoComercial();
  chat = fotoChat();
  abierta = reserva();
});
assert.equal(fotoComercial(),base);
assert.equal(fotoChat(),chat);
assert.equal(leer(1,contexto(699)).contexto,'comercial');
assert.equal(sql('SELECT f.habilitada,o.habilitada FROM private.fase073_control f CROSS JOIN private.org03_control o;'),'f|f');
console.log('1. Instalación conjunta pasiva y conservación de la línea base OK.');

// Comprobar los contratos públicos y la reserva existente con cada configuración.
function controles(f,o) {
  for (const [nombre,valor] of [['fase073',f],['org03',o]]) {
    sql(`UPDATE private.${nombre}_control SET habilitada=${valor}, actualizado_en=statement_timestamp()
      WHERE id IS TRUE AND habilitada IS DISTINCT FROM ${valor};`);
    assert.equal(sql(`SELECT habilitada FROM private.${nombre}_control;`),valor?'t':'f');
  }
  assert.equal(sql(`SELECT count(*),bool_and(habilitada) FROM private.agro_operaciones_comerciales
    WHERE operacion IN ('inventario','ventas_externas','confirmar_pedidos');`),'3|t');
  const filas = evaluar();
  bloqueado(filas,6,'pedido_abierto','reserva_abierta');
  assert.equal(reserva(),abierta);
  assert.equal(sql(`SELECT private.org03_libre('${p(6)}');`),'f');
  if (f) {
    const directa = leer(2,periodo(30)), alterna = leer(2,periodo(14));
    assert.deepEqual([directa.duracion,directa.dias_en_fase,directa.dias_restantes],[120,5,115]);
    assert.deepEqual([alterna.duracion,alterna.dias_en_fase,alterna.dias_restantes],[60,1,59]);
    assert.equal(de(filas,14).dias_umbral,60);
  } else {
    assert.deepEqual(filas,anterior);
    falla(actor(2)+periodo(14),'55000');
  }
  if (o) assert(Array.isArray(leer(1,lista)));
  else {
    falla(actor(1)+lista,'55000');
    falla(actor(3)+consultarOrganico(803,41,1),'55000');
  }
  assert.equal(fotoComercial(),base);
  console.log(`Matriz FASE=${+f} ORG=${+o} OK`);
}
controles(false,false);
controles(true,false);
controles(false,true);

// Conciliar sin tocar existencias y reutilizar la conversación comercial anterior.
const conciliar = `SELECT public.agro_conciliar_organico_historico('${p(41)}','${u(911)}',0,3.25);`;
const recibo = leer(2,conciliar);
assert.deepEqual(leer(2,conciliar),recibo);
assert.equal(leer(2,ofrecer(41,912,1)).activa,true);
assert.equal(leer(1,lista).find(x=>x.id_producto===p(41)).cantidad,3.25);
assert.deepEqual(leer(2,lista),[]);
const consulta = consultarOrganico(801,41,2);
assert.equal(sql(actor(1)+consulta),sala);
assert.equal(sql(actor(1)+consulta),sala);
assert.equal(sql(actor(2)+responder(801,true)),sala);
controles(true,true);
controles(false,false);
assert.equal(leer(1,contexto(801)).oferta_disponible,false);
sql(actor(1)+`INSERT INTO public.mensajes(id_conversacion,id_remitente,contenido)
  VALUES('${sala}','${u(1)}','Seguimos en contacto');`);
controles(true,true);
const ctx = leer(1,contexto(801));
assert.deepEqual([ctx.contexto,ctx.oferta_disponible,ctx.puede_escribir,ctx.permite_operaciones_comerciales],
  ['organico',true,true,false]);
assert.equal(leer(1,contexto(699)).contexto,'comercial');
assert.equal(sql(`SELECT count(*) FROM public.alertas_notificaciones WHERE referencia_id='${s(801)}'
  AND titulo='Nueva consulta orgánica';`),'1');
falla(actor(4)+contexto(801),'42501');
falla(actor(1)+`SELECT public.neg01_consultar('${s(801)}');`,'42501');
assert.equal(fotoComercial(),base);
console.log('2. Matriz, conciliación, chat mixto, avisos y reactivación OK.');

// Probar RLS, auditoría y contratos de programación sin extensiones ni trabajos reales.
for (const [nombre,cambios] of [['fase073',5],['org03',3]]) {
  assert.equal(sql(`SELECT relrowsecurity FROM pg_class WHERE oid='private.${nombre}_control'::regclass;`),'t');
  falla(actor(2)+`SELECT * FROM private.${nombre}_control;`,'42501');
  assert.equal(Number(sql(`SELECT count(*) FROM private.${nombre}_historia
    WHERE entidad='${nombre}_control' AND operacion='UPDATE';`)),cambios);
}
assert.equal(sql("SELECT count(*) FROM pg_extension WHERE extname IN ('pg_cron','pg_net');"),'0');
assert.equal(sql("SELECT private.fase024_cron_valido('0 5,11,17,23 * * *'),to_regclass('cron.job') IS NULL;"),'t|t');
assert.equal(JSON.parse(sql('SELECT private.fase024_sincronizar_pg_cron();')).accion,'omitido');
assert.equal(JSON.parse(sql('SELECT private.fase024_ejecutar_programado();')).estado,'omitido_deshabilitada');
assert.equal(sql(`SELECT to_regprocedure('private.fase025_reclamar_lote_push(integer)') IS NOT NULL,
  to_regprocedure('private.fase025_confirmar_entrega_push(uuid,text,text)') IS NOT NULL;`),'t|t');
// El despachador externo solo se inspecciona como texto. No instalar ni llamar a la red.
const { readFileSync, readdirSync } = require('node:fs');
const push = readFileSync('agents/fase052_instalar_despacho_push.sql','utf8');
for (const literal of ['*/2 * * * *','agro_fase025_despacho_push','SELECT private.fase052_despachar_push_programado();'])
  assert(push.includes(literal));
const finales = readdirSync('supabase/migrations').filter(n=>/^2026121900000[123]_/.test(n));
assert.equal(finales.length,3);
for (const ruta of finales) assert.doesNotMatch(readFileSync('supabase/migrations/'+ruta,'utf8'),
  /cron\s*\.\s*(un)?schedule|fase025_push_config|fase052_despachar_push_programado|net\.http_post/i);
console.log('3. Acceso, auditoría y contrato Cron local OK.');

// Ejecutar compras por ambos orígenes y comprobar el saldo, la lectura por rol y la reserva única.
const inicial = Number(saldo(5));
// Confirmar que el ajuste y la venta se reflejan una sola vez en el libro.
const movimientos = () => Number(sql(`SELECT count(*) FROM public.movimientos_inventario WHERE id_producto='${p(5)}';`));
const previos = movimientos();
const ajuste = `SELECT public.agro_ajustar_inventario_libre('${p(5)}',-1,'Conteo','${u(920)}');`;
for (let i=0;i<2;i++) assert.equal(leer(2,ajuste).saldo_posterior,inicial-1);
leer(2,venta(5,1));
assert.equal(Number(saldo(5)),inicial-2);
assert.equal(movimientos(),previos+2);
sql(actor(3)+envio(90,2));
sql(actor(2)+respuesta(90,true));
const neg = leer(3,`SELECT public.neg01_operar('crear','${s(90)}',gen_random_uuid(),
  p_cantidad=>2,p_unidad=>'unidad',p_precio=>3.125,p_fase=>'venta directa');`);
leer(2,`SELECT public.neg01_operar('aceptar','${s(90)}',gen_random_uuid(),
  '${neg.id_negociacion}','${neg.id_propuesta}',${neg.version},p_unidad=>'unidad',p_fase=>'venta directa');`);
for (const [n,acuerdo] of [[2,neg],[5,compra(5,2)]]) {
  const antes = Number(saldo(n));
  const q = confirmar(acuerdo,`'${u(960+n)}'`);
  const pedido = leer(2,q);
  assert.equal(pedido.resultado,'confirmado');
  assert.equal(leer(2,q).id_pedido,pedido.id_pedido);
  verificarLecturaPedido(pedido.id_pedido);
  leer(2,`SELECT public.agro_operar_pedido('${pedido.id_pedido}','preparar',0,gen_random_uuid());`);
  assert.equal(Number(saldo(n)),antes-2);
  assert.equal(sql(`SELECT count(*) FROM private.reservas_pedido WHERE id_producto='${p(n)}';`),'1');
  bloqueado(evaluar(),n,'pedido_abierto','reserva_abierta');
}
console.log('4. Venta externa, negociación, compra, confirmación, preparación y reservas OK.');

// Verificar el lote del evaluador, la aceptación asistida y el camino manual con ambos controles.
leer(5,`SELECT public.agro_admin_agrupar_referencia('${u(610)}',1,1,true,0);`);
leer(2,`SELECT public.agro_clasificar_publicacion('${u(611)}','${p(14)}',1,0);`);
leer(5,`SELECT public.agro_admin_configurar_periodos_tipo('${u(612)}',1,${hoy},5,1,NULL);`);
assert.equal(leer(2,periodo(14)).es_candidato,true);
for (let i=0;i<2;i++) sql(`SELECT private.fase023_ejecutar_lote(${hoy},100);`);
assert.equal(sql(`SELECT count(*) FROM private.fase025_notificaciones WHERE id_producto='${p(14)}';`),'1');
const propuestas = leer(2,`SELECT public.agro_listar_mis_propuestas_fase('activas','${p(14)}');`);
assert.equal(propuestas.length,1);
assert.equal(propuestas[0].fase_destino,'aprovechamiento orgánico');
assert.equal(leer(2,`SELECT public.agro_aceptar_propuesta_fase('${propuestas[0].id_propuesta}',
  '${u(902)}',NULL,NULL,NULL,true,NULL);`).propuesta.estado,'aceptada');
sql(claims(2)+`SELECT public.agro_pasar_a_canales_alternativos('${p(30)}',5,4,'unidad',1,true);
  SELECT public.agro_pasar_a_aprovechamiento_organico('${p(30)}',4,true);`);
for (const n of [14,30]) {
  // El libro acredita el destino antes de que la primera oferta cree una fila de gestión.
  assert.equal(sql(`SELECT id_fase_actual,estado_publicacion FROM public.productos WHERE id_producto='${p(n)}';`),'2|f');
  const d = leer(2,`SELECT public.agro_consultar_mi_disponibilidad_organica('${p(n)}');`);
  assert.deepEqual([d.activa,d.visible,d.origen,d.disponible,d.revision],[false,false,'destino_organico',5,0]);
  falla(actor(1)+`SELECT public.comp01_operar('crear','${p(n)}',gen_random_uuid(),1,'unidad',1);`,'23514');
}
assert.equal(reserva(),abierta);
console.log('5. Lote idempotente, transiciones asistida y manual, privacidad y reserva histórica OK.');
