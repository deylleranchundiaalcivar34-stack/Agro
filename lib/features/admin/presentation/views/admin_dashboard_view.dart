import 'package:flutter/material.dart';

import '../widgets/admin_placeholder.dart';

/// Presenta la sección inicial de administración.
class AdminDashboardView extends StatelessWidget {
  const AdminDashboardView({super.key});

  @override
  Widget build(BuildContext context) => const AdminPlaceholder(
    title: 'Inicio de administración',
    description: 'Selecciona una sección para conocer las funciones previstas para la administración.',
    icon: Icons.dashboard_outlined,
  );
}
