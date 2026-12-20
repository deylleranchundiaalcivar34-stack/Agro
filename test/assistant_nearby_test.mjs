import test from 'node:test';
import assert from 'node:assert/strict';
import {commercialSearchPlan, searchCommercialCatalogue} from '../supabase/functions/agro-assistant/catalogue_search.ts';
import {approximateDistanceKm, nearbyProducers} from '../supabase/functions/agro-assistant/nearby_producers.ts';
const owner = '00000000-0000-0000-0000-000000000001';
const id = '00000000-0000-0000-0000-000000000002';
const product = '00000000-0000-0000-0000-000000000003';
const location = {id_productor: id, alias_publico: 'Finca pública', nombre_lugar: 'Zona comercial', latitud: -1.67, longitud: -78.64};
test('distancia geográfica conocida y rechazo de coordenadas inválidas', async () => {
  assert.ok(Math.abs(approximateDistanceKm({lat: 0, lon: 0}, {lat: 0, lon: 1}) - 111.195) < .01);
  await assert.rejects(nearbyProducers({lat: 100, lon: 0}, async () => [], owner));
});
test('sin zona no consulta ubicaciones ni sustituye el GPS por una posición ficticia', async () => {
  const plan = commercialSearchPlan('Busco productores cerca de mí', 'buyer');
  assert.ok(plan.nearby);
  const result = await searchCommercialCatalogue(plan, async () => assert.fail('No debe consultar'), owner);
  assert.match(result.needsClarification, /zona aproximada/);
  const followup = commercialSearchPlan('y productores cercanos', 'producer', [{role: 'user', text: 'Mis productos'}]);
  assert.equal(followup.scope, 'public');
});
test('búsqueda cercana filtra el catálogo y transmite distancia sin coordenadas ni GPS privado', async () => {
  const calls = [];
  const result = await searchCommercialCatalogue(commercialSearchPlan('Busco tomates cercanos', 'buyer'), async path => {
    calls.push(path);
    if (path.startsWith('ubicaciones_productores_publicas?')) return [location, {...location, id_productor: owner}, {...location, id_productor: product, latitud: -5}];
    if (path.startsWith('categorias_agricolas?')) return [];
    const query = new URL('https://local/' + path).searchParams;
    assert.equal(query.get('id_productor'), `in.(${id})`);
    assert.equal(query.get('estado_publicacion'), 'eq.true');
    assert.ok(!query.get('or').includes('%cercano%'));
    return [{id_producto: product, id_productor: id, estado_publicacion: true, nombre_producto: 'Tomates', precio_unitario: 2, unidad_medida: 'kg'}];
  }, owner, {lat: -1.674, lon: -78.654});
  assert.equal(result.navigation.products[0].producer.id, id);
  assert.equal(result.navigation.products[0].distanceKm, 1.1);
  assert.equal(calls.filter(path => path.startsWith('ubicaciones_')).length, 1);
  for (const field of ['latitud', 'longitud', 'rec05', 'rec04']) assert.ok(!JSON.stringify(result).includes(field));
  assert.equal(result.products[0].producerName, 'Finca pública');
});
test('solo conserva ubicaciones públicas válidas dentro del radio y marca resultados parciales', async () => {
  const result = await nearbyProducers({lat: -1.67, lon: -78.65}, async () => [
    location, {...location, id_productor: 'https://malicioso'}, {...location, id_productor: product, latitud: null},
  ], owner);
  assert.equal(result.producers.length, 1);
  assert.equal(result.producers[0].id, id);
});
