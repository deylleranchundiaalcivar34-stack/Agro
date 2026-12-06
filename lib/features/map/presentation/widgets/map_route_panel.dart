import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_durations.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/route_preview.dart';

class MapRoutePanel extends StatelessWidget {
  const MapRoutePanel({
    super.key,
    required this.route,
    required this.destination,
    required this.onClose,
  });

  final RoutePreview route;
  final String destination;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final distance = route.distanceKilometers < 1
        ? '${route.distanceMeters.round()} m'
        : '${route.distanceKilometers.toStringAsFixed(1).replaceFirst('.', ',')} km';
    final minutes = route.durationMinutes;
    final duration = minutes < 60
        ? '$minutes min'
        : '${minutes ~/ 60} h ${minutes % 60} min';

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppDurations.resolve(
        context,
        const Duration(milliseconds: 200),
      ),
      curve: Curves.easeOutCubic,
      builder: (_, progress, child) => Transform.translate(
        offset: Offset(0, 10 * (1 - progress)),
        child: Opacity(opacity: progress, child: child),
      ),
      child: RepaintBoundary(
        child: Material(
          color: AppColors.surface,
          elevation: 5,
          shadowColor: AppColors.primaryDark.withValues(alpha: .25),
          shape: AgroUi.panelShape,
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AgroUi.inset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const CircleAvatar(
                      backgroundColor: AppColors.primarySurface,
                      foregroundColor: AppColors.primaryDark,
                      child: Icon(Icons.directions_car_outlined, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ruta a $destination',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'En auto',
                            style: theme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar ruta',
                      onPressed: onClose,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final largeText =
                        MediaQuery.textScalerOf(context).scale(16) > 24;
                    final stacked = largeText && constraints.maxWidth < 320;
                    final width = stacked
                        ? constraints.maxWidth
                        : (constraints.maxWidth - 8) / 2;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: width,
                          child: _RouteMetric(
                            icon: Icons.schedule_rounded,
                            label: 'Tiempo estimado',
                            value: duration,
                            primary: true,
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: _RouteMetric(
                            icon: Icons.route_outlined,
                            label: 'Distancia',
                            value: distance,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Zona pública aproximada · Sin tráfico en vivo',
                  style: theme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RouteMetric extends StatelessWidget {
  const _RouteMetric({
    required this.icon,
    required this.label,
    required this.value,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: primary ? AppColors.primarySurface : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: AppColors.primaryDark, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.labelMedium?.copyWith(
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: theme.titleLarge?.copyWith(
                  color: AppColors.primaryDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
