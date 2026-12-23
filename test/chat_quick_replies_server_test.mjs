import test from 'node:test';
import assert from 'node:assert/strict';
import {createAssistantHandler} from '../supabase/functions/agro-assistant/handler.ts';
import {parseQuickReplies, quickReplyContext} from '../supabase/functions/agro-assistant/quick_replies.ts';
const owner='00000000-0000-0000-0000-000000000001', other='00000000-0000-0000-0000-000000000002', room='00000000-0000-0000-0000-000000000003';
const json=(v,status=200)=>new Response(JSON.stringify(v),{status});
function fixture({role='buyer',quota=true,allowed=true,identity=true,offline=false}={}) {
  const calls=[];
  const handler=createAssistantHandler(k=>({SUPABASE_URL:'https://local',SUPABASE_ANON_KEY:'public',GEMINI_API_KEY:'test',SUPABASE_SERVICE_ROLE_KEY:'budget'})[k],async(url,options)=>{
    calls.push({url,...options});
    if(url.endsWith('/auth/v1/user'))return json({id:owner},identity?200:401);
    if(url.includes('usuarios?'))return json([{tipos_usuario:{nombre_tipo:role}}]);
    if(url.endsWith('agro_reservar_llamada_gemini'))return json(quota);
    if(url.includes('googleapis')){if(offline)throw Error('offline');return json({output_text:'["¿Qué cantidad necesitas?","¿Qué horario te resultaría conveniente?"]'});}
    assert.equal(options.headers.Authorization,'Bearer jwt');
    if(url.includes('conversaciones_privadas?'))return json(allowed?[{usuario_menor:owner,usuario_mayor:other,habilitada_en:'2026-12-20'}]:[]);
    if(url.includes('mensajes?'))return json([{contenido:'Busco tomates. Mi correo es privado@example.com, teléfono 0999999999'}]);
    if(url.endsWith('comp01_listar_versionado'))return json([{id_conversacion:room,estado:'pendiente',nombre_producto_publicado:'Tomate',id_propuesta_actual:'p',id_comprador:owner,propuestas:[{id_propuesta:'p',id_autor:other,estado:'pendiente',cantidad:'5',unidad:'kg',precio_unitario:'2',total:'10',stock_privado:99}]}]);
    throw Error('Lectura inesperada '+url);
  });
  const request=(extra={})=>new Request('https://local',{method:'POST',headers:{Authorization:'Bearer jwt'},body:JSON.stringify({operation:'chat_quick_replies',role,chatId:room,...extra})});
  return {handler,calls,request};
}
test('ambos roles: último mensaje y propuesta mínima con JWT; sin escribir ni consultar inventario',async()=>{
  for(const role of ['buyer','producer']){
    const f=fixture({role}); const r=await f.handler(f.request());assert.equal(r.status,200);
    assert.equal((await r.json()).suggestions.length,2);
    const gemini=JSON.parse(f.calls.find(c=>c.url.includes('googleapis')).body);
    assert.equal(gemini.store,false); assert.equal(gemini.generation_config.max_output_tokens,180);
    assert.ok(gemini.input.includes('Tomate'));assert.ok(!/stock_privado|privado@example|0999999999/.test(gemini.input));assert.ok(!gemini.input.includes(owner));
    assert.ok(!f.calls.some(c=>/rec04|rec05|productos\?|inventario|comp01_operar|neg01_operar/.test(c.url)));
    assert.equal(f.calls.filter(c=>c.url.endsWith('agro_reservar_llamada_gemini')).length,1);
    assert.ok(f.calls.find(c=>c.url.includes('mensajes?')).url.endsWith('limit=1'));
  }
});
test('rol suplantado, chat ajeno, JWT inválido y cuota no alcanzan Gemini',async()=>{
  for(const [config,extra,status] of [[{allowed:false},{},403],[{identity:false},{},401],[{quota:false},{},429],[{role:'admin'},{role:'buyer'},403],[{},{role:'producer'},403],[{},{chatId:'bad'},400]]){
    const f=fixture(config);assert.equal((await f.handler(f.request(extra))).status,status);
    assert.ok(!f.calls.some(c=>c.url.includes('googleapis')));
  }
});
test('fallos no inventan respuestas y filtro rechaza compromisos, enlaces y dinero',async()=>{
  const f=fixture({offline:true});assert.equal((await f.handler(f.request())).status,503);
  assert.deepEqual(parseQuickReplies('["Acepto la propuesta","¿Aceptamos?","¿Reservo cinco?","¿Precio $5?","¿Puedes aclarar la cantidad?"]'),['¿Puedes aclarar la cantidad?']);
});
test('NEG-01 solo usa propuesta actual del mismo chat y no pierde el producto autorizado', async()=>{
  const context=await quickReplyContext({chatId:room,requestId:other},'producer',owner,async(path)=>{
    if(path.startsWith('conversaciones_privadas?'))return [{usuario_menor:owner,usuario_mayor:other,habilitada_en:'today'}];
    if(path.startsWith('mensajes?'))return [{contenido:'¿Qué cantidad?'}];
    if(path==='rpc/comp01_listar_versionado')return [];
    if(path.startsWith('solicitudes_contacto?'))return [{producto_nombre_contacto:'Papa',id_conversacion:room}];
    if(path==='rpc/neg01_consultar')return {negociaciones:[{id_conversacion:room,id_propuesta_actual:'new',estado:'pendiente',propuestas:[{id_propuesta:'old',cantidad:'999',estado:'sustituida'},{id_propuesta:'new',cantidad:'2',estado:'pendiente'}]}]};
    throw Error(path);
  });
  assert.equal(context.product,'Papa');assert.equal(context.proposal.quantity,'2');assert.ok(!JSON.stringify(context).includes('999'));
});
