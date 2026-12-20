import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
let handler;
const env={SUPABASE_URL:'https://supabase.test',SUPABASE_ANON_KEY:'test-public',GEMINI_API_KEY:'test-gemini',SUPABASE_SERVICE_ROLE_KEY:'test-server'};
globalThis.Deno={env:{get:k=>env[k]},serve:h=>handler=h};
const data=s=>'data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(s)).toString('base64');
const validation=data(await readFile(new URL('../supabase/functions/recognize-product/validation.ts',import.meta.url),'utf8'));
const source=(await readFile(new URL('../supabase/functions/recognize-product/index.ts',import.meta.url),'utf8'))
  .replace('import "jsr:@supabase/functions-js/edge-runtime.d.ts";','').replace('"./validation.ts"',JSON.stringify(validation));
await import(data(source));
let role='producer',quota=true,status=200,image=false,calls=0,authorized=true,unverified=false;
const description='Esta publicación corresponde a banano, dentro de la categoría de frutas. El nombre identifica el producto ofrecido por el productor. Antes de solicitar una compra, revisa los datos de la publicación y consulta al productor las condiciones que necesites confirmar para tu solicitud.';
globalThis.fetch=async(url,options={})=>{
  const response=(body,code=200)=>new Response(JSON.stringify(body),{status:code});
  if(url.endsWith('/auth/v1/user')) return response({id:'qa',is_anonymous:false},authorized?200:401);
  if(url.includes('/usuarios?')) return response([{tipos_usuario:{nombre_tipo:role}}]);
  if(url.includes('/categorias_agricolas?')) return response([{nombre_categoria:'Frutas'}]);
  if(url.includes('/rpc/agro_reservar_')) return response(quota);
  if(url.includes('generativelanguage')) {
    calls++;
    const request=JSON.parse(options.body);
    assert.equal(request.input.some(part=>part.type==='image'),image);
    return response({output_text:JSON.stringify(image?{is_agricultural_product:false}:{description:unverified?description.replace('banano','banano fresco certificado'):description})},status);
  }
  throw Error('Consulta inesperada: '+url);
};
const ask=body=>handler(new Request('https://edge.test',{method:'POST',headers:{Authorization:'Bearer test'},body:JSON.stringify(body)}));
const input={mode:'description',productName:'Banano',categoryId:18};
assert.equal((await ask(input)).status,200); assert.equal(calls,1);
role='buyer'; assert.equal((await ask(input)).status,403); assert.equal(calls,1);
role='producer'; authorized=false; assert.equal((await ask(input)).status,401);
authorized=true; quota=false; assert.equal((await ask(input)).status,429); assert.equal(calls,1);
quota=true; assert.equal((await ask({...input,categoryId:null})).status,400);
unverified=true; assert.equal((await ask(input)).status,502); unverified=false;
image=true;
const old=await (await ask({mimeType:'image/jpeg',imageBase64:'AAAA'})).json();
assert.equal(old.isProduct,false); assert.equal(old.description,''); assert.equal(old.validationVersion,2);
console.log('Descripción: autenticación, rol, cuota, texto sin foto y contrato anterior aprobados.');
