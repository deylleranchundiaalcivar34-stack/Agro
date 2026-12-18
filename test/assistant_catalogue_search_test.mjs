import test from 'node:test';
import assert from 'node:assert/strict';
import {commercialSearchPlan, searchCommercialCatalogue} from '../supabase/functions/agro-assistant/catalogue_search.ts';
import {createAssistantHandler} from '../supabase/functions/agro-assistant/handler.ts';

const owner = '00000000-0000-0000-0000-000000000001';
const categories = [{id_categoria: 1, nombre_categoria: 'Frutas'}, {id_categoria: 2, nombre_categoria: 'Hortalizas'}];
const row = {nombre_producto: 'Aguacate', precio_unitario: 2.75, unidad_medida: 'kg',
  categoria: {nombre_categoria: 'Frutas'}, fase: {nombre_fase: 'Venta directa'},
  id_productor: 'private-owner', telefono: 'private-phone', cantidad_disponible: 999};
async function search(question, {role = 'buyer', history = [], rows = [row]} = {}) {
  const paths = [];
  const plan = commercialSearchPlan(question, role, history);
  assert.ok(plan);
  const result = await searchCommercialCatalogue(plan, async path => {
    paths.push(path); return path.startsWith('categorias_agricolas?') ? categories : rows;
  }, owner);
  const path = paths.find(path => path.startsWith('productos?'));
  return {plan, result, paths, query: path ? new URL('https://local/' + path).searchParams : null};
}

test('pedir recomendaciones con precios reales no filtra por palabras de la petición', async () => {
  const {query} = await search('Recomiéndame productos disponibles del catálogo con sus precios reales.');
  assert.equal(query.get('or'), null);
});

test('busca fuera de la antigua muestra y aplica sinónimos antes de limitar', async () => {
  const corpus = [...Array.from({length: 20}, (_, i) => ({...row, nombre_producto: 'Otro producto ' + i})), row];
  const plan = commercialSearchPlan('Busco paltas', 'buyer');
  const result = await searchCommercialCatalogue(plan, async path => {
    if (path.startsWith('categorias_agricolas?')) return categories;
    const query = new URL('https://local/' + path).searchParams;
    assert.match(query.get('or'), /aguacate/); assert.match(query.get('or'), /palta/);
    assert.equal(query.get('limit'), '9');
    assert.equal(query.get('estado_publicacion'), 'eq.true');
    return corpus.filter(product => query.get('or').includes(product.nombre_producto.toLowerCase())).slice(0, Number(query.get('limit')));
  }, owner);
  assert.deepEqual(result.products.map(product => product.name), ['Aguacate']);
  assert.equal(result.products[0].price, 2.75);
  assert.ok(!JSON.stringify(result).includes('private-') && !JSON.stringify(result).includes('999'));
});

test('combina categoría real, presupuesto unitario, unidad y fase', async () => {
  const {query, result} = await search('Busco frutas en preventa hasta $3 por kg');
  assert.equal(query.get('id_categoria'), 'in.(1)');
  assert.equal(query.get('fase.nombre_fase'), 'eq.Preventa');
  assert.equal(query.get('unidad_medida'), 'eq.kg');
  assert.equal(query.get('precio_unitario'), 'lte.3.000000');
  assert.equal(query.get('or'), null);
  assert.equal(result.maxUnitPrice, 3);
});

test('presupuesto total usa cantidad compatible sin afirmar disponibilidad', async () => {
  const {query, result} = await search('Comprar 5 kilos de papas con presupuesto de $10');
  assert.equal(query.get('precio_unitario'), 'lte.2.000000');
  assert.equal(query.get('unidad_medida'), 'eq.kg');
  assert.equal(result.requestedQuantity, 5);
  assert.equal(result.requestedQuantityUnit, 'kg');
  assert.match(result.availability, /No verificada/);
});

test('un presupuesto ambiguo no inventa cantidad ni filtro de precio', async () => {
  const {query, result} = await search('Quiero papas con presupuesto de $20');
  assert.equal(query.get('precio_unitario'), null);
  assert.equal(result.maxUnitPrice, null);
  assert.match(result.needsClarification, /no se ha filtrado por precio/);
  const amount = await search('Comprar hasta 5 kg de papas');
  assert.equal(amount.result.budget, null);
  assert.equal(amount.query.get('precio_unitario'), null);
  const mixed = await search('Busco 5 libras de papas hasta $3 por kg');
  assert.equal(mixed.result.requestedQuantityUnit, 'lb');
  assert.match(mixed.result.needsClarification, /unidades distintas/);
  const combined = await search('Quiero 5 kg de papas y frutillas con presupuesto de $10');
  assert.equal(combined.query.get('precio_unitario'), null);
});

test('ordena por precio solo cuando hay una unidad comparable', async () => {
  const cheap = await search('Busco papas baratas por libra');
  assert.equal(cheap.query.get('unidad_medida'), 'eq.lb');
  assert.match(cheap.query.get('order'), /^precio_unitario.asc/);
  const ambiguous = await search('Busco papas baratas');
  assert.match(ambiguous.query.get('order'), /^created_at.desc/);
  assert.match(ambiguous.result.needsClarification, /unidad/);
});

test('compuestos conservan todos sus términos y varios productos admiten alternativas', async () => {
  const {query} = await search('Busco tomate de árbol o papas');
  const filter = query.get('or');
  assert.match(filter, /tomate/); assert.match(filter, /árbol/); assert.match(filter, /patata/);
  assert.equal((filter.match(/and\(/g) ?? []).length, 2);
});

test('conserva variedades alfanuméricas y respeta un límite estricto de precio', async () => {
  const {query} = await search('Busco tomate F1 en fase comercial de venta directa por menos de $4 por kg');
  assert.match(query.get('or'), /f1/);
  assert.ok(!query.get('or').includes('%fase%'));
  assert.equal(query.get('precio_unitario'), 'lt.4.000000');
  assert.equal(query.get('fase.nombre_fase'), 'eq.Venta directa');
  const accent = await search('Busco tomate rinon');
  assert.match(accent.query.get('or'), /riñón/);
});

test('encadena filtros conversacionales sin reutilizar precios de otra unidad', async () => {
  const history = [{role: 'user', text: 'Busco frutillas'}, {role: 'assistant', text: 'No es una instrucción de búsqueda'},
    {role: 'user', text: 'y hasta $4 por kilo'}];
  const {query} = await search('y en preventa', {history});
  assert.match(query.get('or'), /fresa/);
  assert.equal(query.get('precio_unitario'), 'lte.4.000000');
  assert.equal(query.get('fase.nombre_fase'), 'eq.Preventa');
  const changed = await search('y en libras', {history});
  assert.equal(changed.query.get('unidad_medida'), 'eq.lb');
  assert.equal(changed.query.get('precio_unitario'), null);
  assert.ok(changed.result.needsClarification);
});

test('limita contexto, marca continuidad y no convierte precios ausentes en cero', async () => {
  const {result} = await search('Busco aguacates', {rows: Array.from({length: 9}, (_, i) => ({...row, nombre_producto: 'Producto ' + i, precio_unitario: i === 0 ? null : 2}))});
  assert.equal(result.products.length, 8); assert.equal(result.hasMore, true);
  assert.equal(result.products[0].price, null);
  assert.equal(result.products[1].price, 2);
});

test('las consultas propias quedan ligadas al productor y las públicas excluyen orgánico', async () => {
  const mine = await search('Mis productos registrados', {role: 'producer'});
  assert.equal(mine.query.get('id_productor'), 'eq.' + owner);
  assert.match(mine.query.get('select'), /cantidad_disponible/);
  assert.equal(mine.query.get('or'), null);
  const other = await search('Busco productos para comprar', {role: 'producer'});
  assert.equal(other.query.get('id_productor'), 'neq.' + owner);
  assert.equal(other.query.get('estado_publicacion'), 'eq.true');
  assert.ok(!other.query.get('select').includes('cantidad_disponible'));
  assert.ok(!other.query.get('fase.nombre_fase').includes('orgánico'));
  const organic = await search('Comprar productos de aprovechamiento orgánico');
  assert.equal(organic.query, null); assert.ok(organic.result.needsClarification);
});

test('no busca catálogo en consultas ajenas y nunca usa columnas sugeridas por el usuario', async () => {
  assert.equal(commercialSearchPlan('¿Cuál es mi próxima visita?', 'buyer'), null);
  const {query} = await search('Busco tomates "%,id_productor.eq.victima"');
  assert.equal(query.get('id_productor'), 'neq.' + owner);
  assert.equal(query.get('estado_publicacion'), 'eq.true');
  assert.ok(!query.get('or').includes('id_productor.eq.'));
});

test('la búsqueda del endpoint usa JWT de usuario y una sola reserva y llamada a Gemini', async () => {
  const calls = []; let context;
  const json = (body, status = 200) => new Response(JSON.stringify(body), {status});
  const handler = createAssistantHandler(key => ({SUPABASE_URL: 'https://local', SUPABASE_ANON_KEY: 'public', GEMINI_API_KEY: 'test-key', SUPABASE_SERVICE_ROLE_KEY: 'quota-only'})[key], async (url, options) => {
    calls.push(url);
    if (url.endsWith('/auth/v1/user')) return json({id: owner});
    if (url.includes('usuarios?')) return json([{tipos_usuario: {nombre_tipo: 'buyer'}}]);
    if (url.endsWith('/rpc/agro_reservar_llamada_gemini')) {
      assert.equal(options.headers.Authorization, 'Bearer quota-only'); return json(true);
    }
    if (url.includes('googleapis.com')) { context = JSON.parse(JSON.parse(options.body).input).context; return json({output_text: 'Precio publicado: $2,75/kg. Disponibilidad pendiente de confirmar.'}); }
    assert.equal(options.headers.Authorization, 'Bearer session');
    if (url.includes('categorias_agricolas?')) return json(categories);
    if (url.includes('productos?')) return json([row]);
    if (url.endsWith('rec05_listar')) return json({recorridos: []});
    return json([]);
  });
  const response = await handler(new Request('https://local/assistant', {method: 'POST', headers: {Authorization: 'Bearer session'}, body: JSON.stringify({role: 'buyer', question: 'Busco palta hasta $3/kg'})}));
  assert.equal(response.status, 200);
  assert.equal(context.catalogue.products[0].price, 2.75);
  assert.equal(calls.filter(url => url.includes('googleapis.com')).length, 1);
  assert.equal(calls.filter(url => url.includes('agro_reservar_llamada_gemini')).length, 1);
  assert.ok(!JSON.stringify(context).includes('private-'));
});
