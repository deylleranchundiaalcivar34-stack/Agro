import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';

class ProducerRoutesView extends StatelessWidget {
  const ProducerRoutesView({super.key});

  @override
  Widget build(BuildContext context) => ProfileSubpage(
    title: 'Recorridos',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(
              Icons.bookmark_outline,
              color: AppColors.primary,
            ),
            title: const Text('Puntos frecuentes'),
            subtitle: const Text(
              'Guarda lugares para planificar tus recorridos.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.frequentPoints),
          ),
        ),
      ],
    ),
  );
}
