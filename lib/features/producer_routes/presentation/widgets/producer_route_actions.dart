import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';

class ProducerRouteActions extends StatelessWidget {
  const ProducerRouteActions({
    super.key,
    required this.onSavePoint,
    required this.onCreate,
    required this.onList,
  });
  final VoidCallback onSavePoint, onCreate, onList;
  Future<void> _open(BuildContext context) async {
    final action = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      elevation: 0,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Tus recorridos',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              subtitle: const Text('Planificación privada del productor'),
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: const Text('Guardar punto frecuente'),
              subtitle: const Text(
                'Desde el centro del mapa; podrás ajustar el lugar',
              ),
              onTap: () => Navigator.pop(context, 0),
            ),
            ListTile(
              leading: const Icon(Icons.add_road_outlined),
              title: const Text('Crear recorrido'),
              onTap: () => Navigator.pop(context, 1),
            ),
            ListTile(
              leading: const Icon(Icons.route_outlined),
              title: const Text('Mis recorridos'),
              onTap: () => Navigator.pop(context, 2),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 0:
        onSavePoint();
      case 1:
        onCreate();
      case 2:
        onList();
    }
  }

  @override
  Widget build(BuildContext context) => FloatingActionButton.small(
    heroTag: 'producer-route-actions',
    tooltip: 'Recorridos del productor',
    backgroundColor: AppColors.primary,
    foregroundColor: AppColors.surface,
    elevation: 1,
    onPressed: () => _open(context),
    child: const Icon(Icons.route_outlined),
  );
}
