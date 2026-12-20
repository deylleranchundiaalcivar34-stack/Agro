import test from 'node:test';
import assert from 'node:assert/strict';
import {commercialSearchPlan, searchCommercialCatalogue} from '../supabase/functions/agro-assistant/catalogue_search.ts';
const owner = '00000000-0000-0000-0000-000000000001';
const id = '00000000-0000-0000-0000-000000000002';
async function run(scope, summary, fail = false) {
  let calls = 0;
  const result = await searchCommercialCatalogue(commercialSearchPlan(scope === 'producer' ? 'Mis productos' : 'Busco tomates', scope), async (path, body) => {
    if (path.startsWith('categorias_') || path.startsWith('ubicaciones_')) return [];
    if (path.startsWith('rpc/')) {
      calls++; assert.equal(path, 'rpc/agro_resumir_mis_publicaciones'); assert.deepEqual(body, {p_productos: [id]});
      if (fail) throw Error('Sin permiso');
      return [{id_producto: id, id_productor: owner, id_fase_actual: 2, unidad_medida: 'kg', ...summary}];
    }
    return [{id_producto: id, id_productor: owner, id_fase_actual: 2, estado_publicacion: true, nombre_producto: 'Tomates', cantidad_disponible: 999, unidad_medida: 'kg', precio_unitario: 2}];
  }, owner);
  return {result, calls};
}
test('productor distingue saldo libre, reservado y físico sin descontar dos veces', async () => {
  const {result, calls} = await run('producer', {disponible: 8, reservado: 3});
  assert.deepEqual(result.products[0].stock, {sellable: 8, reserved: 3, physical: 11, unit: 'kg'});
  assert.equal(calls, 1);
  assert.ok(!JSON.stringify(result.navigation).includes('reserved'));
});
test('cero confirmado difiere de datos ausentes y nunca utiliza la cantidad anunciada como saldo', async () => {
  const zero = await run('producer', {disponible: 0, reservado: 0});
  assert.equal(zero.result.products[0].stock.physical, 0);
  const unknown = await run('producer', {disponible: null, reservado: 2});
  assert.equal(unknown.result.products[0].stock.sellable, null);
  assert.equal(unknown.result.products[0].stock.physical, null);
  const denied = await run('producer', {}, true);
  assert.equal(denied.result.products[0].stock, undefined);
});
test('rechaza saldos de otro titular o unidad y no consulta inventario para comprador', async () => {
  for (const summary of [{id_productor: id}, {unidad_medida: 'lb'}, {id_fase_actual: 3}]) {
    const {result} = await run('producer', {disponible: 8, reservado: 3, ...summary});
    assert.equal(result.products[0].stock, undefined);
  }
  const buyer = await run('buyer', {disponible: 8, reservado: 3});
  assert.equal(buyer.calls, 0);
  assert.ok(!JSON.stringify(buyer.result).includes('999'));
  assert.equal(buyer.result.products[0].stock, undefined);
});
