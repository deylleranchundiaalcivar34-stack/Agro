// Solo PostgreSQL 17 desechable. El arnés común crea una base nueva en 127.0.0.1.
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {setTimeout:esperar}=require('node:timers/promises');
const {sql,archivo,actor,u,p,falla,sesion}=require('./pruebas_chat03_local.cjs');
const {prepararFases,hoy}=require('./pruebas_fase021_local.cjs');
const leer=(n,q)=>JSON.parse(sql(actor(n)+q));
const periodo=n=>`SELECT public.agro_consultar_periodo_publicacion('${p(n)}');`;
const ver=n=>leer(2,periodo(n));
const agrupar=(k,r,t,h=true,v=0)=>`SELECT public.agro_admin_agrupar_referencia('${u(k)}',${r},${t},${h},${v});`;
const asignar=(k,n,r,v=0)=>`SELECT public.agro_clasificar_publicacion('${u(k)}','${p(n)}',${r},${v});`;
const tipo=(k,d,a,id='NULL',fecha=hoy)=>`SELECT public.agro_admin_configurar_periodos_tipo('${u(k)}',1,${fecha},${d},${a},${id});`;
const cosecha=(n,k,d,v=0)=>leer(2,`SELECT public.agro_confirmar_cosecha('${p(n)}',${hoy}-${d},'${u(k)}',${v},'Verificación física');`);
const lote=(dias=0)=>JSON.parse(sql(`SELECT private.fase023_ejecutar_lote(${hoy}+${dias},100);`));
const props=n=>leer(2,`SELECT public.agro_listar_mis_propuestas_fase('activas','${p(n)}');`);
const avisos=n=>Number(sql(`SELECT count(*) FROM private.fase025_notificaciones WHERE id_producto='${p(n)}';`));
const buscar="SELECT jsonb_agg(r) FROM public.agro_buscar_productos_referencia('andina') r;";
const estado=()=>sql('SELECT jsonb_build_array('+[
 'public.productos','public.movimientos_inventario','public.historial_fases_producto','private.reservas_pedido',
 'public.pedidos','public.detalles_pedido','private.ventas_externas','private.agro_operaciones_comerciales',
 'private.negociaciones_comerciales','private.org03_lotes','private.org03_recibos','public.productos_referencia',
 'public.alias_producto_referencia','private.fase024_configuracion'
].map(t=>`(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',')+');');

// Reproducir el catálogo de la rama hasta sus políticas y RPC, sin importar las semillas.
function preparar(){
 prepararFases();
 for(const nombre of ['2_fase022_cosecha_periodos','3_fase023_propuestas_asistidas','4_fase024_programacion_control'])
   archivo('supabase/migrations/2026121800000'+nombre+'.sql');
 sql(`ALTER TABLE public.alertas_notificaciones ADD COLUMN IF NOT EXISTS leida boolean DEFAULT false NOT NULL;
   ALTER TABLE public.productos DROP COLUMN oferta_organica_activa;
   CREATE TABLE public.fotografias_producto(id_fotografia int,id_producto uuid,url_fotografia text);
   CREATE TABLE public.ubicaciones_productores_publicas(id_productor uuid,canton text,provincia text);
   ALTER TABLE public.categorias_agricolas ADD COLUMN nombre_categoria text DEFAULT 'Frutas';
   GRANT SELECT ON public.categorias_agricolas TO authenticated;
   CREATE SCHEMA IF NOT EXISTS extensions;
   GRANT USAGE ON SCHEMA extensions TO authenticated;`);
 archivo('supabase/migrations/20261218000005_fase025_notificaciones_avisos.sql');
 archivo('agents/organico03_ofertas_local.sql');
 // Oferta real del entorno de ensayo, independiente de la regla comercial.
 leer(2,`SELECT public.agro_conciliar_organico_historico('${p(12)}','${u(590)}',0,1);`);
 leer(2,`SELECT public.agro_ofrecer_organico('${p(12)}','${u(591)}',1);`);
 const ddl=readFileSync('supabase/migrations/20261205223622_catalogo_agricola_referencia.sql','utf8');
 assert(ddl.includes('DO $categorias$'));
 sql(ddl.split('DO $categorias$')[0]+'COMMIT;');
 sql(`INSERT INTO public.productos_referencia(nombre,id_categoria,variedad,fuente,estado) VALUES
  ('Mora',1,NULL,'local','aprobado'),('Mora castilla',1,'Castilla','local','aprobado'),
  ('Mora sin espinas',1,'Sin espinas','local','aprobado'),('Papa',2,NULL,'local','aprobado'),
  ('En revisión',1,NULL,'local','pendiente');
 INSERT INTO public.alias_producto_referencia(id_producto_referencia,nombre,fuente) VALUES(2,'Andina','local');
 UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-5)+time '05:00' WHERE id_producto='${p(30)}';
 UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-1)+time '05:00' WHERE id_producto='${p(14)}';
 INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
 VALUES('${p(14)}',1,(${hoy}-40)+time '06:00');
 UPDATE public.historial_fases_producto SET fecha_transicion=(${hoy}-2)+time '04:59' WHERE id_producto='${p(35)}';
 INSERT INTO public.historial_fases_producto(id_producto,id_fase_nueva,fecha_transicion)
 SELECT id_producto,id_fase_nueva,fecha_transicion FROM public.historial_fases_producto WHERE id_producto='${p(36)}';`);
 leer(5,`SELECT public.agro_admin_configurar_periodos('${u(600)}','2026-12-01',120,60,NULL,1,NULL,false);`);
}

// Dos sesiones compiten por la misma revisión y la misma clave.
async function carrera(){
 const a=sesion('fase073_a'),b=sesion('fase073_b');
 try{
  const q=asignar(615,30,2);
  const x=a.linea();a.enviar(actor(2)+'BEGIN;\n'+q+'\n');const uno=await x;
  const y=b.linea();b.enviar(actor(2)+q+'\n');
  let bloqueo=false;
  for(let i=0;i<25&&!bloqueo;i++){
   bloqueo=sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='fase073_b' AND cardinality(pg_blocking_pids(pid))>0);")==='t';
   if(!bloqueo)await esperar(60);
  }
  a.enviar('COMMIT;\n');a.cerrar();b.cerrar();
  assert.equal(await y,uno);await Promise.all([a.confirmar(),b.confirmar()]);
  assert(bloqueo);assert.equal(ver(30).revision,1);
 }finally{a.terminar();b.terminar();}
}

async function main(){
 preparar();
 const antes=estado(),busqueda=leer(2,buscar);
 assert.equal(busqueda[0].nombre,'Mora castilla');
 archivo('agents/fase073_modelo_motor_local.sql');
 const inicial=ver(30);
 assert.equal(inicial.origen,'categoria');assert.equal(inicial.duracion,120);
 assert.equal(inicial.dias_en_fase,5);assert.equal(inicial.dias_restantes,115);
 assert.equal(inicial.fecha_real_cosecha,null);assert(inicial.bloqueos.includes('sin_cosecha_confirmada'));
 assert.equal(ver(14).duracion,60);assert.equal(ver(14).dias_en_fase,1);
 assert.equal(ver(35).dias_en_fase,3);assert.equal(ver(32).origen,'sin_regla');
 assert.equal(ver(34).error_historial,'historial_ausente');
 for(const n of [33,36]){assert.equal(ver(n).error_historial,'historial_inconsistente');assert.equal(ver(n).ingreso,null);}
 assert.equal(ver(12).duracion,null);assert.equal(ver(12).es_candidato,false);
 assert.equal(ver(11).es_candidato,true);assert.equal(ver(11).duracion,null);
 assert(ver(6).bloqueos.includes('pedido_abierto'));assert(ver(8).bloqueos.includes('negociacion_pendiente'));
 console.log('1. Regla 120/60, reloj EC, históricos, preventa, orgánico, reservas y negociación.');
 for(const q of [periodo(30),agrupar(601,1,1),asignar(602,30,2),tipo(603,5,3),'SELECT public.agro_listar_tipos_agricolas(1);']){
  falla('SET ROLE anon;'+q,'42501');falla(actor(3)+q,'42501');
 }
 falla(actor(1)+asignar(602,30,2),'42501');falla(actor(2)+agrupar(601,1,1),'42501');
 falla(actor(2)+'SELECT * FROM private.fase073_mapa;','42501');
 falla(actor(2)+'UPDATE private.fase073_clasificacion SET revision=0;','42501');
 falla(actor(5)+agrupar(604,5,5),'23514');
 for(const [r,t] of [[1,1],[2,1],[3,1],[4,4]])leer(5,agrupar(605+r,r,t));
 falla(actor(2)+asignar(610,30,4),'23514');
 assert.equal(leer(2,'SELECT public.agro_listar_tipos_agricolas(1);').length,3);
 await carrera();
 falla(actor(2)+asignar(615,30,3),'22023');falla(actor(2)+asignar(616,30,3),'40001');
 leer(2,asignar(617,14,3));assert.equal(ver(14).tipo,1);
 leer(5,agrupar(618,3,1,false,1));falla(actor(2)+asignar(619,35,3),'23514');
 assert.equal(ver(14).referencia,3);
 console.log('2. Titular, catálogo, variedades, desactivación, permisos y dos sesiones.');
 const regla=leer(5,tipo(620,5,3));assert.deepEqual(leer(5,tipo(620,5,3)),regla);
 leer(5,tipo(621,1,1,'NULL',hoy+'+20'));
 assert.equal(ver(30).origen,'tipo');assert.equal(ver(14).duracion,3);
 assert.equal(ver(30).es_candidato,false);
 cosecha(30,622,20);cosecha(14,623,40);
 assert.equal(ver(30).es_candidato,true);assert.equal(ver(14).es_candidato,false);
 assert.equal(ver(14).dias_restantes,2);
 cosecha(30,624,19,1);
 assert.equal(ver(30).dias_desde_cosecha,19);assert.equal(ver(30).dias_en_fase,5);
 assert.equal(ver(30).ingreso,inicial.ingreso);
 assert.equal(leer(5,'SELECT public.agro_admin_listar_periodos_tipo(1);').length,2);
 console.log('3. Cosecha independiente y corregida, ingreso tardío, vigencia futura y plazo exacto.');
 lote();const [activa]=props(30);assert(activa);const cantidad=avisos(30);assert.equal(cantidad,1);
 lote();assert.equal(avisos(30),cantidad);
 leer(2,`SELECT public.agro_posponer_propuesta_fase('${activa.id_propuesta}','${u(625)}',${hoy}+2,NULL);`);
 const nueva=leer(5,tipo(626,4,3,regla.id_regla));
 lote();assert.equal(props(30).length,0);assert.equal(avisos(30),cantidad);
 assert.equal(sql(`SELECT estado FROM private.fase023_propuestas WHERE id_propuesta='${activa.id_propuesta}';`),'obsoleta');
 lote(1);assert.equal(avisos(30),cantidad);lote(2);assert.equal(avisos(30),cantidad+1);
 lote(2);assert.equal(avisos(30),cantidad+1);
 assert.equal(ver(30).ingreso,inicial.ingreso);
 const especifica=leer(5,`SELECT public.agro_admin_configurar_periodos('${u(627)}',${hoy},50,1,'${p(30)}',NULL,NULL,false);`);
 assert.equal(ver(30).origen,'publicacion');assert.equal(ver(30).dias_restantes,45);
 lote(2);assert.equal(props(30).length,0);
 leer(5,`SELECT public.agro_admin_configurar_periodos('${u(628)}',${hoy},NULL,NULL,'${p(30)}',NULL,${especifica.id_regla},true);`);
 assert.equal(ver(30).id_regla,nueva.id_regla);
 lote(2);const [pendiente]=props(30);assert(pendiente);
 leer(5,agrupar(629,1,1,false,1));assert.equal(ver(30).origen,'tipo');
 falla(actor(2)+asignar(630,35,2),'23514');
 leer(2,asignar(631,30,'NULL',1));assert.equal(ver(30).origen,'categoria');
 falla(actor(2)+`SELECT public.agro_aceptar_propuesta_fase('${pendiente.id_propuesta}','${u(632)}',5,4,'unidad',true,NULL);`,'23514');
 lote(2);assert.equal(props(30).length,0);
 assert.equal(sql(`SELECT estado FROM private.fase023_propuestas WHERE id_propuesta='${pendiente.id_propuesta}';`),'obsoleta');
 assert.equal(ver(30).id_regla,inicial.id_regla);
 assert.equal(sql("SELECT count(*) FROM private.fase073_historia WHERE entidad='fase021_reglas' AND operacion='DELETE';"),'2');
 console.log('4. Prioridad completa, reemplazo, espera, reevaluación e historial sin avisos duplicados.');
 assert.deepEqual(leer(2,buscar),busqueda);
 assert.equal(leer(2,`SELECT public.agro_consultar_mi_disponibilidad_organica('${p(12)}');`).visible,true);
 assert.equal(estado(),antes);
 console.log('5. Búsqueda por alias intacta y comparación completa de datos comerciales y ORG-03.');
}
main().catch(e=>{console.error(e.stack);process.exitCode=1;});
