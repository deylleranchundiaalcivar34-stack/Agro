// PostgreSQL 17 desechable. El arnés compartido fuerza 127.0.0.1 y crea otra base.
const assert = require('node:assert/strict');
const {setTimeout: esperar} = require('node:timers/promises');
const {sql, archivo, falla, actor, p, u, sesion} = require('./pruebas_chat03_local.cjs');
const {prepararFases, hoy} = require('./pruebas_fase021_local.cjs');
const consulta = n => `SELECT public.agro_consultar_mi_disponibilidad_organica('${p(n)}');`;
const cambiar = (n,k,r,activar=true) =>
  `SELECT public.agro_${activar?'ofrecer_organico':'retirar_oferta_organica'}('${p(n)}','${u(k)}',${r});`;
const conciliar = (n,k,c,r=0) =>
  `SELECT public.agro_conciliar_organico_historico('${p(n)}','${u(k)}',${r},${c});`;
const lista = "SELECT coalesce(jsonb_agg(t),'[]') FROM public.agro_listar_ofertas_organicas() t;";
const leer = (a,q) => JSON.parse(sql(actor(a)+q));
const claims = n => actor(n)+`SET request.jwt.claims='{"sub":"${u(n)}"}';\n`;
// Comparar filas completas antes y después de las operaciones de visibilidad.
const foto = () => sql('SELECT jsonb_build_array('+[
  'public.productos','public.movimientos_inventario','public.historial_fases_producto',
  'private.reservas_pedido','public.pedidos','public.detalles_pedido','private.ventas_externas',
  'private.fase023_propuestas','private.agro_operaciones_comerciales'
].map(t=>`(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)) FROM ${t} x)`).join(',')+');');

// Dos conexiones reales envían la misma intención. La segunda espera el recibo.
async function carrera(opuestas=false) {
  const a=sesion('org03_a'), b=sesion('org03_b');
  try {
    const q=opuestas ? cambiar(14,814,2) : cambiar(14,810,0);
    const primera=a.linea();
    a.enviar(actor(2)+'BEGIN;\n'+q+'\n');
    const recibo=JSON.parse(await primera);
    assert.equal(recibo.visible,true);
    const segunda=b.linea();
    // Convertir en marcador solo el conflicto de revisión esperado en la sesión B.
    const rival=opuestas ? `DO $$ BEGIN PERFORM public.agro_retirar_oferta_organica(
      '${p(14)}','${u(815)}',2); RAISE EXCEPTION 'Se aceptó una revisión vencida';
      EXCEPTION WHEN serialization_failure THEN NULL; END $$; SELECT 'conflicto';` : q;
    b.enviar(actor(2)+rival+'\n');
    let espera=false;
    for(let i=0;i<25 && !espera;i++){
      espera=sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='org03_b' AND cardinality(pg_blocking_pids(pid))>0);")==='t';
      if(!espera) await esperar(50);
    }
    a.enviar('COMMIT;\n'); a.cerrar(); b.cerrar();
    if(opuestas) assert.equal(await segunda,'conflicto');
    else assert.deepEqual(JSON.parse(await segunda),recibo);
    await Promise.all([a.confirmar(),b.confirmar()]);
    assert(espera);
    assert.equal(sql(`SELECT count(*) FROM private.org03_recibos WHERE clave='${u(810)}';`),'1');
  } finally {a.terminar();b.terminar();}
}

async function main(){
  prepararFases();
  archivo('agents/fase022_cosecha_periodos_local.sql');
  archivo('agents/fase023_propuestas_local.sql');
  // HAB simula una columna opcional que ORG-02 confirmó ausente. Completar solo el fixture.
  sql(`ALTER TABLE public.productos DROP COLUMN oferta_organica_activa;
    CREATE TABLE public.fotografias_producto(id_fotografia int PRIMARY KEY,id_producto uuid,url_fotografia text);
    CREATE TABLE public.ubicaciones_productores_publicas(id_productor uuid PRIMARY KEY,canton text,provincia text,latitud numeric);
    INSERT INTO public.ubicaciones_productores_publicas VALUES('${u(2)}','Ambato','Tungurahua',-1.25);
    INSERT INTO public.fotografias_producto VALUES
      (1,'${p(14)}','https://example.org/secreto?token=privado'),
      (2,'${p(14)}','https://res.cloudinary.com/demo/image/upload/v123/fruta.jpg');
    INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
      VALUES('${p(41)}','${u(2)}',2,'Histórico','lb',5,false,3);`);
  archivo('agents/organico03_ofertas_local.sql');
  assert.deepEqual(leer(3,lista),[]);
  for(const q of [lista,consulta(41),cambiar(41,800,0),conciliar(41,800,2),cambiar(41,800,0,false)]){
    falla('SET ROLE anon;'+q,'42501');
    falla('SET ROLE authenticated;'+q,'42501');
  }
  for(const a of [1,3,5]) for(const q of [consulta(41),cambiar(41,800,0),conciliar(41,800,2),cambiar(41,800,0,false)])
    falla(actor(a)+q,'42501');
  falla(actor(2)+'UPDATE private.org03_lotes SET activa=true;','42501');
  falla(actor(2)+'SELECT * FROM private.org03_recibos;','42501');
  falla(actor(2)+`SELECT private.org03_libre('${p(6)}');`,'42501');
  falla(actor(2)+cambiar(30,800,0),'23514');
  falla(actor(2)+`UPDATE public.productos SET estado_publicacion=true WHERE id_producto='${p(41)}';`,'23514');
  assert.equal(sql(`SELECT private.org03_libre('${p(6)}'),private.org03_libre('${p(9)}');`),'f|f');
  console.log('1. Privacidad, roles, ACL, reservas reales del fixture y pedido legado.');
  const inicial=foto();
  assert.equal(leer(2,consulta(41)).motivo,'requiere_conciliacion');
  falla(actor(2)+cambiar(41,801,0),'23514');
  for(const c of ['-1','5.01','1.001',"'NaN'"]) falla(actor(2)+conciliar(41,802,c),'23514');
  const fisico=leer(2,conciliar(41,802,3.25));
  assert.equal(fisico.disponible,3.25); assert.equal(fisico.activa,false);
  assert.deepEqual(leer(2,conciliar(41,802,3.25)),fisico);
  falla(actor(2)+conciliar(41,803,5,1),'23514');
  assert.equal(leer(2,cambiar(41,804,1)).visible,true);
  assert.equal(leer(3,lista)[0].cantidad,3.25);
  assert.equal(leer(2,cambiar(41,805,2,false)).activa,false);
  assert.equal(leer(2,conciliar(12,806,0)).motivo,'agotado');
  falla(actor(2)+cambiar(12,807,1),'23514');
  assert.equal(foto(),inicial);
  console.log('2. Histórico de 5 lb, conciliación parcial y cero sin movimientos.');
  // Recorrer las RPC manual y asistida, sin tocar controles ni programadores.
  sql(claims(2)+`SELECT public.agro_pasar_a_canales_alternativos('${p(30)}',5,4,'unidad',1,true);
    SELECT public.agro_pasar_a_aprovechamiento_organico('${p(30)}',4,true);`);
  leer(5,`SELECT public.agro_admin_configurar_periodos('${u(900)}',${hoy},3,4,NULL,1,NULL,false);`);
  leer(2,`SELECT public.agro_confirmar_cosecha('${p(14)}',${hoy}-7,'${u(901)}',0,NULL);`);
  leer(2,'SELECT public.agro_sincronizar_mis_propuestas_fase();');
  const [prop]=leer(2,`SELECT public.agro_listar_mis_propuestas_fase('activas','${p(14)}');`);
  assert.equal(prop.fase_destino,'aprovechamiento orgánico');
  assert.equal(leer(2,`SELECT public.agro_aceptar_propuesta_fase('${prop.id_propuesta}','${u(902)}',NULL,NULL,NULL,true,NULL);`).propuesta.estado,'aceptada');
  for(const n of [14,30]){
    const d=leer(2,consulta(n));
    assert.equal(d.activa,false);assert.equal(d.origen,'destino_organico');assert.equal(d.disponible,5);
    assert.equal(sql(`SELECT saldo_posterior=0 FROM public.movimientos_inventario WHERE id_producto='${p(n)}' AND tipo='destino_organico';`),'t');
    falla(actor(2)+conciliar(n,808,1),'23514');
  }
  assert.deepEqual(leer(3,lista),[]);
  console.log('3. Transiciones manual y asistida privadas con un único destino.');
  const antes=foto();
  await carrera();
  const filas=leer(3,lista);
  assert.deepEqual(filas,leer(1,lista));assert.deepEqual(leer(2,lista),[]);
  assert.deepEqual(filas,[{id_producto:p(14),nombre:'Producto HAB',fotografia:'https://res.cloudinary.com/demo/image/upload/v123/fruta.jpg',cantidad:5,unidad:'unidad',zona:'Ambato, Tungurahua'}]);
  assert.equal(sql(actor(3)+`SELECT count(*) FROM public.productos WHERE id_producto='${p(14)}';`),'0');
  assert.equal(sql(`SELECT estado_publicacion FROM public.productos WHERE id_producto='${p(14)}';`),'f');
  falla(actor(1)+cambiar(14,811,1,false),'42501');
  falla(actor(2)+cambiar(14,810,1,false),'22023');
  falla(actor(2)+cambiar(14,812,0,false),'40001');
  assert.equal(leer(2,cambiar(14,813,1,false)).visible,false);
  assert.equal(leer(2,cambiar(14,810,0)).revision,1);
  assert.deepEqual(leer(3,lista),[]);
  assert.equal(leer(2,consulta(14)).revision,2);
  assert.equal(foto(),antes);
  console.log('4. Dos sesiones, reintentos, proyección exacta, retiro y estado comercial intacto.');
  await carrera(true);
  assert.equal(leer(2,consulta(14)).revision,3);
  assert.equal(foto(),antes);
  // Simular una inconsistencia sobrevenida en la base desechable.
  sql(`WITH legado AS (
      INSERT INTO public.pedidos(id_comprador,id_productor,monto_total,estado_pedido)
      VALUES ('${u(3)}','${u(2)}',4,'pendiente') RETURNING id_pedido
    ) INSERT INTO public.detalles_pedido(id_pedido,id_producto,cantidad_solicitada,precio_unitario_congelado,subtotal)
      SELECT id_pedido,'${p(14)}',1,4,4 FROM legado;`);
  const conPedido=foto();
  assert.deepEqual(leer(3,lista),[]);
  assert.equal(leer(2,consulta(14)).motivo,'compromisos');
  falla(actor(2)+cambiar(14,816,3),'23514');
  assert.equal(leer(2,cambiar(14,817,3,false)).activa,false);
  assert.equal(foto(),conPedido);
  console.log('5. Operaciones opuestas, ocultamiento por compromiso y retiro seguro.');
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
