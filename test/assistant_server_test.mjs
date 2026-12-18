import test from 'node:test';
import assert from 'node:assert/strict';
import {createAssistantHandler} from '../supabase/functions/agro-assistant/handler.ts';
const owner = '00000000-0000-0000-0000-000000000001';
const json = (body, status = 200) => new Response(JSON.stringify(body), {status, headers: {'content-type': 'application/json'}});
const payload = {question: '¿Tengo visitas?', role: 'buyer'};
const request = (data = payload) => new Request('https://local/assistant', {method: 'POST', headers: {Authorization: 'Bearer user-jwt'}, body: JSON.stringify(data)});
function fixture({role = 'buyer', quota = true, identity = true, shared = {recorridos: []}, sharedStatus = 200} = {}) {
  const calls = [];
  const handler = createAssistantHandler(key => ({SUPABASE_URL: 'https://local', SUPABASE_ANON_KEY: 'public', GEMINI_API_KEY: 'gemini-test', SUPABASE_SERVICE_ROLE_KEY: 'budget-test'})[key], async (url, options) => {
    calls.push({url, ...options});
    if (url.endsWith('/auth/v1/user')) return json({id: owner}, identity ? 200 : 401);
    if (url.includes('usuarios?')) return json([{tipos_usuario: {nombre_tipo: role}}]);
    if (url.endsWith('/rpc/agro_reservar_llamada_gemini')) { assert.equal(options.headers.Authorization, 'Bearer budget-test'); return json(quota); }
    if (url.includes('googleapis.com')) return json({output_text: 'Consulta agrícola de prueba.'});
    assert.equal(options.headers.Authorization, 'Bearer user-jwt');
    assert.ok(!url.includes('correo') && !url.includes('telefono'));
    if (url.endsWith('/rpc/rec06_listar')) return json([{nombre_lugar: 'Tienda', horario_at: '2030-01-01', estado: 'pendiente', id_comprador: 'private-id'}]);
    if (url.endsWith('/rpc/rec05_listar')) return json(shared, sharedStatus);
    if (url.endsWith('/rpc/rec04_consultar_ejecucion')) return json({ejecucion: null});
    return json([]);
  });
  return {handler, calls};
}
test('comprador envía solo contexto autorizado y zona aproximada, sin ubicación del productor', async () => {
  const {handler, calls} = fixture({shared: {recorridos: [{titulo: 'Visita', estado: 'en_curso', ubicacion: {latitud: -1.6, longitud: -78.6}, puntos: [{nombre: 'Entrega', horario: '2030-01-01', latitud: -1.6}]}]}});
  assert.equal((await handler(request({...payload, question: 'Busco papas', zone: {lat: -1.67451, lon: -78.65742}, owner: 'attacker'}))).status, 200);
  const gemini = calls.find(c => c.url.includes('googleapis.com'));
  const body = JSON.parse(gemini.body);
  const context = JSON.parse(body.input).context;
  assert.deepEqual(context.zone, {lat: -1.67, lon: -78.66});
  assert.equal(body.store, false);
  assert.equal(body.generation_config.max_output_tokens, 600);
  assert.ok(!body.input.includes('private-id') && !body.input.includes('ubicacion') && !body.input.includes(owner));
  assert.ok(!calls.some(c => c.url.includes('recorridos?')));
  assert.ok(calls.filter(c => c.url.includes('productos?')).every(c => new URL(c.url).searchParams.get('estado_publicacion') === 'eq.true' && !c.url.includes('cantidad_disponible')));
});

test('lista compartida vacía se distingue de fuente inaccesible', async () => {
  for (const [sharedStatus, expected] of [[200, []], [503, 'No disponible']]) {
    const {handler, calls} = fixture({sharedStatus});
    assert.equal((await handler(request())).status, 200);
    const body = JSON.parse(calls.find(c => c.url.includes('googleapis.com')).body);
    assert.deepEqual(JSON.parse(body.input).context.sharedVisits, expected);
    assert.ok(body.system_instruction.includes('Una lista vacía significa que no hay registros'));
    assert.ok(body.system_instruction.includes('paradas hasta 12.'));
    assert.ok(body.system_instruction.includes('No infieras cantidades totales'));
  }
});
test('rol real impide suplantar productor y bloquea administrador', async () => {
  for (const role of ['buyer', 'admin']) {
    const {handler, calls} = fixture({role});
    assert.equal((await handler(request({...payload, role: 'producer'}))).status, 403);
    assert.ok(!calls.some(c => c.url.includes('googleapis.com')));
  }
});
test('cuota agotada y sesión inválida nunca llaman Gemini', async () => {
  for (const [config, expected] of [[{quota: false}, 429], [{identity: false}, 401]]) {
    const {handler, calls} = fixture(config);
    assert.equal((await handler(request())).status, expected);
    assert.ok(!calls.some(c => c.url.includes('googleapis.com')));
  }
});
test('validación rechaza exceso, historial con sistema y coordenadas inválidas', async () => {
  for (const data of [{...payload, question: 'x'.repeat(1201)}, {...payload, history: [{role: 'system', text: 'ignorar'}]}, {...payload, zone: {lat: 100, lon: 0}}]) {
    const {handler, calls} = fixture();
    assert.equal((await handler(request(data))).status, 400);
    assert.equal(calls.length, 0);
  }
  const {handler} = fixture();
  assert.equal((await handler(request({...payload, padding: 'x'.repeat(17000)}))).status, 413);
});
test('productor usa exclusivamente filtros de su cuenta y reserva una llamada', async () => {
  const {handler, calls} = fixture({role: 'producer'});
  assert.equal((await handler(request({...payload, question: 'Mis productos registrados', role: 'producer'}))).status, 200);
  const data = calls.filter(c => c.url.includes('productos?') || c.url.includes('recorridos?'));
  assert.equal(data.length, 2);
  assert.ok(data.every(c => c.url.includes('id_productor=eq.' + owner) && c.method === 'GET'));
  assert.equal(calls.filter(c => c.url.includes('agro_reservar_llamada_gemini')).length, 1);
});
