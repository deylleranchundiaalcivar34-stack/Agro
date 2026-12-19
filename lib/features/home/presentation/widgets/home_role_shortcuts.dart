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
            producer ? Icons.inventory_2_outlined : Icons.receipt_long_outlined,
            size: 20,
          ),
          label: Text(producer ? 'Mi inventario' : 'Mis pedidos'),
        ),
        OutlinedButton.icon(
          onPressed: () => context.pushOnce(
            producer ? AppRoutes.producerRoutes : AppRoutes.visitRequests,
          ),
          icon: Icon(
            producer ? Icons.route_outlined : Icons.event_available_outlined,
            size: 20,
          ),
          label: Text(producer ? 'Mis recorridos' : 'Mis visitas'),
        ),
      ],
    );
  }
}
