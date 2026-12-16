const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { archivo, sql, falla, p, u } = require('./pruebas_chat03_local.cjs');
const { prepararPedidos, abrir } = require('./pruebas_ped01_local.cjs');
const { generarLote, seccionesLote } = require('./lotes_despliegue_qa_03.cjs');

// Reutiliza el arnés de loopback y crea una base sintética exclusiva para PED-01.6.
prepararPedidos({ instalar: false });
sql(`ALTER TABLE public.productos ENABLE ROW LEVEL SECURITY;
  CREATE POLICY ped016_catalogo ON public.productos FOR SELECT TO authenticated
  USING (estado_publicacion OR id_productor=(SELECT auth.uid()));
  CREATE TABLE public.tipos_usuario(id_tipo_usuario integer PRIMARY KEY,nombre_tipo text NOT NULL);
  INSERT INTO public.tipos_usuario VALUES (1,'producer'),(2,'buyer'),(3,'admin');
  ALTER TABLE public.usuarios ADD COLUMN id_tipo_usuario integer REFERENCES public.tipos_usuario;
  UPDATE public.usuarios u SET id_tipo_usuario=t.id_tipo_usuario FROM public.tipos_usuario t WHERE t.nombre_tipo=u.rol;`);
abrir(6);
const inspeccion = JSON.parse(archivo('agents/inspeccion_pre_despliegue_ped01.sql'));
assert.equal(inspeccion.modo, 'on');
assert.deepEqual(inspeccion.bloqueos, []);

// Comparar datos y catálogo desde conexiones nuevas después de cerrar el lote.
const foto = () => sql(`
  SELECT jsonb_build_object(
    'pedidos',(SELECT jsonb_agg(to_jsonb(o) ORDER BY id_pedido) FROM public.pedidos o),
    'detalles',(SELECT jsonb_agg(to_jsonb(d) ORDER BY id_detalle) FROM public.detalles_pedido d),
    'libro',(SELECT jsonb_agg(to_jsonb(m) ORDER BY id_movimiento) FROM public.movimientos_inventario m),
    'senales',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id_conversacion) FROM public.neg01_actualizaciones a),
    'huella_lectura',md5(pg_get_functiondef('private.can_access_order(uuid)'::regprocedure)),
    'historial_v2',md5(pg_get_functiondef(
      'public.agro_listar_movimientos_inventario_v2(uuid,text[],timestamptz,timestamptz,bigint,integer)'::regprocedure)),
    'acl',(SELECT jsonb_agg(jsonb_build_array(oid,relacl) ORDER BY oid) FROM pg_class
      WHERE oid IN ('public.pedidos'::regclass,'public.detalles_pedido'::regclass,'public.movimientos_inventario'::regclass)),
    'tipo_precio',(SELECT format_type(atttypid,atttypmod) FROM pg_attribute
      WHERE attrelid='public.detalles_pedido'::regclass AND attname='precio_unitario_congelado'),
    'lote_ausente',to_regclass('private.reservas_pedido') IS NULL
      AND to_regclass('private.eventos_pedido') IS NULL
      AND to_regclass('private.ped01_confirmacion_piloto') IS NULL
      AND to_regprocedure('public.agro_listar_mis_pedidos(text,text,text,timestamptz,uuid,integer)') IS NULL
  );`);
const antes = foto();
const { fuentes } = seccionesLote('ped01');
assert.equal(fuentes.length, 4);
const lote = generarLote('ped01');
assert.equal((lote.match(/^BEGIN ISOLATION LEVEL REPEATABLE READ;$/gm) ?? []).length, 1);
assert.doesNotMatch(lote, /^\s*COMMIT;\s*$/mi);
const salida = sql(lote).split('\n').map((line) => line.startsWith('{') ? JSON.parse(line) : line);
const verificacion = salida.find((line) => line.verificacion === 'PED-01.6');
assert.equal(verificacion.pedidos_historicos, 1);
assert.equal(verificacion.pedidos_canonicos, 0);
assert.equal(verificacion.piloto_vacio, true);
assert.equal(salida.at(-1).transaccion, 'ROLLBACK');
assert.equal(foto(), antes, 'ROLLBACK debe restituir catálogo, ACL y filas originales');

const conFallo = lote.replace(/^ROLLBACK;$/m, () => `DO $$ BEGIN
  RAISE EXCEPTION 'Fallo controlado tras el último DDL' USING ERRCODE='P9016';
END $$;
ROLLBACK;`);
falla(conFallo, 'P9016');
assert.equal(foto(), antes, 'Un fallo tardío no debe dejar una instalación parcial');

// La plantilla bloquea parámetros vacíos y solo habilita la pareja sintética dentro del rollback.
const textoPiloto = readFileSync(join(__dirname, 'piloto_confirmacion_ped01.sql'), 'utf8');
assert.match(textoPiloto, /\nBEGIN;[\s\S]*\nROLLBACK;\s*$/);
const cuerpoPiloto = textoPiloto.replace(/^BEGIN;\s*$/m, '').replace(/^ROLLBACK;\s*$/m, '');
const agregarPiloto = (cuerpo) => lote.replace(/^ROLLBACK;$/m, () => cuerpo + '\nROLLBACK;');
falla(agregarPiloto(cuerpoPiloto), '22023');
const pilotoLocal = cuerpoPiloto
  .replace('productor constant uuid := NULL', `productor constant uuid := '${u(2)}'`)
  .replace('producto_id constant uuid := NULL', `producto_id constant uuid := '${p(6)}'`);
const salidaPiloto = sql(agregarPiloto(pilotoLocal));
assert(salidaPiloto.split('\n').some((line) => line.startsWith(`${u(2)}|${p(6)}|`)));
assert.equal(foto(), antes, 'El piloto sintético tampoco debe persistir');
console.log('PED-01.6: preinspección, lote atómico, reversión y plantilla de piloto aprobados.');
