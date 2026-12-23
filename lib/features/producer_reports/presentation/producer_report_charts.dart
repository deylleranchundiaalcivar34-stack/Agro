import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/agro_expansion_tile.dart';
import '../../admin/data/models/admin_statistics.dart';
import '../../admin/presentation/widgets/admin_statistics_chart.dart';

/// Comparación de conteos; uno o dos resultados se leen sin una gráfica.
class ProducerReportComparison extends StatefulWidget {
  const ProducerReportComparison({
    super.key,
    required this.title,
    required this.values,
    required this.unit,
    required this.description,
  });
  final String title, unit, description;
  final List<AdminCount> values;

  @override
  State<ProducerReportComparison> createState() =>
      _ProducerReportComparisonState();
}

class _ProducerReportComparisonState extends State<ProducerReportComparison> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final values = widget.values.where((v) => v.total > 0).toList();
    final maximum = values.fold<int>(1, (n, v) => math.max(n, v.total));
    return AdminChartCard(
      title: widget.title,
      children: [
        Text(widget.description, style: Theme.of(context).textTheme.bodySmall),
        if (values.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('Sin registros para mostrar.'),
          ),
        for (final value in _expanded ? values : values.take(5))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              label: '${value.label}: ${value.total} ${widget.unit}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(value.label)),
                      const SizedBox(width: 8),
                      Text(
                        '${value.total}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ],
                  ),
                  if (values.length > 2) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: ColoredBox(
                        color: AppColors.surfaceVariant,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: value.total / maximum,
                            child: const SizedBox(
                              height: 8,
                              child: ColoredBox(color: AppColors.primary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (values.length > 5)
          TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(
              _expanded ? 'Ver menos' : 'Ver todos (${values.length})',
            ),
          ),
      ],
    );
  }
}

/// Distribución de publicaciones; el color siempre tiene etiqueta y conteo.
class ProducerReportPhases extends StatelessWidget {
  const ProducerReportPhases({super.key, required this.values});
  final List<AdminCount> values;
  static const colors = [
    AppColors.primary,
    AppColors.info,
    AppColors.secondary,
    AppColors.warningText,
  ];

  @override
  Widget build(BuildContext context) {
    final nonzero = values.where((v) => v.total > 0).toList();
    return AdminChartCard(
      title: 'Publicaciones por fase',
      children: [
        Text(
          'Distribución actual',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (nonzero.isEmpty) const Text('Sin publicaciones registradas.'),
        if (nonzero.length > 2) ...[
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Row(
                children: [
                  for (var i = 0; i < nonzero.length; i++)
                    Expanded(
                      flex: nonzero[i].total,
                      child: ColoredBox(
                        color: colors[i % colors.length],
                        child: const SizedBox(height: 18),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        for (var i = 0; i < nonzero.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.circle,
                    size: 10,
                    color: colors[i % colors.length],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(nonzero[i].label)),
                const SizedBox(width: 8),
                Text('${nonzero[i].total}'),
              ],
            ),
          ),
      ],
    );
  }
}

/// Dibuja solo días registrados, en su fecha real; no interpola días ausentes.
class ProducerReportTimeline extends StatelessWidget {
  const ProducerReportTimeline({
    super.key,
    required this.values,
    required this.range,
  });
  final List<AdminCount> values;
  final AdminReportRange range;

  @override
  Widget build(BuildContext context) {
    final parsed = [for (final value in values) DateTime.tryParse(value.label)];
    final dates = [
      for (final date in parsed)
        date == null ? null : DateTime.utc(date.year, date.month, date.day),
    ];
    if (values.length < 3 ||
        values.every((value) => value.total == 0) ||
        dates.toSet().length < 3 ||
        dates.any(
          (date) =>
              date == null ||
              date.isBefore(range.start) ||
              date.isAfter(range.end),
        )) {
      return ProducerReportComparison(
        title: 'Solicitudes por día',
        values: values,
        unit: 'solicitudes',
        description: 'Días con solicitudes registradas · Ecuador continental',
      );
    }
    final points = [
      for (var i = 0; i < values.length; i++) (dates[i]!, values[i].total),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final maximum = points.fold<int>(1, (n, p) => math.max(n, p.$2));
    return AdminChartCard(
      title: 'Solicitudes por día',
      children: [
        Text(
          'Días con registros · Ecuador continental',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Text(
          'Máximo diario: $maximum solicitudes',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: SizedBox(
            height: 120,
            width: double.infinity,
            child: CustomPaint(
              painter: _RequestsPainter(points, range, maximum),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text(
              AdminReportRange.isoDate(range.start),
              style: Theme.of(context).textTheme.labelSmall,
            ),
            Text(
              AdminReportRange.isoDate(range.end),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        AgroExpansionTile(
          key: PageStorageKey(('request-days', range.label)),
          title: const Text('Ver cifras por día'),
          children: [
            for (final point in points)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(AdminReportRange.isoDate(point.$1)),
                subtitle: Text('${point.$2} solicitudes'),
              ),
          ],
        ),
      ],
    );
  }
}

class _RequestsPainter extends CustomPainter {
  _RequestsPainter(this.points, this.range, this.maximum);
  final List<(DateTime, int)> points;
  final AdminReportRange range;
  final int maximum;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = AppColors.divider
      ..strokeWidth = 1;
    final ink = Paint()
      ..color = AppColors.info
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const pad = 5.0;
    final width = math.max(0.0, size.width - pad * 2);
    final height = math.max(0.0, size.height - pad * 2);
    for (final fraction in [0.0, .5, 1.0]) {
      final y = pad + height * fraction;
      canvas.drawLine(Offset(pad, y), Offset(pad + width, y), line);
    }
    Offset? previous;
    DateTime? previousDay;
    for (final point in points) {
      final x =
          pad +
          width *
              (point.$1.difference(range.start).inDays /
                      math.max(1, range.days - 1))
                  .clamp(0, 1);
      final y = pad + height * (1 - point.$2 / maximum);
      final position = Offset(x, y);
      if (previous != null && point.$1.difference(previousDay!).inDays == 1) {
        canvas.drawLine(previous, position, ink);
      }
      canvas.drawCircle(position, 4, ink);
      previous = position;
      previousDay = point.$1;
    }
  }

  @override
  bool shouldRepaint(_RequestsPainter old) =>
      old.points != points || old.range != range;
}
