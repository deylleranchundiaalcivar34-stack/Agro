import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createAssistantHandler} from '../supabase/functions/agro-assistant/handler.ts';
import {analyticsFilters, analyticsContext, parseAnalytics} from '../supabase/functions/agro-assistant/producer_analytics.ts';

const owner='00000000-0000-0000-0000-000000000001';
const keys=['publicados','activos','productos','agotados','bajos','sin_stock_verificado','sin_actividad','alta_consulta_bajo_stock',
  'solicitudes','acuerdos','confirmados','entregados','cancelados','recorridos_realizados','visitas_solicitadas','visitas_aceptadas'];
function fixture({role='producer',identity=true,quota=true,globalQuota=true,available=true,empty=false,answer='{"actions":["stock","solicitudes"]}',provider=200}={}) {
  const calls=[];
  const totals=Object.fromEntries(keys.map(key=>[key,empty?0:2]));
  const map={version:1,productor:owner,inicio:'2026-12-01',fin:'2026-12-07',umbral:20,totales:totals,
    productos:[{nombre:'NO_ENVIAR',telefono:'NO_ENVIAR',latitud:88}],comprador:'NO_ENVIAR',coordenadas:'NO_ENVIAR'};
  const handler=createAssistantHandler(k=>({SUPABASE_URL:'https://local',SUPABASE_ANON_KEY:'public',GEMINI_API_KEY:'test',SUPABASE_SERVICE_ROLE_KEY:'budget'})[k],async(url,options)=>{
    calls.push({url,...options});
    if(url.endsWith('/auth/v1/user'))return Response.json({id:owner},{status:identity?200:401});
    if(url.includes('usuarios?'))return Response.json([{tipos_usuario:{nombre_tipo:role}}]);
    if(url.endsWith('rpc/agro_reportes_productor')){
      assert.equal(options.headers.Authorization,'Bearer jwt');
      assert.deepEqual(JSON.parse(options.body),{p_inicio:'2026-12-01',p_fin:'2026-12-07',p_umbral:20});
      return Response.json(map,{status:available?200:404});
    }
    if(url.endsWith('agro_reservar_reconocimiento_producto')){assert.equal(options.headers.Authorization,'Bearer jwt');return Response.json(quota);}
    if(url.endsWith('agro_reservar_llamada_gemini'))return Response.json(globalQuota);
    if(url.includes('googleapis'))return Response.json({output_text:answer},{status:provider});
    throw Error('Lectura o escritura inesperada '+url);
  });
  const request=(extra={})=>new Request('https://local',{method:'POST',headers:{Authorization:'Bearer jwt'},body:JSON.stringify({
    operation:'producer_analytics',role,start:'2026-12-01',end:'2026-12-07',threshold:20,...extra,
  })});
  return {calls,handler,request,map};
}

test('JWT y RPC del titular preceden a cuotas y Gemini; el cliente no impone cifras',async()=>{
  const f=fixture();const r=await f.handler(f.request({totales:{solicitudes:999999},productor:'tercero'}));
  assert.equal(r.status,200);const body=await r.json();assert.equal(body.context.inicio,'2026-12-01');
  assert(body.recommendations.some(x=>x.includes('2 solicitudes')));
  const gemini=JSON.parse(f.calls.find(c=>c.url.includes('googleapis')).body);
  assert.equal(gemini.store,false);assert(!gemini.input.includes('NO_ENVIAR'));assert(!gemini.input.includes(owner));
  assert(!gemini.input.includes('999999'));assert(!Object.hasOwn(body,'productos'));
  assert.deepEqual(f.calls.filter(c=>c.url.includes('/rpc/')).map(c=>c.url.split('/').at(-1)),
    ['agro_reportes_productor','agro_reservar_reconocimiento_producto','agro_reservar_llamada_gemini']);
});
for(const config of [{role:'buyer'},{role:'admin'},{identity:false},{quota:false},{globalQuota:false},{available:false}]){
  test('no consulta IA ante denegación, cuota o backend ausente '+JSON.stringify(config),async()=>{
    const f=fixture(config);assert.notEqual((await f.handler(f.request())).status,200);
    assert(!f.calls.some(c=>c.url.includes('googleapis')));
  });
}
test('sin actividad devuelve información insuficiente y no consume cuotas ni llama a Gemini',async()=>{
  const f=fixture({empty:true});const r=await f.handler(f.request());assert.equal(r.status,200);
  assert.deepEqual((await r.json()).recommendations,[]);assert(!f.calls.some(c=>/reservar|googleapis/.test(c.url)));
});
test('recomendaciones libres, duplicadas o sin evidencia se rechazan',async()=>{
  for(const answer of ['Venderás 100 mañana','{"actions":["__proto__"]}','{"actions":["stock","stock"]}','{"actions":[]}']){
    const f=fixture({answer});assert.equal((await f.handler(f.request())).status,503);
  }
  assert.deepEqual(parseAnalytics('{"actions":["stock"]}',{}),[]);
});
test('fechas inválidas, períodos invertidos, grandes y umbrales no admitidos se rechazan antes de RPC',async()=>{
  for(const filters of [{start:'2026-02-30'},{start:'2026-12-09'},{start:'2020-01-01'}, {threshold:0},{threshold:'20'},{end:'2026-12-07T23:00'}]){
    const f=fixture();assert.equal((await f.handler(f.request(filters))).status,400);
    assert(!f.calls.some(c=>c.url.endsWith('agro_reportes_productor')));
  }
});
test('identidad, período, enteros y propiedad de respuesta vuelven a validarse',()=>{
  const f=fixture();const filters=analyticsFilters({start:'2026-12-01',end:'2026-12-07',threshold:20});
  assert.throws(()=>analyticsContext({...f.map,productor:'tercero'},owner,filters));
  assert.throws(()=>analyticsContext({...f.map,fin:'2026-12-09'},owner,filters));
  assert.throws(()=>analyticsContext({...f.map,totales:{...f.map.totales,solicitudes:NaN}},owner,filters));
  assert.throws(()=>analyticsContext({...f.map,totales:{...f.map.totales,solicitudes:1.5}},owner,filters));
});
for(const provider of [429,503])test('fallo del proveedor '+provider,async()=>{
  const f=fixture({provider});assert.equal((await f.handler(f.request())).status,provider);
});
test('contrato SQL local solo agrega datos propios; no concede lectura de tablas ni cambia reglas',()=>{
  const sql=readFileSync(new URL('../supabase/migrations/20261223000000_reportes_productor.sql',import.meta.url),'utf8');
  assert.match(sql,/actor uuid := auth\.uid\(\)/);assert.match(sql,/private\.has_role\('producer'\) IS DISTINCT FROM true/);
  assert.match(sql,/STABLE SECURITY DEFINER SET search_path = ''/);
  assert.match(sql,/o\.id_productor = actor/);assert.match(sql,/p\.id_productor = actor/);
  assert.match(sql,/v\.id_productor=actor/);assert.match(sql,/rp\.id_productor=actor/);
  assert.match(sql,/created_at >= desde AND s\.created_at < hasta/);
  assert.match(sql,/p_fin - p_inicio > 365/);assert.match(sql,/estado='finalizada'.*fin_real_at>=desde/);
  assert.match(sql,/rp\.es_publica IS TRUE/);assert.match(sql,/REVOKE ALL.*FROM PUBLIC,anon,authenticated,service_role/);
  assert(!/\b(?:INSERT|UPDATE|DELETE|TRUNCATE|ALTER TABLE|CREATE POLICY)\b/i.test(sql));
  assert(!/GRANT SELECT/i.test(sql));assert(!/'(?:latitud|longitud|id_comprador|mensaje)'/.test(sql));
});
