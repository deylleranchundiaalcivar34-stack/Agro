import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../data/models/producer_journey.dart';

class JourneyStopTile extends StatelessWidget {
  const JourneyStopTile({
    super.key,
    required this.stop,
    required this.index,
    required this.count,
    required this.label,
    required this.role,
    required this.enabled,
    required this.onAction,
    this.extraInfo,
    this.weather,
    this.readOnly = false,
  });
  final JourneyStop stop;
  final String? extraInfo;
  final Widget? weather;
  final int index, count;
  final String label, role;
  final bool enabled;
  final bool readOnly;
  final ValueChanged<String> onAction;
  Widget _dragTarget(Widget child) => readOnly
      ? child
      : ReorderableDragStartListener(
          index: index,
          enabled: enabled,
          child: Tooltip(
            message: 'Arrastrar parada $label',
            child: Semantics(
              label: 'Arrastrar parada $label',
              hint: 'También puedes reordenar desde Opciones de parada.',
              child: child,
            ),
          ),
        );
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    child: IntrinsicHeight(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 80),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 48,
              child: _dragTarget(
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: Column(
                        children: [
                          Expanded(
                            child: Center(
                              child: index > 0
                                  ? Container(
                                      width: 2,
                                      color: AppColors.primary.withValues(
                                        alpha: .3,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                          const SizedBox(height: 34),
                          Expanded(
                            child: Center(
                              child: index < count - 1
                                  ? Container(
                                      width: 2,
                                      color: AppColors.primary.withValues(
                                        alpha: .3,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Center(
                      child: CircleAvatar(
                        radius: 17,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          label,
                          style: const TextStyle(color: AppColors.surface),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: InkWell(
                onTap: enabled ? () => onAction('edit') : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stop.name,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        index == 0
                            ? 'Origen del recorrido'
                            : '$role · ${stop.visitMinutes} min de visita',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (extraInfo != null)
                        Text(
                          extraInfo!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ?weather,
                    ],
                  ),
                ),
              ),
            ),
            if (!readOnly)
              Center(
                child: PopupMenuButton<String>(
                  tooltip: 'Opciones de parada $label',
                  enabled: enabled,
                  onSelected: onAction,
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Editar nombre y duración'),
                    ),
                    const PopupMenuItem(
                      value: 'location',
                      child: Text('Cambiar ubicación en mapa'),
                    ),
                    if (index > 0)
                      const PopupMenuItem(
                        value: 'up',
                        child: Text('Mover arriba'),
                      ),
                    if (index < count - 1)
                      const PopupMenuItem(
                        value: 'down',
                        child: Text('Mover abajo'),
                      ),
                    const PopupMenuItem(
                      value: 'remove',
                      child: Text(
                        'Eliminar parada',
                        style: TextStyle(color: AppColors.error),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    ),
  );
}
