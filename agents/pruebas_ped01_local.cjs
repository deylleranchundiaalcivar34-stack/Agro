const assert = require('node:assert/strict');
const { setTimeout: esperar } = require('node:timers/promises');
const { preparar, sql, archivo, falla, actor, sesion, u, p, s, envio, respuesta, migration } =
  require('./pruebas_chat03_local.cjs');

const ped01 = 'supabase/migrations/20261209000001_pedidos_reservas.sql';
const venta = (n, cantidad) =>
  `SELECT public.agro_registrar_venta_externa('${p(n)}',${cantidad},'unidad','feria',gen_random_uuid());`;
const argumentos = (acuerdo, clave = 'gen_random_uuid()') =>
  `'${acuerdo.id_negociacion}','${acuerdo.id_propuesta}',${acuerdo.version},${clave}`;
const confirmar = (acuerdo, clave) => `SELECT public.agro_confirmar_pedido(${argumentos(acuerdo, clave)});`;
const compra = (n, cantidad, comprador = 3, productor = 2) => {
  const acuerdo = JSON.parse(sql(actor(comprador) +
    `SELECT public.comp01_operar('crear','${p(n)}',gen_random_uuid(),${cantidad},'unidad',3.125);`));
  return JSON.parse(sql(actor(productor) +
    `SELECT public.comp01_operar('aceptar','${acuerdo.id_negociacion}',gen_random_uuid());`));
};
const saldo = (n) => sql(`SELECT cantidad_disponible FROM public.productos WHERE id_producto='${p(n)}';`);
const resultado = (n, consulta) => JSON.parse(sql(actor(n) + consulta));
const abrir = (n) => sql(`SELECT private.agro_inventario_abrir('${p(n)}','${u(2)}','Prueba PED-01',gen_random_uuid());`);
const permiso = (n) => sql("INSERT INTO private.ped01_confirmacion_piloto VALUES " +
  `('${u(2)}','${p(n)}',now()+interval '1 hour');`);

function verificarHuellaLectura() {
  // Huellas obtenidas al instalar literalmente el SQL facilitado, sin reformatearlo.
  assert.equal(sql(`
    SELECT md5(pg_get_functiondef(oid)) || ':' || md5(replace(prosrc, E'\\r\\n', E'\\n'))
    FROM pg_proc WHERE oid='private.can_access_order(uuid)'::regprocedure;
  `), 'fde94bb1155a0d5622fdee55db446318:4376fc3a09e5961b7529954c49511485');
}

// Usar las consultas que aplica RLS sobre cabecera y detalle por separado.
function verificarLecturaPedido(pedido, lineas = 1) {
  for (const cuenta of [2, 3, 4, 5]) {
    const participante = [2, 3].includes(cuenta);
    assert.equal(sql(actor(cuenta) + `
      SELECT private.can_access_order('${pedido}');
      SELECT count(*) FROM public.pedidos WHERE id_pedido='${pedido}';
      SELECT count(*) FROM public.detalles_pedido WHERE id_pedido='${pedido}';
    `), participante ? `t\n1\n${lineas}` : 'f\n0\n0');
  }
}

function prepararPedidos({ instalar = true } = {}) {
  preparar();
  archivo(migration);
  sql(`
    ALTER TABLE public.productos ADD COLUMN precio_unitario numeric(10,2);
    ALTER TABLE public.productos ALTER COLUMN precio_unitario TYPE numeric(12,4);
    UPDATE public.productos SET precio_unitario=3.125;
    INSERT INTO public.fases_comercializacion VALUES (2,'Aprovechamiento orgánico');
    INSERT INTO public.usuarios VALUES ('${u(5)}','admin');
    INSERT INTO public.productos (id_producto,id_productor,id_fase_actual,nombre_producto,
      unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
    SELECT ('20000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid,'${u(2)}',1,
      'Producto '||n,'unidad',20,true,3.125 FROM generate_series(6,9) n;
    CREATE TABLE public.pedidos (
      id_pedido uuid PRIMARY KEY DEFAULT gen_random_uuid(), id_comprador uuid REFERENCES public.usuarios,
      id_productor uuid REFERENCES public.usuarios, id_ubicacion_entrega uuid, id_metodo_pago integer,
      monto_total numeric(10,2) NOT NULL, estado_pedido varchar(50) DEFAULT 'pendiente');
    CREATE TABLE public.detalles_pedido (
      id_detalle uuid PRIMARY KEY DEFAULT gen_random_uuid(), id_pedido uuid REFERENCES public.pedidos ON DELETE CASCADE,
      id_producto uuid REFERENCES public.productos, cantidad_solicitada numeric(10,2) NOT NULL,
      precio_unitario_congelado numeric(10,2) NOT NULL, subtotal numeric(10,2) NOT NULL);
    ALTER TABLE public.pedidos ENABLE ROW LEVEL SECURITY;
    ALTER TABLE public.detalles_pedido ENABLE ROW LEVEL SECURITY;
    -- Definición auténtica conciliada con la captura del 09/12/2026.
CREATE OR REPLACE FUNCTION private.can_access_order(order_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  select exists (
    select 1
    from public.pedidos
    where id_pedido = order_id
      and (
        id_comprador = (select auth.uid())
        or id_productor = (select auth.uid())
      )
  );
$function$;
    REVOKE EXECUTE ON FUNCTION private.can_access_order(uuid) FROM PUBLIC;
    GRANT EXECUTE ON FUNCTION private.can_access_order(uuid) TO authenticated;
    CREATE POLICY pedidos_select_participants ON public.pedidos FOR SELECT TO authenticated
      USING (private.can_access_order(id_pedido));
    CREATE POLICY detalles_pedido_select_participants ON public.detalles_pedido FOR SELECT TO authenticated
      USING (private.can_access_order(id_pedido));
    GRANT ALL ON public.pedidos,public.detalles_pedido TO anon,authenticated,service_role;
    GRANT UPDATE (monto_total) ON public.pedidos TO authenticated;
    GRANT REFERENCES (id_producto) ON public.detalles_pedido TO anon;
    WITH previo AS (
      INSERT INTO public.pedidos(id_comprador,id_productor,monto_total)
      VALUES ('${u(3)}','${u(2)}',2.50) RETURNING id_pedido
    )
    INSERT INTO public.detalles_pedido(id_pedido,id_producto,cantidad_solicitada,precio_unitario_congelado,subtotal)
      SELECT id_pedido,'${p(1)}',1,1.25,1.25 FROM previo CROSS JOIN generate_series(1,2);
  `);
  archivo('supabase/migrations/20261208000005_negociacion_canonica.sql');
  archivo('supabase/migrations/20261209000000_compra_directa_canonica.sql');
  archivo('agents/pruebas_neg01_local.sql');
  archivo('agents/pruebas_comp01_local.sql');
  verificarHuellaLectura();
  if (!instalar) return;
  // Una concesión alcanzable por SET ROLE debe abortar el DDL entero.
  sql("DO $$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='ped01_acl_prueba') THEN"
    + " CREATE ROLE ped01_acl_prueba; END IF; END $$;"
    + ' GRANT ped01_acl_prueba TO authenticated WITH INHERIT FALSE, SET TRUE;'
    + ' GRANT UPDATE (monto_total) ON public.pedidos TO ped01_acl_prueba;');
  falla('\\i ' + ped01 + '\n', '42501');
  assert.equal(sql("SELECT to_regclass('private.reservas_pedido') IS NULL;"), 't');
  sql('REVOKE ped01_acl_prueba FROM authenticated;');
  archivo(ped01);
  verificarHuellaLectura();
  assert.equal(sql(actor(3) + 'SELECT count(*) FROM pedidos WHERE id_negociacion IS NULL AND monto_total=2.50;'
    + 'SELECT count(*) FROM detalles_pedido WHERE precio_unitario_congelado=1.25 AND nombre_producto_historico IS NULL;'), '1\n2');
  assert.equal(sql("SELECT count(*) FROM pg_constraint WHERE contype='f' AND "
    + "((conrelid='pedidos'::regclass AND confrelid='detalles_pedido'::regclass) OR "
    + "(conrelid='detalles_pedido'::regclass AND confrelid='pedidos'::regclass));"), '1');
  for (const sentencia of [
    'UPDATE public.pedidos SET monto_total=0;', 'DELETE FROM public.detalles_pedido;',
    'INSERT INTO public.movimientos_inventario DEFAULT VALUES;', 'TRUNCATE public.pedidos;',
    'INSERT INTO private.recibos_pedido DEFAULT VALUES;', 'DELETE FROM private.reservas_pedido;',
    'INSERT INTO private.ped01_confirmacion_piloto DEFAULT VALUES;',
  ]) falla(actor(2) + sentencia, '42501');
}

async function competir(etiqueta, primera, segunda, codigo = '23514', actores = [2, 2]) {
  const a = sesion('ped01_a');
  const b = sesion('ped01_b');
  try {
    const ganadora = a.linea();
    a.enviar(actor(actores[0]) + 'BEGIN;\n' + primera + '\n');
    assert(await ganadora);
    b.enviar(actor(actores[1]) + `DO $$ BEGIN
      PERFORM (${segunda.slice(7, -1)}); RAISE EXCEPTION 'Se admitió la operación competidora';
      EXCEPTION WHEN SQLSTATE '${codigo}' THEN NULL; END $$;\n`);
    b.cerrar();
    let bloqueo = false;
    for (let intento = 0; intento < 30 && !bloqueo; intento++) {
      bloqueo = sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='ped01_b'"
        + " AND cardinality(pg_blocking_pids(pid)) > 0);") === 't';
      if (!bloqueo) await esperar(100);
    }
    assert(bloqueo, etiqueta + ' debe esperar el bloqueo de producto');
    a.enviar('COMMIT;\n');
    a.cerrar();
    await Promise.all([a.confirmar(), b.confirmar()]);
  } finally {
    a.terminar();
    b.terminar();
  }
}

async function main() {
  prepararPedidos();
  const solicitud = s(90);
  const sala = sql(actor(3) + envio(90, 1));
  sql(actor(2) + respuesta(90, true));
  const propuesta = resultado(3, `SELECT public.neg01_operar('crear','${solicitud}',gen_random_uuid(),
    p_cantidad=>2,p_unidad=>'unidad',p_precio=>3.1234,p_fase=>'venta directa');`);
  resultado(2, `SELECT public.neg01_operar('aceptar','${solicitud}',gen_random_uuid(),
    '${propuesta.id_negociacion}','${propuesta.id_propuesta}',${propuesta.version},
    p_unidad=>'unidad',p_fase=>'venta directa');`);
  const clave = "'" + u(950) + "'";
  falla(actor(2) + confirmar(propuesta, clave), '42501');
  falla(actor(3) + confirmar(propuesta), '42501');
  falla(actor(4) + confirmar(propuesta), '42501');
  falla(actor(5) + confirmar(propuesta), '42501');
  permiso(1);
  const antes = saldo(1);
  const revision = () => sql(`SELECT revision FROM public.neg01_actualizaciones WHERE id_conversacion='${sala}';`);
  const revisionAnterior = Number(revision());
  const pedido = resultado(2, confirmar(propuesta, clave));
  assert.equal(pedido.resultado, 'confirmado');
  assert.equal(Number(saldo(1)), Number(antes) - 2);
  assert.equal(resultado(2, `SELECT public.agro_consultar_inventario('${p(1)}');`).cantidad_disponible, Number(antes) - 2);
  assert.equal(sql(`SELECT private.ped01_comprometido('${p(1)}');`), '2.00');
  assert.equal(Number(revision()), revisionAnterior + 1);
  assert.deepEqual(resultado(2, confirmar(propuesta, clave)), pedido);
  assert.equal(resultado(2, confirmar(propuesta)).id_pedido, pedido.id_pedido);
  assert.equal(Number(revision()), revisionAnterior + 1);
  falla(actor(2) + confirmar({ ...propuesta, version: 2 }, clave), '23505');
  assert.equal(sql(`SELECT d.precio_unitario_congelado || ':' || d.subtotal || ':' || d.unidad_pactada
    FROM public.detalles_pedido d WHERE id_pedido='${pedido.id_pedido}';`), '3.1234:6.25:unidad');
  assert.equal(sql(`SELECT count(*) FROM private.reservas_pedido r JOIN public.movimientos_inventario m
    USING(id_reserva,id_producto) WHERE r.id_pedido='${pedido.id_pedido}' AND tipo='reserva' AND cantidad=2;`), '1');
  const historial = resultado(2, `SELECT public.agro_listar_movimientos_inventario_v2('${p(1)}',ARRAY['reserva']);`);
  assert.equal(historial.movimientos.length, 1);
  assert.equal(historial.movimientos[0].tipo, 'reserva');
  assert.equal(historial.movimientos[0].id_reserva, undefined);
  falla(actor(2) + `SELECT public.agro_listar_movimientos_inventario('${p(1)}');`, '0A000');
  for (const cambio of ["unidad_medida='kg'", "id_fase_actual=2", `id_productor='${u(1)}'`]) {
    falla(`UPDATE public.productos SET ${cambio} WHERE id_producto='${p(1)}';`, '23514');
  }
  falla(`DELETE FROM public.productos WHERE id_producto='${p(1)}';`, 'AGRO_ACTIVIDAD_COMERCIAL');
  falla(`DELETE FROM public.pedidos WHERE id_pedido='${pedido.id_pedido}';`, '23503');
  falla(`INSERT INTO public.detalles_pedido(id_pedido,id_producto,cantidad_solicitada,precio_unitario_congelado,subtotal)
    VALUES ('${pedido.id_pedido}','${p(1)}',1,1,1);`, '23514');
  sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(1)}';`);
  verificarLecturaPedido(pedido.id_pedido);
  verificarLecturaPedido(sql('SELECT id_pedido FROM public.pedidos WHERE id_negociacion IS NULL;'), 2);
  sql("UPDATE private.ped01_confirmacion_piloto SET vence_en=now()-interval '1 second';");
  assert.deepEqual(resultado(2, confirmar(propuesta, clave)), pedido);

  for (const n of [5, 6, 7, 8, 9]) permiso(n);
  const noIncorporado = compra(5, 4);
  falla(actor(2) + confirmar(noIncorporado), '23514');
  sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(5)}';`);
  falla(actor(2) + confirmar(noIncorporado), '23514');
  // Simular un acuerdo anterior al cambio de fase de un producto sin apertura.
  sql(`BEGIN; ALTER TABLE public.productos DISABLE TRIGGER agro_inventario_cambio_fase;
    UPDATE public.productos SET id_fase_actual=2,estado_publicacion=true WHERE id_producto='${p(5)}';
    ALTER TABLE public.productos ENABLE TRIGGER agro_inventario_cambio_fase; COMMIT;`);
  falla(actor(2) + confirmar(noIncorporado), '23514');

  for (const n of [6, 7, 8, 9]) abrir(n);
  const directa = compra(6, 4);
  const directaConfirmada = resultado(2, confirmar(directa));
  falla(`DELETE FROM public.productos WHERE id_producto='${p(6)}';`, '23514');
  assert.equal(saldo(6), '16.00');
  assert.equal(sql(`SELECT origen || ':' || moneda || ':' || monto_total FROM public.pedidos
    WHERE id_pedido='${directaConfirmada.id_pedido}' AND id_metodo_pago IS NULL AND id_ubicacion_entrega IS NULL;`),
    'precio_publicado:USD:12.50');
  sql(`INSERT INTO private.agro_inventario_piloto(id_producto,id_actor,operacion,vence_en)
    VALUES ('${p(6)}','${u(2)}','entrada',now()+interval '1 hour'),
      ('${p(8)}','${u(2)}','venta_externa',now()+interval '1 hour');`);
  falla(actor(2) + `SELECT public.agro_registrar_entrada_inventario('${p(6)}',99999980,'Capacidad',gen_random_uuid());`, '23514');
  assert.equal(saldo(6), '16.00');

  const candidata = compra(7, 4);
  sql(`UPDATE public.productos SET estado_publicacion=false WHERE id_producto='${p(7)}';`);
  falla(actor(2) + confirmar(candidata), '23514');
  sql(`UPDATE public.productos SET estado_publicacion=true WHERE id_producto='${p(7)}';`);
  const foto = () => sql(`SELECT jsonb_build_array((SELECT count(*) FROM pedidos),
    (SELECT count(*) FROM detalles_pedido),(SELECT count(*) FROM private.reservas_pedido),
    (SELECT count(*) FROM private.recibos_pedido),(SELECT count(*) FROM movimientos_inventario),
    (SELECT cantidad_disponible FROM productos WHERE id_producto='${p(7)}'),
    (SELECT sum(revision) FROM public.neg01_actualizaciones));`);
  const estadoPrevio = foto();
  sql(`CREATE FUNCTION private.ped01_fallo_prueba() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN RAISE EXCEPTION 'Fallo de prueba' USING ERRCODE='P9012'; END $$;
    CREATE TRIGGER ped01_fallo_prueba BEFORE INSERT ON private.recibos_pedido
    FOR EACH ROW EXECUTE FUNCTION private.ped01_fallo_prueba();`);
  falla(actor(2) + confirmar(candidata), 'P9012');
  assert.equal(foto(), estadoPrevio);
  sql('DROP TRIGGER ped01_fallo_prueba ON private.recibos_pedido;');
  assert.equal(resultado(2, confirmar(candidata)).resultado, 'confirmado');

  const primera = compra(9, 15);
  const segunda = compra(9, 10);
  await competir('Confirmación/confirmación', confirmar(primera), confirmar(segunda));
  assert.equal(saldo(9), '5.00');
  falla(actor(2) + confirmar(segunda), '23514');
  const contraVenta = compra(8, 15);
  await competir('Venta externa/confirmación', venta(8, 10), confirmar(contraVenta));
  assert.equal(saldo(8), '10.00');
  assert.equal(sql(`SELECT count(*) FROM pedidos WHERE id_negociacion IN
    ('${segunda.id_negociacion}','${contraVenta.id_negociacion}');`), '0');
  console.log('PED-01.2: ambos orígenes, históricos, ACL/RLS, reversión, capacidad, inventario V2 y concurrencia aprobados.');
}

// PED-01.3 reutiliza la misma base y los bloqueos observados de PED-01.2.
module.exports = {
  prepararPedidos, compra, confirmar, saldo, resultado, abrir, permiso, venta, competir,
  verificarHuellaLectura, verificarLecturaPedido,
};
if (require.main === module) {
  main().catch((error) => { console.error(error); process.exitCode = 1; });
}
