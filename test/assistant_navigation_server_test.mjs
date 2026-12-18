import test from 'node:test';
import assert from 'node:assert/strict';
import {createAssistantHandler} from '../supabase/functions/agro-assistant/handler.ts';
import {commercialSearchPlan, searchCommercialCatalogue} from '../supabase/functions/agro-assistant/catalogue_search.ts';
const owner = '00000000-0000-0000-0000-000000000001';
const productId = '00000000-0000-0000-0000-000000000002';
const producerId = '00000000-0000-0000-0000-000000000003';
const product = {id_producto: productId, id_productor: producerId, estado_publicacion: true,
  nombre_producto: 'Aguacate', precio_unitario: 2.75, unidad_medida: 'kg', categoria: {nombre_categoria: 'Frutas'}, fase: {nombre_fase: 'Venta directa'}};

test('tarjetas salen de filas autorizadas; Gemini no recibe identificadores ni decide destinos', async () => {
  let context; const locationCalls = [];
  const json = data => new Response(JSON.stringify(data));
  const handler = createAssistantHandler(key => ({SUPABASE_URL: 'https://local', SUPABASE_ANON_KEY: 'public', SUPABASE_SERVICE_ROLE_KEY: 'quota', GEMINI_API_KEY: 'key'})[key], async (url, options) => {
    if (url.endsWith('/auth/v1/user')) return json({id: owner});
    if (url.includes('usuarios?')) return json([{tipos_usuario: {nombre_tipo: 'buyer'}}]);
    if (url.endsWith('agro_reservar_llamada_gemini')) return json(true);
    if (url.includes('googleapis.com')) {
      context = JSON.parse(JSON.parse(options.body).input).context;
      return json({output_text: 'Respuesta', navigation: {url: '/admin', products: [{id: owner}]}});
    }
    assert.equal(options.headers.Authorization, 'Bearer session');
    if (url.includes('categorias_agricolas?')) return json([]);
    if (url.includes('productos?')) return json([product]);
    if (url.includes('ubicaciones_productores_publicas?')) {
      locationCalls.push(url);
      assert.equal(new URL(url).searchParams.get('select'), 'id_productor,alias_publico,nombre_lugar');
      return json([{id_productor: producerId, alias_publico: 'Finca pública', nombre_lugar: 'Manabí', latitud: -1.234567, telefono: 'private-phone'}]);
    }
    if (url.endsWith('rec05_listar')) return json({recorridos: []});
    return json([]);
  });
  const response = await handler(new Request('https://local', {method: 'POST', headers: {Authorization: 'Bearer session'}, body: JSON.stringify({role: 'buyer', question: 'Busco aguacate'})}));
  const body = await response.json(); assert.equal(response.status, 200);
  assert.equal(body.navigation.products[0].id, productId);
  assert.equal(body.navigation.products[0].producer.name, 'Finca pública');
  assert.equal(body.navigation.products[0].price, 2.75);
  for (const secret of [owner, productId, producerId, 'Manabí', 'private-phone', '-1.234567']) assert.ok(!JSON.stringify(context).includes(secret));
  assert.ok(!JSON.stringify(body.navigation).includes('/admin'));
  assert.ok(!JSON.stringify(body.navigation).includes('private-phone'));
  assert.equal(locationCalls.length, 1);
});

test('no ofrece perfiles sin ubicación pública confirmada ni enlaces con IDs inválidos', async () => {
  const result = await searchCommercialCatalogue(commercialSearchPlan('Busco aguacate', 'buyer'), async path => {
    if (path.startsWith('categorias_agricolas?')) return [];
    if (path.startsWith('ubicaciones_productores_publicas?')) throw Error('No autorizado');
    return [product, {...product, id_producto: 'https://malicioso'}, {...product, estado_publicacion: false}];
  }, owner);
  assert.equal(result.navigation.products.length, 1);
  assert.equal(result.navigation.products[0].producer, null);
  assert.equal(result.navigation.products[0].id, productId);
});
