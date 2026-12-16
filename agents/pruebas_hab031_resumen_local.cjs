const assert = require('node:assert/strict');
const { prepararHab021 } = require('./pruebas_hab021_local.cjs');
const { compra, confirmar, resultado } = require('./pruebas_ped01_local.cjs');
const { actor, archivo, falla, p, sql } = require('./pruebas_chat03_local.cjs');

const resumen = (...productos) =>
  `SELECT public.agro_resumir_mis_publicaciones(ARRAY[${productos.map(n => `'${p(n)}'`).join(',')}]::uuid[]);`;
const leer = (...productos) => resultado(2, resumen(...productos));
const operar = (pedido, cuenta, accion, revision, extra) => resultado(cuenta,
  `SELECT public.agro_operar_pedido('${pedido}','${accion}',${revision},gen_random_uuid(),${extra});`);

// Instala los contratos sobre el clúster local y comprueba los permisos y saldos del lote.
prepararHab021();
archivo('supabase/migrations/20261214000000_inventario_automatico.sql');
archivo('supabase/migrations/20261214000001_autorizacion_comercial_general.sql');
archivo('supabase/migrations/20261215000000_hab031_resumen_publicaciones.sql');
const [publicacion, preventa, organico, alternativo] = leer(1, 3, 11, 12, 14, 14);
assert.equal(publicacion.disponible, 19);
assert.equal(publicacion.reservado, 0);
assert.equal(publicacion.pedidos_activos, 0);
assert.equal(preventa.disponible, null);
assert.equal(preventa.pedidos_activos, null);
assert.equal(organico.cantidad_organica, 2);
assert.equal(organico.disponible, null);
assert.equal(alternativo.disponible, 5);
assert.equal(alternativo.operaciones.inventario.habilitada, false);
assert.deepEqual(resultado(4, resumen(7)), []);
for (const cuenta of [3, 5]) falla(actor(cuenta) + resumen(7), '42501');
falla('SET ROLE anon; ' + resumen(7), '42501');
falla(actor(2) + 'SELECT public.agro_resumir_mis_publicaciones(ARRAY[]::uuid[]);', '22023');

sql(`UPDATE private.agro_operaciones_comerciales SET habilitada=true WHERE operacion IN ('inventario','confirmar_pedidos');
  UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(14)}';
  UPDATE public.productos SET oferta_organica_activa=true WHERE id_producto='${p(12)}';`);
assert.equal(leer(14)[0].operaciones.inventario.habilitada, true);
assert.equal(leer(14)[0].operaciones.ventas_externas.habilitada, false);
assert.equal(leer(12)[0].oferta_organica_activa, true);

const pedido = resultado(2, confirmar(compra(7, 6))).id_pedido;
assert.deepEqual(leer(7).map(row => [row.disponible, row.reservado, row.pedidos_activos]), [[14, 6, 1]]);
operar(pedido, 3, 'solicitar_cancelacion', 0, "p_motivo=>'Retorno'");
operar(pedido, 2, 'conciliar_cancelacion', 1, "p_recuperada=>2,p_perdida=>1,p_motivo=>'Verificado'");
assert.deepEqual(leer(7).map(row => [row.disponible, row.reservado, row.pedidos_activos]), [[16, 3, 1]]);
operar(pedido, 2, 'conciliar_cancelacion', 2, "p_recuperada=>0,p_perdida=>3,p_motivo=>'Verificado'");
assert.deepEqual(leer(7).map(row => [row.disponible, row.reservado, row.pedidos_activos]), [[16, 0, 0]]);
console.log('HAB-03.1 SQL: saldos por lote, reservas parciales, fases, controles y aislamiento aprobados.');
