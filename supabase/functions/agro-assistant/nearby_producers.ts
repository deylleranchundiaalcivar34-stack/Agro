type Zone = {lat: number; lon: number};
export function approximateDistanceKm(a: Zone, b: Zone): number {
  const rad = (value: number) => value * Math.PI / 180;
  const h = Math.sin(rad(b.lat - a.lat) / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lon - a.lon) / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(Math.min(1, Math.max(0, h))));
}
export async function nearbyProducers(zone: Zone, read: (path: string) => Promise<unknown>, owner: string) {
  if (!Number.isFinite(zone.lat) || !Number.isFinite(zone.lon) || Math.abs(zone.lat) > 90 || Math.abs(zone.lon) > 180) throw Error('Zona inválida');
  // Misma precisión opcional del asistente, sin recurrir al GPS de Recorridos.
  const origin = {lat: Math.round(zone.lat * 100) / 100, lon: Math.round(zone.lon * 100) / 100};
  const latitude = 25 / 110.5;
  const longitude = Math.min(180, 25 / (110.5 * Math.max(.001, Math.cos(origin.lat * Math.PI / 180))));
  const query = new URLSearchParams({select: 'id_productor,alias_publico,nombre_lugar,latitud,longitud',
    id_productor: 'neq.' + owner, latitud: 'gte.' + Math.max(-90, origin.lat - latitude),
    and: '(latitud.lte.' + Math.min(90, origin.lat + latitude) + ')', limit: '101', order: 'id_productor.asc'});
  // En el antimeridiano conserva ambos lados sin inventar proximidad.
  if (origin.lon - longitude >= -180 && origin.lon + longitude <= 180) {
    query.set('longitud', 'gte.' + (origin.lon - longitude));
    query.set('and', '(latitud.lte.' + Math.min(90, origin.lat + latitude) + ',longitud.lte.' + (origin.lon + longitude) + ')');
  }
  const rows = await read('ubicaciones_productores_publicas?' + query);
  if (!Array.isArray(rows)) throw Error('Ubicaciones no disponibles');
  const matches = rows.slice(0, 100).filter(row => row && row.id_productor !== owner &&
    typeof row.id_productor === 'string' && /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(row.id_productor) &&
    typeof row.alias_publico === 'string' && Number.isFinite(row.latitud) && Number.isFinite(row.longitud) &&
    Math.abs(row.latitud) <= 90 && Math.abs(row.longitud) <= 180).map(row => ({
      id: row.id_productor as string, name: row.alias_publico.slice(0, 120),
      place: typeof row.nombre_lugar === 'string' ? row.nombre_lugar.slice(0, 120) : null,
      distanceKm: Math.round(approximateDistanceKm(origin, {lat: row.latitud, lon: row.longitud}) * 10) / 10,
      inside: approximateDistanceKm(origin, {lat: row.latitud, lon: row.longitud}) <= 25,
    })).filter(row => row.inside).sort((a, b) => a.distanceKm - b.distanceKm || a.id.localeCompare(b.id));
  return {producers: [...new Map(matches.map(row => [row.id, row])).values()].slice(0, 8), partial: rows.length > 100 || matches.length > 8};
}
