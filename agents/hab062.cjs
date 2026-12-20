// HAB-06.2 genera SQL para revisión manual. No abre conexiones ni lee configuración.
const { readFileSync, readdirSync } = require('node:fs');
const { join } = require('node:path');
const { createHash } = require('node:crypto');
const assert = require('node:assert/strict');
const leer = ruta => new TextDecoder('utf-8', { fatal: true })
  .decode(readFileSync(join(__dirname, ruta))).replace(/\r\n/g, '\n');
const huella = texto => createHash('sha256').update(texto).digest('hex');
const acciones = ['inventario', 'ventas_externas', 'confirmar_pedidos'];
const [modo, operacion] = process.argv.slice(2);

// Versiones contrastadas con main en bcb093324874d9c06d3e2811db9e20201c7d0e74.
const mapas = [
  '20261210203228_ampliar_puntos_y_guardar_borradores_privados',
  '20261212150327_guardar_calculo_recorridos_privados',
  '20261212171109_programar_recorridos_semanales_privados',
  '20261212175710_ejecutar_recorridos_privados',
  '20261212194322_compartir_visitas_comerciales_privadas',
  '20261212221824_solicitudes_visita_comercial',
];
const origen = '../supabase/migrations';
const fuentes = [
  ['20261214000000_inventario_automatico.sql', 'ed605a36f8ac7c8eda967882053e0272d4880536b8b093249773254472a583c6'],
  ['20261214000001_autorizacion_comercial_general.sql', 'be62d33b405845b523c7963857418d440594efd5f6aa76da8a8e685bba5d7e5b'],
  ['20261215000000_hab031_resumen_publicaciones.sql', '32012663ae133a4b86541686a29a835231c67c9e84318fb0e27ffbf367347493'],
];
const anteriores = [...leer('hab061_01_historial.sql').matchAll(/\('(\d{14})','(\w+)',0,/g)]
  .map(m => m[1] + '_' + m[2]);
assert.equal(anteriores.length, 46);
const locales = readdirSync(join(__dirname, origen)).filter(x => x.endsWith('.sql'));
// La instalación histórica partía de 52 versiones y añadía las tres HAB.
const inicial = [
  ...anteriores.map(n => [n, 'base']),
  ...mapas.map(n => [n, 'mapas']),
  ...fuentes.map(([n]) => [n.slice(0,-4), 'hab']),
];
// Ambas versiones de reconocimiento se cotejan por nombre exacto y no cuentan como HAB.
const vigente = [
  ...inicial,
  ['20261216170405_limitar_reconocimiento_producto', 'reconocimiento'],
  ['20261216175927_validar_fotos_y_presupuesto_gemini', 'reconocimiento'],
  // Cambios de precisión de REC06 posteriores a la instalación. Solo se reconocen estos dos.
  ['20261216220439_preservar_precision_incorporacion_visitas', 'mapas'],
  ['20261216221007_conservar_coordenadas_visitas_al_guardar', 'mapas'],
  // Automatización asistida de fases (FASE-02.1..02.5). Reconocidas sin habilitar confirmar_pedidos.
  ['20261218000001_fase021_motor_evaluacion', 'fase02'],
  ['20261218000002_fase022_cosecha_periodos', 'fase02'],
  ['20261218000003_fase023_propuestas_asistidas', 'fase02'],
  ['20261218000004_fase024_programacion_control', 'fase02'],
  ['20261218000005_fase025_notificaciones_avisos', 'fase02'],
];
const nombres = vigente.map(([n]) => n);
const totalEsperado = 64;
assert.equal(nombres.length, totalEsperado);
assert.equal(new Set(nombres.map(n => n.slice(0,14))).size, totalEsperado);
assert(anteriores.every(n => locales.includes(n + '.sql')));
assert(locales.every(n => nombres.includes(n.slice(0,-4))), 'Revisar migraciones adicionales');

// Solo se eliminan los límites exteriores. El primer BEGIN conserva READ COMMITTED.
const cuerpos = fuentes.map(([archivo, hash], i) => {
  const sql = leer(origen + '/' + archivo);
  assert.equal(huella(sql), hash, 'Revisar cambios en ' + archivo);
  const inicio = i === 0 ? 'BEGIN ISOLATION LEVEL READ COMMITTED;' : 'BEGIN;';
  assert(sql.startsWith(inicio) && sql.trimEnd().endsWith('COMMIT;'));
  const cuerpo = sql.trimEnd().slice(inicio.length, -7);
  assert.doesNotMatch(cuerpo, /^\s*(?:BEGIN(?: ISOLATION LEVEL .+)?|COMMIT|ROLLBACK);/mi);
  return `-- ${archivo} · SHA-256 LF ${hash}\n${cuerpo}`;
});

// Reutilizar las consultas de HAB-06.1 sin anidar transacciones.
function consulta(nombre) {
  const sql = leer('hab061_' + nombre + '.sql').trim();
  const i = sql.indexOf('\nWITH ');
  assert(i > 0 && sql.endsWith(';\nROLLBACK;'));
  return sql.slice(i+1, -11);
}
const esquema = consulta('02_esquema');
const productos = consulta('03_productos');
const controles = consulta('04_controles');
const inicio = `BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '60s';
-- Fallar si las políticas ocultarían filas al instalador.
SET LOCAL row_security = off;`;

// La modalidad documenta el origen del saldo inicial sin modificar la apertura automática.
function origenSaldos() {
  const opciones = process.argv.slice(3).filter(arg => arg !== '--base64');
  assert.equal(opciones.length, 1, 'Indicar una sola modalidad de saldo inicial');
  if (opciones[0] === '--saldos-registrados-prueba') {
    return 'Cantidades registradas autorizadas para los cinco productos de prueba, sin conteo físico.';
  }
  assert.equal(opciones[0], '--conteo-confirmado', 'Modalidad de saldo inicial desconocida');
  return 'Conteo físico confirmado para los cinco productos pendientes.';
}

// Ambas modalidades usan los mismos lotes de 03 y las mismas validaciones bajo bloqueo.
function saldosIniciales() {
  const filas = JSON.parse(readFileSync(0,'utf8').replace(/^\uFEFF/, ''));
  assert(Array.isArray(filas) && filas.length === 7 && filas.every(p => p.revisar?.length === 0));
  const pendientes = filas.filter(p => p.estado === 'PENDIENTE CONTEO' && p.asientos === 0);
  assert.equal(pendientes.length, 5);
  assert.equal(new Set(pendientes.map(p => p.id_producto)).size, 5);
  return pendientes.map(p => {
    assert.match(p.id_producto, /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/);
    assert(['kg','lb','unidad'].includes(p.unidad_medida));
    assert(typeof p.saldo_registrado === 'number' && /^\d{1,8}(\.\d{1,2})?$/.test(String(p.saldo_registrado)));
    return `('${p.id_producto}'::uuid,'${p.unidad_medida}',${p.saldo_registrado}::numeric)`;
  }).join(',\n    ');
}

// Comparar el conjunto completo, sin insertar ni reparar historial desde SQL Editor.
function historialPara(filas) {
  return `WITH esperado(version,nombre,grupo) AS (VALUES
${filas.map(([n,grupo]) => `  ('${n.slice(0,14)}','${n.slice(15)}','${grupo}')`).join(',\n')})
SELECT count(r.version) AS total,
  count(*) FILTER (WHERE grupo='hab' AND r.version IS NOT NULL) AS registradas,
  array_agg(e.version ORDER BY e.version) FILTER (WHERE grupo='hab' AND r.version IS NULL) AS pendientes,
  array_agg(coalesce(r.version,e.version)) FILTER (WHERE e.version IS NULL
    OR (grupo<>'hab' AND r.version IS NULL)
    OR (grupo IN ('mapas','reconocimiento') AND r.name IS DISTINCT FROM e.nombre)
    OR (grupo IN ('hab','fase02') AND nullif(r.name,'') IS NOT NULL AND r.name<>e.nombre)) AS diferencias
FROM esperado e FULL JOIN supabase_migrations.schema_migrations r ON r.version=e.version`;
}
const historial = historialPara(vigente);
// Verificar y activar exigen el mismo conjunto, incluso si una sustitución conserva el total.
const registroVigente = `v_h.total=${totalEsperado} AND v_h.registradas=3 AND v_h.pendientes IS NULL AND v_h.diferencias IS NULL`;
const estadoEsquema = `SELECT count(*) FILTER (WHERE estado='BASE COINCIDE') AS previas,
  count(*) FILTER (WHERE estado='POR CREAR') AS nuevas,
  count(*) FILTER (WHERE estado='CUERPO HAB') AS instaladas,
  count(*) FILTER (WHERE estado='EXISTE') AS tablas,
  array_agg(objeto||' '||estado) FILTER (WHERE estado NOT IN
    ('OK','BASE COINCIDE','CUERPO HAB','POR CREAR','EXISTE')) AS errores
FROM (${esquema}) q`;
const datos = `SELECT p.*,
  (SELECT count(*) FROM private.reservas_pedido r WHERE
    (SELECT coalesce(sum(CASE WHEN tipo='reserva' THEN cantidad ELSE -cantidad END),0)
     FROM public.movimientos_inventario m WHERE m.id_reserva=r.id_reserva)<>0
    OR (SELECT count(*) FROM public.movimientos_inventario m
        WHERE m.id_reserva=r.id_reserva AND tipo='reserva')<>1
    OR NOT EXISTS (SELECT FROM public.pedidos o WHERE o.id_pedido=r.id_pedido
      AND o.estado_pedido IN ('entregado','cancelado'))) AS reservas_sin_cerrar
FROM (${productos}) p`;
const permisos = `SELECT c.*,NOT EXISTS (
    SELECT FROM jsonb_array_elements(c.privilegios) x
    WHERE (x->>'ejecutar_resumen')::boolean IS DISTINCT FROM (x->>'rolname'='authenticated')
  ) AS ejecucion_correcta FROM (${controles}) c`;
const sano = `v_e.instaladas=18 AND v_e.tablas=1 AND v_e.errores IS NULL AND v_c.corte AND v_c.rls_control
    AND v_c.resumen_instalado AND v_c.ejecucion_correcta AND NOT v_c.algun_acceso_control`;
const base = `v_d.comerciales=7 AND v_d.por_revisar=0 AND v_d.pedidos_canonicos=3
    AND v_d.total_reservas=3 AND v_d.reservas_sin_cerrar=0`;

// Contrastar filas históricas completas en la misma transacción, sin copiarlas al resultado.
const tablas = ['public.pedidos','public.detalles_pedido','private.ventas_externas',
  'private.reservas_pedido','private.eventos_pedido','private.recibos_pedido',
  'private.agro_inventario_piloto','private.ped01_confirmacion_piloto'];
const historia = tablas.map(t => `SELECT '${t}' AS tabla,to_jsonb(x) AS fila FROM ${t} x`).join('\nUNION ALL\n');
const lotes = `SELECT p.id_producto,p.id_productor,p.id_fase_actual,p.unidad_medida,
  p.cantidad_disponible,p.estado_publicacion FROM public.productos p
  JOIN public.fases_comercializacion f ON f.id_fase=p.id_fase_actual
  WHERE lower(btrim(f.nombre_fase)) IN ('venta directa','canales alternativos')`;

function instalar() {
  const historialInicial = historialPara(inicial);
  return `${inicio}
-- Origen de los saldos iniciales. ${origenSaldos()}
-- Conservar el orden de bloqueo comercial. Detenerse si cambió la inspección.
LOCK TABLE public.productos IN EXCLUSIVE MODE;
LOCK TABLE public.pedidos,public.detalles_pedido IN SHARE MODE;
LOCK TABLE public.movimientos_inventario,private.agro_inventario_corte,
  ${tablas.slice(2).join(',')} IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE hab_saldos_iniciales ON COMMIT DROP AS
  SELECT * FROM (VALUES
    ${saldosIniciales()}
  ) v(id_producto,unidad_medida,cantidad_disponible);
DO $previo$
DECLARE v_h record; v_e record; v_d record;
BEGIN
  SELECT * INTO STRICT v_h FROM (${historialInicial}) q;
  SELECT * INTO STRICT v_e FROM (${estadoEsquema}) q;
  SELECT * INTO STRICT v_d FROM (${datos}) q;
  IF (v_h.total=52 AND v_h.registradas=0 AND v_h.diferencias IS NULL) IS NOT TRUE THEN
    RAISE EXCEPTION 'Historial distinto de las 52 versiones esperadas. Revisar antes de instalar.';
  END IF;
  IF (v_e.previas=11 AND v_e.nuevas=8 AND v_e.errores IS NULL) IS NOT TRUE THEN
    RAISE EXCEPTION 'Cambió el esquema o existe una instalación parcial. %',v_e.errores;
  END IF;
  IF (${base} AND NOT v_d.corte AND v_d.sin_libro=5 AND v_d.movimientos=14) IS NOT TRUE
    OR EXISTS (SELECT * FROM pg_temp.hab_saldos_iniciales EXCEPT
      SELECT id_producto,unidad_medida,cantidad_disponible FROM (${lotes}) l
      WHERE NOT EXISTS (SELECT FROM public.movimientos_inventario m WHERE m.id_producto=l.id_producto))
  THEN RAISE EXCEPTION 'Cambiaron los lotes, el corte, los saldos o los compromisos.'; END IF;
END;
$previo$;

CREATE TEMP TABLE hab_historia ON COMMIT DROP AS ${historia};
CREATE TEMP TABLE hab_lotes ON COMMIT DROP AS ${lotes};
CREATE TEMP TABLE hab_libro ON COMMIT DROP AS
  SELECT id_movimiento,to_jsonb(m) AS fila FROM public.movimientos_inventario m;

${cuerpos.join('\n')}
-- Exigir que se hayan comprobado también las restricciones diferibles.
SET CONSTRAINTS ALL IMMEDIATE;
DO $final$
DECLARE v_e record; v_d record; v_c record; v_h record;
BEGIN
  SELECT * INTO STRICT v_e FROM (${estadoEsquema}) q;
  SELECT * INTO STRICT v_d FROM (${datos}) q;
  SELECT * INTO STRICT v_c FROM (${permisos}) q;
  SELECT * INTO STRICT v_h FROM (${historialInicial}) q;
  IF (${sano} AND v_c.tres_cerrados AND ${base} AND v_d.sin_libro=0 AND v_d.movimientos=19
      AND v_h.total=52 AND v_h.registradas=0 AND v_h.diferencias IS NULL) IS NOT TRUE THEN
    RAISE EXCEPTION 'Resultado HAB inesperado. Revisar esquema %, saldos, registro y controles.',v_e.errores;
  END IF;
  -- No sustituir históricos ni permitir movimientos adicionales fuera de los cinco lotes.
  IF EXISTS (WITH actual AS (${historia})
    (TABLE actual EXCEPT ALL TABLE pg_temp.hab_historia)
    UNION ALL (TABLE pg_temp.hab_historia EXCEPT ALL TABLE actual))
    OR EXISTS (TABLE pg_temp.hab_lotes EXCEPT ${lotes})
    OR EXISTS (SELECT FROM pg_temp.hab_libro b LEFT JOIN public.movimientos_inventario m USING(id_movimiento)
      WHERE b.fila IS DISTINCT FROM to_jsonb(m))
    OR EXISTS (SELECT FROM pg_temp.hab_saldos_iniciales a
      WHERE NOT EXISTS (SELECT FROM public.movimientos_inventario m
        WHERE m.id_producto=a.id_producto AND m.tipo='apertura' AND m.saldo_anterior=0
          AND m.saldo_posterior=a.cantidad_disponible AND m.cantidad=a.cantidad_disponible
          AND m.unidad_medida=a.unidad_medida))
  THEN RAISE EXCEPTION 'Se alteró el historial o la apertura no coincide con el saldo inicial.'; END IF;
END;
$final$;
COMMIT;`;
}

// En sesión nueva distinguir la instalación, el registro y cada apertura autorizada.
function verificar() {
  return `BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog, pg_temp;
SET LOCAL row_security = off;
SET LOCAL statement_timeout = '45s';
SELECT v_h.*,v_e.*,v_c.*,v_d.comerciales,v_d.sin_libro,v_d.por_revisar,v_d.movimientos,v_d.pedidos_canonicos,
  v_d.total_reservas,v_d.reservas_sin_cerrar,v_d.historicos,v_d.detalles,v_d.eventos,v_d.recibos,v_d.ventas,
  (${registroVigente}) IS TRUE AS historial_conforme,
  (${sano} AND ${base} AND v_d.sin_libro=0 AND v_d.movimientos=19 AND v_c.tres_cerrados
    AND v_h.diferencias IS NULL AND v_h.total=52+v_h.registradas) IS TRUE AS corte_inicial_conforme
FROM (${historial}) v_h CROSS JOIN (${estadoEsquema}) v_e
CROSS JOIN (${permisos}) v_c CROSS JOIN (${datos}) v_d;
ROLLBACK;`;
}

// Una sola fila por transacción. Pausar sigue siendo posible sin exigir el estado inicial.
function control(activar) {
  assert(acciones.includes(operacion), 'Indicar una de las tres operaciones HAB');
  const estado = n => JSON.stringify(Object.fromEntries(acciones.map((a,i) => [a,i<n])));
  const indice = acciones.indexOf(operacion);
  return `${inicio}
LOCK TABLE private.agro_operaciones_comerciales IN SHARE ROW EXCLUSIVE MODE;
DO $control$
DECLARE v_h record; v_e record; v_c record;
BEGIN
  ${activar ? `SELECT * INTO STRICT v_h FROM (${historial}) q;
  SELECT * INTO STRICT v_e FROM (${estadoEsquema}) q;
  SELECT * INTO STRICT v_c FROM (${permisos}) q;
  IF (${sano} AND ${registroVigente}
    AND v_c.controles='${estado(indice)}'::jsonb) IS NOT TRUE THEN
    RAISE EXCEPTION 'Verificar registro, esquema, permisos y orden de activación.';
  END IF;` : '-- La pausa solo afecta a la operación indicada.'}
  UPDATE private.agro_operaciones_comerciales SET habilitada=${activar}
    WHERE operacion='${operacion}' AND habilitada IS ${!activar};
  IF NOT FOUND THEN RAISE EXCEPTION 'Operación inexistente o ya en el estado solicitado.'; END IF;
  ${activar ? `IF (SELECT jsonb_object_agg(operacion,habilitada) FROM private.agro_operaciones_comerciales)
      IS DISTINCT FROM '${estado(indice+1)}'::jsonb THEN
    RAISE EXCEPTION 'No se confirmó el estado esperado de los tres controles.';
  END IF;` : ''}
END;
$control$;
COMMIT;`;
}

// La opción de portapapeles evita perder acentos con la codificación de Windows PowerShell.
const generar = new Map([['instalar', instalar],['verificar',verificar],
  ['activar',() => control(true)],['pausar',() => control(false)]]);
assert(generar.has(modo), 'Elegir instalar, verificar, activar o pausar');
const salida = generar.get(modo)() + '\n';
assert.equal((salida.match(/^BEGIN\b.*;$/gm) || []).length, 1);
assert.equal((salida.match(/^(COMMIT|ROLLBACK);$/gm) || []).length, 1);
process.stdout.write(process.argv.includes('--base64') ? Buffer.from(salida).toString('base64') : salida);
