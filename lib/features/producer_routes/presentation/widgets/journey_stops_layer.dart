import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_colors.dart';

/// Agrupa únicamente la representación; nunca desplaza coordenadas del plan.
class JourneyStopsLayer extends StatelessWidget {
  const JourneyStopsLayer({
    super.key,
    required this.points,
    required this.names,
    this.states = const [],
    this.next,
    this.onSelect,
  });
  final List<LatLng> points;
  final List<String> names, states;
  final int? next;
  final ValueChanged<LatLng>? onSelect;
  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final groups = <List<int>>[];
    for (var i = 0; i < points.length; i++) {
      final p = camera.project(points[i]);
      final nearby = groups.where((g) {
        final q = camera.project(points[g.first]);
        return (p - q).magnitude < 48;
      }).firstOrNull;
      if (nearby == null) {
        groups.add([i]);
      } else {
        nearby.add(i);
      }
    }
    return MarkerLayer(
      markers: [for (final group in groups) _marker(context, group)],
    );
  }

  Marker _marker(BuildContext context, List<int> group) {
    final i = group.first;
    final cluster = group.length > 1;
    final state = i < states.length ? states[i] : 'pendiente';
    final active = group.contains(next);
    final color = active
        ? AppColors.primary
        : state == 'completada'
        ? AppColors.textSecondary
        : state == 'omitida'
        ? AppColors.textSecondary
        : AppColors.primaryDark;
    final label = cluster
        ? group.map((i) => String.fromCharCode(65 + i)).join(' · ')
        : String.fromCharCode(65 + i);
    final description = group
        .map((n) => '${String.fromCharCode(65 + n)} · ${names[n]}')
        .join('\n');
    return Marker(
      point: points[i],
      width: 48,
      height: 48,
      child: Semantics(
        button: true,
        label: description,
        child: Tooltip(
          message: description,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text(cluster ? 'Paradas en esta zona' : names[i]),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final n in group)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${String.fromCharCode(65 + n)} · ${names[n]}',
                            ),
                            trailing: const Icon(
                              Icons.center_focus_strong_outlined,
                            ),
                            onTap: () {
                              Navigator.pop(c);
                              onSelect?.call(points[n]);
                            },
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cerrar'),
                    ),
                  ],
                ),
              ),
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    boxShadow: active
                        ? [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: .2),
                              spreadRadius: 4,
                            ),
                          ]
                        : null,
                    border: Border.all(
                      color: AppColors.surface,
                      width: active ? 3 : 2,
                    ),
                  ),
                  child: state == 'completada' && !cluster
                      ? const Icon(
                          Icons.check,
                          size: 16,
                          color: AppColors.surface,
                        )
                      : state == 'omitida' && !cluster
                      ? const Icon(
                          Icons.remove,
                          size: 16,
                          color: AppColors.surface,
                        )
                      : Text(
                          cluster ? '${group.length}' : label,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: AppColors.surface,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
