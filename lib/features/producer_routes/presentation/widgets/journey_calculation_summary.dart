import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../viewmodels/journey_planner_viewmodel.dart';
import '../../data/models/journey_schedule.dart';

String journeyTime(DateTime? value) {
  if (value == null) return 'Sin horario';
  final d = EcuadorClock.wall(value);
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String journeyDuration(num seconds) {
  final minutes = (seconds / 60).ceil();
  return minutes < 60
      ? '$minutes min'
      : '${minutes ~/ 60} h ${minutes % 60} min';
}

class JourneyCalculationSummary extends StatelessWidget {
  const JourneyCalculationSummary({
    super.key,
    required this.model,
    required this.onDeparture,
  });
  final JourneyPlannerViewModel model;
  final VoidCallback onDeparture;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.schedule, color: AppColors.primary),
        title: const Text('Salida'),
        subtitle: Text(journeyTime(model.departure)),
        trailing: const Icon(Icons.edit_outlined),
        onTap: model.saving ? null : onDeparture,
      ),
      if (model.calculation case final calculation?) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primarySurface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${(calculation.route.distanceMeters / 1000).toStringAsFixed(1)} km · ${journeyDuration(model.totalSeconds!)}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                'Conducción: ${journeyDuration(calculation.route.durationSeconds)} · visitas: ${journeyDuration(model.visitSeconds)}',
              ),
              if (model.departure != null)
                Text(
                  'Fin estimado: ${journeyTime(model.departure!.add(Duration(seconds: model.totalSeconds!)))}',
                ),
              const Text(
                'Estimaciones sin tráfico en vivo. La salida no incluye estancia en el origen.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}
