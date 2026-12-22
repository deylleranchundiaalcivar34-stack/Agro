import 'package:proyecto_agro/features/producer_reports/data/producer_report.dart';

const reportOwner = '00000000-0000-0000-0000-000000000001';
const otherReportOwner = '00000000-0000-0000-0000-000000000002';
Map<String, dynamic> reportFixture({
  String start = '2026-12-01',
  String end = '2026-12-07',
  int threshold = 20,
  bool empty = false,
}) => {
  'version': 1,
  'productor': reportOwner,
  'inicio': start,
  'fin': end,
  'umbral': threshold,
  'generado_en': '2026-12-08T05:00:00Z',
  'totales': <String, dynamic>{
    for (final key in producerMetricLabels.keys) key: 0,
    if (!empty) ...{
      'productos': 2,
      'activos': 2,
      'solicitudes': 5,
      'acuerdos': 1,
      'confirmados': 1,
      'entregados': 1,
      'valor_confirmado_usd': 12.50,
      'sin_stock_verificado': 1,
    },
  },
  'productos': empty
      ? []
      : [
          {
            'id': 'p1',
            'nombre': 'Mora',
            'unidad': 'kg',
            'fase': 'venta directa',
            'disponible': 2.5,
            'reservado': 1.5,
            'fisico': 4,
            'solicitudes': 5,
            'movimientos': 3,
            'agotado': false,
            'bajo': false,
            'sin_actividad': false,
          },
          {
            'id': 'p2',
            'nombre': 'Papa',
            'unidad': 'lb',
            'fase': 'preventa',
            'disponible': null,
            'reservado': null,
            'fisico': null,
            'solicitudes': 0,
            'movimientos': 0,
            'agotado': false,
            'bajo': false,
            'sin_actividad': true,
          },
        ],
  'dias': empty
      ? []
      : [
          {'nombre': '2026-12-02', 'total': 5},
        ],
  'fases': empty
      ? []
      : [
          {'nombre': 'venta directa', 'total': 1},
        ],
  'movimientos': empty
      ? []
      : [
          {'nombre': 'Mora', 'total': 3},
        ],
  'rutas': [],
  'paradas': [],
  'horas': [],
};
