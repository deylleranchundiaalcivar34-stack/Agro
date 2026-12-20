const assert = require('node:assert/strict');
const { sql, archivo, actor, falla, p, u, s, envio, respuesta } = require('./pruebas_chat03_local.cjs');
const { prepararPedidos, compra, confirmar, resultado, abrir, permiso, verificarHuellaLectura } =
  require('./pruebas_ped01_local.cjs');

// Verifica el contrato de chat contra las dos migraciones comerciales locales.
prepararPedidos();
archivo('supabase/migrations/20261209000002_resolucion_reservas.sql');
archivo('supabase/migrations/20261209000003_pedidos_lectura_chat.sql');
verificarHuellaLectura();
// NEG-01 conserva el contexto de una solicitud aceptada y el precio negociado.
sql(actor(3) + envio(99, 1));
sql(actor(2) + respuesta(99, true));
const negociada = resultado(3, `SELECT public.neg01_operar('crear','${s(99)}',gen_random_uuid(),
  p_cantidad=>2,p_unidad=>'unidad',p_precio=>3.1234,p_fase=>'venta directa');`);
resultado(2, `SELECT public.neg01_operar('aceptar','${s(99)}',gen_random_uuid(),
  '${negociada.id_negociacion}','${negociada.id_propuesta}',1,p_unidad=>'unidad',p_fase=>'venta directa');`);
permiso(1);
const lecturaNeg = `SELECT public.agro_consultar_pedido_acuerdo('${negociada.id_negociacion}');`;
assert.deepEqual(resultado(2, lecturaNeg).acciones, ['confirmar']);
resultado(2, confirmar(negociada));
assert.equal(resultado(3, lecturaNeg).precio, 3.1234);

abrir(6);
const acuerdo = compra(6, 6);
const consulta = `SELECT public.agro_consultar_pedido_acuerdo('${acuerdo.id_negociacion}');`;
const leer = (cuenta) => resultado(cuenta, consulta);
assert.deepEqual(leer(2).acciones, []);
assert.equal(leer(3).estado_acuerdo, 'aceptada');
falla(actor(4) + consulta, '42501');
falla(actor(5) + consulta, '42501');
permiso(6);
assert.deepEqual(leer(2).acciones, ['confirmar']);
assert.equal(leer(2).libre, 20);
assert.equal(leer(2).libre_estimado, 14);
assert.equal(leer(3).libre, null);
const clave = u(933);
const recibo = resultado(2, confirmar(acuerdo, `'${clave}'`));
const consultaRecibo = `SELECT public.agro_consultar_recibo_pedido('${acuerdo.id_negociacion}','${clave}');`;
assert.deepEqual(resultado(2, consultaRecibo), recibo);
assert.deepEqual(resultado(3, consultaRecibo), { estado_recibo: 'ausente' });
assert.deepEqual(resultado(4, consultaRecibo), { estado_recibo: 'ausente' });
assert.equal(leer(3).revision, 0);
assert.equal(leer(3).precio, 3.125);
assert.deepEqual(leer(2).acciones, ['solicitar_cancelacion','reportar_incidencia','preparar']);
assert.equal(leer(3).acciones.includes('preparar'), false);
sql(`UPDATE productos SET estado_publicacion=false WHERE id_producto='${p(6)}';
  UPDATE private.ped01_confirmacion_piloto SET vence_en=now()-interval '1 second';`);
const operar = (cuenta, accion, revision, args = '') => resultado(cuenta,
  `SELECT public.agro_operar_pedido('${recibo.id_pedido}','${accion}',${revision},gen_random_uuid()${args});`);
operar(2, 'preparar', 0);
operar(2, 'despachar', 1);
assert(leer(3).acciones.includes('confirmar_recepcion'));
operar(3, 'reportar_incidencia', 2, ",p_motivo=>'Vía cerrada',p_categoria=>'via_cerrada'");
assert.equal(leer(3).etapa, 'en_entrega');
assert(leer(2).acciones.includes('reanudar'));
operar(2, 'reanudar', 3);
operar(2, 'solicitar_cancelacion', 4, ",p_motivo=>'Retorno'");
assert.equal(leer(3).etapa, 'en_entrega');
assert.deepEqual(leer(3).acciones, ['autorizar_cancelacion']);
assert.deepEqual(leer(2).acciones, []);
operar(3, 'autorizar_cancelacion', 5);
assert.deepEqual(leer(2).acciones, ['conciliar_cancelacion']);
operar(2, 'conciliar_cancelacion', 6, ",p_motivo=>'Retorno parcial',p_recuperada=>2,p_perdida=>1");
const parcial = leer(3);
assert.equal(parcial.comprometido, 3);
assert.equal(parcial.recuperado, 2);
assert.equal(parcial.perdido, 1);
assert.equal(parcial.eventos[0].accion, 'conciliar_cancelacion');
assert.equal(parcial.eventos[0].propio, false);
assert.equal(parcial.eventos[0].id_actor, undefined);
operar(2, 'conciliar_cancelacion', 7, ",p_motivo=>'Retorno completo',p_recuperada=>3");
assert.equal(leer(3).estado, 'cancelado');
assert.deepEqual(leer(2).acciones, []);
console.log('PED-01.4: lectura por acuerdo, recibos, acciones, etapa y privacidad aprobados.');
