import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
const root = new URL('./', import.meta.url);
const validation = stripTypeScriptTypes(readFileSync(new URL('validation.ts', root), 'utf8')).replaceAll('export ', '');
const source = stripTypeScriptTypes(readFileSync(new URL('index.ts', root), 'utf8')).replace(/^import .*;$/gm, '');
let handler;
let attempts = [];
let scenario = {};
const valid = { is_agricultural_product: true, product_name: 'banano', clear_image: true, product_count: 1, confidence: .95 };
const Deno = { env: { get: (key) => ({ SUPABASE_URL: 'https://test.invalid', SUPABASE_ANON_KEY: 'public-test', GEMINI_API_KEY: 'fake-test', SUPABASE_SERVICE_ROLE_KEY: 'fake-server', GEMINI_TERTIARY_MODEL: 'gemini-3.1-flash-lite' })[key] }, serve: (fn) => handler = fn };
const fetch = async (url, options) => {
  if (url.endsWith('/auth/v1/user')) return Response.json({ id: 'test-user', is_anonymous: false });
  if (url.endsWith('/agro_reservar_reconocimiento_producto')) return Response.json(!scenario.userQuota);
  if (url.endsWith('/agro_reservar_llamada_gemini')) return Response.json(!scenario.globalQuota);
  if (url.endsWith('/agro_resolver_producto_imagen')) return Response.json(scenario.unknown ? [] : [{ nombre: 'Banano', id_categoria: 18, nombre_categoria: 'Frutas' }]);
  attempts.push(JSON.parse(options.body).model);
  if (scenario.status && attempts.length === 1) return new Response('', {status: scenario.status});
  return Response.json({ output_text: JSON.stringify({...valid, ...scenario.result}) });
};
new Function('Deno', 'fetch', validation + '\n' + source)(Deno, fetch);
async function run(settings = {}) {
  scenario = settings; attempts = [];
  const response = await handler(new Request('https://test.invalid', { method: 'POST', headers: { Authorization: 'Bearer fake-user', 'Content-Type': 'application/json' }, body: JSON.stringify({mimeType: 'image/jpeg', imageBase64: '/9j/2Q=='}) }));
  return { status: response.status, data: await response.json() };
}
assert.equal((await run()).data.productName, 'Banano');
assert.equal((await run({result: {is_agricultural_product: false}})).data.validationStatus, 'rejected');
for (const result of [{clear_image: false}, {product_count: 2}, {confidence: .4}, {confidence: null}]) {
  assert.equal((await run({result})).data.validationStatus, 'uncertain');
}
assert.equal((await run({unknown: true})).data.validationStatus, 'rejected');
assert.equal((await run({status: 503})).status, 200);
assert.deepEqual(attempts, ['gemini-3.5-flash-lite', 'gemini-3.8-flash']);
assert.equal((await run({status: 429})).status, 429);
assert.equal(attempts.length, 1);
for (const settings of [{userQuota: true}, {globalQuota: true}]) {
  assert.equal((await run(settings)).status, 429);
  assert.equal(attempts.length, 0);
}
console.log('12 comprobaciones de validación, catálogo, respaldo y cuotas: correctas.');
