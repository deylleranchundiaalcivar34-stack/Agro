const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { setTimeout: esperar } = require('node:timers/promises');
const { sql, archivo, falla, actor, sesion, u, p } = require('./pruebas_chat03_local.cjs');
const { prepararPedidos, abrir, permiso, compra, confirmar, resultado, venta, competir } =
  require('./pruebas_ped01_local.cjs');

const migracion = 'supabase/migrations/20261214000000_inventario_automatico.sql';
const insertar = (n, fase, cantidad) => `
  INSERT INTO public.productos(id_producto,id_productor,id_fase_actual,nombre_producto,
    unidad_medida,cantidad_disponible,estado_publicacion,precio_unitario)
  VALUES ('${p(n)}','${u(2)}',${fase},'Producto HAB','unidad',${cantidad},${fase !== 2},4);
`;
const claims = (n) => actor(n) + `SET request.jwt.claims = '{"sub":"${u(n)}"}';\n`;
const transicion = (n, cantidad) =>
  `SELECT public.agro_pasar_a_venta_directa('${p(n)}',${cantidad},4,'unidad',3,true);`;
const libro = (n) => sql(`SELECT tipo || ':' || saldo_posterior FROM public.movimientos_inventario
  WHERE id_producto='${p(n)}' ORDER BY id_movimiento;`);
const historia = () => sql(`SELECT jsonb_build_array(
  (SELECT jsonb_agg(o ORDER BY id_pedido) FROM public.pedidos o),
  (SELECT jsonb_agg(d ORDER BY id_detalle) FROM public.detalles_pedido d),
  (SELECT jsonb_agg(r ORDER BY id_reserva) FROM private.reservas_pedido r),
  (SELECT jsonb_agg(r ORDER BY id_actor,clave_operacion) FROM private.recibos_pedido r),
  (SELECT jsonb_agg(m ORDER BY id_movimiento) FROM public.movimientos_inventario m
    WHERE id_producto IN ('${p(1)}','${p(6)}')),
  (SELECT jsonb_agg(v ORDER BY id_movimiento) FROM private.ventas_externas v),
  (SELECT jsonb_agg(a ORDER BY id_actor,id_producto,operacion) FROM private.agro_inventario_piloto a),
  (SELECT jsonb_agg(a ORDER BY id_actor,id_producto) FROM private.ped01_confirmacion_piloto a)
);`);

function instalarRpcHistoricas() {
  // Usa los cuerpos archivados de las RPC con los permisos mínimos del ejecutor en el fixture.
  const origen = 'supabase/historico_no_ejecutar/';
  const instalar = (archivoSql, verbo, nombre) => {
    const fuente = readFileSync(origen + archivoSql, 'utf8').replace(/\r\n/g, '\n');
    const patron = new RegExp(`^${verbo} FUNCTION ${nombre.replace('.', '\\.')}\\([\\s\\S]*?^\\$\\$;`, 'm');
    const cuerpo = fuente.match(patron)?.[0];
    assert(cuerpo, nombre);
    sql(cuerpo);
  };
  instalar('20261107_product_direct_sale_jwt_claims.sql', 'CREATE', 'agro_direct_sale_private.jwt_user_id');
  for (const [archivoSql, verbo, nombre, firma] of [
    ['20261107_product_direct_sale_jwt_claims.sql','CREATE OR REPLACE','agro_pasar_a_venta_directa',
      'text,numeric,numeric,text,bigint,boolean'],
    ['20261108_product_alternative_channels.sql','CREATE','agro_pasar_a_canales_alternativos',
      'text,numeric,numeric,text,bigint,boolean'],
    ['20261112_product_organic_utilization.sql','CREATE','agro_pasar_a_aprovechamiento_organico','text,bigint,boolean'],
  ]) {
    const rutina = `public.${nombre}(${firma})`;
    instalar(archivoSql, verbo, 'public.' + nombre);
    sql(`ALTER FUNCTION ${rutina} OWNER TO agro_direct_sale_executor;
      REVOKE ALL ON FUNCTION ${rutina} FROM PUBLIC;
      GRANT EXECUTE ON FUNCTION ${rutina} TO authenticated;`);
  }
}

async function corteConcurrente() {
  const previa = sesion('hab021_previa');
  const corte = sesion('hab021_corte');
  const instantanea = sesion('hab021_instantanea');
  try {
    // Las dos escrituras iniciadas antes del corte deben entrar en el lote una sola vez.
    const lista = previa.linea();
    previa.enviar(claims(2) + 'BEGIN;\n' + insertar(20, 1, 11) + transicion(13, 6) + '\n');
    assert.equal(JSON.parse(await lista).cantidad_disponible, 6);
    const anterior = instantanea.linea();
    instantanea.enviar(claims(2) + 'BEGIN ISOLATION LEVEL REPEATABLE READ;\nSELECT 1;\n');
    assert.equal(await anterior, '1');
    corte.enviar(`\\i ${migracion}\n`);
    corte.cerrar();
    let esperando = false;
    for (let intento = 0; intento < 25 && !esperando; intento++) {
      esperando = sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='hab021_corte'"
        + ' AND cardinality(pg_blocking_pids(pid)) > 0);') === 't';
      if (!esperando) await esperar(100);
    }
    assert(esperando, 'El corte debe esperar la escritura anterior');
    previa.enviar('COMMIT;\n');
    previa.cerrar();
    await Promise.all([previa.confirmar(), corte.confirmar()]);
    assert.equal(libro(20), 'apertura:11.00');
    assert.equal(libro(13), 'apertura:6.00');

    // Una instantánea vieja puede rechazar el alta; una apertura ausente nunca es un éxito.
    instantanea.enviar(`DO $$ BEGIN
      ${insertar(21, 1, 8)}
      IF NOT EXISTS (SELECT FROM public.productos WHERE id_producto='${p(21)}') THEN
        RAISE EXCEPTION 'No se encontró el alta';
      END IF;
      EXCEPTION WHEN check_violation OR serialization_failure THEN NULL;
      END $$;
      COMMIT;\n`);
    instantanea.cerrar();
    await instantanea.confirmar();
    const existe = sql(`SELECT count(*) FROM public.productos WHERE id_producto='${p(21)}';`);
    assert.equal(libro(21), existe === '1' ? 'apertura:8.00' : '');
  } finally {
    previa.terminar();
    corte.terminar();
    instantanea.terminar();
  }
}

function prepararHab021() {
  prepararPedidos();
  for (const nombre of ['20261209000002_resolucion_reservas','20261209000003_pedidos_lectura_chat',
    '20261209000004_mis_pedidos']) archivo(`supabase/migrations/${nombre}.sql`);
  sql(`
    CREATE TABLE public.tipos_usuario(id_tipo_usuario int PRIMARY KEY, nombre_tipo text UNIQUE);
    INSERT INTO public.tipos_usuario VALUES (1,'producer'),(2,'buyer'),(3,'admin');
    ALTER TABLE public.usuarios ADD COLUMN id_tipo_usuario integer REFERENCES public.tipos_usuario;
    UPDATE public.usuarios u SET id_tipo_usuario=t.id_tipo_usuario FROM public.tipos_usuario t WHERE t.nombre_tipo=u.rol;
    INSERT INTO public.fases_comercializacion VALUES (3,'Preventa'),(4,'Canales alternativos');
    ALTER TABLE public.productos ALTER COLUMN id_producto SET DEFAULT gen_random_uuid();
    ALTER TABLE public.productos ADD COLUMN oferta_organica_activa boolean DEFAULT false;
    CREATE TABLE public.historial_fases_producto(id_historial uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      id_producto uuid REFERENCES public.productos, id_fase_nueva integer, fecha_cambio timestamptz DEFAULT now());
    GRANT SELECT ON public.productos,public.usuarios,public.tipos_usuario,public.fases_comercializacion,
      public.historial_fases_producto TO agro_direct_sale_executor;
    GRANT UPDATE ON public.productos TO agro_direct_sale_executor;
    GRANT INSERT ON public.historial_fases_producto TO agro_direct_sale_executor;
    GRANT USAGE ON SCHEMA auth TO agro_direct_sale_executor;
    ALTER TABLE public.productos ENABLE ROW LEVEL SECURITY;
    CREATE POLICY hab_catalogo ON public.productos FOR SELECT TO authenticated
      USING (estado_publicacion OR id_productor=auth.uid());
    CREATE POLICY hab_alta ON public.productos FOR INSERT TO authenticated WITH CHECK (id_productor=auth.uid());
    CREATE POLICY hab_edicion ON public.productos FOR UPDATE TO authenticated USING (id_productor=auth.uid());
    CREATE POLICY hab_transicion ON public.productos TO agro_direct_sale_executor USING (id_productor=auth.uid());
    GRANT INSERT, UPDATE ON public.productos TO authenticated;
    ${insertar(11, 3, 30)} ${insertar(12, 2, 2)} ${insertar(13, 3, 40)} ${insertar(14, 4, 5)}
  `);
  instalarRpcHistoricas();
}

async function main() {
  prepararHab021();
  abrir(6);
  permiso(6);
  const acuerdo = compra(6, 4);
  const clave = "'aaaaaaaa-0000-0000-0000-000000000021'";
  const recibo = resultado(2, confirmar(acuerdo, clave));

  sql('GRANT UPDATE (saldo_posterior) ON public.movimientos_inventario TO anon;');
  falla(`\\i ${migracion}\n`, '42501: HAB-02.1 detectó una ruta de escritura directa');
  sql('REVOKE UPDATE (saldo_posterior) ON public.movimientos_inventario FROM anon;');

  // Un pedido legado sin resolver aborta incluso si ya se procesaron otros productos.
  const legado = sql(`INSERT INTO public.pedidos(id_comprador,id_productor,monto_total,estado_pedido)
    VALUES ('${u(3)}','${u(2)}',4,'pendiente') RETURNING id_pedido;`);
  sql(`INSERT INTO public.detalles_pedido(id_pedido,id_producto,cantidad_solicitada,precio_unitario_congelado,subtotal)
    VALUES ('${legado}','${p(9)}',1,4,4);`);
  falla(`\\i ${migracion}\n`, `23514: El saldo o los compromisos del producto ${p(9)}`);
  assert.equal(libro(2), '');
  assert.equal(sql('SELECT count(*) FROM private.agro_inventario_corte;'), '0');
  sql(`UPDATE public.pedidos SET estado_pedido='completado' WHERE id_pedido='${legado}';`);
  const antes = historia();
  await corteConcurrente();
  assert.equal(historia(), antes);
  assert.equal(libro(6), 'apertura:20.00\nreserva:16.00');
  assert.deepEqual(resultado(2, confirmar(acuerdo, clave)), recibo);
  assert.equal(libro(9), 'apertura:20.00');
  assert.equal(libro(14), 'apertura:5.00');
  assert.equal(libro(11), '');
  assert.equal(libro(12), '');
  const total = sql('SELECT count(*) FROM public.movimientos_inventario;');
  archivo(migracion);
  assert.equal(sql('SELECT count(*) FROM public.movimientos_inventario;'), total);
  assert.equal(historia(), antes);

  // Reproduce el alta antigua sin ID y su lectura de la fila devuelta.
  const altaLegada = JSON.parse(sql(claims(2) + `
    WITH alta AS (
      INSERT INTO public.productos(id_productor,id_fase_actual,nombre_producto,unidad_medida,
        cantidad_disponible,estado_publicacion,precio_unitario)
      VALUES ('${u(2)}',1,'Alta legada','unidad',7,true,4)
      RETURNING *
    )
    SELECT row_to_json(alta) FROM alta;
  `));
  assert.equal(altaLegada.id_productor, u(2));
  assert.equal(altaLegada.cantidad_disponible, 7);
  assert.equal(altaLegada.unidad_medida, 'unidad');
  assert.equal(sql(claims(2) + `
    UPDATE public.productos SET nombre_producto='Edición legada', cantidad_disponible=7, unidad_medida='unidad'
    WHERE id_producto='${altaLegada.id_producto}' AND id_productor='${u(2)}' RETURNING nombre_producto;
  `), 'Edición legada');
  falla(claims(2) + `
    UPDATE public.productos SET cantidad_disponible=8
    WHERE id_producto='${altaLegada.id_producto}' AND id_productor='${u(2)}';
  `, '23514');
  assert.equal(sql(`
    SELECT tipo || ':' || saldo_posterior FROM public.movimientos_inventario
    WHERE id_producto='${altaLegada.id_producto}';
  `), 'apertura:7.00');
  const consultaLegada = `
    SELECT o.estado_pedido || ':' || d.cantidad_solicitada || ':' || p.nombre_producto
    FROM public.pedidos o JOIN public.detalles_pedido d USING (id_pedido)
    JOIN public.productos p USING (id_producto) WHERE o.id_pedido='${recibo.id_pedido}';
  `;
  assert.equal(sql(actor(3) + consultaLegada), 'confirmado:4.00:Producto 6');
  assert.equal(sql(actor(4) + consultaLegada), '');

  sql(claims(2) + insertar(22, 1, 15) + insertar(23, 3, 80));
  assert.equal(libro(22), 'apertura:15.00');
  assert.equal(libro(23), '');
  falla(claims(2) + insertar(22, 1, 15), '23505');
  assert.equal(libro(22), 'apertura:15.00');
  falla(claims(2) + insertar(24, 1, 0), '23514');
  assert.equal(sql(`SELECT count(*) FROM public.productos WHERE id_producto='${p(24)}';`), '0');
  assert.equal(libro(24), '');
  falla(claims(2) + `UPDATE public.productos SET cantidad_disponible=30 WHERE id_producto='${p(22)}';`, '23514');
  sql(claims(2) + `UPDATE public.productos SET cantidad_disponible=90 WHERE id_producto='${p(23)}';
    UPDATE public.productos SET nombre_producto='Nombre editado',precio_unitario=3.125 WHERE id_producto='${p(22)}';`);
  assert.equal(libro(23), '');
  const cosecha = JSON.parse(sql(claims(2) + transicion(23, 12)));
  assert.equal(cosecha.cantidad_disponible, 12);
  assert.equal(cosecha.fase_anterior, 3);
  assert.equal(cosecha.historial_registrado, true);
  falla(claims(2) + transicion(23, 12), 'P0001');
  assert.equal(libro(23), 'apertura:12.00');
  assert.equal(sql(`SELECT count(*) FROM public.historial_fases_producto WHERE id_producto='${p(23)}';`), '1');
  sql(claims(2) + `
    SELECT public.agro_pasar_a_canales_alternativos('${p(23)}',12,3,'unidad',1,true);
    SELECT public.agro_pasar_a_aprovechamiento_organico('${p(23)}',4,true);
    UPDATE public.productos SET oferta_organica_activa=true WHERE id_producto='${p(23)}';
  `);
  assert.equal(libro(23), 'apertura:12.00\ndestino_organico:0.00');
  assert.equal(sql(`SELECT estado_publicacion::text || ':' || oferta_organica_activa::text
    FROM productos WHERE id_producto='${p(23)}';`), 'false:true');
  falla(claims(2) + `UPDATE public.productos SET estado_publicacion=true WHERE id_producto='${p(23)}';`, '23514');
  falla(claims(2) + `SELECT public.agro_pasar_a_canales_alternativos('${p(6)}',16,3,'unidad',1,true);`, '23514');
  falla(actor(2) + venta(22, 1), '42501');
  const siguiente = compra(22, 10);
  falla(actor(2) + confirmar(siguiente), '42501');
  sql(`INSERT INTO private.agro_inventario_piloto (id_actor,id_producto,operacion,vence_en)
    VALUES ('${u(2)}','${p(22)}','venta_externa',now()+interval '1 hour');`);
  permiso(22);
  await competir('hab021_venta_reserva', confirmar(siguiente), venta(22, 8));
  assert.equal(libro(22), 'apertura:15.00\nreserva:5.00');
  console.log('HAB-02.1: corte, rollback, reejecución, alta, fases, clientes legados y concurrencia aprobados.');
}

// HAB-02.2 usa el mismo origen de datos y las mismas RPC de fase.
module.exports = { prepararHab021 };
if (require.main === module) {
  main().catch((error) => { console.error(error); process.exitCode = 1; });
}
