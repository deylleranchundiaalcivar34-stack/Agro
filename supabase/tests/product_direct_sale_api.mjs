// Prueba manual de staging: no se ejecuta automáticamente ni imprime el JWT.
import assert from 'node:assert/strict';

async function main() {
  if (!process.argv.includes('--execute-transition')) {
    console.log('Prueba no ejecutada. Requiere --execute-transition y las variables documentadas en product_direct_sale_jwt_claims.md.');
    return;
  }
  const required = (name) => {
    const value = process.env[name];
    if (!value?.trim()) throw new Error(`Falta la variable ${name}.`);
    return value.trim();
  };
  const base = new URL(required('SUPABASE_URL'));
  assert.equal(base.protocol, 'https:', 'Usar el endpoint HTTPS de staging.');
  const headers = {
    apikey: required('SUPABASE_ANON_KEY'),
    Authorization: `Bearer ${required('AGRO_PRODUCER_ACCESS_TOKEN')}`,
  };
  const productId = required('AGRO_TEST_PRODUCT_ID');
  const quantity = Number(required('AGRO_TEST_QUANTITY'));
  const price = Number(required('AGRO_TEST_PRICE'));
  assert(Number.isFinite(quantity) && quantity > 0, 'Cantidad inválida.');
  assert(Number.isFinite(price) && price >= 0, 'Precio inválido.');

  async function api(path, { method = 'GET', body, exact = false } = {}) {
    const response = await fetch(new URL(path, base), {
      method,
      headers: {
        ...headers,
        ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(exact ? { Prefer: 'count=exact' } : {}),
      },
      ...(body ? { body: JSON.stringify(body) } : {}),
      signal: AbortSignal.timeout(20000),
    });
    const data = await response.json();
    // No volcar headers, URL de autenticación ni respuestas completas de usuario.
    if (!response.ok) throw new Error(`API ${method}: HTTP ${response.status}, code=${data.code ?? 'sin código'}.`);
    if (exact) {
      const total = Number(response.headers.get('content-range')?.split('/')[1]);
      assert(Array.isArray(data) && Number.isFinite(total) && total === data.length,
        'Lectura incompleta o sin recuento exacto: no se puede verificar el historial.');
    }
    return data;
  }
  const query = (table, params) => `/rest/v1/${table}?${new URLSearchParams(params)}`;
  const readProduct = async () => {
    const rows = await api(query('productos', {
      id_producto: `eq.${productId}`,
      select: 'id_producto,id_productor,id_fase_actual,cantidad_disponible,precio_unitario,unidad_medida,estado_publicacion,fotografias_producto(id_fotografia,url_fotografia)',
    }));
    assert.equal(rows.length, 1, 'No se encontró exactamente un producto accesible.');
    return rows[0];
  };
  const readHistory = () => api(query('historial_fases_producto', {
    id_producto: `eq.${productId}`, select: 'id_historial,id_producto,id_fase_nueva', order: 'id_historial.asc',
  }), { exact: true });

  // La identidad procede del JWT validado por la API, nunca del payload de la RPC.
  const user = await api('/auth/v1/user');
  const profiles = await api(query('usuarios', {
    id_usuario: `eq.${user.id}`, select: 'id_usuario,tipos_usuario(nombre_tipo)',
  }));
  assert.equal(profiles.length, 1, 'Perfil de prueba no disponible.');
  assert.equal(profiles[0].tipos_usuario?.nombre_tipo, 'producer', 'La sesión no es de productor.');
  const phases = await api(query('fases_comercializacion', { select: 'id_fase,nombre_fase' }));
  const findPhase = (name) => {
    const matches = phases.filter((p) => p.nombre_fase?.trim().toLowerCase() === name);
    assert.equal(matches.length, 1, 'Fase no unívoca.');
    return matches[0].id_fase;
  };
  const presale = findPhase('preventa');
  const sale = findPhase('venta directa');
  const before = await readProduct();
  assert.equal(before.id_productor, user.id, 'El producto no pertenece al productor autenticado.');
  assert.equal(before.id_fase_actual, presale, 'El producto ya no está en Preventa. No reintentar una transición previa.');
  assert(['kg', 'lb', 'unidad'].includes(before.unidad_medida), 'La unidad no coincide con el contrato SQL actual.');
  const historyBefore = await readHistory();
  const oldIds = new Set(historyBefore.map((h) => h.id_historial));

  console.log('Precondiciones correctas. Se enviará una única transición sobre el producto de staging indicado.');
  const result = await api('/rest/v1/rpc/agro_pasar_a_venta_directa', {
    method: 'POST',
    body: {
      p_id_producto: productId, p_cantidad: quantity, p_precio: price,
      p_unidad: before.unidad_medida, p_fase_esperada: presale, p_disponible: true,
    },
  });
  assert.equal(result.id_producto, productId);
  assert.equal(result.id_productor, user.id);
  assert.equal(result.fase_anterior, presale);
  assert.equal(result.id_fase_actual, sale);
  assert.equal(result.historial_registrado, true);
  assert.equal(Number(result.cantidad_disponible), quantity);
  assert.equal(Number(result.precio_unitario), price);
  assert.equal(result.unidad_medida, before.unidad_medida);
  assert.equal(result.estado_publicacion, before.estado_publicacion);

  const after = await readProduct();
  assert.equal(after.id_fase_actual, sale);
  assert.equal(Number(after.cantidad_disponible), quantity);
  assert.equal(Number(after.precio_unitario), price);
  assert.equal(after.unidad_medida, before.unidad_medida);
  assert.equal(after.estado_publicacion, before.estado_publicacion);
  const sortedPhotos = (row) => [...row.fotografias_producto].sort((a, b) =>
    a.id_fotografia.localeCompare(b.id_fotografia));
  assert.deepEqual(sortedPhotos(after), sortedPhotos(before));
  const historyAfter = await readHistory();
  assert.equal(historyAfter.length, historyBefore.length + 1);
  assert(historyBefore.every((h) => historyAfter.some((n) => n.id_historial === h.id_historial && n.id_fase_nueva === h.id_fase_nueva)));
  const newRows = historyAfter.filter((h) => !oldIds.has(h.id_historial));
  assert.equal(newRows.length, 1);
  assert.equal(newRows[0].id_fase_nueva, sale);
  console.log('PASS: RPC por API, identidad, fase, cantidad, precio, unidad, visibilidad, fotos y una sola fila nueva de historial.');
}

main().catch((error) => {
  // Una respuesta incierta no autoriza a repetir automáticamente una escritura.
  console.error(error instanceof assert.AssertionError ? 'FAIL: una comprobación de la prueba no se cumplió.' : error.message);
  console.error('Revisar el producto y su historial antes de reintentar; no hay rollback HTTP automático.');
  process.exitCode = 1;
});
