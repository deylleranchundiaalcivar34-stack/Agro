import test from 'node:test';
import assert from 'node:assert/strict';
import {accountQueries, nextScheduledDeparture} from '../supabase/functions/agro-assistant/account_queries.ts';
const owner = '00000000-0000-0000-0000-000000000001';
const product = '00000000-0000-0000-0000-000000000002';
test('pedidos usan participación autorizada y excluyen identificadores y conversaciones', async () => {
  for (const [role, question, participation] of [['buyer', 'Mis pedidos', 'compra'], ['producer', 'Mis ventas y pedidos', 'venta']]) {
    const result = await accountQueries(question, role, owner, async (path, body) => {
      assert.equal(path, 'rpc/agro_listar_mis_pedidos'); assert.equal(body.p_participacion, participation);
      return {pedidos: [{id: owner, conversacion: product, estado: 'confirmado', total: 20, lineas: [{producto: product, nombre: 'Tomates', cantidad: 2}]}]};
    });
    assert.equal(result.context.orders.orders[0].state, 'confirmado');
    assert.ok(!JSON.stringify(result.context).includes(owner) && !JSON.stringify(result.context).includes(product));
    assert.deepEqual(result.sections, ['orders']);
  }
});
test('comprador jamás consulta ventas externas o programaciones privadas', async () => {
  const result = await accountQueries('Mis ventas externas y recorridos', 'buyer', owner, async () => assert.fail('Lectura privada'));
  assert.equal(result.context.externalSales, 'No autorizado para este rol');
  assert.ok(!result.sections.includes('inventory') && !result.sections.includes('journeys'));
});
test('ventas externas solo consultan productos propios y proyectan movimientos acotados', async () => {
  const result = await accountQueries('Mis ventas externas registradas', 'producer', owner, async (path, body) => {
    if (path.startsWith('productos?')) { assert.equal(new URL('https://local/' + path).searchParams.get('id_productor'), 'eq.' + owner); return [{id_producto: product, nombre_producto: 'Tomates'}]; }
    assert.equal(path, 'rpc/agro_listar_movimientos_inventario_v2'); assert.equal(body.p_producto, product);
    return {movimientos: [{tipo: 'venta_externa', cantidad: 2, importe: 6, observacion: 'privado', id_movimiento: product}]};
  });
  assert.equal(result.context.externalSales[0].movements[0].amount, 6);
  assert.ok(!JSON.stringify(result.context).includes('privado') && !JSON.stringify(result.context).includes(product));
});
test('próximas salidas solo incluyen programaciones activas futuras y errores no se convierten en cero', async () => {
  const result = await accountQueries('Mi próxima salida y visitas', 'producer', owner, async path => {
    assert.ok(!path.startsWith('rpc/'), 'El asistente no materializa ejecuciones');
    if (path.startsWith('recorrido_programaciones?')) {
      const query = new URL('https://local/' + path).searchParams;
      assert.equal(query.get('id_productor'), 'eq.' + owner);
      assert.equal(query.get('estado'), 'eq.activa');
      return [{estado: 'activa', tipo: 'unico', fecha_inicio: '2099-01-01', hora_salida: '08:00:00', plan: 'Ruta comercial'}, {estado: 'cancelada', tipo: 'unico', fecha_inicio: '2099-01-01', hora_salida: '07:00:00'}];
    }
    return [];
  });
  assert.equal(result.context.scheduledDepartures.length, 1);
  assert.equal(result.context.scheduledDepartures[0].title, 'Ruta comercial');
  const unavailable = await accountQueries('Mis pedidos', 'buyer', owner, async () => {throw Error('RLS');});
  assert.equal(unavailable.context.orders, 'No disponible');
});

test('salidas respetan hora continental, días ISO, vencimiento y límite de recurrencia', () => {
  const now = Date.parse('2026-12-17T02:00:00Z'); // Miércoles 21:00 en Ecuador.
  const row = {estado: 'activa', tipo: 'semanal', fecha_inicio: '2026-12-01', dias: [3], hora_salida: '20:00:00'};
  assert.equal(nextScheduledDeparture(row, now), '2026-12-24T01:00:00.000Z');
  assert.equal(nextScheduledDeparture({...row, fecha_fin: '2026-12-20'}, now), null);
  assert.equal(nextScheduledDeparture({...row, tipo: 'unico'}, now), null);
  assert.equal(nextScheduledDeparture({...row, estado: 'pausada'}, now), null);
  assert.equal(nextScheduledDeparture({...row, dias: [7]}, now), '2026-12-21T01:00:00.000Z');
});

test('conserva importes decimales del contrato real y limita la lectura en origen', async () => {
  const result = await accountQueries('Mis ventas externas', 'producer', owner, async (path, body) => {
    if (path.startsWith('productos?')) return [{id_producto: product, nombre_producto: 'Tomates'}];
    assert.equal(body.p_limite, 5);
    return {movimientos: [{tipo: 'venta_externa', cantidad: 2, importe: '12345678.90'},
      {tipo: 'correccion_venta_externa', cantidad: 1, importe: '0.00'},
      {tipo: 'venta_externa', cantidad: 1, importe: 'dato inválido'}]};
  });
  assert.deepEqual(result.context.externalSales[0].movements.map(row => row.amount), ['12345678.90', '0.00', null]);
});
