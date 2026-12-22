import '../../admin/data/models/admin_statistics.dart';

const producerMetricLabels = <String, String>{
  'publicados': 'Publicados en el período',
  'activos': 'Publicaciones visibles actuales',
  'productos': 'Publicaciones actuales',
  'agotados': 'Stock disponible agotado',
  'bajos': 'Stock disponible bajo',
  'sin_stock_verificado': 'Inventarios sin verificar',
  'sin_base_umbral': 'Sin base para umbral',
  'sin_actividad': 'Sin actividad registrada en el período',
  'alta_consulta_bajo_stock': 'Tres o más solicitudes y poco stock',
  'solicitudes': 'Solicitudes comerciales recibidas',
  'acuerdos': 'Acuerdos actualmente aceptados',
  'confirmados': 'Pedidos actualmente confirmados',
  'entregados': 'Pedidos actualmente entregados',
  'cancelados': 'Pedidos actualmente cancelados',
  'pedidos_sin_fecha': 'Pedidos sin fecha o zona verificable',
  'pedidos_sin_importe': 'Pedidos sin importe o moneda verificable',
  'valor_confirmado_usd': 'Valor de pedidos comprometidos (USD)',
  'recorridos_realizados': 'Recorridos finalizados en el período',
  'visitas_solicitadas': 'Solicitudes de visita recibidas',
  'visitas_aceptadas': 'Solicitudes de visita actualmente aceptadas',
  'visitas_sin_vinculo': 'Solicitudes sin recorrido vinculado',
};

class ProducerReport {
  ProducerReport.fromMap(Map<String, dynamic> map)
    : owner = map['productor'] as String,
      range = AdminReportRange(
        DateTime.parse(map['inicio']),
        DateTime.parse(map['fin']),
      ),
      threshold = map['umbral'] as int,
      generatedAt = DateTime.parse(map['generado_en']),
      totals = Map.unmodifiable({
        for (final key in producerMetricLabels.keys)
          key: key == 'valor_confirmado_usd'
              ? _number((map['totales'] as Map)[key])
              : _count((map['totales'] as Map)[key]),
      }),
      products = List.unmodifiable(
        _rows(map, 'productos').map(ProducerReportProduct.fromMap),
      ),
      phases = _counts(map, 'fases'),
      days = _counts(map, 'dias'),
      routes = _counts(map, 'rutas'),
      stops = List.unmodifiable(
        _rows(map, 'paradas').map(
          (row) =>
              AdminCount(row['nombre'] as String, _count(row['solicitudes'])),
        ),
      ),
      hours = _counts(map, 'horas'),
      moved = _counts(map, 'movimientos') {
    if (map['version'] != 1 ||
        range.days < 1 ||
        range.days > 366 ||
        threshold < 5 ||
        threshold > 50) {
      throw const FormatException('Reporte incompatible.');
    }
  }

  final String owner;
  final AdminReportRange range;
  final int threshold;
  final DateTime generatedAt;
  final Map<String, num> totals;
  final List<ProducerReportProduct> products;
  final List<AdminCount> phases, days, routes, stops, hours, moved;
  num metric(String key) => totals[key]!;

  List<AdminCount> get requested => [
    for (final p in products)
      if (p.requests > 0) AdminCount(p.name, p.requests),
  ];

  AdminReport export() => AdminReport(
    title: 'Reportes y análisis del productor',
    headers: const [
      'Indicador o producto',
      'Valor o disponible',
      'Reservado',
      'Físico',
      'Unidad / alcance',
    ],
    // Strings: no se suman indicadores de distinta naturaleza ni unidades diferentes.
    rows: [
      for (final entry in totals.entries)
        [
          producerMetricLabels[entry.key]!,
          entry.value.toString(),
          '',
          '',
          entry.key == 'valor_confirmado_usd'
              ? 'USD; no es ganancia neta ni cobro'
              : 'Registros; ver alcance',
        ],
      for (final p in products)
        [
          p.name,
          p.available?.toString() ?? 'Sin verificar',
          p.reserved?.toString() ?? 'Sin verificar',
          p.physical?.toString() ?? 'Sin verificar',
          p.unit,
        ],
    ],
    scope:
        'Período ${range.label}, Ecuador continental. Stock y visibilidad actuales a ${generatedAt.toUtc().toIso8601String()}. '
        'Umbral: $threshold% del saldo de apertura, por producto/unidad. '
        'Pedidos: cohorte por confirmado_en o fecha histórica; estados actuales, no fecha real de entrega. '
        'Acuerdos: creados en el período y aceptados actualmente. Solicitudes no son ventas; visitas aceptadas no son realizadas. '
        'Productos mostrados: ${products.length} de ${metric('productos')} (máximo 50, por solicitudes). Rankings limitados a esta muestra. '
        'Sin datos suficientes para análisis regional, demanda futura, ganancias o cobros. Exportación sin datos de compradores ni coordenadas.',
  );

  static List<AdminCount> _counts(Map<String, dynamic> map, String key) =>
      List.unmodifiable(
        _rows(map, key).map(
          (row) => AdminCount(row['nombre'] as String, _count(row['total'])),
        ),
      );
}

class ProducerReportProduct {
  ProducerReportProduct.fromMap(Map<String, dynamic> row)
    : id = row['id'] as String,
      name = row['nombre'] as String,
      unit = row['unidad'] as String,
      phase = row['fase'] as String? ?? 'Sin fase',
      available = _nullable(row['disponible']),
      reserved = _nullable(row['reservado']),
      physical = _nullable(row['fisico']),
      requests = _count(row['solicitudes']),
      movements = _count(row['movimientos']),
      exhausted = row['agotado'] == true,
      low = row['bajo'] == true,
      inactive = row['sin_actividad'] == true {
    if (physical != null &&
        (available == null ||
            reserved == null ||
            (physical! - available! - reserved!).abs() > .000001)) {
      throw const FormatException('Saldos incompatibles.');
    }
  }
  final String id, name, unit, phase;
  final num? available, reserved, physical;
  final int requests, movements;
  final bool exhausted, low, inactive;
}

num _number(Object? value) {
  if (value is! num || !value.isFinite || value < 0) {
    throw const FormatException('Indicador no verificable.');
  }
  return value;
}

num? _nullable(Object? value) => value == null ? null : _number(value);
int _count(Object? value) {
  final number = _number(value);
  if (number != number.truncateToDouble()) {
    throw const FormatException('Un conteo no admite fracciones.');
  }
  return number.toInt();
}

Iterable<Map<String, dynamic>> _rows(Map<String, dynamic> map, String key) =>
    (map[key] as List).map((row) => Map<String, dynamic>.from(row as Map));
