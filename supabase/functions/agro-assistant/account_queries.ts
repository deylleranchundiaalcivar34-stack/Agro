type Read = (path: string, body?: object) => Promise<any>;
const text = (value: unknown) => typeof value === 'string' ? value.slice(0, 120) : null;
const amount = (value: unknown) => typeof value === 'number' && Number.isFinite(value) && value >= 0 ? value : null;
// El historial devuelve importes como texto decimal para conservar su precisión.
const money = (value: unknown) => typeof value === 'string' && /^\d{1,16}(?:\.\d{1,2})?$/.test(value) ? value : amount(value);
const uuid = (value: unknown) => typeof value === 'string' && /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(value);
export async function accountQueries(question: string, role: string, owner: string, read: Read) {
  const context: Record<string, unknown> = {};
  const sections: string[] = [];
  const q = question.toLowerCase();
  const external = /ventas? externas?|ventas? registradas?/.test(q);
  if (/pedido|compras/.test(q) || (/mis ventas/.test(q) && !external)) {
    try {
      const participation = role === 'producer' && /venta/.test(q) ? 'venta' : 'compra';
      const page = await read('rpc/agro_listar_mis_pedidos', {p_participacion: participation, p_estado: 'todos', p_busqueda: ''});
      context.orders = {participation, partial: true, orders: page.pedidos.slice(0, 8).map((order: any) => ({
        state: text(order.estado), date: text(order.fecha), total: amount(order.total), currency: text(order.moneda),
        lines: (Array.isArray(order.lineas) ? order.lineas : []).slice(0, 5).map((line: any) => ({name: text(line.nombre), quantity: amount(line.cantidad), unit: text(line.unidad)})),
      }))};
      sections.push('orders');
    } catch { context.orders = 'No disponible'; }
  }
  if (/visita|solicitud/.test(q)) sections.push('visits');
  if (/recorrido|salida/.test(q) && role === 'producer') {
    sections.push('journeys');
    try {
      const schedules = await read('rpc/rec03_listar_programaciones', {});
      context.scheduledDepartures = schedules.filter((row: any) => row.estado === 'activa' &&
        Number.isFinite(Date.parse(row.proxima_salida)) && Date.parse(row.proxima_salida) >= Date.now())
        .sort((a: any, b: any) => Date.parse(a.proxima_salida) - Date.parse(b.proxima_salida)).slice(0, 5)
        .map((row: any) => ({title: text(row.plan?.titulo), departure: text(row.proxima_salida), state: text(row.estado)}));
    } catch { context.scheduledDepartures = 'No disponible'; }
    try {
      const rows = await read('recorridos?' + new URLSearchParams({select: 'titulo,estado,salida_at', id_productor: 'eq.' + owner,
        salida_at: 'gte.' + new Date().toISOString(), order: 'salida_at.asc', limit: '1'}));
      context.nextSavedDeparture = rows.map((row: any) => ({title: text(row.titulo), state: text(row.estado), departure: text(row.salida_at)}));
    } catch { context.nextSavedDeparture = 'No disponible'; }
  }
  if (external) {
    if (role !== 'producer') context.externalSales = 'No autorizado para este rol';
    else try {
      sections.push('inventory');
      const products = await read('productos?' + new URLSearchParams({select: 'id_producto,nombre_producto', id_productor: 'eq.' + owner, order: 'created_at.desc', limit: '3'}));
      context.externalSales = await Promise.all(products.filter((p: any) => uuid(p.id_producto)).map(async (product: any) => {
        try {
          const page = await read('rpc/agro_listar_movimientos_inventario_v2', {p_producto: product.id_producto,
            p_tipos: ['venta_externa', 'correccion_venta_externa'], p_limite: 5});
          return {product: text(product.nombre_producto), partial: true, movements: page.movimientos.slice(0, 5).map((m: any) => ({
            type: text(m.tipo), quantity: amount(m.cantidad), unit: text(m.unidad_medida), date: text(m.fecha_efectiva ?? m.registrado_en), amount: money(m.importe),
          }))};
        } catch { return {product: text(product.nombre_producto), unavailable: true}; }
      }));
    } catch { context.externalSales = 'No disponible'; }
  }
  return {context, sections};
}
