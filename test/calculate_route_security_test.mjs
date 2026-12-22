import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
let handler;
const user = '10000000-0000-0000-0000-000000000001';
const other = '20000000-0000-0000-0000-000000000002';
const env = {SUPABASE_URL:'https://supabase.example',SUPABASE_ANON_KEY:'public-test',SUPABASE_SERVICE_ROLE_KEY:'server-test',ORS_API_KEY:'ors-test-only'};
globalThis.Deno={env:{get:n=>env[n]},serve:h=>handler=h};
const source=(await readFile(new URL('../supabase/functions/calculate-route/index.ts',import.meta.url),'utf8')).replace('import "jsr:@supabase/functions-js/edge-runtime.d.ts";','');
await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source)).toString('base64'));
let authStatus=200,anonymous=false,quotaStatus=200,quota={allowed:true},providerStatus=200,throwProvider=false,actor=user;
let providerCalls=0,quotaCalls=0,providerBody,quotaBody;
let responseBody;
const valid={origin:{latitude:-1.24,longitude:-78.63},destination:{latitude:-1.26,longitude:-78.5}};
const route=()=>({features:[{geometry:{coordinates:[[-78.63,-1.24],[-78.5,-1.26]]},properties:{summary:{distance:35300,duration:2460}}}]});
responseBody=route();
globalThis.fetch=async(url,options)=>{
  assert.ok(options.signal,'Todas las dependencias deben tener timeout');
  if(String(url).endsWith('/auth/v1/user')) return Response.json({id:actor,is_anonymous:anonymous},{status:authStatus});
  if(String(url).endsWith('/ors01_reservar_consulta')){
    quotaCalls++; quotaBody=JSON.parse(options.body);
    assert.equal(options.headers.Authorization,'Bearer server-test');
    return Response.json(quota,{status:quotaStatus});
  }
  assert.equal(String(url),'https://api.heigit.org/openrouteservice/v2/directions/driving-car/geojson');
  providerCalls++; providerBody=JSON.parse(options.body);
  assert.equal(options.headers.Authorization,'ors-test-only');
  if(throwProvider)throw new DOMException('timeout','TimeoutError');
  return Response.json(responseBody,{status:providerStatus});
};
const call=(body=valid,authorization='Bearer session')=>handler(new Request('https://example.test',{
  method:'POST',headers:{'content-type':'application/json',...(authorization?{authorization}:{})},body:JSON.stringify(body)}));
assert.equal((await handler(new Request('https://example.test',{method:'OPTIONS'}))).status,200);
assert.equal((await handler(new Request('https://example.test'))).status,405);
assert.equal((await call(valid,'')).status,401);
for(const status of [400,401,403]) {authStatus=status;assert.equal((await call()).status,401);}
authStatus=503;assert.equal((await call()).status,503);authStatus=200;
anonymous=true;assert.equal((await call()).status,401);anonymous=false;
assert.equal(providerCalls,0);assert.equal(quotaCalls,0);
for(const body of [null,[],{}, {...valid,origin:{latitude:91,longitude:0}}, {...valid,destination:{latitude:0,longitude:181}}]) assert.equal((await call(body)).status,400);
assert.equal(quotaCalls,0,'No consumir cuota con coordenadas invalidas');
delete env.ORS_API_KEY;assert.equal((await call()).status,503);env.ORS_API_KEY='ors-test-only';
quota={allowed:false,retry_after_seconds:42};
let r=await call();assert.equal(r.status,429);assert.equal(r.headers.get('Retry-After'),'42');assert.equal(providerCalls,0);
quotaStatus=503;assert.equal((await call()).status,503);quotaStatus=200;
quota={};assert.equal((await call()).status,503);assert.equal(providerCalls,0);
quota={allowed:true};
r=await call({...valid,id_usuario:other});
assert.equal(r.status,200);
assert.deepEqual(quotaBody,{p_usuario:user},'No admitir suplantacion del contador');
assert.deepEqual(providerBody,{coordinates:[[-78.63,-1.24],[-78.5,-1.26]],instructions:false});
assert.deepEqual(await r.json(),{points:[{latitude:-1.24,longitude:-78.63},{latitude:-1.26,longitude:-78.5}],distanceMeters:35300,durationSeconds:2460});
actor=other;assert.equal((await call()).status,200);assert.equal(quotaBody.p_usuario,other);actor=user;
for(const status of [429,500]) {providerStatus=status;assert.equal((await call()).status,status===429?429:502);}
providerStatus=200;
for(const data of [{}, {features:[{geometry:{coordinates:[[0,0],[0,0]]},properties:{summary:{distance:-1,duration:1}}}]}, {features:[{geometry:{coordinates:[[0,0],[999,0]]},properties:{summary:{distance:1,duration:1}}}]}]) {
  responseBody=data;assert.equal((await call()).status,502);
}
responseBody=route();throwProvider=true;assert.equal((await call()).status,502);
console.log('PASS calculate-route: Auth, suplantacion, entrada, cuota, Retry-After, contrato Flutter y errores ORS.');

// Contrato multiparada: una petición ordenada, una reserva y geometría completa.
throwProvider=false;
const multiPoints=Array.from({length:12},(_,i)=>({latitude:-1.2-i*.01,longitude:-78.6}));
const multiBody={waypoints:multiPoints};
responseBody={features:[{geometry:{coordinates:multiPoints.map(p=>[p.longitude,p.latitude])},properties:{summary:{distance:1100,duration:110},segments:Array.from({length:11},()=>({distance:100,duration:10}))}}]};
const beforeProvider=providerCalls,beforeQuota=quotaCalls;
r=await call(multiBody);assert.equal(r.status,200);let multiResult=await r.json();
assert.equal(multiResult.segments.length,11);assert.equal(providerCalls,beforeProvider+1);assert.equal(quotaCalls,beforeQuota+1);
assert.deepEqual(providerBody.coordinates,multiPoints.map(p=>[p.longitude,p.latitude]));
for(const points of [[],[multiPoints[0]],Array(13).fill(multiPoints[0]),[multiPoints[0],multiPoints[0]],[{latitude:91,longitude:0},multiPoints[1]]]) assert.equal((await call({waypoints:points})).status,400);
responseBody.features[0].properties.segments=[];assert.equal((await call(multiBody)).status,502);
responseBody={features:[{geometry:{coordinates:Array.from({length:3001},(_,i)=>[-78.6,-1.2-i*.00001])},properties:{summary:{distance:1100,duration:110},segments:[{distance:1100,duration:110}]}}]};
r=await call({waypoints:multiPoints.slice(0,2)});assert.equal(r.status,200);multiResult=await r.json();assert.equal(multiResult.points.length,3001,'No truncar destino ni geometría');
console.log('PASS multiparada: 2–12 puntos ordenados, límites, una reserva, tramos completos y geometría sin recortes.');
assert.equal(providerBody.instructions,true,'Multiparada debe solicitar segmentos reales de ORS');
providerStatus=404;responseBody={error:{code:2010,message:'Could not find routable point at coordinate 1'}};
r=await call(multiBody);assert.equal(r.status,422);assert.deepEqual((await r.json()).waypointIndex,1);
responseBody={error:{code:2009,message:'Route could not be found'}};
r=await call(multiBody);assert.equal(r.status,422);assert.equal((await r.json()).code,'NO_ROUTE');
providerStatus=403;r=await call(multiBody);assert.equal(r.status,503);assert.equal((await r.json()).code,'PROVIDER_AUTH');
console.log('PASS diagnóstico: instrucciones activas, código ORS 2010 con parada, 2009 sin conexión y credenciales del proveedor diferenciadas.');

// Dos visitas en el mismo lugar siguen siendo dos paradas comerciales.
providerStatus=200;
const repeated=[multiPoints[0],multiPoints[1],multiPoints[1]];
responseBody={features:[{geometry:{coordinates:repeated.slice(0,2).map(p=>[p.longitude,p.latitude])},properties:{summary:{distance:100,duration:10},segments:[{distance:100,duration:10}],way_points:[0,1]}}]};
const quotaBeforeRepeat=quotaCalls;
r=await call({waypoints:repeated});assert.equal(r.status,200);
const repeatedResult=await r.json();
assert.equal(quotaCalls,quotaBeforeRepeat+1);
assert.deepEqual(providerBody.coordinates,repeated.slice(0,2).map(p=>[p.longitude,p.latitude]));
assert.deepEqual(repeatedResult.segments,[{distanceMeters:100,durationSeconds:10},{distanceMeters:0,durationSeconds:0}]);
assert.deepEqual(repeatedResult.snappedDistancesMeters,[0,0,0]);
assert.equal(repeated.length,3,'No eliminar paradas del plan comercial');
for (const [input,expectedSegments] of [
  [[multiPoints[0],multiPoints[0],multiPoints[1]],[{distanceMeters:0,durationSeconds:0},{distanceMeters:100,durationSeconds:10}]],
  [[multiPoints[0],multiPoints[1],multiPoints[1],multiPoints[1]],[{distanceMeters:100,durationSeconds:10},{distanceMeters:0,durationSeconds:0},{distanceMeters:0,durationSeconds:0}]],
]) {
  r=await call({waypoints:input});assert.equal(r.status,200);
  assert.deepEqual((await r.json()).segments,expectedSegments);
}

const withMiddleRepeat=[multiPoints[0],multiPoints[1],multiPoints[1],multiPoints[2]];
providerStatus=404;responseBody={error:{code:2010,message:'Could not find routable point at coordinate 2'}};
r=await call({waypoints:withMiddleRepeat});assert.equal(r.status,422);
assert.equal((await r.json()).waypointIndex,3,'El error debe identificar la parada original');
console.log('PASS coincidencias: una consulta y cuota, paradas conservadas, tramo sin desplazamiento y diagnóstico con índice original.');
