const assert = require('node:assert/strict');
const { sql, archivo, actor, falla, p, u } = require('./pruebas_chat03_local.cjs');
const { prepararPedidos, compra, confirmar, resultado, abrir, permiso, verificarHuellaLectura } =
  require('./pruebas_ped01_local.cjs');

// Instala toda la cadena local y prueba la consulta bajo los roles de la API.
prepararPedidos();
for (const migration of [
  '20261209000002_resolucion_reservas.sql',
  '20261209000003_pedidos_lectura_chat.sql',
  '20261209000004_mis_pedidos.sql',
]) archivo('supabase/migrations/' + migration);
verificarHuellaLectura();

const crear = (n) => {
  abrir(n);
  permiso(n);
  return resultado(2, confirmar(compra(n, 4))).id_pedido;
};
const uno = crear(6);
const dos = crear(7);
const tres = crear(8);
const operar = (cuenta, pedido, accion, revision, adicionales = '') => resultado(cuenta,
  `SELECT public.agro_operar_pedido('${pedido}','${accion}',${revision},gen_random_uuid()${adicionales});`);
operar(2, uno, 'preparar', 0);
operar(2, uno, 'despachar', 1);
operar(3, uno, 'confirmar_recepcion', 2);
operar(3, dos, 'reportar_incidencia', 0, ",p_motivo=>'Vía cerrada',p_categoria=>'via_cerrada'");
operar(3, tres, 'solicitar_cancelacion', 0, ",p_motivo=>'Retorno'");
operar(2, tres, 'conciliar_cancelacion', 1, ",p_motivo=>'Recuperado',p_recuperada=>4");

// La política sintética de catálogo oculta el producto al comprador.
sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(7)}';
  ALTER TABLE public.productos ENABLE ROW LEVEL SECURITY;
  CREATE POLICY ped015_catalogo ON public.productos FOR SELECT TO authenticated
    USING (estado_publicacion OR id_productor=(SELECT auth.uid()));
  UPDATE private.ped01_confirmacion_piloto SET vence_en=now()-interval '1 second';`);
assert.equal(sql(actor(3) + `SELECT count(*) FROM productos WHERE id_producto='${p(7)}';`), '0');

const listar = (cuenta, lado, otros = '') => resultado(cuenta,
  `SELECT public.agro_listar_mis_pedidos('${lado}'${otros});`);
const primero = listar(3, 'compra', ',p_limite=>1');
assert.deepEqual(primero.contadores, { todos: 4, activos: 1, entregados: 1, incidencias: 1, cancelados: 1 });
assert.equal(primero.hay_mas, true);
assert.equal(primero.pedidos[0].id, tres);
assert.equal(primero.pedidos[0].comprador, u(3));
assert.equal(primero.pedidos[0].productor, u(2));
assert.equal(primero.pedidos[0].id_metodo_pago, undefined);
assert.equal(primero.pedidos[0].id_ubicacion_entrega, undefined);
const siguiente = listar(3, 'compra',
  `,p_antes_fecha=>'${primero.pedidos[0].fecha}',p_antes_id=>'${tres}',p_limite=>1`);
assert.equal(siguiente.pedidos[0].id, dos);
assert.equal(siguiente.pedidos[0].lineas[0].nombre, 'Producto 7');
assert.equal(siguiente.pedidos[0].lineas[0].unidad, 'unidad');
assert.equal(siguiente.pedidos[0].estado, 'con_incidencia');
assert.deepEqual(siguiente.contadores, primero.contadores);
const filtro = listar(2, 'venta', ",p_estado=>'incidencias',p_busqueda=>'PRODUCTO 7'");
assert.equal(filtro.pedidos[0].id, dos);
assert.deepEqual(filtro.contadores, primero.contadores);
assert.deepEqual(listar(3, 'compra', `,p_busqueda=>'${uno.slice(0, 12)}'`).pedidos.map(o => o.id), [uno]);
assert.deepEqual(listar(3, 'compra', ",p_busqueda=>'%_'").pedidos, []);
const historico = listar(3, 'compra').pedidos.at(-1);
assert.equal(historico.negociacion, null);
assert.equal(historico.conversacion, null);
assert.equal(historico.fecha, null);
assert.equal(historico.moneda, null);
assert.equal(historico.lineas.length, 2);
assert.equal(historico.lineas[0].unidad, null);
assert.equal(listar(3, 'compra', `,p_antes_id=>'${historico.id}'`).hay_mas, false);
for (const [cuenta, lado] of [[2,'compra'],[3,'venta'],[4,'venta'],[5,'compra'],[5,'venta']]) {
  assert.deepEqual(listar(cuenta, lado).pedidos, []);
  assert.equal(listar(cuenta, lado).contadores.todos, 0);
}
falla("SET ROLE anon; SELECT public.agro_listar_mis_pedidos('compra');", '42501');
falla(actor(3) + "SELECT public.agro_listar_mis_pedidos('otros');", '22023');

const negociacion = siguiente.pedidos[0].negociacion;
const revision = () => resultado(2, `SELECT public.agro_consultar_pedido_acuerdo('${negociacion}');`);
assert.equal(revision().revision, 1);
assert(revision().acciones.includes('reanudar'));
const recibo = operar(2, dos, 'reanudar', 1);
assert.equal(revision().revision, recibo.revision);
assert.equal(listar(3, 'compra', ",p_estado=>'confirmado'").pedidos[0].id, dos);
console.log('PED-01.5: RLS, ambos sentidos, contadores, filtros, cursor, históricos y pedido oculto aprobados.');
