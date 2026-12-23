import '../../../../core/constants/agro_icons.dart';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../../core/router/navigation.dart';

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
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => context.pushOnce(
            producer
                ? '${AppRoutes.products}?mine=true'
                : AppRoutes.profileOrders,
          ),
          icon: Icon(
            producer ? AgroIcons.inventory : AgroIcons.orders,
            size: 20,
          ),
          label: Text(producer ? 'Mi inventario' : 'Mis pedidos'),
        ),
        OutlinedButton.icon(
          onPressed: () => context.pushOnce(
            producer ? AppRoutes.producerRoutes : AppRoutes.visitRequests,
          ),
          icon: Icon(
            producer ? AgroIcons.journeys : Icons.event_available_outlined,
            size: 20,
          ),
          label: Text(producer ? 'Mis recorridos' : 'Mis visitas'),
        ),
        if (producer)
          OutlinedButton.icon(
            onPressed: () => context.pushOnce(AppRoutes.producerReports),
            icon: const Icon(Icons.insights_outlined, size: 20),
            label: const Text('Reportes'),
          ),
      ],
    );
  }
}
