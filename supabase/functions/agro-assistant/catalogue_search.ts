import {nearbyProducers} from './nearby_producers.ts';
type Read = (path: string, body?: object) => Promise<unknown>;
type Role = 'producer' | 'buyer';
type Plan = {
  scope: 'own' | 'public'; nearby: boolean; terms: string[][]; unit?: string; phase?: string;
  budget?: number; budgetUnit?: string; exclusiveBudget: boolean; quantity?: number; quantityUnit?: string; maxUnitPrice?: number; cheapest: boolean;
};
const limit = 8;
const uuid = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(value);
const fold = (text: string) => text.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const singular = (word: string) => word.length > 3 && word.endsWith('s') ? word.slice(0, -1) : word;
// Equivalencias regionales explícitas; no se equiparan productos o fases diferentes.
const synonyms = [
  ['aguacate', 'aguacates', 'palta', 'paltas'], ['fresa', 'fresas', 'frutilla', 'frutillas'],
  ['papa', 'papas', 'patata', 'patatas'], ['yuca', 'yucas', 'mandioca'],
  ['frijol', 'frijoles', 'frejol', 'fréjol', 'frejoles'],
  ['banana', 'bananas', 'guineo', 'guineos'], ['platano', 'plátano', 'platanos', 'plátanos'],
  ['maiz', 'maíz'], ['pina', 'piña', 'pinas', 'piñas'], ['limon', 'limón', 'limones'],
  ['tomate', 'tomates'], ['arbol', 'árbol'], ['nuez', 'nueces'],
  ['rinon', 'riñon', 'riñón', 'riñones'],
];
const ignored = new Set(fold('que cual cuales cuanto cuanta cuantos cuantas quiero busco busca buscar buscame encontrar encuentra muestra muestrame dame necesito comprar compro compra compras producto productos hay tiene tienes tienen tengo tenemos vende venden vender disponible disponibles disponibilidad precio precios por de del la el las los un una unos unas con sin y o en para mi mis yo me al a se es son esta estan publicado publicados catalogo favor porfavor solo ahora tambien mejor mas barato baratos barata baratas economico economicos maximo maxima hasta menos presupuesto dolar dolares usd categoria categorias tipo unidad unidades kg kilo kilos kilogramo kilogramos libra libras lb ver recomienda recomiendame recomendar puedes puede venderme conseguir cual seria opciones opcion entre no mayor menor total gastar cotizar alrededor aproximado cerca cercano cercanos cercana cercanas alrededor proximidad ubicacion zona aqui actual vendan cada esos esas estos estas anteriores anterior registrado registrados propia propias propio propios inventario stock publicacion publicaciones productor productores otro otros ajeno ajenos fase fases comercial comerciales').split(' ').map(singular));
const units = /\b(kg|kilos?|kilogramos?|lb|libras?|unidades?)\b/;
const unitCode = (word: string) => /^(kg|kilo)/.test(word) ? 'kg' : /^(lb|libra)/.test(word) ? 'lb' : 'unidad';
const number = (value: string) => Number(value.replace(',', '.'));

function parse(question: string, role: Role): Plan | null {
  const text = fold(question);
  const nearby = /\b(cerca|cercanos?|cercanas?|proximidad|alrededor)\b/.test(text);
  const commercial = nearby || /\b(productos?|publicaciones?|inventario|stock|compr\w*|busc\w*|precio\w*|catalogo|presupuesto|vende\w*|preventa|venta directa|canales alternativos|aprovechamiento organico|frutas?|hortalizas?|verduras?|tuberculos?|cereales?|legumbres?|lacteos?)\b/.test(text);
  if (!commercial && /\b(visitas?|recorridos?|paradas?|clima|lluvia|pedidos?|notificaciones?)\b/.test(text)) return null;
  if (!commercial && !/\b(hay|quiero|necesito|tienes|consigo)\b/.test(text) &&
      !synonyms.some(group => group.some(term => new RegExp('\\b' + fold(term) + '\\b').test(text)))) return null;
  const own = !nearby && role === 'producer' && /\b(mis|tengo|tenemos|mi inventario|mi stock|mis publicaciones)\b/.test(text);
  const unitMatch = text.match(units);
  const phase = /aprovechamiento organico/.test(text) ? 'Aprovechamiento orgánico'
    : /\bpre\s?venta\b/.test(text) ? 'Preventa' : /venta directa/.test(text) ? 'Venta directa'
    : /canales alternativos/.test(text) ? 'Canales alternativos' : undefined;
  const quantityMatch = text.match(/\b(\d+(?:[.,]\d+)?)\s*(kg|kilos?|kilogramos?|lb|libras?|unidades?)\b/);
  const quantity = quantityMatch ? number(quantityMatch[1]) : undefined;
  let money = text.match(/(?:presupuesto(?:\s+total)?(?:\s+de)?|hasta|maximo|no mas de|menos de)\s*\$?\s*(\d+(?:[.,]\d{1,2})?)(?![\d.,])/);
  // "Hasta 5 kg" expresa cantidad, no dinero.
  if (money && units.test(text.slice(money.index! + money[0].length).trimStart().split(/\s/)[0]) && !money[0].includes('$') && !money[0].includes('presupuesto')) money = null;
  money ??= text.match(/\$\s*(\d+(?:[.,]\d{1,2})?)(?![\d.,])|\b(\d+(?:[.,]\d{1,2})?)\s*(?:dolares|usd)\b/);
  const amount = money ? number(money[1] ?? money[2]) : undefined;
  const budget = amount != null && Number.isFinite(amount) && amount >= 0 ? amount : undefined;
  const perUnit = money ? text.slice(money.index! + money[0].length).match(/^\s*(?:dolares|usd)?\s*(?:por|\/|el|la)\s*(?:cada\s+)?(kg|kilos?|kilogramos?|lb|libras?|unidades?)\b/) : null;
  let maxUnitPrice = budget != null && Number.isFinite(budget) && budget >= 0
    ? perUnit ? budget : quantity && quantity > 0 ? budget / quantity : undefined : undefined;
  let cleaned = text.replace(/aprovechamiento organico|pre\s?venta|venta directa|canales alternativos/g, ' ').replace(/\b(reales?|recomendaciones?|sus|su)\b/g, ' ');
  if (own) cleaned = cleaned.replace(/\b(fisico|fisica|reservado|reservada|reservados|reservadas|vendible|vendibles|cantidad|cantidades|saldo|saldos|libre|exacto|exactas|exactos)\b/g, ' ');
  if (money) cleaned = cleaned.replace(money[0], ' ');
  if (quantityMatch) cleaned = cleaned.replace(quantityMatch[0], ' ');
  const terms = cleaned.split(/\s+[yo]\s+|[,;](?!\d)/).map(group =>
    [...new Set((group.match(/[a-z0-9]+/g) ?? []).filter(word => !ignored.has(singular(word))))]).filter(group => group.length);
  if (terms.length > 1 && !perUnit) maxUnitPrice = undefined;
  return {scope: own ? 'own' : 'public', nearby, terms, phase,
    unit: perUnit ? unitCode(perUnit[1]) : unitMatch ? unitCode(unitMatch[1]) : undefined,
    budget, budgetUnit: perUnit ? unitCode(perUnit[1]) : undefined, exclusiveBudget: money?.[0].includes('menos de') ?? false,
    quantity, quantityUnit: quantityMatch ? unitCode(quantityMatch[2]) : undefined,
    maxUnitPrice, cheapest: /\b(barat\w*|economic\w*|menor precio|mas barato)\b/.test(text)};
}

export function commercialSearchPlan(question: string, role: Role, history: {role: string; text: string}[] = []): Plan | null {
  let base: Plan | null = null;
  for (const message of [...history.filter(message => message.role === 'user').slice(-8).map(message => message.text), question]) {
    const text = fold(message);
    const followup = /^(?:\W*)(y\b|solo\b|ahora\b|mejor\b|hasta\b|con\b|por\b|en\b|de esos\b)/.test(text);
    const current = parse(message, role) ?? (base && followup && /[\d$]|\b(kg|kilos?|lb|libras?|unidades?)\b/.test(text) ? parse('busca productos ' + message, role) : null);
    if (!current || !base || !followup) { base = current; continue; }
    const merged: Plan = {...base, ...current, terms: current.terms.length ? current.terms : base.terms,
      nearby: current.nearby || base.nearby, scope: /\b(mis|tengo|tenemos|comprar|venden|otros|ajenos)\b/.test(text) ? current.scope : base.scope, phase: current.phase ?? base.phase, unit: current.unit ?? base.unit,
      budget: current.budget ?? base.budget, budgetUnit: current.budget != null ? current.budgetUnit : base.budgetUnit,
      exclusiveBudget: current.budget != null ? current.exclusiveBudget : base.exclusiveBudget,
      quantity: current.quantity ?? base.quantity, quantityUnit: current.quantityUnit ?? base.quantityUnit,
      cheapest: current.cheapest || base.cheapest};
    merged.maxUnitPrice = merged.budgetUnit ? merged.budgetUnit === merged.unit ? merged.budget : undefined
      : merged.quantity && merged.quantity > 0 && merged.quantityUnit === merged.unit && merged.budget != null ? merged.budget / merged.quantity : undefined;
    if (merged.terms.length > 1 && !merged.budgetUnit) merged.maxUnitPrice = undefined;
    if (merged.nearby) merged.scope = 'public';
    base = merged;
  }
  return base;
}

function variants(word: string): string[] {
  const group = synonyms.find(group => group.some(value => singular(fold(value)) === singular(word)));
  if (group) return group;
  const base = singular(word);
  const values = [base];
  for (let i = 0; i < base.length; i++) {
    const accented = ({a: 'á', e: 'é', i: 'í', o: 'ó', u: 'ú', n: 'ñ'} as Record<string, string>)[base[i]];
    if (accented) values.push(base.slice(0, i) + accented + base.slice(i + 1));
  }
  return values.slice(0, 7);
}

export async function searchCommercialCatalogue(plan: Plan, read: Read, owner: string, zone?: {lat: number; lon: number} | null) {
  const metadata = {scope: plan.scope, limit, budget: plan.budget ?? null, requestedQuantity: plan.quantity ?? null,
    requestedUnit: plan.unit ?? null, requestedQuantityUnit: plan.quantityUnit ?? null,
    budgetUnit: plan.budgetUnit ?? null, requestedPhase: plan.phase ?? null,
    maxUnitPrice: plan.maxUnitPrice ?? null, availability: 'No verificada; una publicación o cantidad física no confirma saldo vendible.'};
  if (plan.scope === 'public' && plan.phase === 'Aprovechamiento orgánico') {
    return {...metadata, products: [], navigation: {own: plan.scope === 'own', products: []}, needsClarification: 'Aprovechamiento orgánico no es una fase de compra.'};
  }
  let nearby: Awaited<ReturnType<typeof nearbyProducers>> | null = null;
  if (plan.nearby) {
    if (!zone) return {...metadata, products: [], navigation: {own: false, products: []}, needsClarification: 'Activa opcionalmente Usar mi zona aproximada para buscar ubicaciones comerciales cercanas; no se ha usado GPS de recorridos.'};
    nearby = await nearbyProducers(zone, path => read(path), owner);
    if (!nearby.producers.length) return {...metadata, products: [], navigation: {own: false, products: []}, nearby: {radiusKm: 25, partial: nearby.partial}, needsClarification: 'No se encontraron ubicaciones comerciales públicas en los resultados consultados dentro de unos 25 km.'};
  }
  const categories = await read('categorias_agricolas?select=id_categoria,nombre_categoria&order=nombre_categoria.asc&limit=200');
  if (!Array.isArray(categories)) throw new Error('Referencia no disponible');
  const allWords = new Set(plan.terms.flat().map(singular));
  const categoryWords = new Set<string>();
  const categoryIds: number[] = [];
  for (const category of categories) {
    if (!category || !Number.isSafeInteger(category.id_categoria) || typeof category.nombre_categoria !== 'string') continue;
    const words = (fold(category.nombre_categoria).match(/[a-z]+/g) ?? []).map(singular).filter(word => !ignored.has(word));
    if (words.length && words.every(word => allWords.has(word))) {
      categoryIds.push(category.id_categoria); words.forEach(word => categoryWords.add(word));
    }
  }
  const groups = plan.terms.map(group => group.filter(word => !categoryWords.has(singular(word)))).filter(group => group.length);
  if (new Set(groups.flat()).size > 6) {
    return {...metadata, products: [], navigation: {own: plan.scope === 'own', products: []}, needsClarification: 'Indica el producto o categoría y sus filtros de compra de forma más breve.'};
  }
  const query = new URLSearchParams({
    select: 'id_producto,id_productor,id_fase_actual,estado_publicacion,nombre_producto,precio_unitario,unidad_medida,categoria:categorias_agricolas(nombre_categoria),fase:fases_comercializacion!inner(nombre_fase)' +
      (plan.scope === 'own' ? ',cantidad_disponible' : ''),
    order: plan.cheapest && plan.unit ? 'precio_unitario.asc,created_at.desc,id_producto.asc' : 'created_at.desc,id_producto.asc',
    limit: String(limit + 1),
  });
  if (plan.scope === 'own') query.set('id_productor', 'eq.' + owner);
  else {
    query.set('estado_publicacion', 'eq.true');
    query.set('id_productor', 'neq.' + owner);
  }
  query.set('fase.nombre_fase', plan.phase ? 'eq.' + plan.phase : 'in.("Preventa","Venta directa","Canales alternativos"' + (plan.scope === 'own' ? ',"Aprovechamiento orgánico"' : '') + ')');
  if (categoryIds.length) query.set('id_categoria', 'in.(' + categoryIds.join(',') + ')');
  if (nearby) query.set('id_productor', 'in.(' + nearby.producers.map(producer => producer.id).join(',') + ')');
  if (plan.unit) query.set('unidad_medida', 'eq.' + plan.unit);
  if (plan.maxUnitPrice != null) query.set('precio_unitario', (plan.exclusiveBudget ? 'lt.' : 'lte.') + plan.maxUnitPrice.toFixed(6));
  if (groups.length) {
    // Mismo escape literal del catálogo; ningún nombre de columna viene del usuario.
    const literal = (value: string) => value.replace(/\\/g, '\\\\').replace(/[%_]/g, '\\$&').replace(/"/g, '\\"');
    query.set('or', '(' + groups.map(group => 'and(' + group.map(word =>
      'or(' + variants(word).map(value => 'nombre_producto.ilike."%' + literal(value) + '%"').join(',') + ')').join(',') + ')').join(',') + ')');
  }
  let rows = await read('productos?' + query);
  if (!Array.isArray(rows)) throw new Error('Catálogo no disponible');
  if (nearby) rows = rows.filter(row => nearby!.producers.some(producer => producer.id === row.id_productor))
    .sort((a, b) => nearby!.producers.find(p => p.id === a.id_productor)!.distanceKm - nearby!.producers.find(p => p.id === b.id_productor)!.distanceKm);
  const text = (value: unknown) => typeof value === 'string' ? value.slice(0, 120) : null;
  const candidates = rows.slice(0, limit).filter(row => uuid(row.id_producto) && uuid(row.id_productor) &&
    (plan.scope === 'own' ? row.id_productor === owner : row.estado_publicacion === true));
  const producers = new Map<string, {id: string; name: string | null; place: string | null}>();
  if (nearby) for (const producer of nearby.producers) producers.set(producer.id, producer);
  if (candidates.length && !nearby) {
    try {
      const ids = [...new Set(candidates.map(row => row.id_productor))];
      const locations = await read('ubicaciones_productores_publicas?' + new URLSearchParams({
        select: 'id_productor,alias_publico,nombre_lugar', id_productor: 'in.(' + ids.join(',') + ')', limit: String(limit),
      }));
      if (Array.isArray(locations)) for (const location of locations) {
        if (location && ids.includes(location.id_productor) && typeof location.alias_publico === 'string')
          producers.set(location.id_productor, {id: location.id_productor, name: text(location.alias_publico), place: text(location.nombre_lugar)});
      }
    } catch { /* No habilita perfiles sin confirmar su publicación pública. */ }
  }
  const clarification = plan.quantityUnit && plan.unit && plan.quantityUnit !== plan.unit
    ? 'La cantidad y el precio usan unidades distintas; no se ha calculado un total ni convertido unidades.'
    : plan.budget != null && plan.maxUnitPrice == null
    ? 'Falta una cantidad y unidad inequívocas para aplicar ese presupuesto; no se ha filtrado por precio ni confirmado que alcance.'
    : plan.cheapest && !plan.unit ? 'Indica la unidad para comparar precios; estos resultados no son un ranking global de los más baratos.' : null;
  const products = rows.slice(0, limit).map(row => ({
    ...(nearby ? {distanceKm: nearby.producers.find(producer => producer.id === row.id_productor)?.distanceKm, producerName: producers.get(row.id_productor)?.name} : {}),
    name: text(row.nombre_producto), price: typeof row.precio_unitario === 'number' && Number.isFinite(row.precio_unitario) && row.precio_unitario >= 0 ? row.precio_unitario : null,
    unit: ['kg', 'lb', 'unidad'].includes(row.unidad_medida) ? row.unidad_medida : null,
    category: text(row.categoria?.nombre_categoria), phase: text(row.fase?.nombre_fase),
    ...(plan.scope === 'own' ? {announcedQuantity: typeof row.cantidad_disponible === 'number' && Number.isFinite(row.cantidad_disponible) ? row.cantidad_disponible : null, publication: row.estado_publicacion === true} : {}),
  }));
  if (plan.scope === 'own' && candidates.length) {
    try {
      const summaries = await read('rpc/agro_resumir_mis_publicaciones', {p_productos: candidates.map(row => row.id_producto)});
      if (Array.isArray(summaries)) for (const summary of summaries) {
        const index = rows.slice(0, limit).findIndex(row => row.id_producto === summary?.id_producto &&
          row.id_productor === owner && summary.id_productor === owner && Number.isSafeInteger(row.id_fase_actual) && row.id_fase_actual === summary.id_fase_actual && row.unidad_medida === summary.unidad_medida);
        if (index < 0) continue;
        const valid = (value: unknown): value is number => typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 99999999.99;
        const free = summary.disponible, reserved = summary.reservado;
        Object.assign(products[index], {stock: {
          sellable: valid(free) ? free : null,
          reserved: valid(reserved) ? reserved : null,
          physical: valid(free) && valid(reserved) && free + reserved <= 99999999.99 ? Math.round((free + reserved) * 100) / 100 : null,
          unit: summary.unidad_medida,
        }});
      }
    } catch { /* Nunca sustituye un saldo no verificado por cantidad_disponible. */ }
  }
  const navigation = {own: plan.scope === 'own', products: candidates.map(row => {
    const product = products[rows.slice(0, limit).indexOf(row)];
    return {id: row.id_producto, producerId: row.id_productor, published: row.estado_publicacion === true,
      ...(nearby ? {distanceKm: nearby.producers.find(producer => producer.id === row.id_productor)?.distanceKm} : {}),
      name: product.name, price: product.price, unit: product.unit, category: product.category, phase: product.phase,
      producer: producers.get(row.id_productor) ?? null};
  })};
  return {...metadata, ...(nearby ? {nearby: {radiusKm: 25, partial: nearby.partial, distance: 'Aproximada en línea recta entre zonas comerciales públicas y zona opcional; no es distancia por carretera ni GPS en vivo.'}} : {}), hasMore: rows.length > limit, products, navigation, ...(clarification ? {needsClarification: clarification} : {})};
}
