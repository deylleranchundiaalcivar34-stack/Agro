import 'package:flutter/material.dart';

import '../../../../core/constants/agro_icons.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/router/navigation.dart';
import '../../../../core/widgets/agro_ui.dart';

class HomeRoleShortcuts extends StatelessWidget {
  const HomeRoleShortcuts({
    super.key,
    required this.producer,
    required this.canManage,
  });
  final bool producer, canManage;

  @override
  Widget build(BuildContext context) {
    if (!canManage) return const SizedBox.shrink();
    final tools = [
      (
        producer ? 'Inventario' : 'Mis pedidos',
        producer ? AgroIcons.inventory : AgroIcons.orders,
        producer ? '${AppRoutes.products}?mine=true' : AppRoutes.profileOrders,
      ),
      (
        producer ? 'Recorridos' : 'Mis visitas',
        producer ? AgroIcons.journeys : Icons.event_available_outlined,
        producer ? AppRoutes.producerRoutes : AppRoutes.visitRequests,
      ),
      if (producer) ('Reportes', AgroIcons.reports, AppRoutes.producerReports),
    ];
    return AgroPanel(
      padding: const EdgeInsets.all(AgroUi.gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Mis herramientas',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AgroUi.spaceSm),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final columns = constraints.maxWidth / tools.length >= 88 * scale
                  ? tools.length
                  : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 4) / columns;
              return Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final (label, icon, route) in tools)
                    SizedBox(
                      width: width,
                      child: TextButton(
                        onPressed: () => context.pushOnce(route),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primaryDark,
                          minimumSize: const Size(48, 64),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: AgroUi.icon),
                            const SizedBox(height: 6),
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (producer) ...[
            const SizedBox(height: AgroUi.spaceSm),
            AgroPanel(
              color: AppColors.surfaceVariant,
              padding: const EdgeInsets.all(AgroUi.gap),
              onTap: () => context.pushOnce(AppRoutes.producerReports),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        AgroIcons.assistant,
                        size: 18,
                        color: AppColors.primaryDark,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Decisiones con Gemini',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Revisa tu actividad, productos que requieren atención y recomendaciones basadas en tus datos.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Explorar mis análisis',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: AppColors.primaryDark),
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: AppColors.primaryDark,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
